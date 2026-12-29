<#
.SYNOPSIS
  Reads what the development tools captured in a game, replays it, or fetches it from an Android device.
.DESCRIPTION
  A capture is a folder in user://devtools: a picture, the state, the settings, the metrics, the errors, and the last seconds as a recording. Reading needs no Godot.
  -List       (default) the captures of this game, the newest first
  -Latest     what the newest one says. -Id <id> for another one, -Json for its report as it is
  -Replay     plays its recording again with the code as it is now, and says whether the failure comes back
              -StopAtTick n ends there. -Show does it in a window, at normal speed, and stays there held.
  -Note, -Protect, -Unprotect   for one capture. Protected ones are never removed to make room.
  -Pull       copies the newest capture, or -Id, from the debug build on an Android device to user://devtools/pulled. The copy on the device stays.
              -Preset <name> fetches that preset instead, into the presets of this PC. It never replaces another one.
              -Serial names the device; without it, the only running emulator is used. -List -Serial <device> lists what is there.
              -Package if it differs from the first Android preset.
  Exit codes: 0 done; for -Replay: 0 the same course, or proven to be fixed, 1 the failure came back, the course differs or the proof has a gap, 2 it can't be replayed;
  otherwise 2 not found or not possible.
.EXAMPLE
  pwsh -File capture.ps1 -Project . -Latest
  pwsh -File capture.ps1 -Project . -Id 20261223-163703-838-7256 -Replay -StopAtTick 360
  pwsh -File capture.ps1 -Project . -Pull -Serial emulator-5554
