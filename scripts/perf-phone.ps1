<#
.SYNOPSIS
  Measures a game's scenarios on a phone, once for each value of a setting, and says which ones hold the frame rate.
.DESCRIPTION
  Needs a debug build with the in-game tools 1.2.0 or newer on the phone (devtools.ps1 -Update, then android-test.ps1 -Steps export,install, or -Install here), USB debugging, and the phone unlocked.
  Each run starts the game anew, plays one scenario in real time and closes it. Nobody has to touch the phone, and nobody should.
    -Scenario  one or more, separated by commas. The worst moment of the game, and an ordinary one
    -Vary      one setting and its values: 'sand.columns=108,120,144'. Without it each scenario runs once
    -Set       settings that stay the same in every run: 'glass.finish=Frost+light.frozen=true'
    -Seconds   longest time of one run. 0: until the scenario's ticks are through, 120 s at most
    -Fps       what to hold, 60 by default
    -Repeat    rounds. Every second round goes backwards, so that a phone that warms up doesn't always punish the same value
  HOLDS: no second below 95% of -Fps, at most 1% of the frames late, none over 50 ms, and a game at 98% of its speed or more. CLOSE: 90%, 5%, one, 95%. Else MISSES, with the reason.
  Late counts whole refreshes of the screen, so 60 fps on a screen at 80 Hz isn't a miss. The rules are in the addon's bench.gd. A run under 3 s, or a game that didn't tick, is UNMEASURED.
  A debug build runs GDScript slower than a release does. Times of an emulator say nothing.
  A run plays in the installed game, with the player's own files: a game that saves during a scenario changes them. So its files are copied to this computer first, and what changed is
  listed at the end. Nothing is put back by itself. The game must not be open: its unsaved progress would be lost.
  The settings that each run really had are in the results: <project>/.godot/godotkit/<run>/phone.json.
  Exit codes: 0 all hold, 1 some are close or miss, 2 something could not be measured.
.EXAMPLE
  pwsh -File perf-phone.ps1 -Project . -Serial <serial> -Scenario sand_stress,ordinary -Vary 'sand.columns=108,120,144' -Repeat 2
#>
#Requires -Version 7.5
param(
	[string]$Project = '.',
	[string]$Serial = '',
	[string[]]$Scenario = @(),
	[string]$Vary = '',
	[string]$Set = '',
	[string]$Preset = '',
	$Seconds = 0,
	$Fps = 60,
	$Repeat = 1,
	[string]$ExportPreset = 'Android',
	[switch]$Install,
	[switch]$Json,
	[string]$Godot = ''
)

$ErrorActionPreference = 'Stop'
trap { Stop-Setup "$_" }
. "$PSScriptRoot\godot-run.ps1"
. "$PSScriptRoot\android-sdk.ps1"
. "$PSScriptRoot\android-device.ps1"
function Stop-Setup([string]$Message) { if ($Json) { @{ error = $Message; exit = 2 } | ConvertTo-Json -Compress } else { Write-Output "CANNOT MEASURE: $Message" }; exit 2 }
function Out-Line([string]$Text) { if (-not $Json) { Write-Output $Text } }

