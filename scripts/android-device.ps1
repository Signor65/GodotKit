# Programs with a time limit, adb, an emulator, and the choice of a device, for android-test.ps1, capture.ps1, perf-phone.ps1 and android-doctor.ps1. The caller sets $adb and $Serial.

# Runs a program with a time limit and returns its text, errors included. -OutFile saves raw bytes: PowerShell 5.1 would corrupt a PNG.
# $lastTool then has the exit code (none if it ran out of time) and the two texts apart: adb writes about its server and lost devices where an answer is expected.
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
	$script:lastTool = [pscustomobject]@{ code = $null; out = ''; err = "timed out after ${Seconds}s" }
	if (-not $proc.WaitForExit($Seconds * 1000)) { $proc.Kill(); if ($stream) { $stream.Dispose() }; return $script:lastTool.err }
	# A server that adb started by itself, because the old one was stopped a moment ago, keeps the output open for as long as it runs
	if (-not [System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($out, $err), 5000)) { $script:lastTool.err = "a program that $(Split-Path $File -Leaf) started keeps its output open, so the answer is lost"; if ($stream) { $stream.Dispose() }; return $script:lastTool.err }
	$script:lastTool = [pscustomobject]@{ code = $proc.ExitCode; out = $(if ($OutFile) { '' } else { $out.Result }); err = $err.Result }
	if ($OutFile) { $out.Wait(); $stream.Dispose(); return $err.Result }
	return ($out.Result + $err.Result).Trim()
}
function Invoke-Adb([string[]]$AdbArgs, [int]$Seconds = 30, [string]$OutFile = '') { Start-AdbServer; return Invoke-Tool $adb (@('-s', $script:Serial) + $AdbArgs) $Seconds $OutFile }
function Invoke-Shell([string]$Command) { return Invoke-Adb @('shell', $Command) }

function Test-AdbServer {
	$client = [System.Net.Sockets.TcpClient]::new()
	try { return $client.ConnectAsync('127.0.0.1', $(if ($env:ANDROID_ADB_SERVER_PORT) { [int]$env:ANDROID_ADB_SERVER_PORT } else { 5037 })).Wait(300) } catch { return $false } finally { $client.Dispose() }
}

# Before every call, because any Godot that ends an import or an export stops the server, whoever uses it. An adb command would start it again, but with this
# script's output, and whoever reads that output would then wait until the server ends. Started through the shell, it doesn't get it.
function Start-AdbServer {
	if (Test-AdbServer) { return }
	$psi = [System.Diagnostics.ProcessStartInfo]::new($adb, 'start-server')
	$psi.UseShellExecute = $true
	$psi.WindowStyle = 'Hidden'
	[void][System.Diagnostics.Process]::Start($psi).WaitForExit(20000)
}

# Leaves no adb server behind if there was none, because it locks the SDK folder.
function Stop-AdbServer {
	[void](Invoke-Tool $adb @('kill-server'))
	for ($i = 0; $i -lt 10 -and (Get-Process adb -ErrorAction Ignore); $i++) { Start-Sleep -Milliseconds 300 }
}

