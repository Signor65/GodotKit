<#
.SYNOPSIS
  Read-only check of everything Godot needs to export for Android. Changes nothing.
.DESCRIPTION
  Looks in the same places as Godot 4.8: editor settings first, then ANDROID_HOME / JAVA_HOME, then Godot's own folder.
  Never prints passwords. Exit codes: 0 ready for a debug APK, 1 something required is missing, 2 not checked: the game's .gamekit.json doesn't have
  android in targets. For any game, whatever its platform: doctor.ps1.
.EXAMPLE
  pwsh -File android-doctor.ps1 -Project C:\Dev\MyGame
#>
param(
	[string]$Project = '',
	[string]$Godot = ''
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-path.ps1"
. "$PSScriptRoot\android-sdk.ps1"
. "$PSScriptRoot\android-device.ps1"
. "$PSScriptRoot\profile.ps1"
if ($Project -and (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) {
	$refused = Get-TargetRefusal (Get-GameProfile $Project) 'android'
	if ($refused) { Write-Output "NOT CHECKED: $refused"; exit 2 }
}
$script:missing = 0
# Godot 4.8 refuses to export, even without Gradle, unless these exact folders exist (android_sdk_manager.cpp).
# Update this list when moving to a newer Godot.
$requiredPackages = 'build-tools\36.1.0', 'platforms\android-36', 'cmdline-tools\latest'

function Write-Check([string]$State, [string]$Name, [string]$Detail) {
	if ($State -eq 'MISSING') { $script:missing++ }
	Write-Output ('{0,-8} {1}: {2}' -f $State, $Name, $Detail)
}

# Godot and its export templates
$exe = Find-Godot $Godot
if (-not $exe) {
	Write-Check MISSING 'Godot' 'not found; pass -Godot <path> or set GODOT'
	exit 1
}
$version = (& $exe --version | Select-Object -Last 1).Trim()          # 4.8.stable.official.6b1d9928d
$versionDir = ($version -split '\.official|\.custom')[0]              # 4.8.stable or 4.8.1.stable
Write-Check OK 'Godot' $version
if ($version -notlike '4.8*') { Write-Check WARN 'Doctor' 'the SDK package list below is for Godot 4.8 and may differ for this version' }
$templates = Join-Path $env:APPDATA "Godot\export_templates\$versionDir"
foreach ($item in @(@('android_debug.apk', 'debug APK'), @('android_release.apk', 'release APK'), @('android_source.zip', 'Gradle/AAB builds'))) {
	$found = Test-Path -LiteralPath (Join-Path $templates $item[0])
	$state = if ($found) { 'OK' } elseif ($item[0] -eq 'android_debug.apk') { 'MISSING' } else { 'WARN' }
	Write-Check $state "Export template $($item[0])" $(if ($found) { $templates } else { "not in $templates (needed for $($item[1])); with a project open: Editor > Manage Export Templates" })
}

# Paths Godot will use
$settings = Read-GodotEditorSettings $versionDir
function Get-EditorSetting([string]$Key) { return Get-GodotEditorSetting $settings $Key }
$studioJdk = 'C:\Program Files\Android\Android Studio\jbr'

$java = Get-EditorSetting 'export/android/java_sdk_path'
$javaFrom = 'editor setting'
if (-not $java) { $java = $env:JAVA_HOME; $javaFrom = 'JAVA_HOME' }
if (-not $java) { $java = "$env:APPDATA\Godot\java-sdk-17"; $javaFrom = "Godot's default" }
if ($java -and (Test-Path -LiteralPath "$java\bin\java.exe")) {
	$release = if (Test-Path -LiteralPath "$java\release") { Get-Content -LiteralPath "$java\release" -Raw } else { '' }
	$major = if ($release -match 'JAVA_VERSION="(\d+)') { [int]$Matches[1] } else { 0 }
	$state = if ($major -ge 17) { 'OK' } elseif ($major) { 'MISSING' } else { 'WARN' }
	Write-Check $state 'JDK' "$major at $java ($javaFrom); Godot needs 17 or later and recommends 17"
	if ($major -gt 24) { Write-Check WARN 'JDK for AAB' "Godot 4.8's Gradle 8.14 does not run on JDK $major. A plain APK is fine; for an AAB, set Java SDK Path to JDK 17" }
} else {
	$hint = if (Test-Path -LiteralPath $studioJdk) { "Android Studio's JDK is at $studioJdk" } else { 'install JDK 17' }
	Write-Check MISSING 'JDK' "no JDK at $java ($javaFrom); $hint"
}

$studioSdk = "$env:LOCALAPPDATA\Android\Sdk"
$sdk, $sdkFrom = Find-AndroidSdk $settings
if (Test-Path -LiteralPath $sdk) {
	Write-Check OK 'Android SDK' "$sdk ($sdkFrom)"
} elseif (Test-Path -LiteralPath $studioSdk) {
	# Godot does not look in Android Studio's folder by itself, so report the path and check that SDK's contents.
	Write-Check MISSING 'Android SDK path' "Godot looks in $sdk ($sdkFrom). Point it at ${studioSdk}: with a project open: Editor Settings > Advanced Settings on > Export > Android > Android SDK Path"
	$sdk = $studioSdk
} else {
	Write-Check MISSING 'Android SDK' "nothing at $sdk ($sdkFrom) or $studioSdk"
}
$adb = "$sdk\platform-tools\adb.exe"
if (Test-Path -LiteralPath $sdk) {
	if (Test-Path -LiteralPath $adb) { Write-Check OK 'platform-tools' 'adb found' } else { Write-Check MISSING 'platform-tools' 'install Android SDK Platform-Tools' }
	foreach ($package in $requiredPackages) {
		if (Test-Path -LiteralPath (Join-Path $sdk $package)) { Write-Check OK $package 'found'; continue }
		$parent = Join-Path $sdk (Split-Path $package)
		$have = @(Get-ChildItem -LiteralPath $parent -Directory -ErrorAction Ignore).Name -join ', '
		Write-Check MISSING $package "Godot needs this exact package$(if ($have) { "; found only $have" }). Android Studio > SDK Manager, with Show Package Details ticked"
	}
}

# Debug keystore: Godot creates its own when it first needs one
$keystore = Get-EditorSetting 'export/android/debug_keystore'
if (-not $keystore) { $keystore = Join-Path $env:APPDATA 'Godot\keystores\debug.keystore' }
if (Test-Path -LiteralPath $keystore) { Write-Check OK 'Debug keystore' $keystore } else { Write-Check WARN 'Debug keystore' "not at $keystore; Godot creates it on export when keytool is available" }

# Connected devices
if (Test-Path -LiteralPath $adb) {
	# Listing devices needs an adb server. Started before and by itself, it doesn't get this script's output, for whose end the reader would wait.
	# Stop it again if it wasn't running, so it can't lock the SDK folder.
	$wasRunning = [bool](Get-Process adb -ErrorAction Ignore)
	Start-AdbServer
	[void](Invoke-Tool $adb @('devices', '-l'))
	$devices = @($script:lastTool.out -split '\r?\n' | Select-Object -Skip 1 | Where-Object { $_.Trim() -and $_ -notmatch '^\* ' })
	$wrong = if ($null -eq $script:lastTool.code -or $script:lastTool.code) { "adb can't list the devices: $("$($script:lastTool.err)".Trim() -replace '\s*[\r\n]+\s*', '; ')" }
	if (-not $wasRunning) { Stop-AdbServer }
	if ($wrong) { Write-Check WARN 'Device' $wrong }
	elseif ($devices) { $devices | ForEach-Object { Write-Check $(if ($_ -match '\sdevice\s') { 'OK' } else { 'WARN' }) 'Device' $_.Trim() } }
	else { Write-Check WARN 'Device' 'none connected; needed only to install and test' }
}

# Project settings that block an export
if ($Project) {
	$projectFile = Join-Path $Project 'project.godot'
	if (-not (Test-Path -LiteralPath $projectFile)) {
		Write-Check MISSING 'Project' "no project.godot in $Project"
		exit 1
	}
	$text = Get-Content -LiteralPath $projectFile -Raw
	if ($text -match 'textures/vram_compression/import_etc2_astc=true') { Write-Check OK 'ETC2/ASTC import' 'enabled' }
	else { Write-Check MISSING 'ETC2/ASTC import' 'set rendering/textures/vram_compression/import_etc2_astc=true in project.godot' }
	$presets = Join-Path $Project 'export_presets.cfg'
	if ((Test-Path -LiteralPath $presets) -and (Get-Content -LiteralPath $presets -Raw) -match 'platform="Android"') { Write-Check OK 'Android preset' $presets }
	else { Write-Check MISSING 'Android preset' 'no Android preset in export_presets.cfg' }
	if (Get-Command git -ErrorAction Ignore) {
		$tracked = @(git -C $Project ls-files -- '*.keystore' '*.jks' '*.p12' '.godot/export_credentials.cfg' 2>$null)
		if ($tracked) { Write-Check WARN 'Secrets in Git' ($tracked -join ', ') }
	}
}

if ($script:missing) {
	Write-Output "NOT READY: $($script:missing) required item(s) missing."
	exit 1
}
Write-Output 'READY for a debug APK export.'
exit 0