if (-not $Serial) { Stop-Setup 'pass -Serial. adb devices lists what is connected.' }
foreach ($number in 'Seconds', 'Fps', 'Repeat') { if ("$(Get-Variable $number -ValueOnly)" -notmatch '^\d{1,4}$') { Stop-Setup "-$number takes a whole number, not '$(Get-Variable $number -ValueOnly)'" } }
$Seconds = [int]$Seconds; $Fps = [int]$Fps; $Repeat = [int]$Repeat
if ($Fps -lt 1 -or $Repeat -lt 1) { Stop-Setup '-Fps and -Repeat start at 1' }
if ($Seconds -in 1..3) { Stop-Setup '-Seconds: a verdict takes more than 3, or 0 for the whole scenario' }
Initialize-GodotRun $Project $Godot
$Scenario = @($Scenario -split ',' | ForEach-Object Trim | Where-Object { $_ })
$setting = ''; $values = @('')
if ($Vary) {
	if ($Vary -notmatch '^([a-z0-9_.]{1,64})=(.+)$') { Stop-Setup "-Vary takes 'setting=value,value', not '$Vary'" }
	$setting = $Matches[1]; $values = @($Matches[2] -split ',' | ForEach-Object Trim | Where-Object { $_ })
}
if (-not $Scenario.Count -or -not $values.Count) { Stop-Setup 'pass -Scenario <name>, and with -Vary at least one value' }
foreach ($name in $Scenario) { if ($name -notmatch '^[a-z0-9_.]{1,64}$') { Stop-Setup "'$name' isn't a scenario name" } }
if ($Preset -and $Preset -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') { Stop-Setup "'$Preset' isn't a preset name" }
if ("$Set$($values -join '')" -match '[:"\\]' -or ($values -join '') -match '[+=]' -or ($Set -split '\+' | Where-Object { ($_ -split '=').Count -gt 2 })) { Stop-Setup 'values can''t hold : + = " or \' }
if ($Set -and ($Set -split '\+' | Where-Object { $_ -notmatch '^[a-z0-9_.]{1,64}=.+$' })) { Stop-Setup "-Set takes 'setting=value+setting=value', not '$Set'" }

$sdk, $null = Find-AndroidSdk (Read-GodotEditorSettings (((& $exe --version) | Select-Object -Last 1).Trim()))
$adb = Join-Path $sdk 'platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) { Stop-Setup "no Android SDK at $sdk. Run android-doctor.ps1." }
$presetFile = Join-Path $project 'export_presets.cfg'
$block = if (Test-Path -LiteralPath $presetFile) { ([IO.File]::ReadAllText($presetFile) -split '(?m)(?=^\[preset\.\d+\]\s*$)') | Where-Object { $_ -match "(?m)^name=`"$([regex]::Escape($ExportPreset))`"" -and $_ -match '(?m)^platform="Android"' } | Select-Object -First 1 }
if ("$block" -notmatch '(?m)^package/unique_name="([\w.]+)"') { Stop-Setup "no Android preset '$ExportPreset' with a package name in export_presets.cfg" }
$package = $Matches[1]

$adbWasRunning = [bool](Get-Process adb -ErrorAction Ignore)
if ($Install) {
	$out = @(& "$PSHOME\pwsh.exe" -NoProfile -File "$PSScriptRoot\android-test.ps1" -Project $project -Serial $Serial -Preset $ExportPreset -Steps 'export,install' -Godot $exe 2>&1 | ForEach-Object { "$_" })
	if ($LASTEXITCODE) { Stop-Setup "the build didn't get onto the phone:`n$($out -join "`n")" }
}
$chosen = Select-AndroidDevice
if ($chosen.error) { Stop-Setup $chosen.error }
if ((Invoke-Shell "pm list packages $package") -notmatch "(?m)^package:$([regex]::Escape($package))\s*$") { Stop-Setup "$package isn't installed. Pass -Install, or install it with android-test.ps1." }
if ((Invoke-Shell "run-as $package id") -notmatch '^uid=') { Stop-Setup "$package on the device isn't a debug build, so a scenario can't be started in it" }
$activity = @((Invoke-Shell "cmd package resolve-activity --brief -c android.intent.category.LAUNCHER $package") -split '\r?\n')[-1]
$emulator = (Invoke-Shell 'getprop ro.kernel.qemu') -eq '1' -or $Serial -like 'emulator-*'

# The game's files with their checksums, without the caches and the tools' own. Nothing at all if the device didn't answer to the end, which isn't the same as no files.
function Get-GameFile {
	$found = @{}
	$listed = Invoke-Adb @('shell', "run-as $package sh -c 'mkdir -p files && cd files && find . -type f -exec md5sum {} + && echo listed'") 120
	if ($listed -notmatch '(?m)^listed\s*$') { return $null }
	foreach ($line in $listed -split '\r?\n') {
		if ($line -match '^([0-9a-f]{32})\s+\./(.+)$' -and $Matches[2] -notmatch '^(devtools|shader_cache|vulkan|logs)/') { $found[$Matches[2]] = $Matches[1] }
	}
	return $found
}

function Test-Ready { return (Invoke-Shell 'dumpsys power') -match 'mWakefulness=Awake' -and (Invoke-Shell 'dumpsys window') -notmatch 'isKeyguardShowing=true|mDreamingLockscreen=true' }
function Get-Heat {
	$battery = Invoke-Shell 'dumpsys battery'
	$status = Invoke-Shell 'dumpsys thermalservice'
	return [ordered]@{
		battery_c = if ($battery -match '(?m)^\s*temperature: (\d+)') { [int]$Matches[1] / 10 }
		battery_percent = if ($battery -match '(?m)^\s*level: (\d+)') { [int]$Matches[1] }
		charging = $battery -match '(?m)^\s*(AC|USB|Wireless) powered: true'
		# 0 none, 1 light, 2 moderate, 3 severe and more: the phone slows itself down
		throttling = if ($status -match 'Thermal Status: (\d)') { [int]$Matches[1] }
	}
}

$files = "files/devtools"
function Measure-One([string]$Name, [string]$Value) {
	$with = @("--devtools-scenario=$Name", "--devtools-bench=$Seconds", "--devtools-fps=$Fps")
	$all = @($Set -split '\+' | Where-Object { $_ } | ForEach-Object { $_ -replace '^([^=]+)=', '$1:' }) + @(if ($setting) { "${setting}:$Value" })
	if ($all) { $with += "--devtools-set=$($all -join '+')" }
	if ($Preset) { $with += "--devtools-preset=$Preset" }
	$request = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((@{ arguments = $with; at = [long](Invoke-Shell 'date +%s') } | ConvertTo-Json -Compress)))
	[void](Invoke-Shell "am force-stop $package")
	$wrote = Invoke-Shell "run-as $package sh -c 'mkdir -p $files && rm -f $files/answer.json && echo $request | base64 -d > $files/request.json && echo written'"
	if ($wrote -notmatch 'written') { return @{ error = "can't leave the request on the device: $wrote" } }
	if ((Invoke-Shell "am start -W -n $activity") -notmatch 'Status: ok') { return @{ error = "the game didn't start" } }
	$clock = [Diagnostics.Stopwatch]::StartNew()
	$longest = $(if ($Seconds) { $Seconds } else { 120 }) + 30
	while ($clock.Elapsed.TotalSeconds -lt $longest) {
		Start-Sleep -Seconds 2
		$state = Invoke-Shell "echo there; run-as $package ls $files; pidof $package"
		if ($state -notmatch '(?m)^there') { return @{ error = 'the phone is no longer connected' } }
		if ($state -match 'answer\.json(?!\.)') {
			try { return (Invoke-Shell "run-as $package cat $files/answer.json") | ConvertFrom-Json -AsHashtable } catch { return @{ error = "the answer can't be read: $_" } }
		}
		if ($state -match 'request\.json' -and $clock.Elapsed.TotalSeconds -gt 15) { return @{ error = 'the build on the phone doesn''t read requests. Update the in-game tools (devtools.ps1 -Update) and pass -Install' } }
		if ($state -notmatch '(?m)^\d+\s*$') { return @{ error = 'the game ended without an answer. Its log: adb logcat -d -s godot AndroidRuntime libc' } }
	}
	return @{ error = "no answer after $longest s" }
}

$rows = [Collections.Generic.List[object]]::new()
$heatBefore = Get-Heat
$info = [ordered]@{ model = Invoke-Shell 'getprop ro.product.model'; android = Invoke-Shell 'getprop ro.build.version.release'; emulator = $emulator; power_saving = (Invoke-Shell 'settings get global low_power') -eq '1' }
if (-not (Test-Ready)) { Stop-Setup 'the phone is locked or its screen is off. Unlock it, and turn on Stay awake in the developer options.' }
Out-Line "$($info.model), Android $($info.android)$(if ($emulator) { ', EMULATOR: these times say nothing about a phone' }), battery $($heatBefore.battery_percent)%, $($heatBefore.battery_c) C$(if ($info.power_saving) { ', POWER SAVING IS ON' })"
if ((Invoke-Shell 'dumpsys window') -match "mCurrentFocus=.*[ /]$([regex]::Escape($package))/") { Stop-Setup 'the game is open on the phone. Leave it first, so that no progress is lost' }
$filesBefore = Get-GameFile
if ($null -eq $filesBefore) { Stop-Setup "the game's files could not be listed, so nothing was run" }
$backup = Join-Path $logDir 'player-files.tar'
if ($filesBefore.Count) {
	[void](Invoke-Adb @('exec-out', "run-as $package tar -cf - --exclude=devtools --exclude=shader_cache --exclude=vulkan --exclude=logs files") 120 $backup)
	$inside = @(& "$env:SystemRoot\System32\tar.exe" -tf $backup 2>$null | Where-Object { $_ -notmatch '/$' })
	if ($inside.Count -lt $filesBefore.Count) { Stop-Setup "the game's files could not be copied first ($($inside.Count) of $($filesBefore.Count)), so nothing was run" }
}
$changed = @()
$wrong = ''
try {
	for ($round = 1; $round -le $Repeat -and -not $wrong; $round++) {
		$order = @(foreach ($name in $Scenario) { foreach ($value in $values) { , @($name, $value) } })
		if ($round % 2 -eq 0) { [array]::Reverse($order) }
		foreach ($one in $order) {
			if (-not (Test-Ready)) { $wrong = 'the phone was locked or its screen went off in between'; break }
			# A phone that slows itself down would be measured, and not the game
			for ($i = 0; $i -lt 30 -and (Get-Heat).throttling -gt 1; $i++) { Start-Sleep 10 }
			if ($i -eq 30) { $wrong = 'the phone still slows itself down after five minutes. Let it cool'; break }
			$heat = Get-Heat
			$answer = Measure-One $one[0] $one[1]
			if ($answer.error) { $wrong = "$($one[0])$(if ($setting) { ", $setting $($one[1])" }): $($answer.error)"; break }
			$after = Get-Heat
			$why = @($answer.why)
			if ($after.throttling -gt 1) { $why += "the phone slowed itself down (heat status $($after.throttling))" }
			if ($answer.stopped -eq 'game' -and $answer.asked_ticks -gt $answer.all_ticks) { $why += "the game was over at tick $($answer.all_ticks) of $($answer.asked_ticks), and nothing after that was measured" }
			if ($answer.missing_settings) { $why += "the preset has settings that the game doesn't: $($answer.missing_settings -join ', ')" }
			if ($answer.errors) { $why += "$(@($answer.errors).Count) error(s) in the game, first: $($answer.errors[0].text)" }
			foreach ($key in 'fps', 'worst_second_fps', 'late_percent', 'speed_percent', 'memory_mb', 'seconds', 'paused_seconds') { if ($null -ne $answer[$key]) { $answer[$key] = [math]::Round($answer[$key], 2) } }
			foreach ($group in @($answer.frame_ms, $answer.render_cpu_ms, $answer.gpu_ms) + @($answer.parts_ms.Values)) { foreach ($key in @($group.Keys)) { $group[$key] = [math]::Round($group[$key], 2) } }
			$rows.Add([ordered]@{ scenario = $one[0]; value = $one[1]; round = $round; verdict = $answer.verdict; notes = $why; heat = $heat; heat_after = $after; result = $answer })
			$parts = @($answer.parts_ms.Keys | Sort-Object | Where-Object { $answer.parts_ms[$_].Count } | ForEach-Object { "$_ $($answer.parts_ms[$_].p95) (max $($answer.parts_ms[$_].max))" })
			Out-Line "$($answer.verdict) $($one[0])$(if ($setting) { " $setting=$($one[1])" }): $($answer.fps) fps, worst second $($answer.worst_second_fps ?? '-'), late $($answer.late_percent)%, longest frame $($answer.frame_ms.max) ms, speed $(if ($null -ne $answer.speed_percent) { "$($answer.speed_percent)%" } else { 'not measured' }), $($answer.seconds) s$(if ($answer.paused_seconds) { " with $($answer.paused_seconds) s of pauses" })"
			$why | ForEach-Object { Out-Line "       $_" }
			Out-Line "       p95 in ms: $((@("render cpu $($answer.render_cpu_ms.p95)", "gpu $($answer.gpu_ms.p95 ?? 'n/a')") + $parts) -join ', '); screen $(@($answer.refresh_hz | ForEach-Object { [math]::Round($_) } | Select-Object -Unique) -join ' to ') Hz, $($heat.battery_c) C"
		}
	}
} finally {
	[void](Invoke-Shell "am force-stop $package; run-as $package rm -f $files/request.json $files/answer.json")
	$now = Get-GameFile
	if ($null -eq $now -and -not $wrong) { $wrong = 'the phone no longer answered at the end, so it is unknown whether the game changed files of its own' }
	$changed = @(if ($null -ne $now) { @($filesBefore.Keys) + @($now.Keys) | Sort-Object -Unique | Where-Object { $filesBefore[$_] -ne $now[$_] } })
	$heatAfter = Get-Heat
	if (-not $adbWasRunning) { Stop-AdbServer }
}
$first = if ($rows.Count) { $rows[0].result }
if ($first) { $info.debug_build = $first.debug_build; $info.gpu = $first.adapter; $info.window = $first.window }
$code = if ($wrong -or -not $rows.Count -or ($rows | Where-Object { $_.verdict -notin 'HOLDS', 'CLOSE', 'MISSES' })) { 2 } elseif ($rows | Where-Object { $_.verdict -ne 'HOLDS' }) { 1 } else { 0 }
$report = [ordered]@{ device = $info; package = $package; fps = $Fps; setting = $setting; set = $Set; preset = $Preset; heat_before = $heatBefore; heat_after = $heatAfter; runs = $rows; changed_files = $changed; player_files = $(if ($filesBefore.Count) { $backup }); error = $wrong; exit = $code }
$file = Join-Path $logDir 'phone.json'
[IO.File]::WriteAllText($file, (ConvertTo-Json $report -Depth 12))
if ($Json) { ConvertTo-Json $report -Depth 12; exit $code }
if ($setting -and -not $wrong) {
	foreach ($name in $Scenario) {
		# The worst round counts
		$each = foreach ($value in $values) { "$value $(foreach ($word in 'UNMEASURED', 'MISSES', 'CLOSE', 'HOLDS') { if ($rows | Where-Object { $_.scenario -eq $name -and $_.value -eq $value -and $_.verdict -eq $word }) { $word; break } })" }
		Write-Output "$name at $Fps fps, by ${setting}: $($each -join ', ')"
	}
}
if ($first) { Write-Output "$(if ($first.debug_build) { 'Debug' } else { 'Release' }) build, battery now $($heatAfter.battery_c) C" }
if ($changed) { Write-Output "The game changed files of its own meanwhile: $(($changed | Select-Object -First 8) -join ', ')$(if ($changed.Count -gt 8) { " and $($changed.Count - 8) more" }). As they were before: $backup" }
if ($wrong) { Write-Output "BROKE OFF: $wrong" }
Write-Output "Results: $file"
exit $code
