<#
.SYNOPSIS
  The in-game development tools on an Android emulator: opened and used by touch, a preset and captures saved, pulled and replayed here, background and
  restart, and a release build without them. Takes three to four minutes.
.DESCRIPTION
  Exports the fixture game as com.godotkit.devtoolsfixture, with Godot's own debug key, and installs it on the emulator. -Avd boots one without a window, throws its
  changes away and stops it afterwards. -Serial takes an emulator that runs already. Phones are refused.
  It shows that touch reaches the right place. It says nothing about how a finger feels, or about speed.
  Exit codes: 0 all passed, 1 a check failed, 2 no emulator, SDK or export templates.
.EXAMPLE
  pwsh -File tests/devtools-android.ps1 -Avd Medium_Phone_API_37.0 -Pictures C:\Temp\pictures
#>
#Requires -Version 7.5
param([string]$Avd = '', [string]$Serial = '', [string]$Pictures = '', [switch]$Keep)

$ErrorActionPreference = 'Stop'
$kit = (Resolve-Path "$PSScriptRoot\..").Path
. "$kit\scripts\godot-path.ps1"
. "$kit\scripts\android-sdk.ps1"
. "$kit\scripts\android-device.ps1"
$godot = Find-Godot ''
if (-not $godot) { Write-Output 'CANNOT RUN: Godot not found.'; exit 2 }
$sdk, $null = Find-AndroidSdk (Read-GodotEditorSettings (((& $godot --version) | Select-Object -Last 1).Trim()))
$adb = Join-Path $sdk 'platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) { Write-Output "CANNOT RUN: no Android SDK at $sdk"; exit 2 }
if ($Serial -and $Serial -notlike 'emulator-*') { Write-Output 'CANNOT RUN: this test installs a game, so it only takes an emulator.'; exit 2 }

$clock = [System.Diagnostics.Stopwatch]::StartNew()
$shell = (Get-Process -Id $PID).Path
$realAppData = $env:APPDATA
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit devtools android $PID"
$project = "$root\game"
$package = 'com.godotkit.devtoolsfixture'
if (-not $Pictures) { $Pictures = "$root\pictures" }
[void](New-Item -ItemType Directory -Force $root, $Pictures, "$root\user")
$script:bad = $script:done = 0
$script:out = ''
$emulator = $null
$adbWasRunning = [bool](Get-Process adb -ErrorAction Ignore)
function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { $script:done++; Write-Output "$(if ($Ok) { 'PASS' } else { 'FAIL' }) $What"; if (-not $Ok) { $script:bad++; if ($Shown) { Write-Output "    $($Shown.Substring(0, [math]::Min(1500, $Shown.Length)))" } } }
function Invoke-Kit([string]$Script, [string[]]$With) { $script:out = @(& $shell -NoProfile -File "$kit\scripts\$Script" @With 2>&1 | ForEach-Object { "$_" }) -join "`n"; return $LASTEXITCODE }
function Save-Picture([string]$Name) { [void](Invoke-Adb @('exec-out', 'screencap', '-p') 30 "$Pictures\$Name.png") }
# Runs capture.ps1 with a user folder of the test on this side, while adb and Godot keep the real one
function Invoke-Capture([string[]]$With) { $sdkBefore = $env:ANDROID_HOME; $env:APPDATA = "$root\user"; $env:ANDROID_HOME = $sdk; try { return Invoke-Kit 'capture.ps1' (@('-Project', $project) + $With) } finally { $env:APPDATA = $realAppData; $env:ANDROID_HOME = $sdkBefore } }
function Get-Remote([string]$Path) { return Invoke-Shell "run-as $package cat files/devtools/$Path" }