# What the last call of adb to $Serial went wrong with, in adb's own words
function Format-DeviceError {
	$words = "$($script:lastTool.err) $($script:lastTool.out)".Trim() -replace '\s*[\r\n]+\s*', '; '
	if ($words.Length -gt 300) { $words = $words.Substring(0, 300) + ' ...' }
	if ($null -eq $script:lastTool.code) { return "$($script:Serial) doesn't answer: $words" }
	return "adb got no answer from $($script:Serial): $(if ($words) { $words } else { "nothing was said, exit code $($script:lastTool.code)" })"
}
# Waits a little for $Serial, since a restarted adb server needs a moment to find its devices. Returns "" if it answers, else what is wrong. Never tries another device.
function Get-DeviceTrouble([int]$Tries = 5, [int]$Seconds = 10) {
	for ($try = 1; ; $try++) {
		[void](Invoke-Adb @('shell', 'echo godotkit') $Seconds)
		if ($script:lastTool.code -eq 0 -and $script:lastTool.out.Trim() -eq 'godotkit') { return '' }
		if ($try -ge $Tries) { return Format-DeviceError }
		Start-Sleep 1
	}
}
# The process of an app: its number, "" if it surely isn't running, nothing at all if the device didn't answer. A missing answer must not look like an app that ended.
function Get-DevicePid([string]$Package, [int]$Tries = 5) {
	for ($try = 1; $try -le $Tries; $try++) {
		if ($try -gt 1) { Start-Sleep 1 }
		[void](Invoke-Adb @('shell', "pidof $Package; echo godotkit") 10)
		if ($script:lastTool.code -eq 0 -and $script:lastTool.out -match '\A(\d+)?[\d ]*\s*godotkit\s*\z') { return "$($Matches[1])" }
	}
}
# The device's clock as logcat takes it, or "" if it doesn't come
function Get-DeviceTime([int]$Tries = 5) {
	for ($try = 1; $try -le $Tries; $try++) {
		if ($try -gt 1) { Start-Sleep 1 }
		[void](Invoke-Adb @('shell', "date '+%m-%d %H:%M:%S.000'") 10)
		if ($script:lastTool.code -eq 0 -and $script:lastTool.out.Trim() -match '^\d\d-\d\d \d\d:\d\d:\d\d\.000$') { return $Matches[0] }
	}
	return ''
}
# The processor types that $Serial takes, best first, or in error why that isn't known. Only a list of such names counts as an answer.
function Get-DeviceAbis([int]$Tries = 5, [int]$Seconds = 10) {
	$abi = '(armeabi|armeabi-v7a|arm64-v8a|x86|x86_64|riscv64|mips|mips64)'
	for ($try = 1; ; $try++) {
		[void](Invoke-Adb @('shell', 'getprop ro.product.cpu.abilist') $Seconds)
		$list = $script:lastTool.out.Trim()
		if ($script:lastTool.code -eq 0 -and $list -cmatch "\A$abi(,$abi)*\z") { return [pscustomobject]@{ abis = @($list -split ','); error = '' } }
		if ($try -ge $Tries) { return [pscustomobject]@{ abis = @(); error = Format-DeviceError } }
		Start-Sleep 1
	}
}
# Why an APK with these processor types can't run on such a device, or "". An APK without native code runs on all.
function Get-AbiMismatch([string[]]$Has, [string[]]$Device) {
	if (-not $Has -or ($Has | Where-Object { $_ -in $Device })) { return '' }
	return "the APK has $($Has -join ', '), the device takes $($Device -join ' or '). Turn on architectures/$($Device[0]) in the preset$(if ($Device[0] -like 'x86*') { ', which a PC emulator needs' })."
}
# adb install -r, which keeps the app's data. ok, or error; lost says that it is the connection's and not the APK's, again that it took a second try.
# Only 'Failure [...]' is final at once. Everything else gets one more try, and is then reported in the words of Android or of adb.
function Install-Apk([string]$File) {
	for ($try = 1; ; $try++) {
		$answer = Invoke-Adb @('install', '-r', $File) 120
		if ($answer -match '(?m)^Success') { return [pscustomobject]@{ ok = $true; error = ''; lost = $false; again = $try -gt 1 } }
		if ($answer -match '(?m)^.*(Failure \[|INSTALL_).*$') { return [pscustomobject]@{ ok = $false; error = $Matches[0].Trim(); lost = $false; again = $try -gt 1 } }
		if ($try -eq 2) {
			# An exception comes from Android, so the connection is there. It is in the same line or in the next one, and then come the places
			if ($answer -match "Exception occurred while \w+(?: '[^']*')?:\s*(\S.*)") { $why = $Matches[1].Trim(); $lost = $why -match 'Dead(Object|System)(Runtime)?Exception' }
			else { $why = if ($answer -match 'failed to install .*\.apk:\s*(\S.*)') { $Matches[1].Trim() }; $lost = -not $why -or $why -match 'closed|not found|no devices|offline|authori|daemon|protocol|connect|pipe|EOF|timed? ?out|reset|service' }
			return [pscustomobject]@{ ok = $false; error = $(if ($lost) { Format-DeviceError } else { "failed to install $(Split-Path $File -Leaf): $why" }); lost = $lost; again = $true }
		}
		$trouble = Get-DeviceTrouble
		# The shell answers before Android is up, or while it restarts. The second try only counts with the service that installs
		for ($wait = 0; -not $trouble -and (Invoke-Adb @('shell', 'pm path android') 10) -notmatch '(?m)^package:'; $wait++) { if ($wait -ge 20) { $trouble = "Android isn't up on $($script:Serial): $(Format-DeviceError)" } else { Start-Sleep 1 } }
		if ($trouble) { return [pscustomobject]@{ ok = $false; error = $trouble; lost = $true; again = $false } }
	}
}
# The lines of an app since $Since: text, the crash log of the device, or in error why they can't be read. An unread log is no log without errors.
function Read-AppLog([string]$Package, [string]$Since, [string]$AppPid) {
	$log = [pscustomobject]@{ text = ''; crash = ''; error = '' }
	# The uid covers every process the app has had
	$uid = if ((Invoke-Shell "pm list packages -U $Package") -match "package:$([regex]::Escape($Package)) uid:(\d+)") { $Matches[1] } else { '' }
	if ($uid) { $log.text = Invoke-Adb @('logcat', '-d', '-T', $Since, '--uid', $uid) }
	# Older versions of Android don't know --uid
	if ((-not $uid -or $script:lastTool.code -gt 0) -and $AppPid -and $script:lastTool.err -notmatch '(?m)^(error:|adb(\.exe)?:)') { $log.text = Invoke-Adb @('logcat', '-d', '-T', $Since, '--pid', $AppPid) }
	elseif (-not $uid) { $log.error = Format-DeviceError; return $log }
	if ($script:lastTool.code -ne 0) { $log.error = Format-DeviceError; return $log }
	$log.crash = Invoke-Adb @('logcat', '-d', '-b', 'crash', '-T', $Since)
	if ($script:lastTool.code -ne 0) { $log.error = Format-DeviceError }
	return $log
}

