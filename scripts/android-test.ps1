<#
.SYNOPSIS
  Export a debug APK, install it on an emulator or device, start it and check that it survives.
.DESCRIPTION
  -Steps, in this order whatever order they are given in (default export,install,start):
    export   debug APK to builds/<name>-debug.apk with the -Preset preset, checked for errors and freshness
    install  adb install -r, which keeps the app's data. Never uninstalls.
    start    launch, wait -Wait seconds, check the process and its log
    input    -Touch commands, e.g. 'tap 540 1200','swipe 200 1500 800 1500 200','wait 500' (device pixels)
    shot     screenshot of the app, only if it is in front
    resume   home, then back to the app: same process, in front, no errors, and a picture, since a black screen logs nothing
    kill     home, then let Android kill it in the background, then start it again. Unsaved progress is lost.
  Device: -Avd <name> boots that emulator without a window, discards its changes and stops it afterwards. Otherwise the
  only running emulator is used. A physical phone is used only with -Serial. An emulator says nothing about
  performance, touch feel or haptics.
  Reads only this app's log lines and never clears the device log. Logs and images: <project>/.godot/godotkit/<run>.
  Exit codes: 0 passed, 1 failed, 2 could not run (no device, no SDK, no preset).
.EXAMPLE
  pwsh -File android-test.ps1 -Project . -Avd Medium_Phone_API_37.0 -Steps export,install,start,shot,resume
  pwsh -File android-test.ps1 -Project . -Serial emulator-5554 -Steps start,input,shot -Touch 'tap 540 1200','wait 500'
