# Programs with a time limit, adb, an emulator, and the choice of a device, for android-test.ps1 and capture.ps1. The caller sets $adb and $Serial.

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

# Checks $Serial, or takes the only running emulator. A phone is never chosen by itself. Returns serial, or error.
function Select-AndroidDevice {
	# A new server needs a moment to find its devices
	Start-AdbServer
	for ($try = 0; $try -lt 10; $try++) {
		$devices = @((Invoke-Tool $adb @('devices')) -split '\r?\n' | Where-Object { $_ -match '^(\S+)\s+device$' } | ForEach-Object { ($_ -split '\s+')[0] })
		if ($(if ($script:Serial) { $script:Serial -in $devices } else { $devices })) { break }
		Start-Sleep -Milliseconds 500
	}
	if ($script:Serial) { return [pscustomobject]@{ serial = $script:Serial; error = $(if ($script:Serial -notin $devices) { "device $($script:Serial) is not connected or not authorised" } else { '' }) } }
	$emulators = @($devices | Where-Object { $_ -like 'emulator-*' })
	if ($emulators.Count -eq 1) { return [pscustomobject]@{ serial = $emulators[0]; error = '' } }
	return [pscustomobject]@{ serial = ''; error = "choose a device. Connected: $(if ($devices) { $devices -join ', ' } else { 'none' }). Use -Serial for a running device or phone" }
}

# Boots an emulator without a window, whose changes are thrown away. Returns "" or what went wrong. Sets $Serial, and
# $emulator as soon as it runs, so that the caller's clean-up can stop it with Stop-Emulator even when booting is interrupted.
function Start-Emulator([string]$Sdk, [string]$Name, [string]$LogDir) {
	$emulatorExe = Join-Path $Sdk 'emulator\emulator.exe'
	$avds = @(& $emulatorExe -list-avds)
	if ($Name -notin $avds) { return "no emulator called '$Name'. There is: $($avds -join ', ')" }
	$port = 5584
	while (Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction Ignore) { $port += 2 }
	$script:emulator = Start-Process $emulatorExe -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $LogDir 'emulator.log') -RedirectStandardError (Join-Path $LogDir 'emulator.err') `
		-ArgumentList '-avd', $Name, '-read-only', '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot', '-port', $port
	$script:Serial = "emulator-$port"
	Start-AdbServer
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	while ((Invoke-Shell 'getprop sys.boot_completed') -ne '1') {
		if ($script:emulator.HasExited -or $clock.Elapsed.TotalSeconds -gt 150) { return "the emulator didn't boot. See $LogDir\emulator.log" }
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
