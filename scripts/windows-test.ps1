<#
.SYNOPSIS
  Export a Windows build of a game, start it and check that it survives what a desktop does to it. Needs no Android tools.
.DESCRIPTION
  -Steps, in this order whatever order they are given in (default all):
    export    debug build to builds/windows/<name>-debug.exe with the export preset, checked for errors and freshness
    start     launch in a window, wait -Wait seconds, check the process, its window and its log
    shot      picture of the game's own window, also when another one covers it
    minimise  minimised and brought back: same process, same size, no errors, and a picture, since a black window logs nothing
    close     the window's close button: the game ends by itself, with exit code 0 and no errors
  -Release    a release build instead, builds/windows/<name>.exe. Signing and publishing aren't done here.
  -Size       window size, such as 2560x1080 for an ultrawide screen. -Fullscreen starts it that way. Default: as the project says
  -Preset     default: the one named in .gamekit.json, or 'Windows'
  -Exe        test this build instead of the usual place. It is never exported over, so the export step is left out
  The game gets an empty user folder of its own, so the player's saves and settings are neither used nor changed. -OwnUserData uses the real one.
  A window opens for some seconds and may take the focus. Says nothing about how the game feels, about other PCs, or about a real Alt-Tab in play.
  Logs and pictures: <project>/.godot/godotkit/<run>. -Json prints one JSON object instead.
  Exit codes: 0 passed, 1 failed, 2 could not run (no preset, no export templates, or windows isn't a target of this game).
.EXAMPLE
  pwsh -File windows-test.ps1 -Project .
  pwsh -File windows-test.ps1 -Project . -Steps start,shot -Size 2560x1080
#>
#Requires -Version 7.5
param(
	[string]$Project = '.',
	[string[]]$Steps = @('export', 'start', 'shot', 'minimise', 'close'),
	[string]$Preset = '',
	[string]$Exe = '',
	[string]$Size = '',
	[switch]$Fullscreen,
	[switch]$Release,
	[switch]$OwnUserData,
	[int]$Wait = 5,
	[int]$TimeoutSec = 300,
	[string]$Godot = '',
	[switch]$Json
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-run.ps1"
. "$PSScriptRoot\profile.ps1"
$build = $Exe
$stages = [Collections.Generic.List[object]]::new()
$picture = ''
function Stop-Setup([string]$Reason) { if ($Json) { [ordered]@{ result = 'NOT RUN'; exit = 2; reason = $Reason; stages = @() } | ConvertTo-Json -Compress } else { Write-Output "CANNOT RUN: $Reason" }; exit 2 }
function Exit-Test {
	$failed = $stages.status -contains 'FAIL'
	if ($Json) {
		$list = @($stages | ForEach-Object { [ordered]@{ name = $_.name; status = $_.status; detail = $_.detail; seconds = $_.seconds; errors = @($_.errors | Select-Object -First 20); log = $_.log } })
		[ordered]@{ result = $(if ($failed) { 'FAILED' } else { 'passed' }); exit = [int]$failed; exe = $build; picture = $picture; stages = $list } | ConvertTo-Json -Depth 6 -Compress
	} else { Write-Output "Windows test $(if ($failed) { 'FAILED' } else { 'passed, on this PC' })" }
	exit [int]$failed
}
function Add-Stage([string]$Name, [bool]$Ok, [string]$Detail, [string[]]$Errors = @(), [string]$Log = '') {
	$stage = New-StageResult $Name $(if ($Ok) { 'PASS' } else { 'FAIL' }) $Detail
	$stage.errors = $Errors
	$stage.log = $Log
	$stages.Add($stage)
	if (-not $Json) { Write-Stage $stage }
}

$known = 'export', 'start', 'shot', 'minimise', 'close'
# pwsh -File passes "a,b" as one string
$Steps = @($Steps -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
if (-not $Steps -or ($Steps | Where-Object { $_ -notin $known })) { Stop-Setup "unknown step. Use: $($known -join ', ')" }
if ($Exe) {
	if ($PSBoundParameters.ContainsKey('Steps') -and 'export' -in $Steps) { Stop-Setup '-Exe is a build to test, and the export step would write over it. Leave out one of the two.' }
	$Steps = @($Steps | Where-Object { $_ -ne 'export' })
}
if ($Size -and $Size -notmatch '^[1-9]\d{2,4}x[1-9]\d{2,4}$') { Stop-Setup "-Size takes width x height, such as 1280x720, not '$Size'" }
if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) { Stop-Setup "no project.godot in $Project" }
$game = Get-GameProfile $Project
$refused = Get-TargetRefusal $game 'windows'
if ($refused) { Stop-Setup $refused }
if (-not $Json) { Get-SecondTargetNote $game 'windows' }
if (-not $Preset) { $Preset = if ($game.source -eq 'file') { $game.targets.windows.exportPreset } else { (Select-ExportPreset (Get-ExportPresets $Project) 'windows').name ?? 'Windows' } }
Initialize-GodotRun $Project $Godot

$name = (ConvertFrom-GodotString (Read-ProjectSetting ([IO.File]::ReadAllText("$project\project.godot")) 'application' 'config/name')) -replace '[^A-Za-z0-9]', ''
if (-not $name) { $name = 'game' }
if (-not $build) { $build = "$project\builds\windows\$($name.ToLower())$(if (-not $Release) { '-debug' }).exe" }
$build = [IO.Path]::GetFullPath($build, $PWD.ProviderPath)

if ('export' -in $Steps) {
	if (-not (Get-ExportPresets $project | Where-Object { $_.name -eq $Preset -and $_.platform -eq $platforms.windows.export })) { Stop-Setup "no Windows preset called '$Preset' in export_presets.cfg. $PSScriptRoot\..\templates\platforms\windows\export_preset.cfg is one to copy." }
	if (-not (Test-EngineFolder)) { Stop-Setup $noEngineFolder }
	[void](New-Item -ItemType Directory -Force (Split-Path $build))
	$started = [datetime]::UtcNow
	$stage = Invoke-GodotStage 'export' @($(if ($Release) { '--export-release' } else { '--export-debug' }), $Preset, $build) $TimeoutSec
	$fresh = (Test-Path -LiteralPath $build) -and (Get-Item -LiteralPath $build).LastWriteTimeUtc -ge $started
	if (-not $fresh) { $stage.status = 'FAIL'; $stage.detail += ', no new build was written' }
	elseif ($stage.status -eq 'PASS') { $stage.detail = '{0}, {1:n1} MB, {2}' -f $(if ($Release) { 'release' } else { 'debug' }), ((Get-ChildItem -LiteralPath (Split-Path $build) -File | Where-Object { $_.BaseName -eq [IO.Path]::GetFileNameWithoutExtension($build) } | Measure-Object Length -Sum).Sum / 1MB), $build }
	$stages.Add($stage)
	if (-not $Json) { Write-Stage $stage }
	if ($stage.status -eq 'FAIL') { Exit-Test }
}
$Steps = @($known | Where-Object { $_ -in $Steps -and $_ -ne 'export' })
if (-not $Steps) { Exit-Test }
if (-not (Test-Path -LiteralPath $build)) { Stop-Setup "no build at $build. Add the export step." }

if (-not ('GodotKit.Window' -as [type])) {
	Add-Type -Namespace GodotKit -Name Window -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
[DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
[DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr window, out Rect rect);
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr window, IntPtr target, uint flags);
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr a, IntPtr b, uint flags, uint milliseconds, out IntPtr answer);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr a, IntPtr b);
'@
}
# Real pixels, also on a screen with scaling
[void][GodotKit.Window]::SetThreadDpiAwarenessContext([IntPtr]::new(-4))
Add-Type -AssemblyName System.Drawing.Common -ErrorAction Ignore