# Checks $Serial, or takes the only running emulator. A phone is never chosen by itself. Returns serial, or error.
function Select-AndroidDevice {
	# A new server needs a moment to find its devices
	Start-AdbServer
	for ($try = 0; $try -lt 10; $try++) {
		[void](Invoke-Tool $adb @('devices'))
		$all = @(if ($script:lastTool.code -eq 0) { $script:lastTool.out -split '\r?\n' | Where-Object { $_ -match '^(\S+)\t(\S.*)$' } | ForEach-Object { [pscustomobject]@{ serial = $Matches[1]; state = $Matches[2].Trim() } } })
		$devices = @($all | Where-Object state -eq 'device' | ForEach-Object serial)
		if ($(if ($script:Serial) { $script:Serial -in $devices } else { $devices })) { break }
		Start-Sleep -Milliseconds 500
	}
	$wrong = if ($null -eq $script:lastTool.code -or $script:lastTool.code) { "adb can't list the devices: $("$($script:lastTool.err) $($script:lastTool.out)".Trim() -replace '\s*[\r\n]+\s*', '; ')" }
	if ($script:Serial) {
		$state = ($all | Where-Object serial -eq $script:Serial).state
		if (-not $wrong -and $state -ne 'device') { $wrong = "device $($script:Serial) is $(if (-not $state) { 'not connected' } elseif ($state -eq 'unauthorized') { 'not authorised: unlock it and allow USB debugging from this PC' } else { "there, but adb says: $state" })" }
		return [pscustomobject]@{ serial = $script:Serial; error = "$wrong" }
	}
	if ($wrong) { return [pscustomobject]@{ serial = ''; error = $wrong } }
	$emulators = @($devices | Where-Object { $_ -like 'emulator-*' })
	if ($emulators.Count -eq 1) { return [pscustomobject]@{ serial = $emulators[0]; error = '' } }
	$names = @($all | ForEach-Object { if ($_.state -eq 'device') { $_.serial } else { "$($_.serial) ($($_.state))" } })
	return [pscustomobject]@{ serial = ''; error = "choose a device. Connected: $(if ($names) { $names -join ', ' } else { 'none' }). Use -Serial for a running device or phone" }
}

