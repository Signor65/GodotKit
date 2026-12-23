# Runs headless Godot stages for check.ps1 and verify.ps1. Godot exits 0 on script errors, so the output decides.
# Full logs go to <project>/.godot/godotkit/<time-pid>, which Git, the importer and exports all ignore. Each run gets its
# own folder, so two sessions in one project can't read each other's results. The last ten are kept.
. "$PSScriptRoot\godot-path.ps1"
$script:printed = [System.Collections.Generic.HashSet[string]]::new()

function Initialize-GodotRun([string]$Project, [string]$Godot) {
	if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) {
		Write-Output "CANNOT RUN: no project.godot in $Project"
		exit 2
	}
	$script:project = (Resolve-Path -LiteralPath $Project).ProviderPath.TrimEnd('\')
	$script:exe = Find-Godot $Godot
	if (-not $script:exe) {
		Write-Output 'CANNOT RUN: Godot not found. Pass -Godot <path> or set the GODOT environment variable.'
		exit 2
	}
	$script:runRoot = Join-Path $script:project '.godot\godotkit'
	$script:runName = "$(Get-Date -Format 'yyyyMMdd-HHmmss')-$PID"
	$script:logDir = Join-Path $script:runRoot $script:runName
	New-Item -ItemType Directory -Force -Path $script:logDir | Out-Null
	Get-ChildItem -LiteralPath $script:runRoot -Directory | Where-Object Name -match '^\d{8}-\d{6}-\d+$' | Sort-Object Name -Descending |
		Select-Object -Skip 10 | Remove-Item -Recurse -Force -ErrorAction Ignore
}

# Returns name, status (PASS, FAIL, SKIP), detail, seconds, errors (list), log (path), lines (raw output) and exit.
# -OutputOnly leaves judging the errors to the caller: test runners log expected errors.
function Invoke-GodotStage([string]$Name, [string[]]$GodotArgs, [int]$TimeoutSec, [switch]$OutputOnly, [switch]$Windowed) {
	$display = @(if ($Windowed) { '--windowed'; '--resolution'; '64x64' } else { '--headless' })
	$psi = [System.Diagnostics.ProcessStartInfo]::new($script:exe)
	$psi.Arguments = ($display + @('--no-header', '--path', $script:project) + $GodotArgs | ForEach-Object { '"{0}"' -f $_ }) -join ' '
	$psi.RedirectStandardOutput = $true
	$psi.RedirectStandardError = $true
	$psi.StandardOutputEncoding = $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
	$psi.UseShellExecute = $false
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	$proc = [System.Diagnostics.Process]::Start($psi)
	$out = $proc.StandardOutput.ReadToEndAsync()
	$err = $proc.StandardError.ReadToEndAsync()
	$timedOut = -not $proc.WaitForExit($TimeoutSec * 1000)
	if ($timedOut) {
		# The console exe is a wrapper, so stop its child too. Only this process tree: open editors are left alone.
		& taskkill.exe /T /F /PID $proc.Id 2>&1 | Out-Null
	}
	$proc.WaitForExit()
	$lines = ($out.Result + "`n" + $err.Result) -replace '\x1b\[[0-9;]*m', '' -split '\r?\n'
	$log = Join-Path $script:logDir (($Name -replace '[^\w.-]+', '_') + '.log')
	[IO.File]::WriteAllLines($log, [string[]]$lines)

	$errors = @(Get-GodotErrors $lines)
	$failed = $timedOut -or ($proc.ExitCode -ne 0) -or ($errors.Count -and -not $OutputOnly)
	$detail = if ($timedOut) { "timed out after ${TimeoutSec}s" } elseif ($errors.Count -and -not $OutputOnly) { "$($errors.Count) error(s)" } else { "exit $($proc.ExitCode)" }
	return [pscustomobject]@{
		name = $Name; status = $(if ($failed) { 'FAIL' } else { 'PASS' }); detail = $detail
		seconds = [math]::Round($clock.Elapsed.TotalSeconds, 1); errors = $errors; log = $log
		lines = $lines; exit = $proc.ExitCode; timedOut = $timedOut
	}
}

function Get-GodotErrors([string[]]$Lines) {
	for ($i = 0; $i -lt $Lines.Count; $i++) {
		if ($Lines[$i] -notmatch '^\s*((SCRIPT|USER|SHADER) )?ERROR:|^CHECK FAIL') { continue }
		$text = $Lines[$i].Trim()
		if ($i + 1 -lt $Lines.Count -and $Lines[$i + 1] -match '^\s+at: ') { $text += '  ' + $Lines[$i + 1].Trim() }
		$text
	}
}

function New-StageResult([string]$Name, [string]$Status, [string]$Detail) {
	return [pscustomobject]@{ name = $Name; status = $Status; detail = $Detail; seconds = 0; errors = @(); log = ''; lines = @(); exit = 0; timedOut = $false }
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

# Number and newest write time of the project's files, to skip an import when nothing changed.
function Get-ProjectStamp {
	$count = 0
	$newest = [datetime]::MinValue
	$pending = [System.Collections.Generic.Stack[string]]::new()
	$pending.Push($script:project)
	while ($pending.Count) {
		$dir = [IO.DirectoryInfo]::new($pending.Pop())
		foreach ($sub in $dir.GetDirectories()) { if ($sub.Name[0] -ne '.' -and $sub.Name -ne 'builds') { $pending.Push($sub.FullName) } }
		foreach ($file in $dir.GetFiles()) {
			$count++
			if ($file.LastWriteTimeUtc -gt $newest) { $newest = $file.LastWriteTimeUtc }
		}
	}
	return "$($script:exe)|$count|$($newest.Ticks)"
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
