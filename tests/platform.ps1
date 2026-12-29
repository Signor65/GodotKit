<#
.SYNOPSIS
  Regression tests for a game's platforms: the profile (.gamekit.json), the scripts that must respect it, doctor.ps1, adopt.ps1 and windows-test.ps1.
.DESCRIPTION
  Everything happens in small games in the temp folder. Groups:
    profile   what is read, inferred, refused and only noted. Needs no engine
    guards    Android scripts on a Windows-only game and the other way round, a second target, games without a profile
    doctor    what it reports for each kind of game. A Windows-only game is checked with no Android SDK, Java or adb to be found
    device    what the Android scripts make of adb's answers, and the emulator's graphics setting. With a stand-in for adb: no device, SDK or engine
    adopt     an existing game gets only the files it lacks
    sandbox   checks where Godot's own folder can't be written, as in the sandbox of an agent
    windows   real exports, started, minimised, closed. Opens small windows for some seconds. SKIP without export templates
  Exit codes: 0 all passed, 1 a check failed, 2 no Godot.
.EXAMPLE
  pwsh -File tests/platform.ps1
  pwsh -File tests/platform.ps1 -Only profile,guards -Keep
#>
#Requires -Version 7.5
param([string[]]$Only = @(), [switch]$Keep)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\scripts\godot-path.ps1"
$godot = Find-Godot ''
if (-not $godot) { Write-Output 'CANNOT RUN: Godot not found.'; exit 2 }
$Only = @($Only -split ',' | ForEach-Object Trim | Where-Object { $_ })
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$shell = (Get-Process -Id $PID).Path
$kit = (Resolve-Path "$PSScriptRoot\..").Path
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit platforms $PID"
$script:bad = 0
function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { Write-Output "$(if ($Ok) { 'PASS' } else { 'FAIL' }) $What"; if (-not $Ok) { $script:bad++; if ($Shown) { Write-Output "    $Shown" } } }
function Test-Group([string]$Name) { if ($Only -and $Name -notin $Only) { return $false }; Write-Host "--- $Name"; return $true }
# Runs a script of the kit as a user does, and keeps its output in $out
function Invoke-Kit([string]$Script, [string[]]$With, [hashtable]$Env = @{}) {
	$old = @{}
	foreach ($key in $Env.Keys) { $old[$key] = [Environment]::GetEnvironmentVariable($key); [Environment]::SetEnvironmentVariable($key, $Env[$key]) }
	try { $script:out = @(& $shell -NoProfile -File "$kit\scripts\$Script.ps1" @With 2>&1 | ForEach-Object { "$_" }) -join "`n"; return $LASTEXITCODE }
	finally { foreach ($key in $old.Keys) { [Environment]::SetEnvironmentVariable($key, $old[$key]) } }
}
function New-Folder([string]$Name, [hashtable]$Files) {
	$dir = "$root\$Name"
	foreach ($file in $Files.Keys) { [void](New-Item -ItemType Directory -Force (Split-Path "$dir\$file")); [IO.File]::WriteAllText("$dir\$file", $Files[$file]) }
	return $dir
}
$project = "config_version=5`n`n[application]`n`nconfig/name=`"Small`"`nrun/main_scene=`"res://main.tscn`"`nconfig/features=PackedStringArray(`"4.8`", `"Forward Plus`")`n"
$flat = "[gd_scene format=3]`n`n[node name=`"Main`" type=`"Node2D`"]`n"
$solid = "[gd_scene format=3]`n`n[node name=`"Main`" type=`"Node3D`"]`n"
function Get-Preset([int]$Index, [string]$Name, [string]$Platform, [string]$More = '') { return "[preset.$Index]`n`nname=`"$Name`"`nplatform=`"$Platform`"`nrunnable=true`nexport_filter=`"all_resources`"`ninclude_filter=`"`"`nexclude_filter=`"`"`nexport_path=`"`"`n`n[preset.$Index.options]`n`n$More`n" }
$windowsPreset = Get-Preset 0 'Windows' 'Windows Desktop' 'binary_format/embed_pck=true'
$androidPreset = Get-Preset 0 'Android' 'Android' 'package/unique_name="com.godotkit.small"'
$windowsOnly = '{ "schemaVersion": 1, "engine": "godot", "dimension": "3d", "primaryPlatform": "windows", "targets": { "windows": { "input": ["keyboard-mouse", "gamepad"], "targetFps": 60, "exportPreset": "Windows" } } }'
$androidOnly = '{ "schemaVersion": 1, "engine": "godot", "dimension": "2d", "primaryPlatform": "android", "targets": { "android": { "input": ["touch"], "targetFps": 60, "exportPreset": "Android" } } }'
$both = '{ "schemaVersion": 1, "engine": "godot", "dimension": "3d", "primaryPlatform": "windows", "targets": { "windows": {}, "android": { "targetFps": 30 } } }'
# No Android SDK, Java or adb can be found with these
$bare = @{ ANDROID_HOME = "$root\nothing"; ANDROID_SDK_ROOT = "$root\nothing"; JAVA_HOME = "$root\nothing"; LOCALAPPDATA = "$root\local"; PATH = "$env:SystemRoot\System32;$PSHOME" }