#>
#Requires -Version 7.5
param(
	[string]$Project = '.',
	[switch]$List,
	[switch]$Latest,
	[string]$Id = '',
	[switch]$Json,
	[switch]$Replay,
	[string]$StopAtTick = '',
	[switch]$Show,
	[string]$Note = '',
	[switch]$Protect,
	[switch]$Unprotect,
	[switch]$Pull,
	[string]$Preset = '',
	[string]$Serial = '',
	[string]$Package = '',
	[int]$TimeoutSec = 60,
	[string]$Godot = ''
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\devtools-data.ps1"
. "$PSScriptRoot\godot-run.ps1"
function Stop-Setup([string]$Reason) { if ($Json) { @{ error = $Reason; exit = 2 } | ConvertTo-Json -Compress } else { Write-Output "NOT POSSIBLE: $Reason" }; exit 2 }
if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) { Stop-Setup "no project.godot in $Project" }
$Project = (Resolve-Path -LiteralPath $Project).ProviderPath.TrimEnd('\')
$user = Get-GodotUserData $Project
$projectId = Get-ProjectId $Project
if (-not $projectId) { Stop-Setup 'devtools\devtools.json with the project_id is missing or damaged. See devtools.ps1 -Status.' }
if ($Id -and -not (Test-DataName $Id)) { Stop-Setup "'$Id' isn't the id of a capture" }

function Get-Line($Id, $Report, [string]$Extra = '') {
	$what = if ($Report.failure) { "$($Report.failure.check) failed at tick $($Report.failure.tick)" } elseif ($null -ne $Report.tick) { "tick $($Report.tick)" } else { $Report.scene }
	return "$Id  $what$(if ($Report.scenario) { "  $($Report.scenario), seed $($Report.seed)" })  replay: $($Report.support.replay)$(if ($Report.protected) { '  protected' })$Extra$(if ($Report.note) { "  '$($Report.note)'" })"
}

# --- From a device

if ($Preset -and (-not $Pull -or $Id)) { Stop-Setup '-Preset goes with -Pull, and without -Id.' }
if ($Preset -and -not (Test-DataName $Preset)) { Stop-Setup "'$Preset' isn't a preset name" }
if ($Pull -or ($List -and $Serial)) {
	. "$PSScriptRoot\android-sdk.ps1"
	. "$PSScriptRoot\android-device.ps1"
	$exe = Find-Godot $Godot
	$sdk, $null = Find-AndroidSdk (Read-GodotEditorSettings $(if ($exe) { ((& $exe --version) | Select-Object -Last 1).Trim() } else { '4.8' }))
	$adb = Join-Path $sdk 'platform-tools\adb.exe'
	if (-not (Test-Path -LiteralPath $adb)) { Stop-Setup "no Android SDK at $sdk. Run android-doctor.ps1." }
	if (-not $Package) {
		$presets = if (Test-Path -LiteralPath "$Project\export_presets.cfg") { [IO.File]::ReadAllText("$Project\export_presets.cfg") } else { '' }
		if ($presets -notmatch '(?m)^package/unique_name="([^"]+)"') { Stop-Setup 'no Android preset names a package. Pass -Package.' }
		$Package = $Matches[1]
	}
	if ($Package -notmatch '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$') { Stop-Setup "'$Package' isn't a package name" }
	$adbWasRunning = [bool](Get-Process adb -ErrorAction Ignore)
	$part = ''
	$code = 0
	try {
		$chosen = Select-AndroidDevice
		if ($chosen.error) { Stop-Setup $chosen.error }
		$Serial = $chosen.serial
		$places = "files/devtools/$(if ($Preset) { 'presets' } else { 'captures' })"
		# run-as works for debug builds only, and reaches nothing but this one app's data
		$answer = Invoke-Shell "run-as $Package ls $places"
		if ($answer -match 'not debuggable') { Stop-Setup "the $Package on $Serial isn't a debug build, so its data can't be read. Release builds have no tools anyway." }
		if ($answer -match "unknown package|is not installed|couldn't stat|run-as: ") { Stop-Setup "$Package on ${Serial}: $(($answer -split '\r?\n')[0])" }
		$there = @(if ($answer -notmatch 'No such file') { $answer -split '\r?\n' | ForEach-Object { if ($Preset) { $_ -replace '\.json$' } else { $_ } } | Where-Object { Test-DataName $_ } | Sort-Object -Descending })
		$device = "$Serial, $(Invoke-Shell 'getprop ro.product.model'), Android $(Invoke-Shell 'getprop ro.build.version.release')"
		if ($Preset -and $Preset -notin $there) { Stop-Setup "$Package on $device has no preset '$Preset'. There is: $(if ($there) { ($there | Sort-Object) -join ', ' } else { 'none' })" }
		if (-not $there) { Stop-Setup "$Package on $device has no captures. Touch the tab at the edge of the screen, then the camera." }

		function Get-Remote([string]$File, [string]$To) {
			$note = Invoke-Adb @('exec-out', "run-as $Package cat $places/$File") 120 $To
			$sum = ((Invoke-Shell "run-as $Package sha256sum $places/$File") -split '\s+')[0]
			if ($sum -notmatch '^[0-9a-f]{64}$' -or (Get-FileHash -LiteralPath $To).Hash.ToLower() -ne $sum) { throw "$File didn't arrive whole. $note" }
		}
		$pulled = "$user\devtools\pulled"
		$part = "$pulled\.part-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
		[void](New-Item -ItemType Directory -Force $part)
		if (-not $Pull) {
			$rows = foreach ($one in $there | Select-Object -First 10) {
				Get-Remote "$one/report.json" "$part\report.json"
				$report = Read-JsonFile "$part\report.json"
				[pscustomobject]@{ id = $one; report = $report; local = Test-Path -LiteralPath "$pulled\$one" }
			}
			if ($Json) { ConvertTo-Json @{ device = $device; captures = @($rows) } -Depth 12 }
			else { "On ${device}:"; $rows | ForEach-Object { Get-Line $_.id $_.report $(if ($_.local) { '  (already here)' } elseif ($_.report.project.id -ne $projectId) { '  (of another project)' }) }; if ($there.Count -gt 10) { "... and $($there.Count - 10) older" } }
		} elseif ($Preset) {
			Get-Remote "$Preset.json" "$part\preset.json"
			$data = Read-JsonFile "$part\preset.json"
			if (-not $data -or $data.kind -ne 'godotkit.preset') { throw "the preset $Preset is damaged" }
			if ($data.project_id -ne $projectId) { throw "$Preset belongs to another project: $($data.game) ($($data.project_id)), and this is $projectId" }
			$to = "$user\devtools\presets\$Preset.json"
			if ((Test-Path -LiteralPath $to) -and (Get-FileHash -LiteralPath $to).Hash -ne (Get-FileHash -LiteralPath "$part\preset.json").Hash) { throw "there is another preset '$Preset' on this PC. Rename or delete it first: $to" }
			$said = if (Test-Path -LiteralPath $to) { 'is already here' } else { [void](New-Item -ItemType Directory -Force (Split-Path $to)); [IO.File]::Move("$part\preset.json", $to); "copied from $device" }
			if ($Json) { ConvertTo-Json @{ preset = $Preset; file = $to; device = $device } } else { "$Preset ${said}: $to"; "Use it: play.ps1 -Project . -Preset $Preset" }
		} else {
			$want = if ($Id) { $Id } else { $there[0] }
			if ($want -notin $there) { throw "there is no capture $want on $Serial. The newest is $($there[0])" }
			$names = @((Invoke-Shell "run-as $Package ls $places/$want") -split '\r?\n' | Where-Object { $_ -match '^[a-z]+\.(json|png)$' })
			if ('report.json' -notin $names) { throw "$want on $Serial has no report" }
			foreach ($name in $names) { Get-Remote "$want/$name" "$part\$name" }
			$report = Read-JsonFile "$part\report.json"
			if (-not $report -or $report.id -ne $want) { throw "the report of $want is damaged" }
			if ($report.project.id -ne $projectId) { throw "$want belongs to another project: $($report.project.name) ($($report.project.id)), and this is $projectId" }
			[IO.File]::WriteAllText("$part\origin.json", ([ordered]@{ device = $device; package = $Package; pulled = (Get-Date -Format 'yyyy-MM-ddTHH:mm:sszzz') } | ConvertTo-Json) + "`n")
			if (Test-Path -LiteralPath "$pulled\$want") { $said = 'is already here' } else { [IO.Directory]::Move($part, "$pulled\$want"); $part = ''; $said = "copied from $device" }
			if ($Json) { ConvertTo-Json @{ id = $want; folder = "$pulled\$want"; device = $device; files = $names } -Depth 4 } else { "$want ${said}: $pulled\$want"; "Look at it: capture.ps1 -Project . -Id $want" }
		}
	} catch { $code = 2; if ($Json) { @{ error = $_.Exception.Message; exit = 2 } | ConvertTo-Json -Compress } else { Write-Output "NOT POSSIBLE: $($_.Exception.Message)" } } finally {
		if ($part -and (Test-Path -LiteralPath $part)) { Remove-Item -LiteralPath $part -Recurse -Force }
		if (-not $adbWasRunning) { Stop-AdbServer }
	}
	exit $code
}

# --- On this computer

$all = Get-Captures $user $projectId
if (-not ($Latest -or $Id -or $Replay -or $Note -or $Protect -or $Unprotect)) {
	if ($Json) { ConvertTo-Json @{ folder = "$user\devtools"; captures = @($all | ForEach-Object { [ordered]@{ id = $_.id; folder = $_.folder; pulled = $_.pulled; error = $_.error; time = $_.report.time; note = $_.report.note; tick = $_.report.tick; failure = $_.report.failure; scenario = $_.report.scenario; seed = $_.report.seed; replay = $_.report.support.replay; protected = $_.report.protected } }) } -Depth 6; exit 0 }
	if (-not $all) { Write-Output "No captures in $user\devtools. F2 in a debug run makes one." }
	foreach ($one in $all) { if ($one.error) { "$($one.id)  $($one.error)" } else { Get-Line $one.id $one.report $(if ($one.pulled) { '  from a device' }) } }
	exit 0
}
$found = if ($Id) { $all | Where-Object id -eq $Id | Select-Object -First 1 } else { $all | Where-Object { -not $_.error } | Select-Object -First 1 }
if (-not $found) { Stop-Setup "$(if ($Id) { "there is no capture $Id" } else { 'there is no capture that can be read' }) in $user\devtools" }
if ($found.error) { Stop-Setup "$($found.id): $($found.error)" }
$report = $found.report

if ($Note -or $Protect -or $Unprotect) {
	if ($Protect -and $Unprotect) { Stop-Setup 'pass -Protect or -Unprotect, not both.' }
	if ($Note) { $report.note = $Note }
	if ($Protect -or $Unprotect) { $report.protected = [bool]$Protect }
	$file = "$($found.folder)\report.json"
	try { Save-Text $file ((ConvertTo-Json $report -Depth 32) + "`n") } catch { Stop-Setup "$($found.id) couldn't be changed: $($_.Exception.Message)" }
	Write-Output (Get-Line $found.id $report)
	exit 0
}

if ($Replay) {
	if (-not (Test-DevtoolsInstalled $Project)) { Stop-Setup "this game doesn't have the development tools. Add them with devtools.ps1 -Project <dir> -Install." }
	if ($StopAtTick -and $StopAtTick -notmatch '^\d{1,15}$') { Stop-Setup "-StopAtTick takes a whole number, not '$StopAtTick'" }
	if ($report.support.replay -eq 'none') { Stop-Setup "$($found.id) has no recording to replay: $($report.support.reason)" }
	Initialize-GodotRun $Project $Godot
	if (-not (Test-EngineFolder)) { Stop-Setup $noUserFolder }
	$import = Invoke-ImportStage 300
	if ($import.status -eq 'FAIL') { if ($Json) { Stop-Setup "the import failed: $($import.errors | Select-Object -First 1)" }; Write-Stage $import; exit 2 }
	$with = @("--devtools-replay=$($found.id)")
	if ($StopAtTick) { $with += "--devtools-stop-at=$StopAtTick" }
	if ($Show) {
		$windowed = $exe -replace '_console(?=\.exe$)', ''
		if (-not (Test-Path -LiteralPath $windowed)) { $windowed = $exe }
		$process = Start-Process $windowed -PassThru -ArgumentList ((@('--path', $Project, '--log-file', "$logDir\game.log", '--') + $with + '--devtools-pace=60' | ForEach-Object { ConvertTo-Argument $_ }) -join ' ')
		if ($Json) { @{ pid = $process.Id; log = "$logDir\game.log"; exit = 0 } | ConvertTo-Json -Compress } else { Write-Output "Replaying $($found.id) in a window, PID $($process.Id). It ends held; F9 goes on, F10 is one tick, F3 opens the panel." }
		exit 0
	}
	$answer = Invoke-Devtools 'replay' ($with + "--devtools-timeout=$TimeoutSec" + '--devtools-run') ($TimeoutSec + 60)
	if ($Json) { ConvertTo-Json $answer -Depth 12; exit $answer.exit }
	Write-Output "$(([string]($answer.verdict ?? 'no answer')).ToUpper().Replace('_', ' ')): $($answer.text ?? $answer.error)"
	if ($answer.failure.check) { Write-Output "  $($answer.failure.check) at tick $($answer.failure.tick): $($answer.failure.text)" }
	if ($answer.recorded) { Write-Output "  played ticks $($answer.from_tick) to $($answer.stopped_at) of $($answer.end_tick). Code: $(if ($answer.same_code) { 'the same as when it was captured' } elseif ($null -eq $answer.same_code) { 'unknown whether it changed' } else { "changed since ($($answer.recorded.code) then, $($answer.now.code) now)" })" }
	if ($answer.missing_settings) { Write-Output "  settings that the game doesn't have any more: $($answer.missing_settings -join ', ')" }
	$answer.engine_errors | Select-Object -First 5 | ForEach-Object { "  $_" }
	Write-Output "  log: $($answer.log)"
	exit $answer.exit
}

$files = @(Get-ChildItem -LiteralPath $found.folder -File | ForEach-Object Name)
if ($Json) { $report.folder = $found.folder; $report.files = $files; $report.pulled = $found.pulled; ConvertTo-Json $report -Depth 32; exit 0 }
$origin = Read-JsonFile "$($found.folder)\origin.json"
$errors = Read-JsonFile "$($found.folder)\errors.json"
Write-Output "$($found.id)  $($report.time)$(if ($report.note) { "  '$($report.note)'" })"
Write-Output "  $($found.folder)  ($($files -join ', '))"
if ($origin) { Write-Output "  from $($origin.device)" }
Write-Output "  $($report.project.name) $($report.project.version), code $($report.project.code.code)$(if ($report.project.code.commit) { ", commit $($report.project.code.commit.Substring(0, [math]::Min(10, $report.project.code.commit.Length)))" }), $($report.engine), $($report.device.os) $($report.device.model)"
Write-Output "  scene $($report.scene)$(if ($report.scenario) { ", scenario $($report.scenario)" })$(if ($null -ne $report.seed) { ", seed $($report.seed)" })$(if ($report.preset) { ", preset $($report.preset)" })$(if ($null -ne $report.tick) { ", tick $($report.tick)" })"
if ($report.failure) { Write-Output "  FAILED $($report.failure.check) at tick $($report.failure.tick): $($report.failure.text)" }
if ($report.changed_settings.Count) { Write-Output "  changed settings: $((@($report.changed_settings.Keys | Sort-Object) | ForEach-Object { "$_ $(ConvertTo-Json $report.changed_settings[$_].now -Compress) (default $(ConvertTo-Json $report.changed_settings[$_].default -Compress))" }) -join ', ')" }
Write-Output "  metrics: $((@($report.metrics.Keys | Where-Object { $null -ne $report.metrics[$_].value }) | ForEach-Object { $v = $report.metrics[$_].value; "$_ $(if ($v -is [double]) { [math]::Round($v, 2) } else { $v })$($report.metrics[$_].unit)" }) -join ', ')"
$window = $report.window
Write-Output "  replay: $($report.support.replay)$(if ($report.support.reason) { ", $($report.support.reason)" })$(if ($window.recording) { ". Ticks $($window.from_tick) to $($window.to_tick), $($window.seconds) s, $($window.checkpoints) checkpoints, $($window.commands) commands" })$(if ($window.reason) { ". $($window.reason)" })"
if ($errors -and $errors.errors) {
	$real = @($errors.errors | Where-Object kind -ne 'warning')
	Write-Output "  errors of that run: $($real.Count) kept, $($errors.total) with warnings$(if ($real) { ". First kept: $($real[0].text)  $($real[0].script ?? $real[0].at)" })"
}
foreach ($gap in $report.missing) { Write-Output "  missing: $($gap.what), $($gap.why)" }
if ('screenshot.png' -in $files) { Write-Output "  picture: $($found.folder)\screenshot.png" }
if ($report.support.replay -ne 'none') { Write-Output "Replay it: capture.ps1 -Project . -Id $($found.id) -Replay" }
exit 0
