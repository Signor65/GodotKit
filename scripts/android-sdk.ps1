# Finds the Android SDK the way Godot 4.8 does: editor setting, then ANDROID_HOME, then Godot's own folder.
function Read-GodotEditorSettings([string]$Version) {
	$series = ($Version -split '\.')[0..1] -join '.'
	$file = Join-Path $env:APPDATA "Godot\editor_settings-$series.tres"
	if (Test-Path -LiteralPath $file) { return Get-Content -LiteralPath $file -Raw }
	return ''
}

function Get-GodotEditorSetting([string]$Settings, [string]$Key) {
	if ($Settings -match ('(?m)^' + [regex]::Escape($Key) + ' = "(.*)"')) { return $Matches[1].Replace('\\', '\') }
	return ''
}

# Returns the path and where it came from. The path may not exist.
function Find-AndroidSdk([string]$Settings) {
	$path = Get-GodotEditorSetting $Settings 'export/android/android_sdk_path'
	if ($path) { return $path, 'editor setting' }
	if ($env:ANDROID_HOME) { return $env:ANDROID_HOME, 'ANDROID_HOME' }
	return "$env:APPDATA\Godot\android-sdk", "Godot's default"
}
