# Runs headless Godot stages for check.ps1 and verify.ps1. Godot exits 0 on script errors, so the output decides.
# Full logs go to <project>/.godot/godotkit/<time-pid>, which Git, the importer and exports all ignore. Each run gets its
# own folder, so two sessions in one project can't read each other's results. The last ten are kept, and all that still run.
. "$PSScriptRoot\godot-path.ps1"
. "$PSScriptRoot\bounded-process.ps1"
$script:printed = [System.Collections.Generic.HashSet[string]]::new()

# verify.ps1 replaces this to answer in JSON.
function Stop-Setup([string]$Reason) { Write-Output "CANNOT RUN: $Reason"; exit 2 }

# Opens a file that nobody else can open until it is closed. Windows then deletes it, also when this process was killed.
# Returns nothing if it stays taken for longer than -WaitMs. Being a file, it also works for one folder with two drive letters.
function Open-Lock([string]$Path, [int]$WaitMs = 0) {
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	while ($true) {
		try { return [IO.FileStream]::new($Path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose) }
		catch [IO.IOException], [UnauthorizedAccessException] { if ($clock.ElapsedMilliseconds -ge $WaitMs) { return } }
		Start-Sleep -Milliseconds 50
	}
}

# Makes a folder for this run in $Root and removes the ones beyond the newest $Keep. A run holds .active open until its
# process ends, so a running one is never removed, however old. -Spare: a check on a folder, true to keep that one too.
function New-RunFolder([string]$Root, [int]$Keep, [scriptblock]$Spare = { $false }) {
	[void](New-Item -ItemType Directory -Force -Path $Root)
	$gate = Open-Lock (Join-Path $Root '.godotkit-lock') 10000
	$stem = Join-Path $Root "$(Get-Date -Format 'yyyyMMdd-HHmmss')-$PID"
	$run = $stem
	for ($n = 2; Test-Path -LiteralPath $run; $n++) { $run = "$stem-$n" }
	[void](New-Item -ItemType Directory -Path $run)
	$script:active = Open-Lock (Join-Path $run '.active')
	if ($gate) {  # otherwise another run is cleaning up
		Get-ChildItem -LiteralPath $Root -Directory | Where-Object Name -match '^\d{8}-\d{6}-[\d-]+$' | Sort-Object Name -Descending | Select-Object -Skip $Keep | ForEach-Object {
			$free = Open-Lock (Join-Path $_.FullName '.active')
			if (-not $free) { return }
			$free.Dispose()
			if (-not (& $Spare $_.FullName)) { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Ignore }
		}
		$gate.Dispose()
	}
	return $run
}

# Godot keeps settings, logs and the game's user:// in %APPDATA%\Godot, and calls it an error when it can't. In a sandbox, such as Codex's, only the project can be
# written. Then a headless run gets a folder of its own below .godot, so that its verdict is about the game. Everywhere else nothing changes.
# An export can't do without the real one, which has the templates and signing keys.
$script:noEngineFolder = '%APPDATA%\Godot can''t be written here, probably because of a sandbox, and an export needs it. Run this command again outside the sandbox, with the user''s approval.'
$script:engineFolder = $null
function Test-EngineFolder {
	if ($null -eq $script:engineFolder) {
		$script:engineFolder = $true
		$probe = Join-Path $env:APPDATA "Godot\godotkit-$([guid]::NewGuid().ToString('N')).tmp"
		try { [void][IO.Directory]::CreateDirectory((Split-Path $probe)); [IO.FileStream]::new($probe, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose).Dispose() }
		catch [UnauthorizedAccessException], [IO.IOException], [Security.SecurityException] { $script:engineFolder = $false }
	}
	return $script:engineFolder
}
function Get-RunEnvironment([hashtable]$More = @{}) {
	if (Test-EngineFolder) { return $More }
	$own = Join-Path $script:runRoot 'appdata'
	[void][IO.Directory]::CreateDirectory($own)
	return @{ APPDATA = $own; LOCALAPPDATA = $own } + $More
}