try {
	[void](New-Item -ItemType Directory $root)

	if (Test-Group 'profile') {
		. "$kit\scripts\profile.ps1"
		function Read-As([string]$Json, [string]$Presets = '', [string]$Name = 'p', [string]$Scene = $solid) {
			$dir = New-Folder "$Name $([guid]::NewGuid().ToString('N').Substring(0, 6))" @{ 'project.godot' = $project; 'main.tscn' = $Scene }
			if ($Json) { [IO.File]::WriteAllText("$dir\.gamekit.json", $Json) }
			if ($Presets) { [IO.File]::WriteAllText("$dir\export_presets.cfg", $Presets) }
			$script:game = Get-GameProfile $dir
			return $script:game
		}
		$g = Read-As $windowsOnly $windowsPreset
		Assert 'a Windows game is read' ($g.source -eq 'file' -and -not $g.problems -and $g.primary -eq 'windows' -and $g.dimension -eq '3d' -and @($g.targets.Keys) -join ',' -eq 'windows' -and $g.targets.windows.targetFps -eq 60) ($g | ConvertTo-Json -Depth 5)
		Assert '  what the engine has is read from there: version and renderer' ($g.engineVersion -eq '4.8' -and $g.renderer -eq 'forward_plus') "$($g.engineVersion) $($g.renderer)"
		$g = Read-As $both ($windowsPreset + (Get-Preset 1 'Android' 'Android'))
		Assert 'two targets, one of them first; what is left out has a default' (-not $g.problems -and $g.primary -eq 'windows' -and $g.targets.Count -eq 2 -and $g.targets.android.targetFps -eq 30 -and $g.targets.android.input -join ',' -eq 'touch' -and $g.targets.windows.exportPreset -eq 'Windows') ($g | ConvertTo-Json -Depth 5)
		Assert '  in words' ((Format-GameProfile $g) -eq 'Windows first, also Android, 3D') (Format-GameProfile $g)
		$wrong = [ordered]@{
			'broken JSON' = @('{ "schemaVersion": 1, ', "isn't valid JSON"); 'a list instead of an object' = @('[1]', 'one JSON object')
			'an empty file' = @(' ', 'empty'); 'no schemaVersion' = @($windowsOnly.Replace('"schemaVersion": 1,', ''), 'schemaVersion is missing')
			'a newer schema' = @($windowsOnly.Replace('"schemaVersion": 1', '"schemaVersion": 2'), 'schemaVersion is 2.*[Uu]pdate GodotKit'); 'another engine' = @($windowsOnly.Replace('"godot"', '"unity"'), "engine is 'unity'")
			'no dimension' = @($windowsOnly.Replace('"dimension": "3d",', ''), 'dimension is missing'); 'an unknown dimension' = @($windowsOnly.Replace('"3d"', '"4d"'), "dimension is '4d'")
			'no primary' = @($windowsOnly.Replace('"primaryPlatform": "windows",', ''), 'primaryPlatform is missing'); 'an unsupported platform' = @($windowsOnly.Replace('"primaryPlatform": "windows"', '"primaryPlatform": "ios"'), "'ios'.*windows, android")
			'a primary that is no target' = @($windowsOnly.Replace('"primaryPlatform": "windows"', '"primaryPlatform": "android"'), "primaryPlatform is 'android'.*targets")
			'no targets' = @('{ "schemaVersion": 1, "engine": "godot", "dimension": "2d", "primaryPlatform": "windows" }', 'targets is missing'); 'targets as a list' = @('{ "schemaVersion": 1, "engine": "godot", "dimension": "2d", "primaryPlatform": "windows", "targets": ["windows"] }', 'targets must be an object')
			'an unsupported target' = @($both.Replace('"android": {', '"web": {'), "targets has 'web'"); 'an unknown input' = @($windowsOnly.Replace('"gamepad"', '"joystick"'), "'joystick'.*keyboard-mouse, gamepad, touch")
			'no input at all' = @($windowsOnly.Replace('["keyboard-mouse", "gamepad"]', '[]'), 'input.*empty'); 'a frame rate in words' = @($windowsOnly.Replace('60', '"fast"'), "targetFps is 'fast'"); 'a frame rate of 0' = @($windowsOnly.Replace('60', '0'), "targetFps is 0")
			'a frame rate in quotes' = @($windowsOnly.Replace('60', '"60"'), "targetFps is '60'.*without quotes"); 'a frame rate of "00"' = @($windowsOnly.Replace('60', '"00"'), "targetFps is '00'"); 'a frame rate of 9' = @($windowsOnly.Replace('60', '9'), 'from 10 to 999'); 'a frame rate of 1000' = @($windowsOnly.Replace('60', '1000'), 'from 10 to 999')
			'half a frame' = @($windowsOnly.Replace('60', '59.94'), 'whole number'); 'a negative frame rate' = @($windowsOnly.Replace('60', '-60'), 'from 10 to 999'); 'a frame rate of true' = @($windowsOnly.Replace('60', 'true'), 'whole number'); 'a frame rate of null' = @($windowsOnly.Replace('60', 'null'), 'targetFps is null'); 'a list of frame rates' = @($windowsOnly.Replace('60', '[60]'), 'whole number')
			'a huge frame rate' = @($windowsOnly.Replace('60', '99999999999999999999'), 'from 10 to 999'); 'the schema in quotes' = @($windowsOnly.Replace('"schemaVersion": 1', '"schemaVersion": "1"'), 'schemaVersion must be a whole number'); 'the schema as true' = @($windowsOnly.Replace('"schemaVersion": 1', '"schemaVersion": true'), 'schemaVersion must be a whole number'); 'schema 0' = @($windowsOnly.Replace('"schemaVersion": 1', '"schemaVersion": 0'), 'schemaVersion is 0')
			'an engine in a list' = @($windowsOnly.Replace('"godot"', '["godot"]'), 'engine must be a text'); 'a dimension in a list' = @($windowsOnly.Replace('"3d"', '["3d"]'), 'dimension must be a text'); 'a primary in a list' = @($windowsOnly.Replace('"primaryPlatform": "windows"', '"primaryPlatform": ["windows"]'), 'primaryPlatform must be a text')
			'an empty input' = @($windowsOnly.Replace('"gamepad"', '""'), "input has ''"); 'null as input' = @($windowsOnly.Replace('"gamepad"', 'null'), "input has 'null'"); 'no input, as null' = @($windowsOnly.Replace('["keyboard-mouse", "gamepad"]', 'null'), 'input is empty'); 'a number as input' = @($windowsOnly.Replace('"gamepad"', '1'), "input has '1'"); 'a list in the inputs' = @($windowsOnly.Replace('"gamepad"', '["gamepad"]'), 'input has')
			'an empty preset name' = @($windowsOnly.Replace('"exportPreset": "Windows"', '"exportPreset": " "'), 'exportPreset must be'); 'a number as preset' = @($windowsOnly.Replace('"exportPreset": "Windows"', '"exportPreset": 1'), 'exportPreset must be')
		}
		foreach ($name in $wrong.Keys) { $g = Read-As $wrong[$name][0]; Assert "refused: $name" ($g.source -eq 'file' -and $g.problems -and ($g.problems -join ' ') -match $wrong[$name][1]) ($g.problems -join ' | ') }
		foreach ($fps in 10, 30, 60, 144, 999, '60.0', '6e1') { $g = Read-As $windowsOnly.Replace('60', "$fps") $windowsPreset; Assert "taken: a frame rate of $fps" (-not $g.problems -and $g.targets.windows.targetFps -eq [double]$fps -and $g.targets.windows.targetFps -is [int]) ($g.problems -join ' | ') }
		foreach ($case in @('["gamepad"]', 'gamepad', ''), @('"gamepad"', 'gamepad', ''), @('["touch", "gamepad"]', 'touch,gamepad', ''), @('["GamePad"]', 'gamepad', ''), @('["gamepad", "gamepad"]', 'gamepad', 'names something twice')) {
			$g = Read-As $windowsOnly.Replace('["keyboard-mouse", "gamepad"]', $case[0]) $windowsPreset
			Assert "taken: $($case[0]) as input$(if ($case[2]) { ', with a note' })" (-not $g.problems -and $g.targets.windows.input -join ',' -eq $case[1] -and ($g.notes -join ' ') -match $case[2] -and [bool]$g.notes -eq [bool]$case[2]) "$($g.problems) $($g.notes)"
		}
		$g = Read-As $windowsOnly.Replace('"exportPreset": "Windows"', '"exportPreset": "Größe [1] & more"') (Get-Preset 0 'Größe [1] & more' 'Windows Desktop')
		Assert 'taken: a preset with an unusual name' (-not $g.problems -and -not $g.notes -and $g.targets.windows.exportPreset -ceq 'Größe [1] & more') "$($g.problems) $($g.notes)"
		$g = Read-As $androidOnly (Get-Preset 0 'Android' 'Windows Desktop')
		Assert 'refused: the export preset of that name is for another platform' (($g.problems -join ' ') -match "preset 'Android'.*Windows Desktop") ($g.problems -join ' | ')
		$g = Read-As $windowsOnly.Replace('"dimension"', '"orientation": "portrait", "dimension"') ($windowsPreset + (Get-Preset 1 'Phone' 'Android'))
		Assert 'only noted: a key that does nothing, and a preset for a platform that is no target' (-not $g.problems -and ($g.notes -join ' ') -match "'orientation'.*project\.godot" -and ($g.notes -join ' ') -match "'Phone'.*android") ($g.notes -join ' | ')
		$g = Read-As $windowsOnly
		Assert 'only noted: a target without its export preset' (-not $g.problems -and ($g.notes -join ' ') -match "no export preset 'Windows'") ($g.notes -join ' | ')
		$g = Read-As '' $androidPreset 'none' $flat
		Assert 'no profile, one platform in the presets: inferred, and said so' ($g.source -eq 'inferred' -and $g.primary -eq 'android' -and $g.dimension -eq '2d' -and -not $g.problems -and (Format-GameProfile $g) -match 'Android.*2D') ($g | ConvertTo-Json -Depth 5)
		$g = Read-As '' ($windowsPreset + (Get-Preset 1 'Android' 'Android'))
		Assert 'no profile, two platforms: not guessed' ($g.source -eq 'none' -and -not $g.primary -and @($g.targets.Keys) -join ',' -eq 'windows,android' -and ($g.notes -join ' ') -match 'which one comes first') ($g | ConvertTo-Json -Depth 5)
		$g = Read-As ''
		Assert 'no profile and no presets: not guessed' ($g.source -eq 'none' -and -not $g.primary -and ($g.notes -join ' ') -match 'adopt\.ps1') ($g | ConvertTo-Json -Depth 5)
		$g = Read-As '' $windowsPreset 'inherited' "[gd_scene format=3]`n`n[node name=`"Main`" instance=ExtResource(`"1`")]`n`n[node name=`"Hud`" type=`"Control`" parent=`".`"]`n"
		Assert 'a main scene that inherits from another one doesn''t say whether it is 2D or 3D, and neither does what is below it' ($g.dimension -eq '') $g.dimension
		$store = Get-Preset 0 'Play Store' 'Android'
		foreach ($case in @(($store + (Get-Preset 1 'Android' 'Android')), 'Android'), @(($store.Replace('runnable=true', 'runnable=false') + (Get-Preset 1 'Debug' 'Android')), 'Debug'), @(($store.Replace('runnable=true', 'runnable=false') + (Get-Preset 1 'Other' 'Android').Replace('runnable=true', 'runnable=false')), 'Play Store')) {
			$g = Read-As '' $case[0]; Assert "several presets for one platform, without a profile: '$($case[1])'" ($g.targets.android.exportPreset -eq $case[1]) $g.targets.android.exportPreset
		}
		foreach ($case in @(@('windows'), '3d'), @(@('android'), '2d'), @(@('android', 'windows'), '2d')) {
			$g = Read-As (New-GameProfileText $case[0][0] $case[0] $case[1])
			Assert "what is written for $($case[0] -join ' and ') $($case[1]) is read back the same" (-not $g.problems -and $g.primary -eq $case[0][0] -and (@($g.targets.Keys) -join ',') -eq ($case[0] -join ',') -and $g.dimension -eq $case[1]) ($g | ConvertTo-Json -Depth 5)
		}
	}

	if (Test-Group 'guards') {
		$pc = New-Folder 'Only PC' @{ 'project.godot' = $project; 'main.tscn' = $solid; '.gamekit.json' = $windowsOnly; 'export_presets.cfg' = $windowsPreset + (Get-Preset 1 'Android' 'Android' 'package/unique_name="com.godotkit.small"') }
		$phone = New-Folder 'Only phone' @{ 'project.godot' = $project; 'main.tscn' = $flat; '.gamekit.json' = $androidOnly; 'export_presets.cfg' = $androidPreset }
		$mixed = New-Folder 'Both' @{ 'project.godot' = $project; 'main.tscn' = $flat; '.gamekit.json' = $both; 'export_presets.cfg' = $windowsPreset }
		$old = New-Folder 'Old game' @{ 'project.godot' = $project; 'main.tscn' = $flat; 'export_presets.cfg' = $windowsPreset }
		$torn = New-Folder 'Torn' @{ 'project.godot' = $project; 'main.tscn' = $flat; '.gamekit.json' = '{ "schemaVersion": 1'; 'export_presets.cfg' = $androidPreset }
		foreach ($one in @('android-test', @('-Steps', 'export')), @('perf-phone', @('-Serial', 'emulator-5554', '-Scenario', 'x')), @('android-doctor', @())) {
			$code = Invoke-Kit $one[0] (@('-Project', $pc) + $one[1])
			Assert "$($one[0]) on a Windows-only game: refused with 2, even with an Android preset there" ($code -eq 2 -and $out -match 'android' -and $out -match 'targets' -and $out -notmatch 'SDK' -and -not (Test-Path "$pc\builds")) "$code $out"
			$code = Invoke-Kit $one[0] (@('-Project', $torn) + $one[1])
			Assert "  and on a profile that can't be read" ($code -eq 2 -and $out -match "isn't valid JSON") "$code $out"
		}
		$code = Invoke-Kit 'windows-test' @('-Project', $phone, '-Steps', 'export')
		Assert 'windows-test on an Android-only game: refused with 2' ($code -eq 2 -and $out -match 'windows.*targets' -and -not (Test-Path "$phone\builds")) "$code $out"
		# Past the check of the platform it stops at the preset or the SDK, which shows that it wasn't refused
		$code = Invoke-Kit 'android-test' @('-Project', $mixed, '-Steps', 'export')
		Assert 'android-test on a game with Android as second target: goes on, and says which target' ($code -eq 2 -and $out -match 'Android, a second target.*Windows comes first' -and $out -match "no Android preset called 'Android'|no Android SDK") "$code $out"
		$code = Invoke-Kit 'android-test' @('-Project', $old, '-Steps', 'export')
		Assert 'a game without a profile: as before' ($code -eq 2 -and $out -match "no Android preset called 'Android'|no Android SDK" -and $out -notmatch 'gamekit') "$code $out"
		$code = Invoke-Kit 'verify' @('-Project', $phone)
		Assert 'an Android game is still verified on this PC' ($code -eq 0 -and $out -match 'PASS profile: Android, 2D') "$code $out"
		$code = Invoke-Kit 'verify' @('-Project', $torn, '-Json')
		$answer = $out | ConvertFrom-Json
		Assert 'verify fails on a broken profile, and still does the rest' ($code -eq 1 -and ($answer.stages | Where-Object name -eq 'profile').status -eq 'FAIL' -and ($answer.stages | Where-Object name -like 'run*').status -eq 'PASS') "$code $out"
		$code = Invoke-Kit 'verify' @('-Project', $old)
		Assert '  and says nothing about one that isn''t there' ($code -eq 0 -and $out -notmatch 'profile') "$code $out"
	}

	if (Test-Group 'doctor') {
		$pc = New-Folder 'Doctor PC' @{ 'project.godot' = $project; 'main.tscn' = $solid; '.gamekit.json' = $windowsOnly; 'export_presets.cfg' = $windowsPreset }
		$code = Invoke-Kit 'doctor' @('-Project', $pc, '-Json') ($bare + @{ GODOT = $godot })
		$answer = $out | ConvertFrom-Json
		Assert 'a Windows game, with no Android tools on the PC: fine, and Android isn''t mentioned' ($code -eq 0 -and $answer.profile.primary -eq 'windows' -and $answer.engine.version -match '^4\.8' -and $out -notmatch 'ANDROID_HOME|JDK|adb') "$code $out"
		Assert '  kit, version, workflow and what is optional are in it' ($answer.kit.path -eq $kit -and $answer.kit.version -match '^\d+\.\d+\.\d+$' -and ($answer.workflow -join ' ') -match 'windows-test' -and ($answer.workflow -join ' ') -notmatch 'android' -and @($answer.checks | Where-Object group -eq 'optional').Count -ge 4) $out
		$code = Invoke-Kit 'doctor' @('-Project', $pc) ($bare + @{ GODOT = $godot })
		Assert '  the same to read' ($code -eq 0 -and $out -match 'Windows, 3D' -and $out -match 'Godot' -and $out -cnotmatch 'MISSING') "$code $out"
		$phone = New-Folder 'Doctor phone' @{ 'project.godot' = $project; 'main.tscn' = $flat; '.gamekit.json' = $androidOnly; 'export_presets.cfg' = $androidPreset }
		$code = Invoke-Kit 'doctor' @('-Project', $phone) ($bare + @{ GODOT = $godot })
		Assert 'an Android game on such a PC: 1, and what is missing' ($code -eq 1 -and $out -match 'MISSING.*Android' -and $out -match 'ETC2') "$code $out"
		$torn = New-Folder 'Doctor torn' @{ 'project.godot' = $project; 'main.tscn' = $flat; '.gamekit.json' = $windowsOnly.Replace('"primaryPlatform": "windows"', '"primaryPlatform": "android"') }
		$code = Invoke-Kit 'doctor' @('-Project', $torn) ($bare + @{ GODOT = $godot })
		Assert 'a contradiction in the profile: 1, and what to do' ($code -eq 1 -and $out -match "primaryPlatform is 'android'") "$code $out"
		$old = New-Folder 'Doctor old' @{ 'project.godot' = $project; 'main.tscn' = $flat; 'export_presets.cfg' = $androidPreset }
		$code = Invoke-Kit 'doctor' @('-Project', $old, '-Json') ($bare + @{ GODOT = $godot })
		$answer = $out | ConvertFrom-Json
		Assert 'an old game: its platform is inferred, and adopt.ps1 is named' ($answer.profile.source -eq 'inferred' -and $answer.profile.primary -eq 'android' -and $out -match 'adopt\.ps1') "$code $out"
		$code = Invoke-Kit 'doctor' @('-Project', $pc) ($bare + @{ GODOT = "$root\no such godot.exe" })
		Assert 'no Godot: 1, and where it was looked for' ($code -eq 1 -and $out -match 'MISSING.*Godot.*GODOT') "$code $out"
		[IO.File]::WriteAllText("$root\silent.cmd", "@exit /b 0`r`n"); $code = Invoke-Kit 'doctor' @('-Project', $pc) ($bare + @{ GODOT = "$root\silent.cmd" })
		Assert 'a Godot that gives no version: said, and not that the game is from another one' ($out -match 'gave no version' -and $out -notmatch 'last saved by' -and $code -eq 1 -and $out -notmatch '(?m)^READY') "$code $out"
		# Java's release file is held open, so that android-doctor.ps1 breaks off in the middle
		[void](New-Item -ItemType Directory "$root\jdk\bin"); [IO.File]::WriteAllText("$root\jdk\bin\java.exe", ''); $held = [IO.File]::Open("$root\jdk\release", 'Create', 'ReadWrite', 'None')
		try { $with = $bare + @{ GODOT = $godot; APPDATA = "$root\nobody" }; $with.JAVA_HOME = "$root\jdk"; $code = Invoke-Kit 'doctor' @('-Project', $phone) $with } finally { $held.Dispose() }
		Assert 'the Android check breaks off: that is something missing, and not READY' ($code -eq 1 -and $out -match 'MISSING\s+Android check: it broke off.*release') "$code $out"
		# An adb like the real one: when no server runs, a command starts it, with the output of that command, and it stays
		$bin = "$root\sdk\platform-tools"; [void](New-Item -ItemType Directory $bin)
		[IO.File]::WriteAllText("$root\adb.cs", 'using System; using System.Diagnostics; using System.IO; class Adb { static int Main(string[] a) { string on = AppDomain.CurrentDomain.BaseDirectory + "server"; if (a[0] == "start-server") File.WriteAllText(on, ""); else if (a[0] == "kill-server") File.Delete(on); else { if (File.Exists(on + ".broken")) { Console.Error.WriteLine("error: cannot connect to daemon"); return 1; } if (!File.Exists(on)) { ProcessStartInfo p = new ProcessStartInfo("ping.exe", "-n 60 127.0.0.1"); p.UseShellExecute = false; Process.Start(p); } Console.WriteLine("List of devices attached\nPHONE7 device model:x"); } return 0; } }')
		& "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo "/out:$bin\adb.exe" "$root\adb.cs" | Out-Null
		$with = $bare + @{ GODOT = $godot; APPDATA = "$root\nobody" }; $with.ANDROID_HOME = "$root\sdk"; $with.ANDROID_ADB_SERVER_PORT = '1'
		$watch = [Diagnostics.Stopwatch]::StartNew(); [void](Invoke-Kit 'doctor' @('-Project', $phone) $with)
		Assert 'no adb server runs, or it stopped a moment ago: the devices are listed, and doctor doesn''t wait for the new server' ($out -match 'PHONE7' -and $watch.Elapsed.TotalSeconds -lt 40) "$([int]$watch.Elapsed.TotalSeconds)s $out"
		[IO.File]::WriteAllText("$bin\server.broken", ''); [void](Invoke-Kit 'doctor' @('-Project', $phone) $with)
		Assert '  adb gives no list: its words, and not that none is connected' ($out -match 'Device.*cannot connect to daemon' -and $out -notmatch 'none connected') $out
		$code = Invoke-Kit 'doctor' @() ($bare + @{ GODOT = $godot })
		Assert 'without a game: kit and engine only' ($code -eq 0 -and $out -match 'GodotKit' -and $out -notmatch 'profile') "$code $out"
		Assert 'no game here: 2' ((Invoke-Kit 'doctor' @('-Project', "$root\nowhere")) -eq 2) $out
	}

	if (Test-Group 'device') {
		. "$kit\scripts\android-device.ps1"
		# Stands for adb: gives the answers in $Answers one after the other, then the last one again. Each is what it writes, its errors, its exit code.
		$fake = "$root\adb"; [void](New-Item -ItemType Directory $fake); $adb = "$fake\adb.cmd"
		[IO.File]::WriteAllText($adb, "@echo off`r`nsetlocal enabledelayedexpansion`r`nset n=0`r`nif exist `"%~dp0n`" set /p n=<`"%~dp0n`"`r`nset /a n+=1`r`n>`"%~dp0n`" echo !n!`r`n>>`"%~dp0asked`" echo %*`r`nset f=%~dp0!n!`r`nif not exist `"!f!.out`" set f=%~dp0last`r`nif exist `"!f!.hangs`" ping -n 6 127.0.0.1 >nul`r`ntype `"!f!.out`"`r`ntype `"!f!.err`" 1>&2`r`nset /p c=<`"!f!.code`"`r`nexit /b !c!`r`n")
		function Set-Answers([object[]]$Answers) {
			Get-ChildItem $fake -File | Where-Object Name -ne 'adb.cmd' | Remove-Item
			for ($i = 1; $i -le $Answers.Count; $i++) { foreach ($name in @("$i") + @(if ($i -eq $Answers.Count) { 'last' })) { $one = $Answers[$i - 1]; [IO.File]::WriteAllText("$fake\$name.out", $one[0]); [IO.File]::WriteAllText("$fake\$name.err", $one[1]); [IO.File]::WriteAllText("$fake\$name.code", "$($one[2])`r`n"); if ($one[0] -eq 'HANGS') { [IO.File]::WriteAllText("$fake\$name.hangs", '') } } }
		}
		function Get-Asked { return @(if (Test-Path "$fake\asked") { [IO.File]::ReadAllLines("$fake\asked") }) }
		# Something listens, so that no server is started, neither the stand-in's nor the real one
		$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $listener.Start()
		$portBefore = $env:ANDROID_ADB_SERVER_PORT; $env:ANDROID_ADB_SERVER_PORT = "$($listener.LocalEndpoint.Port)"
		$gone = @('', "adb.exe: device 'emulator-5584' not found", 1)
		$restart = @('', "* daemon not running; starting now at tcp:5037`n* daemon started successfully`nerror: closed", 1)
		$Serial = 'emulator-5584'
		try {
			Set-Answers @(, @("x86_64,arm64-v8a`r`n", '', 0)); $said = Get-DeviceAbis
			Assert 'a device''s processors are read' (-not $said.error -and ($said.abis -join ' ') -eq 'x86_64 arm64-v8a' -and (Get-Asked).Count -eq 1) ($said | ConvertTo-Json)
			Set-Answers @(, @('arm64-v8a,armeabi-v7a,armeabi', "* daemon not running; starting now at tcp:5037`n* daemon started successfully", 0)); $said = Get-DeviceAbis
			Assert '  also when adb adds a line about its server' (-not $said.error -and ($said.abis -join ' ') -eq 'arm64-v8a armeabi-v7a armeabi') ($said | ConvertTo-Json)
			Set-Answers @($restart, $gone, @('x86_64,arm64-v8a', '', 0)); $said = Get-DeviceAbis
			Assert 'the server is restarted meanwhile: asked again, and answered' (-not $said.error -and ($said.abis -join ' ') -eq 'x86_64 arm64-v8a' -and (Get-Asked).Count -eq 3) ($said | ConvertTo-Json)
			Assert '  always the same device' (-not (Get-Asked | Where-Object { $_ -notmatch '^"-s" "emulator-5584" ' })) ((Get-Asked) -join ' | ')
			Set-Answers @(, $gone); $said = Get-DeviceAbis
			Assert 'the device is gone: an error in adb''s words after some tries, and no processors' (-not $said.abis -and $said.error -match 'emulator-5584' -and $said.error -match 'not found' -and (Get-Asked).Count -in 2..6) ($said | ConvertTo-Json)
			foreach ($case in @('offline', 'adb.exe: device offline'), @('unauthorized', 'adb.exe: device unauthorized.')) { Set-Answers @(, @('', $case[1], 1)); $said = Get-DeviceAbis -Tries 2; Assert "  $($case[0])" (-not $said.abis -and $said.error -match $case[0]) ($said | ConvertTo-Json) }
			foreach ($text in 'error: closed', '* daemon started successfully', '', 'x86_64 arm64', "x86_64,arm64-v8a`nerror: closed") { Set-Answers @(, @($text, '', 0)); $said = Get-DeviceAbis -Tries 2; Assert "  '$($text -replace '\s+', ' ')' is no list of processors, whatever the exit code" (-not $said.abis -and $said.error -match 'emulator-5584') ($said | ConvertTo-Json) }
			Set-Answers @(, @('HANGS', '', 0)); $watch = [Diagnostics.Stopwatch]::StartNew(); $said = Get-DeviceAbis -Tries 2 -Seconds 1
			Assert 'a device that doesn''t answer: said so, and it ends in time' (-not $said.abis -and $said.error -match "doesn't answer.*timed out after 1s" -and $watch.Elapsed.TotalSeconds -lt 6) "$($said | ConvertTo-Json) $($watch.Elapsed.TotalSeconds)"
			[IO.File]::WriteAllText("$root\holds.cmd", "@start /b ping -n 25 127.0.0.1`r`n@echo hello`r`n"); $watch = [Diagnostics.Stopwatch]::StartNew(); $said = Invoke-Tool "$root\holds.cmd" @('x') 20
			Assert '  nor for a server that adb started and that keeps its output: the answer that came before counts' ($watch.Elapsed.TotalSeconds -lt 12 -and $lastTool.code -eq 0 -and $said -match 'hello') "$said $($watch.Elapsed.TotalSeconds)"
			# What the APK has against what the device takes
			Assert 'an APK that fits' (-not (Get-AbiMismatch @('arm64-v8a', 'x86_64') @('x86_64', 'arm64-v8a')) -and -not (Get-AbiMismatch @('arm64-v8a') @('x86_64', 'arm64-v8a')) -and -not (Get-AbiMismatch @() @('x86_64')))
			$said = Get-AbiMismatch @('arm64-v8a') @('x86_64', 'x86'); Assert '  one that doesn''t: both are named, and what to turn on' ($said -match 'APK has arm64-v8a' -and $said -match 'x86_64 or x86' -and $said -match 'architectures/x86_64') $said
			$said = Get-AbiMismatch @('x86_64') @('arm64-v8a'); Assert '  on a phone it is the phone''s' ($said -match 'architectures/arm64-v8a' -and $said -notmatch 'emulator') $said
			# Choosing a device. A phone is never taken by itself, whatever is missing
			$listed = { param([string[]]$Lines) , @("List of devices attached`r`n$($Lines -join "`r`n")`r`n", '', 0) }
			$Serial = 'PHONE1'; Set-Answers @(, (& $listed "PHONE2`tdevice", "emulator-5554`tdevice")); $said = Select-AndroidDevice
			Assert 'the device that was named isn''t there: an error, and no other one instead' ($said.error -match 'PHONE1 is not connected' -and $said.serial -ne 'PHONE2' -and $said.serial -ne 'emulator-5554') ($said | ConvertTo-Json)
			foreach ($case in @('offline', 'offline'), @('unauthorized', 'allow')) { Set-Answers @(, (& $listed "PHONE1`t$($case[0])")); $said = Select-AndroidDevice; Assert "  it is $($case[0]): said so" ($said.error -match 'PHONE1' -and $said.error -match $case[1]) ($said | ConvertTo-Json) }
			Set-Answers @((& $listed "PHONE1`toffline"), (& $listed "PHONE1`tdevice")); $said = Select-AndroidDevice; Assert '  and it is waited for' ($said.serial -eq 'PHONE1' -and -not $said.error) ($said | ConvertTo-Json)
			$Serial = ''; Set-Answers @(, (& $listed "PHONE2`tdevice")); $said = Select-AndroidDevice
			Assert 'none named and only a phone there: it isn''t taken' ($said.error -match 'choose a device.*PHONE2' -and -not $said.serial) ($said | ConvertTo-Json)
			Set-Answers @(, (& $listed "PHONE2`tdevice", "emulator-5554`tdevice")); $said = Select-AndroidDevice; Assert '  the only emulator is' ($said.serial -eq 'emulator-5554' -and -not $said.error) ($said | ConvertTo-Json)
			Set-Answers @(, @('', "error: cannot connect to daemon at tcp:5037", 1)); $said = Select-AndroidDevice; Assert '  adb itself fails: its words, not "none connected"' ($said.error -match 'cannot connect to daemon' -and -not $said.serial) ($said | ConvertTo-Json)
			# Installing. The device's own reasons begin with 'Failure'
			$Serial = 'emulator-5584'; $cut = @('', "Performing Streamed Install`nadb.exe: failed to install a.apk: ", 1); $here = @('godotkit', '', 0); $up = @("package:/system/framework/framework-res.apk`r`nService mount: found`r`n1`r`n", '', 0)
			Set-Answers @(, @("Performing Streamed Install`r`nSuccess`r`n", '', 0)); $said = Install-Apk 'a.apk'; Assert 'installed' ($said.ok -and -not $said.again -and @(Get-Asked)[0] -match '"install" "-r" "a\.apk"') ($said | ConvertTo-Json)
			Set-Answers @($cut, $here, $up, @('Success', '', 0)); $said = Install-Apk 'a.apk'; Assert '  the connection is cut meanwhile: once more, and that is said' ($said.ok -and $said.again) ($said | ConvertTo-Json)
			Set-Answers @($cut, $here, $up, $cut, $here); $said = Install-Apk 'a.apk'; Assert '  cut again: an error of the connection, not of the APK' (-not $said.ok -and $said.lost -and $said.error -match 'emulator-5584.*failed to install' -and (Get-Asked).Count -eq 4) "$($said | ConvertTo-Json) $((Get-Asked).Count)"
			Set-Answers @(, @('', 'adb.exe: failed to install a.apk: Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: signatures do not match]', 1)); $said = Install-Apk 'a.apk'; Assert '  refused by the device: its reason, and not tried again' (-not $said.ok -and -not $said.lost -and $said.error -match 'UPDATE_INCOMPATIBLE' -and (Get-Asked).Count -eq 1) ($said | ConvertTo-Json)
			# As Android prints it: an empty line first, then the exception, then where it happened
			$thrown = { param($What) @('Performing Streamed Install', "adb.exe: failed to install a.apk: `r`nException occurred while executing 'install':`r`n$What`r`n`tat com.android.server.pm.Some.where(Some.java:100)`r`n`tat android.os.Binder.execTransact(Binder.java:1)`r`n", 1) }
			foreach ($heading in "executing 'install':", 'executing:', 'dumping:') {
				$words = @(& $thrown 'java.io.IOException: Requested internal only, but not enough space'); $words[1] = $words[1].Replace("executing 'install':", $heading)
				Set-Answers @($words, $here, $up, $words, $here); $said = Install-Apk 'a.apk'
				Assert "  refused with an exception, 'while $heading' it: once more, and then the exception is the reason" (-not $said.ok -and -not $said.lost -and $said.error -match 'failed to install a\.apk: java\.io\.IOException: Requested internal only, but not enough space$' -and @(Get-Asked).Count -eq 4) ($said | ConvertTo-Json)
			}
			foreach ($what in "java.lang.NullPointerException: Attempt to invoke virtual method 'void a.b.c()' on a null object reference", 'java.lang.SecurityException: com.studio.pipedream may not', 'android.os.ServiceManager$ServiceNotFoundException: No service published for: storage') {
				Set-Answers @((& $thrown $what), $here, $up, @('Success', '', 0)); $said = Install-Apk 'a.apk'; $once = $said.ok -and $said.again
				Set-Answers @((& $thrown $what), $here, $up, (& $thrown $what), $here); $said = Install-Apk 'a.apk'; Assert "  '$($what.Substring(0, 36))...': the same, and no lost connection" ($once -and -not $said.ok -and -not $said.lost -and $said.error.EndsWith($what)) ($said | ConvertTo-Json)
			}
			foreach ($dead in 'android.os.DeadSystemException', 'android.os.DeadSystemRuntimeException') {
				$words = & $thrown $dead; Set-Answers @($words, $here, $up, $words, $here); $said = Install-Apk 'a.apk'; Assert '  Android itself went away, twice: not the APK''s fault' (-not $said.ok -and $said.lost -and $said.error.Contains($dead)) ($said | ConvertTo-Json)
			}
			# Its shell answers before Android is up, so the second try waits for the service that installs
			$not = @('', "cmd: Can't find service: package", 20); $words = & $thrown 'android.os.ServiceManager$ServiceNotFoundException: No service published for: storage'
			$half = @("package:/system/framework/framework-res.apk`r`nService mount: not found`r`n1`r`n", '', 0)
			Set-Answers @($words, $here, $not, $half, $up, @('Success', '', 0)); $said = Install-Apk 'a.apk'; Assert '  Android isn''t up yet: waited for, and then it works' ($said.ok -and $said.again -and @(Get-Asked).Count -eq 6) ($said | ConvertTo-Json)
			Set-Answers (@($words, $here) + @(1..40 | ForEach-Object { , $not })); $said = Install-Apk 'a.apk'; Assert '  and never is: not the APK''s fault, and said' (-not $said.ok -and $said.lost -and $said.error -match "isn't up.*Can't find service") ($said | ConvertTo-Json)
			foreach ($why in "cmd: Can't find service: package", 'cmd: Failure calling service package: Broken pipe (32)', 'device still authorizing', "`n* daemon not running; starting now at tcp:5037") {
				$words = @('', "adb.exe: failed to install a.apk: $why", 1)
				Set-Answers @($words, $here, $up, @('Success', '', 0)); $said = Install-Apk 'a.apk'; $once = $said.ok -and $said.again
				Set-Answers @($words, $here, $up, $words, $here); $said = Install-Apk 'a.apk'; Assert "  '$($why.Trim())': once more, and then not the APK's fault" ($once -and -not $said.ok -and $said.lost) ($said | ConvertTo-Json)
			}
			$words = @('', 'adb.exe: failed to install a.apk: something new', 1)
			Set-Answers @($words, $here, $up, $words, $here); $said = Install-Apk 'a.apk'; Assert '  words that nobody knows, twice, from a device that answers: a refusal, in those words' (-not $said.ok -and -not $said.lost -and $said.error -match 'something new$') ($said | ConvertTo-Json)
			Set-Answers @(@('', "adb.exe: failed to install a.apk: device 'emulator-5584' not found", 1), $here, $up, @('Success', '', 0)); $said = Install-Apk 'a.apk'; Assert '  but adb''s own words about the connection are not' ($said.ok -and $said.again) ($said | ConvertTo-Json)
			# The app's log. One that can't be read must not look like one without errors
			$Serial = 'emulator-5584'
			Set-Answers @(@("package:com.a.b uid:10200`r`n", '', 0), @('fine', '', 0), @('--------- beginning of crash', '', 0)); $said = Read-AppLog 'com.a.b' '01-01 00:00:00.000' '77'
			Assert 'an app''s log is read' (-not $said.error -and $said.text -eq 'fine' -and $said.crash -match 'beginning') ($said | ConvertTo-Json)
			Set-Answers @(@("package:com.a.b uid:10200`r`n", '', 0), $restart); $said = Read-AppLog 'com.a.b' '01-01 00:00:00.000' '77'
			Assert '  the connection is lost: an error, not an empty log' ($said.error -match 'closed') ($said | ConvertTo-Json)
			Set-Answers @(, $gone); $said = Read-AppLog 'com.a.b' '01-01 00:00:00.000' '77'; Assert '  also before the app''s number is known' ($said.error -match 'not found') ($said | ConvertTo-Json)
			Set-Answers @(@("package:com.a.b uid:10200`r`n", '', 0), @('', 'logcat: unrecognized option: --uid', 1), @('by pid', '', 0), @('', '', 0)); $said = Read-AppLog 'com.a.b' '01-01 00:00:00.000' '77'
			Assert '  an older Android without --uid: by process' (-not $said.error -and $said.text -eq 'by pid' -and (Get-Asked)[2] -match '"--pid" "77"') ($said | ConvertTo-Json)
			Set-Answers @(, @("4711`r`ngodotkit`r`n", '', 0)); Assert 'the process of an app' ((Get-DevicePid 'com.a.b') -ceq '4711')
			Set-Answers @(, @("godotkit`r`n", '', 0)); Assert '  it surely isn''t running: empty' ('' -ceq (Get-DevicePid 'com.a.b'))
			Set-Answers @($restart, @("4711 4712`ngodotkit", '', 0)); Assert '  no answer at first: asked again, and not taken for an app that ended' ((Get-DevicePid 'com.a.b') -ceq '4711')
			Set-Answers @(, $gone); Assert '  no answer at all: nothing, which isn''t the same as empty' ($null -eq (Get-DevicePid 'com.a.b' 2))
			Set-Answers @($gone, @("12-29 21:39:05.000`r`n", '', 0)); Assert 'the device''s clock, asked again when the first answer is an error' ((Get-DeviceTime) -ceq '12-29 21:39:05.000')
			Set-Answers @(, $gone); Assert '  an error is never taken for a time' ('' -ceq (Get-DeviceTime 2))
			Set-Answers @(@('', 'error: closed', 1), @('godotkit', '', 0)); Assert 'the device answers again: no trouble' (-not (Get-DeviceTrouble)) (Get-DeviceTrouble)
			Set-Answers @(, $gone); $said = Get-DeviceTrouble 2; Assert '  it doesn''t: what adb says' ($said -match 'emulator-5584' -and $said -match 'not found') $said
		} finally { $env:ANDROID_ADB_SERVER_PORT = $portBefore; $listener.Stop() }
		# The emulator's graphics
		$gpuBefore = $env:GODOTKIT_EMULATOR_GPU
		try {
			foreach ($case in @('', 'host'), @('swiftshader', 'swiftshader'), @(' Host ', 'host'), @('auto', 'auto')) { $env:GODOTKIT_EMULATOR_GPU = $case[0]; $mode, $wrong = Get-EmulatorGpu; Assert "GODOTKIT_EMULATOR_GPU '$($case[0])': $($case[1])" ($mode -ceq $case[1] -and -not $wrong) "$mode $wrong" }
			$env:GODOTKIT_EMULATOR_GPU = 'fast -wipe-data'; $mode, $wrong = Get-EmulatorGpu
			Assert '  anything else is refused, with what there is' ($wrong -match "'fast -wipe-data'" -and $wrong -match 'host, auto' -and -not $mode) "$mode $wrong"
			$phone = New-Folder 'Graphics' @{ 'project.godot' = $project; 'main.tscn' = $flat; '.gamekit.json' = $androidOnly; 'export_presets.cfg' = $androidPreset }
			$code = Invoke-Kit 'android-test' @('-Project', $phone, '-Avd', 'none')
			$own = "$phone\mine.apk"; [IO.File]::WriteAllText($own, 'mine'); $env:GODOTKIT_EMULATOR_GPU = ''
			$refused = (Invoke-Kit 'android-test' @('-Project', $phone, '-Apk', $own, '-Steps', 'export,install')) -eq 2 -and $out -match 'write over it'
			Assert 'an APK of one''s own is never exported over' ($refused -and [IO.File]::ReadAllText($own) -eq 'mine') $out
			$env:GODOTKIT_EMULATOR_GPU = 'fast -wipe-data'; $code = Invoke-Kit 'android-test' @('-Project', $phone, '-Avd', 'none')
			Assert '  and android-test stops before it exports' ($code -eq 2 -and $out -match "GODOTKIT_EMULATOR_GPU is 'fast -wipe-data'" -and -not (Test-Path "$phone\builds")) "$code $out"
		} finally { $env:GODOTKIT_EMULATOR_GPU = $gpuBefore }
	}

	if (Test-Group 'adopt') {
		$rules = "# My game`n`nMy own rules.`n"
		$old = New-Folder 'Adopted game' @{ 'project.godot' = $project; 'main.tscn' = $flat; 'export_presets.cfg' = $androidPreset; 'CLAUDE.md' = $rules; 'save.gd' = "extends Node`n" }
		$print = { (Get-ChildItem $old -Recurse -File -Force | Where-Object FullName -NotLike '*\.godot\*' | Sort-Object FullName | ForEach-Object { "$($_.FullName) $((Get-FileHash $_.FullName).Hash)" }) -join "`n" }
		$before = & $print
		$code = Invoke-Kit 'adopt' @('-Project', $old)
		Assert 'shows what it would add, and changes nothing' ($code -eq 0 -and $out -match 'WOULD ADD.*\.gamekit\.json' -and $out -match 'WOULD ADD.*AGENTS\.md' -and $out -match '-Apply' -and (& $print) -ceq $before) "$code $out"
		$code = Invoke-Kit 'adopt' @('-Project', $old, '-Apply')
		$g = $null; . "$kit\scripts\profile.ps1"; $g = Get-GameProfile $old
		Assert '-Apply adds them; every file of the game is as it was' ($code -eq 0 -and $g.source -eq 'file' -and $g.primary -eq 'android' -and -not $g.problems -and ((& $print) -split "`n" | Where-Object { $_ -in ($before -split "`n") }).Count -eq ($before -split "`n").Count) "$code $out"
		Assert '  AGENTS.md sends the reader to the game''s own rules, which win' ((Get-Content "$old\AGENTS.md" -Raw) -match 'CLAUDE\.md' -and (Get-Content "$old\CLAUDE.md" -Raw) -ceq $rules)
		$after = & $print
		Assert '  and a second time adds nothing' ((Invoke-Kit 'adopt' @('-Project', $old, '-Apply')) -eq 0 -and $out -match 'Nothing to add' -and (& $print) -ceq $after) $out
		$unclear = New-Folder 'Unclear game' @{ 'project.godot' = $project; 'main.tscn' = $flat }
		$code = Invoke-Kit 'adopt' @('-Project', $unclear, '-Apply')
		Assert 'an unclear platform: 2, nothing written, and what to pass' ($code -eq 2 -and $out -match '-Platform' -and -not (Test-Path "$unclear\.gamekit.json") -and -not (Test-Path "$unclear\AGENTS.md")) "$code $out"
		$code = Invoke-Kit 'adopt' @('-Project', $unclear, '-Platform', 'Windows', '-Apply')
		$g = Get-GameProfile $unclear
		Assert '  with -Platform it goes on, and names the preset that is missing' ($code -eq 0 -and $g.primary -eq 'windows' -and $g.dimension -eq '2d' -and $out -match "no export preset 'Windows'") "$code $out"
		# A profile that is there already decides what the instructions say, and so do its inputs
		$pad = $windowsOnly.Replace('["keyboard-mouse", "gamepad"]', '["gamepad"]').Replace('"3d"', '"2d"')
		$own = New-Folder 'Pad game' @{ 'project.godot' = $project; 'main.tscn' = $flat; 'export_presets.cfg' = $windowsPreset; '.gamekit.json' = $pad }
		$code = Invoke-Kit 'adopt' @('-Project', $own, '-Apply'); $rules = Get-Content "$own\AGENTS.md" -Raw
		Assert 'a game for the controller only: no word of mouse or keyboard in its instructions, which send the reader to the profile' ($code -eq 0 -and $rules -match 'Made for \*\*Windows\*\*, 2D' -and $rules -notmatch '(?i)mouse|keyboard|hover|shortcut|touch' -and $rules -match '`input` of that platform in `\.gamekit\.json`' -and (Get-Content "$own\.gamekit.json" -Raw) -ceq $pad) "$code $out $rules"
		$mix = '{ "schemaVersion": 1, "engine": "godot", "dimension": "2d", "primaryPlatform": "android", "targets": { "android": { "input": ["touch", "gamepad"] }, "windows": { "input": ["keyboard-mouse"] } } }'
		$two = New-Folder 'Mixed game' @{ 'project.godot' = $project; 'main.tscn' = $flat; 'export_presets.cfg' = $windowsPreset + $androidPreset.Replace('preset.0', 'preset.1'); '.gamekit.json' = $mix }
		$code = Invoke-Kit 'adopt' @('-Project', $two, '-Apply'); $rules = Get-Content "$two\AGENTS.md" -Raw
		Assert 'two targets with inputs of their own: both platforms, the first one first, and no input that could be wrong' ($code -eq 0 -and $rules -match 'Made for \*\*Android\*\*, also for Windows, 2D' -and $rules -match 'windows-test' -and $rules -match 'android-test' -and $rules -match 'can be for another target than the first' -and $rules -notmatch '(?i)mouse|keyboard|hover|gamepad') "$code $out $rules"
		$code = Invoke-Kit 'doctor' @('-Project', $two); Assert '  the doctor shows the inputs of each' ($out -match 'Android: first, touch and gamepad' -and $out -match 'Windows: keyboard-mouse,' -and $out -notmatch 'NOTE\s+Instructions') $out

		# After a change of the profile
		$file = "$own\AGENTS.md"; $rules = [IO.File]::ReadAllText($file).Replace('<One-sentence pitch.>', 'A game about ä goose.') + "`n## Mine`nNever touch the goose.`n"; [IO.File]::WriteAllText($file, $rules)
		Assert 'in line, also with words of the user around: nothing to do' ((Invoke-Kit 'adopt' @('-Project', $own, '-Sync', '-Apply')) -eq 0 -and $out -match 'In line' -and [IO.File]::ReadAllText($file) -ceq $rules) $out
		[IO.File]::WriteAllText("$own\.gamekit.json", $pad.Replace('["gamepad"]', '["keyboard-mouse"]').Replace('60', '30')); $code = Invoke-Kit 'adopt' @('-Project', $own, '-Sync')
		Assert '  other inputs and another frame rate change nothing there, since they are only in the profile' ($code -eq 0 -and $out -match 'In line') $out
		[IO.File]::WriteAllText("$own\.gamekit.json", $pad.Replace('"targets": {', '"targets": { "android": {},')); [void](Invoke-Kit 'doctor' @('-Project', $own))
		Assert '  a new target: the doctor says that they differ, which one counts, and what to run' ($out -match 'NOTE\s+Instructions: AGENTS\.md no longer says.*\.gamekit\.json counts.*adopt\.ps1 -Sync') $out
		$code = Invoke-Kit 'adopt' @('-Project', $own, '-Sync')
		Assert '  -Sync shows what would change' ($code -eq 0 -and $out -match 'WOULD CHANGE' -and $out -match 'also for Android' -and [IO.File]::ReadAllText($file) -ceq $rules) $out
		$code = Invoke-Kit 'adopt' @('-Project', $own, '-Sync', '-Apply'); $new = [IO.File]::ReadAllText($file); $mark = '(?s)<!-- godotkit:platform.*?/godotkit:platform -->'
		Assert '  -Sync -Apply changes those lines, and not one character around them' ($code -eq 0 -and $new -match 'Made for \*\*Windows\*\*, also for Android, 2D' -and $new -match 'android-test' -and ($new -replace $mark) -ceq ($rules -replace $mark) -and -not (Get-ChildItem $own -Force -Filter '*.part*')) "$out $new"
		[void](Invoke-Kit 'doctor' @('-Project', $own)); Assert '  then the doctor is content' ($out -notmatch 'NOTE\s+Instructions') $out
		$crlf = "`u{FEFF}" + $rules.Replace("`n", "`r`n"); [IO.File]::WriteAllText($file, $crlf); $code = Invoke-Kit 'adopt' @('-Project', $own, '-Sync', '-Apply'); $new = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($file))
		Assert '  in a file with Windows line endings and a byte order mark as well' ($code -eq 0 -and $new[0] -eq [char]0xFEFF -and $new -notmatch '(?<!\r)\n' -and $new -match 'also for Android' -and ($new -replace $mark) -ceq ($crlf -replace $mark)) $out
		$mine = $rules.Replace('- Bring in nothing for other platforms unless I ask.', '- Mac comes later.'); [IO.File]::WriteAllText($file, $mine); $code = Invoke-Kit 'adopt' @('-Project', $own, '-Sync', '-Apply')
		Assert '  lines that the user changed: 1, left alone, and the new ones shown' ($code -eq 1 -and $out -match 'changed by hand' -and $out -match 'also for Android' -and [IO.File]::ReadAllText($file) -ceq $mine) $out
		[IO.File]::WriteAllText($file, "# Goose`nMade for **Android**, 2D.`n"); $code = Invoke-Kit 'adopt' @('-Project', $own, '-Sync', '-Apply')
		Assert '  a file without those lines is the user''s: 1, left alone' ($code -eq 1 -and $out -match 'it is yours' -and [IO.File]::ReadAllText($file) -ceq "# Goose`nMade for **Android**, 2D.`n") $out
		[void](Invoke-Kit 'doctor' @('-Project', $own)); Assert '  where the doctor still sees another platform named' ($out -match 'AGENTS\.md says that the game is made for Android.*\.gamekit\.json counts') $out
		Assert '  -Sync without a profile, or with other wishes: 2' ((Invoke-Kit 'adopt' @('-Project', (New-Folder 'No profile' @{ 'project.godot' = $project }), '-Sync')) -eq 2 -and (Invoke-Kit 'adopt' @('-Project', $own, '-Sync', '-Platform', 'Windows')) -eq 2) $out
		$code = Invoke-Kit 'adopt' @('-Project', $unclear, '-Platform', 'Android', '-Apply')
		Assert 'another platform than the profile''s: refused, never rewritten' ($code -eq 2 -and (Get-GameProfile $unclear).primary -eq 'windows' -and $out -match '\.gamekit\.json') "$code $out"
	}

	if (Test-Group 'sandbox') {
		# Where Godot would make its folder there is a file, so it can't be written, for whatever user this runs as
		[IO.File]::WriteAllText("$(New-Folder 'sealed' @{ 'x' = '' })\Godot", ''); $sealed = @{ APPDATA = "$root\sealed" }
		$small = @{ 'project.godot' = $project; 'main.tscn' = "[gd_scene load_steps=2 format=3]`n`n[ext_resource type=`"Script`" path=`"res://main.gd`" id=`"1`"]`n`n[node name=`"Main`" type=`"Node2D`"]`nscript = ExtResource(`"1`")`n"; '.gamekit.json' = $windowsOnly; 'export_presets.cfg' = $windowsPreset }
		$say = { param($Name, $Line) New-Folder $Name ($small + @{ 'main.gd' = "extends Node2D`nfunc _ready() -> void:`n`t$Line`n" }) }
		$certificates = & $say 'certificates' 'printerr("ERROR: Failed to read the root certificate store.\n   at: get_system_ca_certificates (platform/windows/os_windows.cpp:2647)")'
		$code = Invoke-Kit 'verify' @('-Project', $certificates, '-Mode', 'Quick') $sealed
		Assert 'Windows'' certificates can''t be read in a sandbox: not an error of the game' ($code -eq 0 -and (Test-Path "$certificates\.godot\godotkit\appdata")) "$code $out"
		$code = Invoke-Kit 'verify' @('-Project', $certificates, '-Mode', 'Quick')
		Assert '  outside of one it is an error, as before' ($code -eq 1 -and $out -match 'root certificate store') "$code $out"
		$code = Invoke-Kit 'verify' @('-Project', (& $say 'broken' 'push_error("broken on purpose")'), '-Mode', 'Quick') $sealed
		Assert '  any other error counts in a sandbox too' ($code -eq 1 -and $out -match 'broken on purpose') "$code $out"
		$code = Invoke-Kit 'windows-test' @('-Project', $certificates, '-Steps', 'export') $sealed
		Assert 'an export there: 2, and to run it outside' ($code -eq 2 -and $out -match 'outside the sandbox') "$code $out"
	}

	if (Test-Group 'windows') {
		$templates = Get-ChildItem "$env:APPDATA\Godot\export_templates\4.8*\windows_debug_x86_64.exe" -ErrorAction Ignore
		if (-not $templates) { Write-Output 'SKIP windows: no Windows export templates' } else {
			$scene = "[gd_scene load_steps=2 format=3]`n`n[ext_resource type=`"Script`" path=`"res://main.gd`" id=`"1`"]`n`n[node name=`"Main`" type=`"Node2D`"]`nscript = ExtResource(`"1`")`n`n[node name=`"Box`" type=`"ColorRect`" parent=`".`"]`noffset_right = 300.0`noffset_bottom = 200.0`ncolor = Color(0.9, 0.4, 0.1, 1)`n"
			$code0 = "extends Node2D`nfunc _ready() -> void:`n`tprint(`"USER `", OS.get_user_data_dir(), `" DEBUG `", OS.is_debug_build())`n`tFileAccess.open(`"user://save.txt`", FileAccess.WRITE).store_string(`"x`")`n"
			$make = { param($Name, $Script, $Json = $windowsOnly) New-Folder $Name @{ 'project.godot' = $project.Replace('"Small"', "`"$Name`"") + "`n[display]`n`nwindow/size/viewport_width=640`nwindow/size/viewport_height=360`n"; 'main.tscn' = $scene; 'main.gd' = $Script; '.gamekit.json' = $Json; 'export_presets.cfg' = $windowsPreset } }
			$fine = & $make "Fine PC $PID" $code0
			$fails = & $make "Failing PC $PID" ($code0 + "`tget_tree().create_timer(0.5).timeout.connect(func() -> void: push_error(`"broken on purpose`"))`n")
			$stays = & $make "Stubborn PC $PID" ($code0 + "`tget_tree().auto_accept_quit = false`n")
			$ends = & $make "Short PC $PID" ($code0 + "`tget_tree().quit(3)`n")
			$frozen = & $make "Frozen PC $PID" ($code0 + "`tawait get_tree().create_timer(0.3).timeout`n`twhile true: pass`n")
			$loads = & $make "Loading PC $PID" ($code0 + "`tawait get_tree().create_timer(2.0).timeout`n`tOS.delay_msec(12000)`n")
			$leaves = & $make "Leaving PC $PID" ($code0 + "func _process(_delta: float) -> void:`n`tif DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED: get_tree().quit()`n")
			$runs = @(
				@{ dir = $frozen; with = @('-Wait', '1') }, @{ dir = $loads; with = @('-Wait', '8') }, @{ dir = $leaves; with = @('-Wait', '1', '-Json') },
				@{ dir = $fine; with = @('-Wait', '2', '-Json') }, @{ dir = $fails; with = @('-Wait', '2') }, @{ dir = $stays; with = @('-Wait', '1') }, @{ dir = $ends; with = @('-Wait', '1') }
			) | ForEach-Object -ThrottleLimit 2 -Parallel { $_.out = @(& $using:shell -NoProfile -File "$using:kit\scripts\windows-test.ps1" -Project $_.dir @($_.with) 2>&1 | ForEach-Object { "$_" }) -join "`n"; $_.exit = $LASTEXITCODE; $_ }
			$of = { param($Dir) $runs | Where-Object dir -eq $Dir }
			$run = & $of $fine; $answer = $run.out | ConvertFrom-Json
			Assert 'export, start, picture, minimise and return, close: all pass' ($run.exit -eq 0 -and (@($answer.stages.name) -join ',') -eq 'export,start,shot,minimise,close' -and -not ($answer.stages | Where-Object status -ne 'PASS')) "$($run.exit) $($run.out)"
			Assert '  a debug build in builds/windows' ($answer.exe -like '*\builds\windows\*-debug.exe' -and (Test-Path $answer.exe)) $run.out
			Assert '  with a picture of the window' ((Test-Path $answer.picture) -and (Get-Item $answer.picture).Length -gt 500) $run.out
			Assert '  the player''s own files are not touched' (-not (Test-Path "$env:APPDATA\Godot\app_userdata\Fine PC $PID\save.txt") -and (Get-ChildItem $fine -Recurse -Force -Filter save.txt)) "$env:APPDATA\Godot\app_userdata\Fine PC $PID"
			$run = & $of $fails; Assert 'an error in the running game: 1, with the error' ($run.exit -eq 1 -and $run.out -match 'FAIL start' -and $run.out -match 'broken on purpose') $run.out
			$run = & $of $stays; Assert 'a game that doesn''t close: 1, and it is stopped' ($run.exit -eq 1 -and $run.out -match 'FAIL close' -and -not (Get-Process -Name 'stubborn*' -ErrorAction Ignore)) $run.out
			$run = & $of $ends; Assert 'a game that ends by itself: 1, with its exit code' ($run.exit -eq 1 -and $run.out -match 'FAIL start.*ended.*3') $run.out
			$code = Invoke-Kit 'windows-test' @('-Project', $fine, '-Release', '-Wait', '1', '-Steps', 'export,start,close', '-Size', '1000x400')
			Assert 'a release build, in a size of choice' ($code -eq 0 -and $out -match '1000x400' -and (Get-ChildItem "$fine\builds\windows" -Filter '*.exe' | Where-Object Name -NotLike '*-debug*')) "$code $out"
			Assert 'unknown steps and sizes: 2' ((Invoke-Kit 'windows-test' @('-Project', $fine, '-Steps', 'fly')) -eq 2 -and (Invoke-Kit 'windows-test' @('-Project', $fine, '-Size', 'big')) -eq 2) $out
			$run = & $of $frozen; Assert 'a game that is frozen, with its window there and nothing in the log: 1, and it is stopped' ($run.exit -eq 1 -and $run.out -match 'FAIL start.*frozen' -and -not (Get-Process -Name 'frozenpc*' -ErrorAction Ignore)) $run.out
			$run = & $of $loads; Assert '  one that only loads for 12 seconds: waited for, all passes, and the wait is said' ($run.exit -eq 0 -and $run.out -match 'PASS close' -and $run.out -match "PASS start.*didn't answer for \d+") $run.out
			$run = & $of $leaves; Assert 'a game that ends before its window is closed: the close step fails too, and isn''t left out' ($run.exit -eq 1 -and ($run.out | ConvertFrom-Json).stages[-1].name -eq 'close' -and $run.out -match 'had ended by itself before') $run.out
			$own = "$fine\mine.exe"; Copy-Item (& $of $fine | ForEach-Object { ($_.out | ConvertFrom-Json).exe }) $own; $print = (Get-FileHash $own).Hash
			$code = Invoke-Kit 'windows-test' @('-Project', $fine, '-Exe', $own, '-Wait', '1')
			Assert '-Exe: that build is tested and never exported over' ($code -eq 0 -and $out -notmatch 'export' -and (Get-FileHash $own).Hash -eq $print) "$code $out"
			Assert '  with the export step named as well: 2' ((Invoke-Kit 'windows-test' @('-Project', $fine, '-Exe', $own, '-Steps', 'export,start')) -eq 2 -and $out -match 'write over it' -and (Get-FileHash $own).Hash -eq $print) $out
			$locked = & $make "Locked PC $PID" $code0
			$code = Invoke-Kit 'windows-test' @('-Project', $locked, '-Steps', 'start')
			Assert 'start without a build: 2, and what is missing' ($code -eq 2 -and $out -match 'export step') "$code $out"
		}
	}
} finally {
	# The export itself makes a user folder for each game
	foreach ($name in 'Fine', 'Failing', 'Stubborn', 'Short', 'Locked', 'Frozen', 'Leaving', 'Loading') { Remove-Item -LiteralPath "$env:APPDATA\Godot\app_userdata\$name PC $PID" -Recurse -Force -ErrorAction Ignore }
	if (-not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore }
}
Write-Output "$(if ($bad) { "$bad check(s) FAILED" } else { 'All passed' }), $([math]::Round($clock.Elapsed.TotalSeconds))s$(if ($Keep) { ", games in $root" })"
exit [int]($bad -gt 0)