#>
param(
	[string]$Project = '.',
	[string[]]$Steps = @('export', 'install', 'start'),
	[string]$Preset = 'Android',
	[string]$Apk = '',
	[string]$Avd = '',
	[string]$Serial = '',
	[string[]]$Touch = @(),
	[int]$Wait = 6,
	[string]$Godot = '',
	[int]$TimeoutSec = 300
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-run.ps1"
. "$PSScriptRoot\android-sdk.ps1"
Initialize-GodotRun $Project $Godot
$known = 'export', 'install', 'start', 'input', 'shot', 'resume', 'kill'
# pwsh -File passes "a,b" as one string
$Steps = @($Steps -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
$Touch = @($Touch -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$emulator = $null
$adbWasRunning = $true
# Stops only what this run started. Leaves no adb server behind if there was none, because it locks the SDK folder.
function Clear-Run {
	if ($script:emulator) {
		[void](Invoke-Tool $adb @('-s', $script:Serial, 'emu', 'kill'))
		if (-not $script:emulator.WaitForExit(20000)) { & taskkill.exe /T /F /PID $script:emulator.Id 2>&1 | Out-Null }
		$script:emulator = $null
	}
	if (-not $script:adbWasRunning) { 
		[void](Invoke-Tool $adb @('kill-server'))
		for ($i = 0; $i -lt 10 -and (Get-Process adb -ErrorAction Ignore); $i++) { Start-Sleep -Milliseconds 300 }
		$script:adbWasRunning = $true
	}
}
function Stop-Run([string]$Message) { Clear-Run; Write-Output "CANNOT RUN: $Message"; exit 2 }
if ($Steps | Where-Object { $_ -notin $known }) { Stop-Run "unknown step. Use: $($known -join ', ')" }
if ($Touch | Where-Object { $_ -notmatch '^(tap \d+ \d+|swipe \d+ \d+ \d+ \d+( \d+)?|wait \d{1,4})$' }) { Stop-Run "-Touch takes 'tap x y', 'swipe x1 y1 x2 y2 [ms]' and 'wait ms'" }

$sdk, $null = Find-AndroidSdk (Read-GodotEditorSettings (((& $exe --version) | Select-Object -Last 1).Trim()))
$adb = Join-Path $sdk 'platform-tools\adb.exe'
if (-not (Test-Path -LiteralPath $adb)) { Stop-Run "no Android SDK at $sdk. Run android-doctor.ps1." }

# Preset: name, package and output file
$presetFile = Join-Path $project 'export_presets.cfg'
if (-not (Test-Path -LiteralPath $presetFile)) { Stop-Run 'no export_presets.cfg. See the game-release skill, debug mode.' }
$block = ([IO.File]::ReadAllText($presetFile) -split '(?m)(?=^\[preset\.\d+\]\s*$)') | Where-Object { $_ -match "(?m)^name=`"$([regex]::Escape($Preset))`"" -and $_ -match '(?m)^platform="Android"' } | Select-Object -First 1
if (-not $block) { Stop-Run "no Android preset called '$Preset'" }
$appName = if ([IO.File]::ReadAllText((Join-Path $project 'project.godot')) -match '(?m)^config/name="(.*)"') { ($Matches[1] -replace '[^A-Za-z0-9]', '').ToLower() } else { '' }
if (-not $appName) { $appName = 'game' }
if (-not $Apk) { $Apk = Join-Path $project "builds\$appName-debug.apk" }

$failed = $false
function Out-Stage([string]$Name, [bool]$Ok, [string]$Detail, [string[]]$Errors = @(), [string]$Log = '') {
	$stage = New-StageResult $Name $(if ($Ok) { 'PASS' } else { 'FAIL' }) $Detail
	$stage.errors = $Errors
	$stage.log = $Log
	Write-Stage $stage
	if (-not $Ok) { $script:failed = $true }
}

# Runs a program with a time limit and returns its text. -OutFile saves raw bytes: PowerShell 5.1 would corrupt a PNG.
function Invoke-Tool([string]$File, [string[]]$ToolArgs, [int]$Seconds = 30, [string]$OutFile = '') {
	$psi = [System.Diagnostics.ProcessStartInfo]::new($File)
	$psi.Arguments = ($ToolArgs | ForEach-Object { '"{0}"' -f $_.Replace('"', '\"') }) -join ' '
	$psi.RedirectStandardOutput = $psi.RedirectStandardError = $true
	$psi.UseShellExecute = $false
	$psi.CreateNoWindow = $true
	$psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
	$proc = [System.Diagnostics.Process]::Start($psi)
	$err = $proc.StandardError.ReadToEndAsync()
	$stream = if ($OutFile) { [IO.File]::Create($OutFile) }
	$out = if ($OutFile) { $proc.StandardOutput.BaseStream.CopyToAsync($stream) } else { $proc.StandardOutput.ReadToEndAsync() }
	if (-not $proc.WaitForExit($Seconds * 1000)) { $proc.Kill(); if ($stream) { $stream.Dispose() }; return "timed out after ${Seconds}s" }
	if ($OutFile) { $out.Wait(); $stream.Dispose(); return $err.Result }
	return ($out.Result + $err.Result).Trim()
}
function Invoke-Adb([string[]]$AdbArgs, [int]$Seconds = 30, [string]$OutFile = '') { return Invoke-Tool $adb (@('-s', $script:Serial) + $AdbArgs) $Seconds $OutFile }
function Invoke-Shell([string]$Command) { return Invoke-Adb @('shell', $Command) }

if ('export' -in $Steps) {
	New-Item -ItemType Directory -Force -Path (Split-Path $Apk) | Out-Null
	$started = [datetime]::UtcNow
	$stage = Invoke-GodotStage 'export' @('--export-debug', $Preset, $Apk) $TimeoutSec
	$fresh = (Test-Path -LiteralPath $Apk) -and (Get-Item -LiteralPath $Apk).LastWriteTimeUtc -ge $started
	if (-not $fresh) { $stage.status = 'FAIL'; $stage.detail += ', no new APK was written' }
	elseif ($stage.status -eq 'PASS') { $stage.detail = '{0:n1} MB, {1}' -f ((Get-Item -LiteralPath $Apk).Length / 1MB), $Apk }
	Write-Stage $stage
	if ($stage.status -eq 'FAIL') { exit 1 }
}
if (-not ($Steps | Where-Object { $_ -ne 'export' })) { exit 0 }

# The package and ABIs come from the APK itself
if (-not (Test-Path -LiteralPath $Apk)) { Stop-Run "no APK at $Apk. Add the export step." }
$aapt = Get-ChildItem (Join-Path $sdk 'build-tools\*\aapt2.exe') | Sort-Object { [version]($_.Directory.Name -replace '[^\d.].*') } | Select-Object -Last 1
$badging = Invoke-Tool $aapt.FullName @('dump', 'badging', $Apk)
if ($badging -notmatch "package: name='([^']+)'") { Stop-Run "aapt2 can't read $Apk" }
$package = $Matches[1]
$abis = if ($badging -match "native-code: (.+)") { @([regex]::Matches($Matches[1], "'([^']+)'") | ForEach-Object { $_.Groups[1].Value }) } else { @() }

$adbWasRunning = [bool](Get-Process adb -ErrorAction Ignore)
try {
	if ($Avd) {
		$emulatorExe = Join-Path $sdk 'emulator\emulator.exe'
		$avds = @(& $emulatorExe -list-avds)
		if ($Avd -notin $avds) { Stop-Run "no emulator called '$Avd'. There is: $($avds -join ', ')" }
		$port = 5584
		while (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction Ignore) { $port += 2 }
		$emulator = Start-Process $emulatorExe -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $logDir 'emulator.log') -RedirectStandardError (Join-Path $logDir 'emulator.err') `
			-ArgumentList '-avd', $Avd, '-read-only', '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot', '-port', $port
		$Serial = "emulator-$port"
		$clock = [System.Diagnostics.Stopwatch]::StartNew()
		while ((Invoke-Shell 'getprop sys.boot_completed') -ne '1') {
			if ($emulator.HasExited -or $clock.Elapsed.TotalSeconds -gt 150) { Stop-Run "the emulator didn't boot. See $logDir\emulator.log" }
			Start-Sleep 2
		}
		# Android's "Viewing full screen" hint would cover the game. This emulator's changes are thrown away.
		[void](Invoke-Shell 'settings put secure immersive_mode_confirmations confirmed')
	}
	$devices = @((Invoke-Tool $adb @('devices')) -split '\r?\n' | Where-Object { $_ -match '^(\S+)\s+device$' } | ForEach-Object { ($_ -split '\s+')[0] })
	if (-not $Serial) {
		$emulators = @($devices | Where-Object { $_ -like 'emulator-*' })
		if ($emulators.Count -ne 1) {
			Stop-Run "choose a device. Connected: $(if ($devices) { $devices -join ', ' } else { 'none' }). Use -Serial for a running device or phone, or -Avd to boot an emulator."
		}
		$Serial = $emulators[0]
	} elseif ($Serial -notin $devices) { Stop-Run "device $Serial is not connected or not authorised" }
	$isEmulator = (Invoke-Shell 'getprop ro.kernel.qemu') -eq '1' -or $Serial -like 'emulator-*'
	Write-Output "Device: $Serial, $(Invoke-Shell 'getprop ro.product.model'), Android $(Invoke-Shell 'getprop ro.build.version.release'), $(if ($isEmulator) { 'EMULATOR' } else { 'physical' })"

	$launched = $false
	$since = ''
	# Marks the device clock, so later log reads skip everything older without clearing the device's log.
	function Set-LogStart { $script:since = Invoke-Shell "date '+%m-%d %H:%M:%S.000'" }
	function Get-AppPid { return (Invoke-Shell "pidof $package") -replace '\D.*' }
	function Test-InFront { return (Invoke-Shell 'dumpsys activity activities') -match "(ResumedActivity|mFocusedApp).*$([regex]::Escape($package))/" }
	function Start-App {
		$activity = @((Invoke-Shell "cmd package resolve-activity --brief -c android.intent.category.LAUNCHER $package") -split '\r?\n')[-1]
		if ($activity -notlike "$package/*") { return "$package is not installed" }
		return Invoke-Shell "am start -W -n $activity"
	}
	function Save-Screen([string]$Name) {
		$png = Join-Path $logDir "$Name.png"
		if (-not (Test-InFront)) { Out-Stage $Name $false 'the app is not in front, so no picture was taken'; return }
		[void](Invoke-Adb @('exec-out', 'screencap', '-p') 30 $png)
		$bytes = [IO.File]::ReadAllBytes($png)
		Out-Stage "$Name picture" ($bytes.Count -gt 1000 -and $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50) $png
	}
	# Checks process, foreground and log since the last mark. The uid covers every process the app has had.
	function Out-AppCheck([string]$Name, [string]$WantPid = '') {
		$appPid = Get-AppPid
		$uid = if ((Invoke-Shell "pm list packages -U $package") -match "package:$([regex]::Escape($package)) uid:(\d+)") { $Matches[1] } else { '' }
		$text = if ($uid) { Invoke-Adb @('logcat', '-d', '-T', $since, '--uid', $uid) } else { '' }
		$crash = (Invoke-Adb @('logcat', '-d', '-b', 'crash', '-T', $since)) -split '\r?\n'
		$at = @(0..($crash.Count - 1) | Where-Object { $crash[$_] -match [regex]::Escape($package) })
		$log = Join-Path $logDir "$Name.log"
		[IO.File]::WriteAllText($log, $text)
		# The drawing surface is taken away when the app goes to the background, and Godot logs that as an error.
		$text = $text -replace '(?m)^.*\bERROR: .*VK_ERROR_SURFACE_LOST_KHR.*$', '(surface lost while in the background)'
		$lines = $text -split '\r?\n'
		$problems = @(for ($i = 0; $i -lt $lines.Count; $i++) {
				if ($lines[$i] -notmatch '\sgodot\s*:.*\bERROR:|\s[EF]\s+AndroidRuntime\s*:|\sF\s+libc\s*:') { continue }
				$source = if ($i + 1 -lt $lines.Count -and $lines[$i + 1] -match 'godot\s*:\s+(at: .+)') { $Matches[1] } else { '' }
				# -Avd boots without sound, so its audio driver can fail
				if ($Avd -and $source -match 'opensl') { continue }
				"$($lines[$i])  $source"
			}) | Select-Object -First 10
		$problems = @($problems)
		if ($at) { $problems += @($crash[$at[0]..([math]::Min($at[0] + 8, $crash.Count - 1))]) }
		$front = Test-InFront
		$state = if (-not $appPid) { 'the app is not running' } elseif (-not $front) { "running (pid $appPid) but not in front" } elseif ($WantPid -and $appPid -ne $WantPid) { "restarted: pid $WantPid became $appPid" } else { "running in front, pid $appPid" }
		if ($problems) { $state += ', with errors in the log' }
		Out-Stage $Name ($appPid -and $front -and -not $problems -and (-not $WantPid -or $appPid -eq $WantPid)) $state $problems $log
	}

	foreach ($step in $known | Where-Object { $_ -in $Steps -and $_ -ne 'export' }) {
		if ($step -ne 'install' -and -not $launched -and $step -ne 'start') {
			# Later steps can run against an app that is already open
			if (-not (Get-AppPid)) { Out-Stage $step $false 'the app is not running; add the start step'; break }
			Set-LogStart
			$launched = $true
		}
		switch ($step) {
			'install' {
				$deviceAbis = (Invoke-Shell 'getprop ro.product.cpu.abilist') -split ','
				if ($abis -and -not ($abis | Where-Object { $_ -in $deviceAbis })) {
					Out-Stage 'install' $false "the APK has $($abis -join ', '), the device needs $($deviceAbis -join ' or '). For a PC emulator, turn on architectures/x86_64 in the preset."
					break
				}
				$answer = Invoke-Adb @('install', '-r', $Apk) 120
				$hint = if ($answer -match 'UPDATE_INCOMPATIBLE') { ' The installed copy is signed with another key. Uninstalling it would delete its saves, so that is left to you.' }
				Out-Stage 'install' ($answer -match '(?m)^Success') $(if ($answer -match '(?m)^Success') { $package } else { (($answer -split '\r?\n' | Where-Object { $_ } | Select-Object -Last 1) + $hint) })
			}
			'start' {
				[void](Invoke-Shell "am force-stop $package")
				Set-LogStart
				$answer = Start-App
				$launched = $true
				Start-Sleep $Wait
				if ($answer -notmatch 'Status: ok') { Out-Stage 'start' $false (($answer -split '\r?\n')[-1]) } else { Out-AppCheck 'start' }
			}
			'input' {
				foreach ($command in $Touch) {
					if ($command -match '^wait (\d+)') { Start-Sleep -Milliseconds ([int]$Matches[1]) } else { [void](Invoke-Shell "input $command") }
				}
				Start-Sleep 1
				Out-AppCheck 'input'
				Write-Output '  input was sent; check its effect in a screenshot or the log'
			}
			'shot' { Save-Screen 'shot' }
			'resume' {
				$before = Get-AppPid
				[void](Invoke-Shell 'input keyevent KEYCODE_HOME')
				Start-Sleep 3
				if (Test-InFront) { Out-Stage 'resume' $false 'home did not move the app to the background'; break }
				[void](Start-App)
				Start-Sleep 3
				Out-AppCheck 'resume' $before
				Save-Screen 'resume'
			}
			'kill' {
				[void](Invoke-Shell 'input keyevent KEYCODE_HOME')
				Start-Sleep 3
				[void](Invoke-Shell "am kill $package")
				Start-Sleep 1
				if (Get-AppPid) { Out-Stage 'kill' $false 'Android did not kill the app in the background'; break }
				[void](Start-App)
				Start-Sleep $Wait
				Out-AppCheck 'kill'
			}
		}
		if ($failed) { break }
	}
} finally {
	Clear-Run
}
if ($failed) { Write-Output 'Android test FAILED'; exit 1 }
Write-Output "Android test passed$(if ($isEmulator) { ' on an emulator, not a phone' })"
exit 0