$logFile = "$logDir\game.log"
$read = 0
# What the game said since the last call
function Read-News {
	$text = foreach ($file in "$logDir\game.out", "$logDir\game.err") {
		$reader = [IO.StreamReader]::new([IO.FileStream]::new($file, 'Open', 'Read', 'ReadWrite, Delete')); try { $reader.ReadToEnd() } finally { $reader.Dispose() }
	}
	$lines = @(($text -join "`n") -replace '\x1b\[[0-9;]*m', '' -split '\r?\n')
	[IO.File]::WriteAllLines($logFile, [string[]]$lines)
	$errors = @(Get-GodotErrors $lines)
	$new = @($errors | Select-Object -Skip $script:read)
	$script:read = $errors.Count
	return [pscustomobject]@{ lines = $lines; errors = $new }
}
function Get-WindowSize {
	$rect = [GodotKit.Window+Rect]::new()
	[void][GodotKit.Window]::GetClientRect($window, [ref]$rect)
	return "$($rect.Right)x$($rect.Bottom)"
}
# Returns the file and how many different colours a grid over the picture has. One colour is an empty scene, or a black window.
function Save-Picture([string]$Name) {
	$width, $height = (Get-WindowSize) -split 'x' | ForEach-Object { [int]$_ }
	if ($width -lt 1 -or $height -lt 1) { return @{ colours = 0; file = '' } }
	$bitmap = [System.Drawing.Bitmap]::new($width, $height)
	try {
		$canvas = [System.Drawing.Graphics]::FromImage($bitmap)
		$handle = $canvas.GetHdc()
		try { $ok = [GodotKit.Window]::PrintWindow($window, $handle, 3) } finally { $canvas.ReleaseHdc($handle); $canvas.Dispose() }  # 3: without the frame, with what the graphics card drew
		if (-not $ok) { return @{ colours = 0; file = '' } }
		$seen = [Collections.Generic.HashSet[int]]::new()
		for ($x = 0; $x -lt 40; $x++) { for ($y = 0; $y -lt 40; $y++) { [void]$seen.Add($bitmap.GetPixel([int](($x + 0.5) * $width / 40), [int](($y + 0.5) * $height / 40)).ToArgb()) } }
		$bitmap.Save("$logDir\$Name.png", [System.Drawing.Imaging.ImageFormat]::Png)
		return @{ colours = $seen.Count; file = "$logDir\$Name.png" }
	} finally { $bitmap.Dispose() }
}