try {
	Copy-Item "$kit\tests\fixtures\devtools-game" $project -Recurse
	Copy-Item "$kit\templates\tests\harness.gd" "$project\test"
	Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
	# The release is exported here, while the emulator boots
	Copy-Item $project "$root\release" -Recurse
	$release = Start-Process $godot "--headless --path `"$root\release`" --export-release Android `"$root\release.apk`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$root\release.log" -RedirectStandardError "$root\release.err" `
		-Environment @{ GODOT_ANDROID_KEYSTORE_RELEASE_PATH = "$realAppData\Godot\keystores\debug.keystore"; GODOT_ANDROID_KEYSTORE_RELEASE_USER = 'androiddebugkey'; GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = 'android' }
	if ($Avd) { $wrong = Start-Emulator $sdk $Avd $root; if ($wrong) { Write-Output "CANNOT RUN: $wrong"; exit 2 } }
	$release.WaitForExit()  # at its end Godot stops the adb server
	$chosen = Select-AndroidDevice
	if ($chosen.error -or $chosen.serial -notlike 'emulator-*') { Write-Output "CANNOT RUN: $($chosen.error). Or -Avd to boot one."; exit 2 }
	$Serial = $chosen.serial

	Assert 'debug build: exported, installed, started' ((Invoke-Kit 'android-test.ps1' '-Project', $project, '-Serial', $Serial, '-Steps', 'export,install,start', '-Wait', '5') -eq 0) $out
	[void](Select-AndroidDevice)
	$size = [int[]](((Invoke-Shell 'wm size') -split '\s')[-1] -split 'x')
	$dp = [int]((Invoke-Shell 'wm density') -split '\s')[-1] / 160.0
	Save-Picture 'start'
	# Where things are: the tab at 42% of the height, the panel at the bottom, its buttons in dp. The bars of the system take a little off, less than half a button.
	$panel = @{ left = [math]::Max(0, ($size[0] - 560 * $dp) / 2); top = $size[1] - [math]::Min([math]::Max($size[1] * 0.48, 250 * $dp), 460 * $dp) }
	function Send-Tap([double]$X, [double]$Y, [int]$WaitMs = 700) { [void](Invoke-Shell "input tap $([int]$X) $([int]$Y)"); Start-Sleep -Milliseconds $WaitMs }
	function Send-PanelTap([double]$X, [double]$Y, [int]$WaitMs = 700) { Send-Tap ($panel.left + $X * $dp) ($panel.top + $Y * $dp) $WaitMs }
	# An emulator given with -Serial may have some already
	$had = if ((Invoke-Capture '-List', '-Serial', $Serial) -eq 0) { [regex]::Matches($out, '(?m)^\d{8}-').Count } else { 0 }
	$tab = @((10 * $dp), (($size[1] - 58 * $dp) * 0.42 + 29 * $dp))
	Send-Tap $tab[0] $tab[1] 1200
	Save-Picture 'panel'

	# The camera button, twice
	Send-PanelTap 214 22 2500
	Save-Picture 'captured'
	Assert 'a tap on the tab and one on the camera make a capture' ((Invoke-Capture '-List', '-Serial', $Serial) -eq 0 -and [regex]::Matches($out, '(?m)^\d{8}-\S+  tick \d+').Count -eq $had + 1) $out
	$first = if ($out -match '(?m)^(\d{8}-\S+)  tick') { $Matches[1] }
	$report = Get-Remote "captures/$first/report.json" | ConvertFrom-Json
	Assert '  with a picture, and this device in it' ($report.artifacts.screenshot -and $report.device.os -eq 'Android' -and $report.support.replay -eq 'exact' -and $report.debug_build) ($report | ConvertTo-Json -Depth 5)

	# A setting changed by dragging its slider, and saved as a preset
	Send-PanelTap 70 57 1000
	[void](Invoke-Shell "input swipe $([int]($panel.left + 60 * $dp)) $([int]($panel.top + 317 * $dp)) $([int]($panel.left + 240 * $dp)) $([int]($panel.top + 317 * $dp)) 500"); Start-Sleep 1
	Send-PanelTap 150 171 1000
	[void](Invoke-Shell 'input text phone'); Start-Sleep 1
	Save-Picture 'typing'
	[void](Invoke-Shell 'input keyevent KEYCODE_ENTER'); Start-Sleep 1
	$width = [math]::Min($size[0] / $dp, 560)
	Send-PanelTap ($width - 40) 171 1200
	Save-Picture 'preset'
	$preset = Get-Remote 'presets/phone.json'
	Assert 'a slider dragged and a preset saved by touch' ($preset -match '"sim.fall_every"' -and $preset -match 'fixture-0001') $preset

	# Background, and killed by Android
	Assert 'to the background and back: the same process, no errors' ((Invoke-Kit 'android-test.ps1' '-Project', $project, '-Serial', $Serial, '-Steps', 'resume') -eq 0) $out
	Send-PanelTap 214 22 2500
	[void](Invoke-Capture '-List', '-Serial', $Serial)
	Assert '  the tools still work' ([regex]::Matches($out, '(?m)^\d{8}-').Count -eq $had + 2) $out
	Assert 'killed in the background and started again: no errors' ((Invoke-Kit 'android-test.ps1' '-Project', $project, '-Serial', $Serial, '-Steps', 'kill') -eq 0) $out
	Assert '  preset and captures are still there' ((Get-Remote 'presets/phone.json') -eq $preset -and (Invoke-Capture '-List', '-Serial', $Serial) -eq 0 -and [regex]::Matches($out, '(?m)^\d{8}-').Count -eq $had + 2) $out

	# Measured by perf-phone.ps1. How fast an emulator is doesn't matter here, only that the right thing runs and the answer comes back.
	Assert 'perf-phone: refused while the game is open' ((Invoke-Kit 'perf-phone.ps1' '-Project', $project, '-Serial', $Serial, '-Scenario', 'almost_full') -eq 2 -and $out -match 'is open on the phone') $out
	[void](Invoke-Shell "input keyevent KEYCODE_HOME"); [void](Invoke-Shell "run-as $package sh -c 'mkdir -p files/save && echo mine > files/save/progress'"); Start-Sleep 2
	Assert '  also in the background, and with -Install, which would end it: still the same process' ((Invoke-Kit 'perf-phone.ps1' '-Project', $project, '-Serial', $Serial, '-Scenario', 'almost_full', '-Install') -eq 2 -and $out -match 'in the background' -and (Get-DevicePid $package)) $out
	[void](Invoke-Shell "am force-stop $package")
	$code = Invoke-Kit 'perf-phone.ps1' '-Project', $project, '-Serial', $Serial, '-Scenario', 'almost_full', '-Vary', 'sim.fall_every=3,12', '-Set', 'look.shape=round', '-Seconds', '8', '-Json'
	$runs = @(($out | ConvertFrom-Json -AsHashtable -ErrorAction Ignore).runs)
	Assert 'perf-phone: both values measured, with frames, ticks and the game''s own times' ($code -in 0, 1, 2 -and $out -notmatch 'BROKE OFF' -and $runs.Count -eq 2 -and $runs[0].value -eq '3' -and $runs[1].value -eq '12' -and -not ($runs | Where-Object { $_.result.frames -lt 1 -or $_.result.ticks -lt 1 -or -not $_.result.parts_ms['sim.step_ms'].Count })) $out
	Assert '  a value that the game refuses ends it, with the reason' ((Invoke-Kit 'perf-phone.ps1' '-Project', $project, '-Serial', $Serial, '-Scenario', 'almost_full', '-Vary', 'sim.clear_at=9', '-Seconds', '5') -eq 2 -and $out -match 'BROKE OFF.*the fixture refuses 9') $out
	# The game quit while its window was still opening. A start right after that crashed the emulator itself ("Failed to find ColorBuffer" in its log).
	Start-Sleep 10
	$tar = Get-ChildItem "$project\.godot\godotkit" -Recurse -Filter player-files.tar | Select-Object -Last 1
	Assert '  the player''s files were copied here first, and are as they were' ("$(& "$env:SystemRoot\System32\tar.exe" -xOf $tar.FullName files/save/progress)" -eq 'mine' -and (Invoke-Shell "run-as $package cat files/save/progress") -eq 'mine' -and $runs.Count -and -not ($out -match 'changed files of its own'))
	$old = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"arguments":["--devtools-scenario=empty","--devtools-bench=4"],"at":1000}'))
	[void](Invoke-Shell "run-as $package sh -c 'echo $old | base64 -d > files/devtools/request.json'")
	Assert '  a request that was left behind long ago is thrown away, and the game starts as always' ((Invoke-Kit 'android-test.ps1' '-Project', $project, '-Serial', $Serial, '-Steps', 'start', '-Wait', '12') -eq 0 -and (Invoke-Shell "run-as $package ls files/devtools") -notmatch 'request|answer') $out

	# To this computer
	$before = Invoke-Shell "run-as $package ls -lR files/devtools"
	Assert 'pulled' ((Invoke-Capture '-Pull', '-Id', $first, '-Serial', $Serial) -eq 0 -and $out -match 'copied from') $out
	$here = "$root\user\Godot\app_userdata\Devtools Fixture\devtools\pulled"
	Assert '  every file, and where it is from' ((Test-Path "$here\$first\screenshot.png") -and (Test-Path "$here\$first\replay.json") -and (Get-Content "$here\$first\origin.json" -Raw) -match 'emulator-' -and -not (Get-ChildItem $here -Force -Filter '.part*')) $out
	Assert '  what is on the device stays as it was' ((Invoke-Shell "run-as $package ls -lR files/devtools") -eq $before)
	Assert '  a second time: already here' ((Invoke-Capture '-Pull', '-Id', $first, '-Serial', $Serial) -eq 0 -and $out -match 'already here') $out
	Assert '  it replays on this computer, with the same code and the same state in every tick' ((Invoke-Capture '-Id', $first, '-Replay', '-Json') -eq 0 -and ($out | ConvertFrom-Json).same_code -and ($out | ConvertFrom-Json).verdict -eq 'same' -and ($out | ConvertFrom-Json).compared.every_tick) $out
	Assert 'the preset too: pulled, known the second time' ((Invoke-Capture '-Pull', '-Preset', 'phone', '-Serial', $Serial) -eq 0 -and $out -match 'copied from' -and [IO.File]::ReadAllText("$(Split-Path $here)\presets\phone.json").Trim() -eq $preset.Replace("`r", '').Trim() -and (Invoke-Capture '-Pull', '-Preset', 'phone', '-Serial', $Serial) -eq 0 -and $out -match 'already here') $out
	Add-Content "$(Split-Path $here)\presets\phone.json" ' '
	Assert '  another one of that name here stays, and an unknown one is refused' ((Invoke-Capture '-Pull', '-Preset', 'phone', '-Serial', $Serial) -eq 2 -and $out -match 'another preset' -and (Invoke-Capture '-Pull', '-Preset', 'nothing', '-Serial', $Serial) -eq 2 -and $out -match 'There is: phone') $out
	Assert 'one that isn''t there: refused' ((Invoke-Capture '-Pull', '-Id', '20200101-000000-000-0000', '-Serial', $Serial) -eq 2) $out
	$config = [IO.File]::ReadAllText("$project\devtools\devtools.json"); [IO.File]::WriteAllText("$project\devtools\devtools.json", $config.Replace('fixture-0001', 'another-game'))
	Assert 'into another project: refused, nothing kept' ((Invoke-Capture '-Pull', '-Serial', $Serial) -eq 2 -and $out -match 'another project' -and @(Get-ChildItem $here -Force).Count -eq 1) $out
	[IO.File]::WriteAllText("$project\devtools\devtools.json", $config)
	Assert 'a package that isn''t installed: said so' ((Invoke-Capture '-Pull', '-Serial', $Serial, '-Package', 'com.godotkit.nothing') -eq 2 -and $out -match 'NOT POSSIBLE') $out
	Assert 'a device that isn''t there: said so' ((Invoke-Capture '-Pull', '-Serial', 'emulator-9999') -eq 2 -and $out -match 'not connected') $out

	# The release over it, with the data still there
	Assert 'release: exported without the tools' ((Test-Path "$root\release.apk") -and (Invoke-Kit 'devtools.ps1' '-Project', $project, '-CheckPackage', "$root\release.apk") -eq 0) "$out $(Get-Content "$root\release.log" -Raw)"
	Assert '  installed over the debug build and started without errors' ((Invoke-Kit 'android-test.ps1' '-Project', $project, '-Serial', $Serial, '-Apk', "$root\release.apk", '-Steps', 'install,start', '-Wait', '5') -eq 0) $out
	Send-Tap $tab[0] $tab[1] 1200
	Save-Picture 'release'
	Assert '  its data can''t be read, and capture.ps1 says why' ((Invoke-Capture '-Pull', '-Serial', $Serial) -eq 2 -and $out -match "isn't a debug build") $out
} finally {
	$env:APPDATA = $realAppData
	if ($release -and -not $release.HasExited) { & taskkill.exe /T /F /PID $release.Id 2>&1 | Out-Null }
	if (-not $emulator -and $Serial) { [void](Invoke-Shell "am force-stop $package") }
	if ($emulator) { Stop-Emulator }
	if (-not $adbWasRunning) { Stop-AdbServer }
	# The emulator leaves a helper behind that holds its log for another 20 s
	if (-not $Keep) { for ($i = 0; $i -lt 100 -and (Test-Path -LiteralPath $root); $i++) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore; Start-Sleep -Milliseconds 300 } } else { Write-Output "Kept: $root" }
}
Write-Output "$(if ($script:bad) { "$script:bad of " })$script:done check(s) $(if ($script:bad) { 'FAILED' } else { 'passed' }), $([int]$clock.Elapsed.TotalSeconds)s"
exit [int]($script:bad -gt 0)