function Initialize-GodotRun([string]$Project, [string]$Godot) {
	if (-not (Test-Path -LiteralPath $Project -PathType Container) -or -not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) { Stop-Setup "no project.godot in $Project" }
	$script:project = (Resolve-Path -LiteralPath $Project).ProviderPath.TrimEnd('\')
	$script:exe = Find-Godot $Godot
	if (-not $script:exe) { Stop-Setup 'Godot not found. Pass -Godot <path> or set the GODOT environment variable.' }
	$script:runRoot = Join-Path $script:project '.godot\godotkit'
	$script:logDir = New-RunFolder $script:runRoot 10
	$script:runName = Split-Path $script:logDir -Leaf
}

# Returns name, status (PASS, FAIL, SKIP), detail, seconds, errors (list), log (path), lines (raw output) and exit.
# -OutputOnly leaves judging the errors to the caller, because tests can provoke errors on purpose.
function Invoke-GodotStage([string]$Name, [string[]]$GodotArgs, [int]$TimeoutSec, [switch]$OutputOnly, [switch]$Windowed, [switch]$AsPlayed, [hashtable]$Environment = @{}) {
	# -AsPlayed: the window that the project asks for
	$display = @(if ($AsPlayed) { } elseif ($Windowed) { '--windowed'; '--resolution'; '64x64' } else { '--headless' })
	$log = Join-Path $script:logDir (($Name -replace '[^\w.-]+', '_') + '.log')
	$run = Invoke-BoundedProcess $script:exe ($display + @('--no-header', '--path', $script:project) + $GodotArgs) $TimeoutSec $log -Environment (Get-RunEnvironment $Environment)
	$lines = [IO.File]::ReadAllText($log) -replace '\x1b\[[0-9;]*m', '' -split '\r?\n'
	[IO.File]::WriteAllLines($log, [string[]]$lines)

	$errors = @(Get-GodotErrors $lines)
	$failed = $run.timedOut -or ($run.exit -ne 0) -or ($errors.Count -and -not $OutputOnly)
	$stage = New-StageResult $Name $(if ($failed) { 'FAIL' } else { 'PASS' }) $(
		if ($run.timedOut) { "timed out after ${TimeoutSec}s" } elseif ($errors.Count -and -not $OutputOnly) { "$($errors.Count) error(s)" } else { "exit $($run.exit)" })
	$stage.seconds = $run.seconds; $stage.errors = $errors; $stage.log = $log
	$stage.lines = $lines; $stage.exit = $run.exit; $stage.timedOut = $run.timedOut
	return $stage
}

function Get-GodotErrors([string[]]$Lines) {
	for ($i = 0; $i -lt $Lines.Count; $i++) {
		if ($Lines[$i] -notmatch '^\s*((SCRIPT|USER|SHADER) )?ERROR:|^CHECK FAIL') { continue }
		# Said by Godot in Codex's sandbox, whose user can't read Windows' certificates. It is about the place, not the game; the log keeps it
		if ($Lines[$i] -match '^\s*ERROR: Failed to read the root certificate store\.\s*$' -and -not (Test-EngineFolder)) { continue }
		$text = $Lines[$i].Trim()
		if ($i + 1 -lt $Lines.Count -and $Lines[$i + 1] -match '^\s+at: ') { $text += '  ' + $Lines[$i + 1].Trim() }
		$text
	}
}

function New-StageResult([string]$Name, [string]$Status, [string]$Detail) {
	return [pscustomobject]@{ name = $Name; status = $Status; detail = $Detail; seconds = 0; errors = @(); log = ''; lines = @(); exit = 0; timedOut = $false; counts = $null; absent = $false }
}

function Write-Stage($Stage, [int]$MaxErrors = 20) {
	$time = if ($Stage.seconds) { ", $($Stage.seconds)s" } else { '' }
	Write-Output "$($Stage.status) $($Stage.name): $($Stage.detail)$time"
	if ($Stage.status -ne 'FAIL') { return }
	# The same broken file usually fails every stage. Print each error once.
	$new = @($Stage.errors | Where-Object { $script:printed.Add($_) })
	$new | Select-Object -First $MaxErrors | ForEach-Object { "  $_" }
	if ($new.Count -gt $MaxErrors) { "  ... $($new.Count - $MaxErrors) more" }
	if ($Stage.errors.Count -gt $new.Count) { "  $($Stage.errors.Count - $new.Count) already shown above" }
	if ($Stage.log) { "  log: $($Stage.log)" }
}

# Number of the project's files, and the sums of their write times and sizes, to skip an import when nothing changed. The newest
# time alone would miss an older file that is put back.
function Get-ProjectStamp {
	$count = 0
	$times = $sizes = [decimal]0
	$pending = [System.Collections.Generic.Stack[string]]::new()
	$pending.Push($script:project)
	while ($pending.Count) {
		$dir = [IO.DirectoryInfo]::new($pending.Pop())
		foreach ($sub in $dir.GetDirectories()) { if ($sub.Name[0] -ne '.' -and $sub.Name -ne 'builds') { $pending.Push($sub.FullName) } }
		foreach ($file in $dir.GetFiles()) {
			$count++
			$times += $file.LastWriteTimeUtc.Ticks
			$sizes += $file.Length
		}
	}
	return "$($script:exe)|$count|$times|$sizes"
}

function Invoke-ImportStage([int]$TimeoutSec) {
	$stampFile = Join-Path $script:runRoot 'import.stamp'
	if ((Test-Path -LiteralPath $stampFile) -and [IO.File]::ReadAllText($stampFile) -eq (Get-ProjectStamp)) {
		return New-StageResult 'import' 'SKIP' 'no files changed since the last clean import'
	}
	Remove-Item -LiteralPath $stampFile -ErrorAction Ignore
	$stage = Invoke-GodotStage 'import' @('--import') $TimeoutSec
	if ($stage.status -eq 'PASS') { [IO.File]::WriteAllText($stampFile, (Get-ProjectStamp)) }
	return $stage
}

# Import, load every script and scene, then run the game. Emits one result per stage.
function Invoke-HealthStages([string]$Scene, [int]$Frames, [int]$TimeoutSec, [switch]$NoRun) {
	Invoke-ImportStage $TimeoutSec
	Invoke-GodotStage 'load' @('--script', "$PSScriptRoot\load_all.gd") $TimeoutSec
	if ($NoRun) { return }
	if (-not $Scene -and [IO.File]::ReadAllText((Join-Path $script:project 'project.godot')) -notmatch '(?m)^run/main_scene=".+"') {
		return New-StageResult 'run' 'SKIP' 'the project has no main scene; pass -Scene'
	}
	$run = @('--quit-after', "$Frames")
	if ($Scene) { $run += $Scene }
	Invoke-GodotStage "run $Frames frames" $run $TimeoutSec
}

# Headless Godot doesn't compile shaders, so this one opens a tiny window. Returns nothing when there are no shader files.
function Invoke-ShaderStage([int]$TimeoutSec, [switch]$Skip) {
	$shaders = @(Get-ChildItem -LiteralPath $script:project -Recurse -Filter '*.gdshader' | Where-Object { $_.FullName.Substring($script:project.Length) -notmatch '\\(\.[^\\]+|addons|android)\\' })
	if (-not $shaders) { return }
	if ($Skip) { return New-StageResult 'shaders' 'SKIP' "$($shaders.Count) file(s) not compiled headless; use -Mode Full or shot.gd to check them" }
	Invoke-GodotStage 'shaders' @('--script', "$PSScriptRoot\load_all.gd", '--', '--shaders') $TimeoutSec -Windowed
}