$with = @(if ($Fullscreen) { '--fullscreen' } elseif ($Size) { '--windowed'; '--resolution'; $Size })
$own = @{}
if (-not $OwnUserData) { foreach ($key in 'APPDATA', 'LOCALAPPDATA') { $own[$key] = "$logDir\user"; [void](New-Item -ItemType Directory -Force "$logDir\user") } }
$start = @{ FilePath = $build; WorkingDirectory = (Split-Path $build); PassThru = $true; RedirectStandardOutput = "$logDir\game.out"; RedirectStandardError = "$logDir\game.err" }
if ($with) { $start.ArgumentList = $with }
if ($own.Count) { $start.Environment = $own }
$job = [GodotKit.Job]::CreateJobObject([IntPtr]::Zero, $null)
$process = Start-Process @start
try {
	[void][GodotKit.Job]::AssignProcessToJobObject($job, $process.Handle)
	$window = [IntPtr]::Zero
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	while ($window -eq [IntPtr]::Zero -and -not $process.HasExited -and $clock.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 100; $process.Refresh(); $window = $process.MainWindowHandle }
	# The window is there before the first frame, which can take seconds on a first start without a shader cache. A game that plays answers messages, so several answers mean frames.
	# A window that Windows takes for hung gives no answer at once, so only answers count.
	function Test-Answer([int]$Milliseconds) { $answer = [IntPtr]::Zero; return [GodotKit.Window]::SendMessageTimeout($window, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, $Milliseconds, [ref]$answer) -ne [IntPtr]::Zero }
	for ($answers = 0; $answers -lt 10 -and $window -ne [IntPtr]::Zero -and -not $process.HasExited -and $clock.Elapsed.TotalSeconds -lt 60; ) { if (Test-Answer 10000) { $answers++ }; Start-Sleep -Milliseconds 50 }
	$up = [math]::Round($clock.Elapsed.TotalSeconds, 1)
	if (-not $process.HasExited) { [void]$process.WaitForExit($Wait * 1000) }
	# Frozen: the window is there, and nobody plays. A game that loads something big doesn't answer for a while either, so it gets 30 seconds
	$since = [System.Diagnostics.Stopwatch]::StartNew(); $frozen = $window -ne [IntPtr]::Zero
	while ($frozen -and -not $process.HasExited -and $since.Elapsed.TotalSeconds -lt 30) { if (Test-Answer 5000) { $frozen = $false } else { Start-Sleep -Milliseconds 200 } }
	if ($process.HasExited) { $frozen = $false }
	$silent = [math]::Round($since.Elapsed.TotalSeconds)
	$news = Read-News
	$driver = @($news.lines | Where-Object { $_ -match '^(D3D12|Vulkan|OpenGL|OpenGL API)\b' })[0]
	$state = if ($process.HasExited) { "the game ended by itself after $([math]::Round($clock.Elapsed.TotalSeconds, 1))s, exit code $($process.ExitCode)" } elseif ($window -eq [IntPtr]::Zero) { 'the game runs, but no window came up in 30 seconds' } elseif ($frozen) { "the game is frozen: its window gave no answer for 30 seconds" } else { "running, up after ${up}s, window $(Get-WindowSize)$(if ($driver) { ", $($driver.Trim())" })$(if ($silent -ge 1) { ". After $Wait seconds it didn't answer for $silent more, as a player would see: loading, or stuck?" })" }
	$alive = -not $process.HasExited -and $window -ne [IntPtr]::Zero -and -not $frozen
	if ('start' -in $Steps -or -not $alive -or $news.errors) { Add-Stage 'start' ($alive -and -not $news.errors) "$state$(if ($news.errors) { ', with errors in the log' })" $news.errors $logFile }
	if (-not $alive) { Exit-Test }

	$before = $null
	if ('shot' -in $Steps -or 'minimise' -in $Steps) { $before = Save-Picture 'shot' }
	if ('shot' -in $Steps) {
		$picture = $before.file
		Add-Stage 'shot' ([bool]$before.file) $(if ($before.file) { "$($before.file)$(if ($before.colours -eq 1) { ', one colour only: an empty scene, or a black window' })" } else { 'the window gave no picture' })
	}
	if ('minimise' -in $Steps) {
		$was = Get-WindowSize
		[void][GodotKit.Window]::ShowWindow($window, 6)
		Start-Sleep -Milliseconds 1500
		$down = [GodotKit.Window]::IsIconic($window)
		[void][GodotKit.Window]::ShowWindow($window, 9)
		[void]$process.WaitForExit(1500)
		$news = Read-News
		$after = if (-not $process.HasExited) { Save-Picture 'minimise' }
		$wrong = if ($process.HasExited) { "the game ended, exit code $($process.ExitCode)" } elseif (-not $down) { 'the window could not be minimised' } elseif ([GodotKit.Window]::IsIconic($window)) { 'the window did not come back' }
		elseif ((Get-WindowSize) -ne $was) { "the window was $was and is now $(Get-WindowSize)" } elseif ($before.colours -gt 1 -and $after.colours -le 1) { "the window has one colour only now: $($after.file)" }
		Add-Stage 'minimise' (-not $wrong -and -not $news.errors) $(if ($wrong) { $wrong } else { "minimised and back, still $was, $($after.file)$(if ($news.errors) { ', with errors in the log' })" }) $news.errors $logFile
	}
	if ('close' -in $Steps -and $process.HasExited) {
		$news = Read-News
		Add-Stage 'close' $false "the game had ended by itself before its window was closed, exit code $($process.ExitCode)" $news.errors $logFile
	} elseif ('close' -in $Steps) {
		[void][GodotKit.Window]::PostMessage($window, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
		$ended = $process.WaitForExit(10000)
		if ($ended) { $process.WaitForExit() }
		$news = Read-News
		$detail = if (-not $ended) { 'still running 10 seconds after its window was closed. If the game asks first, check that by hand and leave out this step' } else { "ended by itself, exit code $($process.ExitCode)$(if ($news.errors) { ', with errors in the log' })" }
		Add-Stage 'close' ($ended -and $process.ExitCode -eq 0 -and -not $news.errors) $detail $news.errors $logFile
	}
} finally {
	if (-not $process.HasExited) { [void][GodotKit.Job]::TerminateJobObject($job, 1); if (-not $process.WaitForExit(3000)) { $process.Kill($true) } }
	[void][GodotKit.Job]::CloseHandle($job)
}
Exit-Test