# What the emulator draws with: its mode, and what is wrong with the setting. On this PC's GPU by default: without a window the emulator would choose software, where
# the 3D shader of Godot's Compatibility renderer, which a 2D game loads too, needs more uniforms than there are (261), and fails. For a PC without a usable GPU.
function Get-EmulatorGpu {
	$modes = 'host', 'auto', 'software', 'swiftshader', 'swangle', 'lavapipe'
	$mode = "$env:GODOTKIT_EMULATOR_GPU".Trim().ToLowerInvariant()
	if (-not $mode) { return 'host', '' }
	if ($mode -notin $modes) { return '', "GODOTKIT_EMULATOR_GPU is '$env:GODOTKIT_EMULATOR_GPU'. There are: $($modes -join ', ')" }
	return $mode, ''
}
# What a device really draws with, since the emulator falls back to software by itself when a GPU can't be used
function Get-DeviceRenderer { if ((Invoke-Shell 'dumpsys SurfaceFlinger | grep -m1 GLES:') -match 'GLES:\s*(.+)') { return $Matches[1].Trim() } }

# Boots an emulator without a window, whose changes are thrown away. Returns "" or what went wrong. Sets $Serial, and
# $emulator as soon as it runs, so that the caller's clean-up can stop it with Stop-Emulator even when booting is interrupted.
function Start-Emulator([string]$Sdk, [string]$Name, [string]$LogDir) {
	$gpu, $wrong = Get-EmulatorGpu
	if ($wrong) { return $wrong }
	$emulatorExe = Join-Path $Sdk 'emulator\emulator.exe'
	$avds = @(& $emulatorExe -list-avds)
	if ($Name -notin $avds) { return "no emulator called '$Name'. There is: $($avds -join ', ')" }
	$port = 5584
	while (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction Ignore) { $port += 2 }
	$script:emulator = Start-Process $emulatorExe -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $LogDir 'emulator.log') -RedirectStandardError (Join-Path $LogDir 'emulator.err') `
		-ArgumentList '-avd', $Name, '-read-only', '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot', '-gpu', $gpu, '-port', $port
	$script:Serial = "emulator-$port"
	Start-AdbServer
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	while ((Invoke-Shell 'getprop sys.boot_completed') -ne '1') {
		if ($script:emulator.HasExited -or $clock.Elapsed.TotalSeconds -gt 150) { return "the emulator didn't boot, with graphics '$gpu'. See $LogDir\emulator.log$(if ($gpu -eq 'host') { '. If that is about the GPU or its driver: $env:GODOTKIT_EMULATOR_GPU = ''swiftshader''' })" }
		Start-Sleep 2
	}
	# Android's "Viewing full screen" hint would cover the game. This emulator's changes are thrown away.
	[void](Invoke-Shell 'settings put secure immersive_mode_confirmations confirmed')
	return ''
}
function Stop-Emulator {
	[void](Invoke-Tool $adb @('-s', $script:Serial, 'emu', 'kill'))
	if (-not $script:emulator.WaitForExit(20000)) { & taskkill.exe /T /F /PID $script:emulator.Id 2>&1 | Out-Null }
	$script:emulator = $null
}
