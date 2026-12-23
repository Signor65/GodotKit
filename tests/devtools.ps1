<#
.SYNOPSIS
  Regression tests for the in-game development tools: the addon, and scripts/devtools.ps1, play.ps1 and capture.ps1. Takes about a minute.
.DESCRIPTION
  Everything happens in copies of tests/fixtures/devtools-game in the temp folder, with a user folder of their own. Groups, side by side:
    engine    settings, presets, metrics, scenarios, history, replay and captures, inside the running game without a window
    window    who gets which input, focus, sizes and pictures, in two real windows outside the screen
    install   adding, updating and removing, with changed files, other addons, interruptions and an open editor
    play      play.ps1: scenarios, seeds, presets, refusals
    proof     a defect of the fixture: captured after the history wrapped, replayed, fixed, replayed again, kept as a test, and the tools removed
    release   Windows and Android exports, what is in them, and whether they start
    starters  new-game.ps1 -DevTools for all three templates
    overhead  only with -Only: what the tools cost in a frame, absent, idle, with metrics, with the panel and recording. Run it with nothing else going on.
  The phone side needs a device: tests/devtools-android.ps1.
  -Pictures <folder> keeps the pictures of the windows. Exit codes: 0 all passed, 1 a check failed, 2 no Godot.
.EXAMPLE
  pwsh -File tests/devtools.ps1
  pwsh -File tests/devtools.ps1 -Only install -Keep
#>
#Requires -Version 7
param([string]$Only = '', [string]$Pictures = '', [switch]$Keep)

$ErrorActionPreference = 'Stop'
$kit = (Resolve-Path "$PSScriptRoot\..").Path
. "$kit\scripts\godot-path.ps1"
. "$kit\scripts\bounded-process.ps1"
$godot = Find-Godot ''
if (-not $godot) { Write-Output 'CANNOT RUN: Godot not found.'; exit 2 }
$shell = (Get-Process -Id $PID).Path
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$groups = 'engine', 'window', 'install', 'play', 'proof', 'release', 'starters'

if (-not $Only) {
	$folder = Join-Path ([IO.Path]::GetTempPath()) "godotkit devtools output $PID"
	[void](New-Item -ItemType Directory $folder)
	$running = foreach ($group in $groups) {
		$with = @('-NoProfile', '-File', "`"$PSCommandPath`"", '-Only', $group) + $(if ($Pictures) { '-Pictures', "`"$Pictures`"" }) + $(if ($Keep) { '-Keep' })
		[pscustomobject]@{ name = $group; process = Start-Process $shell $with -PassThru -WindowStyle Hidden -RedirectStandardOutput "$folder\$group.txt" -RedirectStandardError "$folder\$group.err" }
		Start-Sleep -Milliseconds 300
	}
	$failed = 0
	foreach ($one in $running) {
		$one.process.WaitForExit()
		$text = [IO.File]::ReadAllText("$folder\$($one.name).txt") + [IO.File]::ReadAllText("$folder\$($one.name).err")
		if ($one.process.ExitCode) { $failed++; Write-Output "== $($one.name): FAILED"; ($text -split '\r?\n' | Where-Object { $_ -and $_ -notlike 'PASS*' }) } else { Write-Output "== $($one.name): $(($text.Trim() -split '\r?\n')[-1])" }
	}
	Remove-Item -LiteralPath $folder -Recurse -Force
	Write-Output "$(if ($failed) { "$failed group(s) FAILED" } else { 'All passed' }), $([int]$clock.Elapsed.TotalSeconds)s"
	exit [int]($failed -gt 0)
}
if ($Only -notin $groups + 'overhead') { Write-Output "CANNOT RUN: no group '$Only'. There are: $($groups -join ', ')"; exit 2 }

$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit devtools $Only $PID"
[void](New-Item -ItemType Directory $root)
$realAppData = $env:APPDATA
$script:bad = $script:done = 0
$script:out = ''
function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { $script:done++; Write-Output "$(if ($Ok) { 'PASS' } else { 'FAIL' }) $What"; if (-not $Ok) { $script:bad++; if ($Shown) { Write-Output "    $($Shown.Substring(0, [math]::Min(1500, $Shown.Length)))" } } }
function Invoke-Kit([string]$Script, [string[]]$With) { $script:out = @(& $shell -NoProfile -File "$kit\scripts\$Script" @With 2>&1 | ForEach-Object { "$_" }) -join "`n"; return $LASTEXITCODE }
# A copy of the fixture, named after the folder it is in. User data goes to a folder of the test.
function New-Fixture([string]$Name) {
	$project = "$root\$Name"
	Copy-Item "$kit\tests\fixtures\devtools-game" $project -Recurse
	Copy-Item "$kit\templates\tests\harness.gd" "$project\test"
	return $project
}
function Use-UserFolder([string]$Name) { $env:APPDATA = "$root\user $Name"; [void](New-Item -ItemType Directory -Force $env:APPDATA) }
function Get-Tree([string]$Folder) { (Get-ChildItem -LiteralPath $Folder -Recurse -File -Force | Where-Object FullName -notmatch '\\\.godot\\' | Sort-Object FullName | ForEach-Object { "$($_.FullName.Substring($Folder.Length)) $((Get-FileHash -LiteralPath $_.FullName).Hash)" }) -join "`n" }
function Start-Godot([string[]]$With, [string]$Log) { return Start-Process $godot (($With | ForEach-Object { ConvertTo-Argument $_ }) -join ' ') -PassThru -WindowStyle Hidden -RedirectStandardOutput $Log -RedirectStandardError "$Log.err" }
# Prints the checks of a script that ran in Godot, and counts them. Errors that the engine reports are failures, except those that the test makes itself.
function Read-Checks([string]$Title, $Process, [string]$Log, [int]$Seconds = 90) {
	if (-not $Process.WaitForExit($Seconds * 1000)) { & taskkill.exe /T /F /PID $Process.Id 2>&1 | Out-Null; Assert "$Title ended" $false "not within $Seconds s"; return }
	$text = [IO.File]::ReadAllText($Log) + [IO.File]::ReadAllText("$Log.err")
	foreach ($line in $text -split '\r?\n' | Where-Object { $_ -match '^(PASS|FAIL) ' }) { $script:done++; if ($line -like 'FAIL*') { $script:bad++ }; Write-Output "$($line.Substring(0, 5))$Title, $($line.Substring(5))" }
	$errors = @([regex]::Matches($text, '(?m)^(SCRIPT |USER )?ERROR: .*') | ForEach-Object Value | Where-Object { $_ -notmatch "of the test|didn't report it through command" })
	Assert "$Title ran to its end without engine errors" ($Process.ExitCode -eq 0 -and $text -match '(?m)^CHECKED \d+, 0 wrong' -and -not $errors) (($errors + ($text -split '\r?\n' | Select-Object -Last 3)) -join "`n")
}

try {
	switch ($Only) {
		'engine' {
			$project = New-Fixture 'game'
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
			$import = Start-Godot @('--headless', '--path', $project, '--import') "$root\import.log"; $import.WaitForExit()
			Assert 'the addon imports without errors or warnings' ((Get-Content "$root\import.log", "$root\import.log.err" -Raw) -join '' -cnotmatch '(^|\W)(ERROR|WARNING):') ((Get-Content "$root\import.log", "$root\import.log.err" -Raw) -join '')
			$parts = 'values', 'presets', 'metrics', 'scenarios', 'recording', 'replay', 'captures'
			$running = foreach ($part in $parts) { Use-UserFolder $part; Start-Godot @('--headless', '--no-header', '--path', $project, '--script', "$kit\tests\devtools\checks.gd", '--', "--part=$part") "$root\$part.log" }
			for ($i = 0; $i -lt $parts.Count; $i++) { Read-Checks $parts[$i] $running[$i] "$root\$($parts[$i]).log" }
		}
		'window' {
			$project = New-Fixture 'game'
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
			$import = Start-Godot @('--headless', '--path', $project, '--import') "$root\import.log"; $import.WaitForExit()
			$sizes = [ordered]@{ portrait = '540x960'; landscape = '1000x560' }
			$running = foreach ($name in $sizes.Keys) {
				Use-UserFolder $name
				$to = if ($Pictures) { Join-Path $Pictures $name } else { "$root\$name" }
				[void](New-Item -ItemType Directory -Force $to)
				Start-Godot @('--no-header', '--path', $project, '--resolution', $sizes[$name], '--position', '-4000,-4000', '--script', "$kit\tests\devtools\window.gd", '--', "--out=$to") "$root\$name.log"
			}
			$i = 0
			foreach ($name in $sizes.Keys) { Read-Checks $name $running[$i++] "$root\$name.log" }
		}
		'install' {
			Use-UserFolder 'install'
			# Every byte that isn't ours stays, in a file with things that look like entries but aren't
			$mixed = New-Fixture 'mixed'
			$text = [IO.File]::ReadAllText("$mixed\project.godot").Replace('config/version="0.1"', "config/version=`"0.1`"`nconfig/description=`"A text with`n[autoload]`nGodotKitDevtools=\`"no\`"`n[editor_plugins]`"").Replace('[display]', "; a comment with a `" in it`n[autoload]`n`nGame=`"*res://main.gd`"`n`n[editor_plugins]`n`nenabled=PackedStringArray(`"res://addons/one/plugin.cfg`", `"res://addons/two/plugin.cfg`")`n`n[display]").Replace("`n", "`r`n")
			[IO.File]::WriteAllText("$mixed\project.godot", $text)
			foreach ($name in 'one', 'two') { [void](New-Item -ItemType Directory -Force "$mixed\addons\$name"); Set-Content "$mixed\addons\$name\plugin.cfg" '[plugin]' }
			$plain = New-Fixture 'plain'
			foreach ($project in $mixed, $plain) {
				$name = Split-Path $project -Leaf
				$before = Get-Tree $project
				Assert "${name}: install" ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
				$with = [IO.File]::ReadAllText("$project\project.godot")
				Assert '  one autoload entry, after the game''s own, and one plugin entry' ([regex]::Matches($with, '(?m)^GodotKitDevtools="\*res').Count -eq 1 -and [regex]::Matches($with, 'godotkit_devtools/plugin\.cfg').Count -eq 1 -and ($name -ne 'mixed' -or $with -match '(?m)^Game="[^"]*"\r\nGodotKitDevtools="\*res'))
				Assert '  the same line endings throughout' ($name -ne 'mixed' -or $with -notmatch '(?<!\r)\n')
				$once = Get-Tree $project
				Assert '  again: nothing changes' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0 -and (Get-Tree $project) -eq $once) $out
				Assert '  update: nothing changes' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Update') -eq 0 -and (Get-Tree $project) -eq $once) $out
				Assert '  status is OK' ((Invoke-Kit 'devtools.ps1' '-Project', $project) -eq 0 -and $out -match '(?m)^OK') $out
				Assert '  remove: the project is byte for byte what it was' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Remove') -eq 0 -and (Get-Tree $project) -eq $before) $out
				Assert '  remove again: nothing to do' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Remove') -eq 0 -and $out -match 'Nothing to remove') $out
			}

			# A game without anything for the tools yet
			$bare = New-Fixture 'bare'; Remove-Item "$bare\devtools" -Recurse
			Assert 'a game without an adapter gets one, and a project id' ((Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Install') -eq 0 -and (Test-Path "$bare\devtools\adapter.gd") -and (Get-Content "$bare\devtools\devtools.json" -Raw | ConvertFrom-Json).project_id.Length -eq 16) $out
			Add-Content "$bare\devtools\adapter.gd" '# mine'
			$mine = (Get-FileHash "$bare\devtools\adapter.gd").Hash + (Get-FileHash "$bare\devtools\devtools.json").Hash
			$data = "$env:APPDATA\Godot\app_userdata\Devtools Fixture\devtools\presets"; [void](New-Item -ItemType Directory -Force $data); Set-Content "$data\mine.json" '{}'
			[void](Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Install'); [void](Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Remove')
			Assert '  both survive a second install and the removal, and so do presets' ($mine -eq (Get-FileHash "$bare\devtools\adapter.gd").Hash + (Get-FileHash "$bare\devtools\devtools.json").Hash -and (Test-Path "$data\mine.json") -and $out -match 'Kept') $out
			[void](Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Install')

			# Changed files
			$file = "$bare\addons\godotkit_devtools\clock.gd"
			$original = (Get-FileHash $file).Hash
			Add-Content $file '# changed here'
			$changed = Get-Tree $bare
			Assert 'a changed file: status names it' ((Invoke-Kit 'devtools.ps1' '-Project', $bare) -eq 1 -and $out -match 'clock\.gd \(changed\)') $out
			foreach ($action in '-Update', '-Remove', '-Install') { Assert "  $action refuses and changes nothing" ((Invoke-Kit 'devtools.ps1' '-Project', $bare, $action) -eq 1 -and $out -match 'clock\.gd' -and (Get-Tree $bare) -eq $changed) $out }
			Assert '  -Update -Force brings the original back and keeps a copy' ((Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Update', '-Force') -eq 0 -and (Get-FileHash $file).Hash -eq $original -and (Get-Content (Get-ChildItem "$bare\devtools\backup" -Recurse -Filter clock.gd).FullName -Raw) -match 'changed here' -and (Test-Path "$bare\devtools\backup\.gdignore")) $out
			Remove-Item $file
			Assert 'a missing file: status names it, -Update -Force brings it back' ((Invoke-Kit 'devtools.ps1' '-Project', $bare) -eq 1 -and $out -match 'clock\.gd \(missing\)' -and (Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Update', '-Force') -eq 0 -and (Test-Path $file)) $out

			# Git with autocrlf, after a clone
			foreach ($one in Get-ChildItem "$bare\addons\godotkit_devtools" -Recurse -File) { [IO.File]::WriteAllText($one.FullName, [IO.File]::ReadAllText($one.FullName).Replace("`r`n", "`n").Replace("`n", "`r`n")) }
			Assert 'other line endings are no change: status, update, remove, install' ((Invoke-Kit 'devtools.ps1' '-Project', $bare) -eq 0 -and $out -match '(?m)^OK' -and (Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Update') -eq 0 -and (Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Remove') -eq 0 -and (Invoke-Kit 'devtools.ps1' '-Project', $bare, '-Install') -eq 0) $out

			# An older kit
			$old = "$root\old kit"; [void](New-Item -ItemType Directory $old); Copy-Item "$kit\scripts", "$kit\templates", "$kit\addons" $old -Recurse
			$cfg = "$old\addons\godotkit_devtools\plugin.cfg"; [IO.File]::WriteAllText($cfg, ([IO.File]::ReadAllText($cfg) -replace '(?m)^version="[^"]*"', 'version="0.9.0"')); Set-Content "$old\addons\godotkit_devtools\gone.gd" 'extends RefCounted'
			$aged = New-Fixture 'aged'
			& $shell -NoProfile -File "$old\scripts\devtools.ps1" -Project $aged -Install | Out-Null
			Assert 'an older version: status says so, -Install leaves it' ((Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 0 -and $out -match '0\.9\.0, and this kit has' -and (Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Install') -eq 0 -and (Test-Path "$aged\addons\godotkit_devtools\gone.gd")) $out
			$hold = [IO.File]::Open("$aged\addons\godotkit_devtools\gone.gd", 'Open', 'Read', 'None')
			$held = Get-ChildItem "$aged\addons\godotkit_devtools" -Recurse -File | Measure-Object
			$code = Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Update'; $hold.Dispose()
			Assert '  an update that can''t move the old files leaves everything as it was' ($code -ne 0 -and (Get-Content "$aged\addons\godotkit_devtools\plugin.cfg" -Raw) -match '0\.9\.0' -and (Get-ChildItem "$aged\addons\godotkit_devtools" -Recurse -File | Measure-Object).Count -eq $held.Count -and -not (Get-ChildItem "$aged\addons" -Force -Filter '.godotkit*')) "$code $out"
			Assert '  -Update brings the new one, and what it no longer has is gone' ((Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Update') -eq 0 -and -not (Test-Path "$aged\addons\godotkit_devtools\gone.gd") -and (Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 0 -and $out -match '(?m)^OK') $out
			Rename-Item "$aged\addons\godotkit_devtools" '.godotkit_devtools.old-cut'; [void](New-Item -ItemType Directory "$aged\addons\.godotkit_devtools.new-cut")
			Assert 'cut off in the middle of an update: status says so' ((Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 1 -and $out -match 'interrupted') $out
			Assert '  and the next run puts it right' ((Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Update') -eq 0 -and (Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 0 -and -not (Get-ChildItem "$aged\addons" -Force -Filter '.godotkit*')) $out

			# Things in the way
			$taken = New-Fixture 'taken'; Add-Content "$taken\project.godot" "`n[autoload]`n`nGodotKitDevtools=`"*res://main.gd`"`n"
			$before = Get-Tree $taken
			Assert 'another autoload of the same name: refused, nothing changed' ((Invoke-Kit 'devtools.ps1' '-Project', $taken, '-Install') -eq 1 -and (Get-Tree $taken) -eq $before) $out
			Set-Content "$aged\uses.gd" "extends Node`nfunc _ready() -> void: get_node(`"/root/GodotKitDevtools`").run(`"status`")"
			Assert 'a game that uses the tools: status and -Remove name the file' ((Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 1 -and $out -match 'uses\.gd' -and (Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Remove') -eq 1 -and $out -match 'uses\.gd' -and (Test-Path "$aged\addons\godotkit_devtools")) $out
			Remove-Item "$aged\uses.gd"
			$presets = [IO.File]::ReadAllText("$aged\export_presets.cfg")
			[IO.File]::WriteAllText("$aged\export_presets.cfg", $presets.Replace('exclude_filter="test/*"', 'exclude_filter="test/*, addons/*"'))
			Assert 'a preset that leaves out all addons is reported' ((Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 1 -and $out -match 'excludes the addon') $out
			[IO.File]::WriteAllText("$aged\export_presets.cfg", $presets)
			[IO.File]::WriteAllText("$aged\project.godot", ([IO.File]::ReadAllText("$aged\project.godot") -replace 'enabled=PackedStringArray\([^)]*\)', 'enabled=PackedStringArray()'))
			Assert 'a plugin that was turned off is reported, and -Install turns it on' ((Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 1 -and $out -match 'RELEASE EXPORTS WOULD' -and (Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Install') -eq 0 -and (Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 0) $out
			Set-Content "$aged\devtools\devtools.json" '{broken'
			Assert 'a damaged devtools.json is reported and never replaced' ((Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 1 -and $out -match 'devtools\.json' -and (Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Install') -eq 0 -and (Get-Content "$aged\devtools\devtools.json" -Raw) -match 'broken') $out
			Assert 'no project: stopped' ((Invoke-Kit 'devtools.ps1' '-Project', $root, '-Install') -eq 2) $out
			Assert 'two actions at once: stopped' ((Invoke-Kit 'devtools.ps1' '-Project', $plain, '-Install', '-Remove') -eq 2) $out
			$editor = Start-Godot @('--headless', '--editor', '--path', $plain) "$root\editor.log"
			try { Start-Sleep 1; $before = [IO.File]::ReadAllText("$plain\project.godot"); Assert 'an open editor: refused' ((Invoke-Kit 'devtools.ps1' '-Project', $plain, '-Install') -eq 1 -and $out -match 'Close it' -and -not (Test-Path "$plain\addons\godotkit_devtools") -and [IO.File]::ReadAllText("$plain\project.godot") -eq $before) $out }
			finally { & taskkill.exe /T /F /PID $editor.Id 2>&1 | Out-Null }

			# The user folder, as the engine sees it
			. "$kit\scripts\devtools-data.ps1"
			Set-Content "$root\where.gd" "extends SceneTree`nfunc _initialize() -> void:`n`tprint(`"USER `", OS.get_user_data_dir())`n`tquit()"
			$cases = [ordered]@{ simple = 'config/name="My Game"'; signs = 'config/name="Pro: be? <1> a/b|c*"'; quote = 'config/name="Say \"Hi\" \\ x"'; letters = 'config/name="Tränenmühle 滴"'; none = ''; spaces = 'config/name="  wide  "'
				own = "config/name=`"G`"`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"Studio/My: Game`""; ownempty = "config/name=`"Just: me`"`nconfig/use_custom_user_dir=true"; windows = "config/name=`"G`"`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"A`"`nconfig/custom_user_dir_name.windows=`"B`"" }
			$running = foreach ($name in $cases.Keys) { [void](New-Item -ItemType Directory "$root\where $name"); [IO.File]::WriteAllText("$root\where $name\project.godot", "config_version=5`n`n[application]`n`n$($cases[$name])`n"); Start-Godot @('--headless', '--no-header', '--path', "$root\where $name", '--script', "$root\where.gd") "$root\where $name.log" }
			$i = 0
			foreach ($name in $cases.Keys) {
				$running[$i++].WaitForExit()
				$engine = if ((Get-Content "$root\where $name.log" -Raw) -match '(?m)^USER (.*?)\r?$') { $Matches[1].Replace('/', '\') }
				$ours = Get-GodotUserData "$root\where $name"
				Assert "user folder of '$name' is where Godot has it" ($engine -and $ours -ceq $engine) "engine $engine, ours $ours"
			}
		}
		'play' {
			Use-UserFolder 'play'
			$project = New-Fixture 'game'
			$folder = "$env:APPDATA\Godot\app_userdata\Devtools Fixture\devtools"
			Assert 'without the tools, play.ps1 says how to add them' ((Invoke-Kit 'play.ps1' '-Project', $project, '-ListScenarios') -eq 2 -and $out -match 'devtools\.ps1') $out
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
			Assert 'the scenarios are listed' ((Invoke-Kit 'play.ps1' '-Project', $project, '-ListScenarios') -eq 0 -and $out -match '(?m)^almost_full  seed 7, 600 ticks  \[stress\]') $out
			Assert '  as JSON too' ((Invoke-Kit 'play.ps1' '-Project', $project, '-ListScenarios', '-Json') -eq 0 -and @(($out | ConvertFrom-Json).scenarios).Count -eq 3) $out
			foreach ($wrong in @('-Scenario', 'nope'), @('-Scenario', 'a b;c'), @('-Scenario', 'empty', '-Seed', 'x'), @('-Seed', '3'), @('-Scenario', 'empty', '-Preset', '..\x'), @('-Scenario', 'empty', '-Ticks', '5'), @()) { Assert "refused: play $($wrong -join ' ')" ((Invoke-Kit 'play.ps1' (@('-Project', $project) + $wrong + $(if ($wrong -notcontains '-Ticks') { '-Headless' }))) -eq 2) $out }
			$fine = Invoke-Kit 'play.ps1' '-Project', $project, '-Scenario', 'two_drops', '-Headless', '-Json'
			$first = ($out | ConvertFrom-Json).fingerprint
			[void](Invoke-Kit 'play.ps1' '-Project', $project, '-Scenario', 'two_drops', '-Headless', '-Json')
			Assert 'without the defect a scenario passes, and twice in the same way' ($fine -eq 0 -and $first -and ($out | ConvertFrom-Json).fingerprint -eq $first) $out
			# Presets, read without the game
			[void](New-Item -ItemType Directory -Force "$folder\presets")
			foreach ($one in @{ n = 'slow'; v = @{ 'sim.fall_every' = 12 } }, @{ n = 'busy'; v = @{ 'sim.fall_every' = 12; 'sim.spawn_chance' = 0.2 } }) { @{ schema = 1; kind = 'godotkit.preset'; project_id = 'fixture-0001'; game = 'Devtools Fixture'; name = $one.n; saved = '2026-01-01'; values = $one.v; defaults = @{ 'sim.fall_every' = 6; 'sim.spawn_chance' = 0.03 } } | ConvertTo-Json | Set-Content "$folder\presets\$($one.n).json" }
			Assert 'presets are listed' ((Invoke-Kit 'play.ps1' '-Project', $project, '-ListPresets') -eq 0 -and $out -match 'slow.*sim\.fall_every=12') $out
			Assert '  and compared' ((Invoke-Kit 'play.ps1' '-Project', $project, '-ComparePresets', 'slow,busy') -eq 0 -and $out -eq 'sim.spawn_chance: 0.03 in slow, 0.2 in busy') $out
			Assert '  and used' ((Invoke-Kit 'play.ps1' '-Project', $project, '-Scenario', 'two_drops', '-Preset', 'slow', '-Headless', '-Json') -eq 0 -and ($out | ConvertFrom-Json).fingerprint -ne $first) $out
		}
		'proof' {
			Use-UserFolder 'proof'
			$project = New-Fixture 'game'
			$folder = "$env:APPDATA\Godot\app_userdata\Devtools Fixture\devtools"
			function Set-Defect([bool]$On) { $file = "$project\sim.gd"; [IO.File]::WriteAllText($file, ([IO.File]::ReadAllText($file) -replace 'const DEFECT := \w+', "const DEFECT := $("$On".ToLower())")) }
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
			Assert 'no captures yet' ((Invoke-Kit 'capture.ps1' '-Project', $project) -eq 0 -and $out -match 'No captures' -and (Invoke-Kit 'capture.ps1' '-Project', $project, '-Latest') -eq 2) $out

			# The defect
			Set-Defect $true
			Assert 'with the defect the scenario fails, at a tick' ((Invoke-Kit 'play.ps1' '-Project', $project, '-Scenario', 'two_drops', '-Headless') -eq 1 -and $out -match 'mass failed at tick 362: 11 grains, expected 12' -and $out -match '(?m)^  capture: (\S+)') $out
			$id = if ($out -match '(?m)^  capture: (\S+)') { $Matches[1] }
			Assert 'the capture says what happened, without starting Godot' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Latest') -eq 0 -and $out -match 'FAILED mass at tick 362' -and $out -match 'scenario two_drops, seed 3, tick 362') $out
			Assert '  as JSON too' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', $id, '-Json') -eq 0 -and ($out | ConvertFrom-Json).window.from_tick -gt 0) $out
			$evidence = Get-Tree "$folder\captures\$id"
			Assert 'its history has wrapped, and the replay still brings the failure back at the same tick' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', $id, '-Replay') -eq 1 -and $out -match '^REPRODUCED: mass fails again at tick 362') $out
			Assert '  stopped one tick before, all is well' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', $id, '-Replay', '-StopAtTick', '361') -eq 0 -and $out -match '^SAME SO FAR') $out
			Set-Defect $false
			Assert 'with the defect corrected, the same recording passes' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', $id, '-Replay') -eq 0 -and $out -match '^FIXED: mass failed at tick 362' -and $out -match 'changed since') $out
			Assert '  and the evidence is untouched' ((Get-Tree "$folder\captures\$id") -eq $evidence)
			$file = "$project\sim.gd"; $good = [IO.File]::ReadAllText($file)
			[IO.File]::WriteAllText($file, $good.Replace('if _rng.randf() < spawn_chance:', 'if _rng.randf() < spawn_chance + 0.2:'))
			Assert 'another rule changed: it doesn''t claim a correction' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', $id, '-Replay') -eq 1 -and $out -match '^INCONCLUSIVE') $out
			[IO.File]::WriteAllText($file, $good)

			# What to do with captures
			Assert 'a note with quotes and an umlaut' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', $id, '-Note', 'two "drops" für 1', '-Protect') -eq 0 -and (Get-Content "$folder\captures\$id\report.json" -Raw | ConvertFrom-Json).note -ceq 'two "drops" für 1' -and (Get-Content "$folder\captures\$id\report.json" -Raw | ConvertFrom-Json).protected) $out
			Assert '  and it can still be replayed' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', $id, '-Replay') -eq 0) $out
			Copy-Item "$folder\captures\$id" "$folder\captures\20990101-000000-000-0001" -Recurse
			$other = "$folder\captures\20990101-000000-000-0001\report.json"; [IO.File]::WriteAllText($other, [IO.File]::ReadAllText($other).Replace('fixture-0001', 'someone-else'))
			[void](New-Item -ItemType Directory "$folder\captures\20990101-000000-000-0002"); Set-Content "$folder\captures\20990101-000000-000-0002\report.json" '{'
			Assert 'a foreign and a damaged one are listed as that, and -Latest skips them' ((Invoke-Kit 'capture.ps1' '-Project', $project) -eq 0 -and $out -match 'another project' -and $out -match 'missing or damaged' -and (Invoke-Kit 'capture.ps1' '-Project', $project, '-Latest') -eq 0 -and $out -match "^$id") $out
			Assert '  -Preset only with -Pull, and only a name' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Preset', 'x') -eq 2 -and $out -match 'goes with -Pull' -and (Invoke-Kit 'capture.ps1' '-Project', $project, '-Pull', '-Preset', '../x') -eq 2 -and $out -match 'preset name') $out
			Assert '  and can''t be replayed' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', '20990101-000000-000-0001', '-Replay') -eq 2 -and (Invoke-Kit 'capture.ps1' '-Project', $project, '-Id', '..\..\x') -eq 2) $out

			# Kept as a test that needs neither the tools nor the capture
			$data = Get-Content "$folder\captures\$id\replay.json" -Raw | ConvertFrom-Json
			$commands = $data.entries | Where-Object { $_[1] -eq 'command' } | ForEach-Object { "[$([int]$_[0]), `"$($_[2])`", $(if ($_[3] -match '^i:(-?\d+)$') { $Matches[1] } else { 'null' })]" }
			Set-Content "$project\test\test_two_drops.gd" "extends `"res://test/harness.gd`"`n`nconst Sim := preload(`"res://sim.gd`")`nconst COMMANDS := [[1, `"move`", -1], $($commands -join ', ')]`n`n`nfunc test_two_drops_into_one_column() -> void:`n`tvar sim := Sim.new()`n`tsim.start(3, 20)`n`trun_ticks(`"seed 3`", 362, func(tick: int) -> void:`n`t`tfor one: Array in COMMANDS:`n`t`t`tif one[0] == tick: sim.queue.append([one[1], one[2]])`n`t`tsim.step(), sim.lost_grains)"
			Assert 'the recorded commands as a test: passes' ((Invoke-Kit 'verify.ps1' '-Project', $project, '-Mode', 'Test', '-RequireTests') -eq 0) $out
			Set-Defect $true
			Assert '  and fails with the defect' ((Invoke-Kit 'verify.ps1' '-Project', $project, '-Mode', 'Test', '-RequireTests') -eq 1 -and $out -match '362') $out
			Set-Defect $false
			Assert 'the tools removed' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Remove') -eq 0) $out
			Assert '  the game starts, and its tests pass' ((Invoke-Kit 'verify.ps1' '-Project', $project, '-Mode', 'Test', '-RequireTests') -eq 0) $out
			Assert '  captures can still be read' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Latest') -eq 0) $out
		}
		'overhead' {
			$with = New-Fixture 'with'
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $with, '-Install') -eq 0) $out
			$without = New-Fixture 'without'
			foreach ($project in $with, $without) { (Start-Godot @('--headless', '--path', $project, '--import') "$root\import.log").WaitForExit() }
			Use-UserFolder 'overhead'
			$results = foreach ($round in 1..3) {
				foreach ($state in 'absent', 'idle', 'metrics', 'panel', 'recording', 'recording large') {
					$log = "$root\$state $round.log"
					$process = Start-Godot (@('--no-header', '--path', $(if ($state -eq 'absent') { $without } else { $with }), '--resolution', '540x960', '--position', '-4000,-4000', '--script', "$kit\tests\devtools\overhead.gd", '--', "--state=$($state.Split(' ')[0])") + $(if ($state -match 'large') { '--cells=20000' })) $log
					if (-not $process.WaitForExit(40000)) { & taskkill.exe /T /F /PID $process.Id 2>&1 | Out-Null }
					if ([IO.File]::ReadAllText($log) -match '(?m)^OVERHEAD (.*)$') { $one = $Matches[1] | ConvertFrom-Json; $one.state = $state; $one } else { Assert "$state, round $round" $false ([IO.File]::ReadAllText($log) + [IO.File]::ReadAllText("$log.err")) }
				}
			}
			# The middle of three runs, and the lowest and highest
			function Get-Spread([object[]]$Of) { $sorted = @($Of | Sort-Object); "$($sorted[[math]::Floor($sorted.Count / 2)]) ($($sorted[0])-$($sorted[-1]))" }
			foreach ($group in $results | Group-Object state) {
				$all = $group.Group
				Write-Output "$($group.Name): process $(Get-Spread $all.process_ms) ms, p99 $(Get-Spread $all.process_p99_ms); drawing $(Get-Spread $all.drawing_ms), p99 $(Get-Spread $all.drawing_p99_ms); tick $(Get-Spread @($all | ForEach-Object { [math]::Round($_.tick_usec, 1) })) us; memory $(Get-Spread $all.memory_mb) MB; $($all[1].nodes) nodes$(if ($all[1].opening_ms) { "; opening it $(Get-Spread $all.opening_ms) ms" })"
				if ($all[0].capture) { Write-Output "    history: $($all[1].window | ConvertTo-Json -Compress)`n    capture: game held $(Get-Spread $all.capture.held_ms) ms, state alone $(Get-Spread $all.capture.state_ms), on disk after $(Get-Spread $all.capture.done_ms), $($all[1].capture.bytes) bytes" }
			}
			Assert 'every state was measured three times' (@($results).Count -eq 18)
		}
		'release' {
			$project = New-Fixture 'game'
			# Another addon and a second autoload, which must stay in
			[void](New-Item -ItemType Directory "$project\addons\other"); Set-Content "$project\addons\other\other.gd" "extends Node`nfunc _ready() -> void: print(`"OTHER is there`")"
			Add-Content "$project\project.godot" "`n[autoload]`n`nOther=`"*res://addons/other/other.gd`"`n"
			Add-Content "$project\main.gd" "`n`nfunc _enter_tree() -> void: print(`"GAME tools=%s files=%s debug=%s`" % [has_node(`"/root/GodotKitDevtools`"), FileAccess.file_exists(`"res://devtools/devtools.json`"), OS.is_debug_build()])"
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
			$presets = [IO.File]::ReadAllText("$project\export_presets.cfg")
			$presets += "`n" + (($presets.Substring($presets.IndexOf('[preset.1]'))).Replace('preset.1', 'preset.2').Replace('name="Windows"', "name=`"Test build`"`ncustom_features=`"no_devtools`""))
			[IO.File]::WriteAllText("$project\export_presets.cfg", $presets)
			Copy-Item $project "$root\android" -Recurse
			$import = Start-Godot @('--headless', '--path', $project, '--import') "$root\import.log"; $import.WaitForExit()
			$before = Get-Tree $project
			[void](New-Item -ItemType Directory "$root\out", "$root\android out")
			function Export([string]$How, [string]$Preset, [string]$To, [string]$From = $project, [hashtable]$With = @{}) { return Invoke-BoundedProcess $godot @('--headless', '--no-header', '--path', $From, "--export-$How", $Preset, $To) 120 "$To.log" -Environment $With }
			# The keystore is Godot's own one for debug builds. Nothing here is ever published.
			$sdkReady = Test-Path "$realAppData\Godot\export_templates\4.8.stable\android_release.apk"
			$android = if ($sdkReady) { Start-Process $shell ('-NoProfile', '-Command', "`"& '$godot' --headless --path '$root\android' --export-release Android '$root\android out\release.apk' *> '$root\android out\release.log'; & '$godot' --headless --path '$root\android' --export-debug Android '$root\android out\debug.apk' *> '$root\android out\debug.log'`"") -PassThru -WindowStyle Hidden -Environment @{ GODOT_ANDROID_KEYSTORE_RELEASE_PATH = "$realAppData\Godot\keystores\debug.keystore"; GODOT_ANDROID_KEYSTORE_RELEASE_USER = 'androiddebugkey'; GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = 'android' } }

			$cases = [ordered]@{ release = @('release', 'Windows', $false); 'debug' = @('debug', 'Windows', $true); 'debug build with no_devtools' = @('debug', 'Test build', $false) }
			foreach ($name in $cases.Keys) {
				$how, $preset, $tools = $cases[$name]
				$exe = "$root\out\$($name -replace ' ', '_').exe"
				$run = Export $how $preset $exe
				$log = Get-Content "$exe.log" -Raw
				Assert "${name}: exports without errors" ($run.exit -eq 0 -and (Test-Path $exe) -and $log -cnotmatch '(^|\W)ERROR:') $log
				Assert "  the package check says $(if ($tools) { 'the tools are in it' } else { 'they are not' })" ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-CheckPackage', $exe) -eq [int]$tools) $out
				Use-UserFolder $name
				[void](Invoke-BoundedProcess $exe @('--headless', '--log-file', "$exe.run", '--quit-after', '60') 60 "$exe.out")
				$log = Get-Content "$exe.run" -Raw; $env:APPDATA = $realAppData
				Assert "  it starts without errors, tools: $tools" ($log -match "GAME tools=$("$tools".ToLower()) files=$("$tools".ToLower())" -and $log -match 'OTHER is there' -and $log -cnotmatch '(^|\W)(ERROR|WARNING):') $log
			}
			Assert 'the project is as it was, also project.godot' ((Get-Tree $project) -eq $before)
			# A capture of the exported game names the code it was built from
			Use-UserFolder 'debug'
			[void](Invoke-BoundedProcess "$root\out\debug.exe" @('--headless', '--log-file', "$root\out\cap.run", '--', '--devtools-scenario=two_drops', '--devtools-run', '--devtools-capture') 60 "$root\out\cap.out")
			Assert 'a capture of the exported debug build replays in the project, as the same code' ((Invoke-Kit 'capture.ps1' '-Project', $project, '-Latest', '-Replay', '-Json') -eq 0 -and ($out | ConvertFrom-Json).same_code -and ($out | ConvertFrom-Json).verdict -eq 'same') $out
			$env:APPDATA = $realAppData

			# The control: with the plugin off the tools do get in. The check must find them, and the tools must stay asleep.
			$text = [IO.File]::ReadAllText("$project\project.godot")
			[IO.File]::WriteAllText("$project\project.godot", $text.Replace('enabled=PackedStringArray("res://addons/godotkit_devtools/plugin.cfg")', 'enabled=PackedStringArray()'))
			[void](Export 'release' 'Windows' "$root\out\off.exe")
			Assert 'control, plugin turned off: the package check finds files and autoload' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-CheckPackage', "$root\out\off.exe") -eq 1 -and $out -match 'file\(s\), and their autoload') $out
			Use-UserFolder 'off'
			[void](Invoke-BoundedProcess "$root\out\off.exe" @('--headless', '--log-file', "$root\out\off.run", '--quit-after', '60', '--', '--devtools-list=scenarios') 60 "$root\out\off.out")
			$log = Get-Content "$root\out\off.run" -Raw; $env:APPDATA = $realAppData
			Assert '  in such a release they stay asleep and answer nothing' ($log -match 'GAME tools=\w+ files=true debug=false' -and $log -cnotmatch 'DEVTOOLS|ERROR:') $log

			if ($android) {
				if (-not $android.WaitForExit(240000)) { & taskkill.exe /T /F /PID $android.Id 2>&1 | Out-Null }
				foreach ($how in 'release', 'debug') {
					$apk = "$root\android out\$how.apk"
					$log = Get-Content "$root\android out\$how.log" -Raw
					Assert "Android ${how}: exports without errors" ((Test-Path $apk) -and $log -cnotmatch '(^|\W)ERROR:') $log
					Assert "  the package check says $(if ($how -eq 'debug') { 'the tools are in it' } else { 'they are not' })" ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-CheckPackage', $apk) -eq [int]($how -eq 'debug')) $out
				}
			} else { Write-Output 'SKIP Android: no export templates' }
		}
		'starters' {
			$all = '2d-portrait', '2d-landscape', '3d-mobile'
			$running = foreach ($name in $all) { Start-Process $shell ('-NoProfile', '-File', "`"$kit\scripts\new-game.ps1`"", '-Project', "`"$root\$name`"", '-PackageId', 'com.godotkit.starter', '-Template', $name, '-DevTools') -PassThru -WindowStyle Hidden -RedirectStandardOutput "$root\$name.txt" -RedirectStandardError "$root\$name.err" }
			$running | ForEach-Object { $_.WaitForExit() }
			$checks = foreach ($name in $all) { Start-Process $shell ('-NoProfile', '-File', "`"$kit\scripts\verify.ps1`"", '-Project', "`"$root\$name`"", '-Mode', 'Quick') -PassThru -WindowStyle Hidden -RedirectStandardOutput "$root\$name.check" -RedirectStandardError "$root\$name.check.err" }
			$checks | ForEach-Object { $_.WaitForExit() }
			for ($i = 0; $i -lt 3; $i++) {
				$name = $all[$i]
				Assert "$name with -DevTools is made" ($running[$i].ExitCode -eq 0 -and (Test-Path "$root\$name\addons\godotkit_devtools\devtools.gd") -and (Test-Path "$root\$name\devtools\adapter.gd")) (Get-Content "$root\$name.txt" -Raw)
				Assert '  imports, loads and runs' ($checks[$i].ExitCode -eq 0) (Get-Content "$root\$name.check" -Raw)
				Assert '  status is OK' ((Invoke-Kit 'devtools.ps1' '-Project', "$root\$name") -eq 0) $out
			}
			$ids = $all | ForEach-Object { (Get-Content "$root\$_\devtools\devtools.json" -Raw | ConvertFrom-Json).project_id }
			Assert 'each has a project id of its own' (@($ids | Sort-Object -Unique).Count -eq 3)
			[void](Invoke-Kit 'new-game.ps1' '-Project', "$root\without", '-PackageId', 'com.godotkit.starter')
			Assert 'without -DevTools nothing of them is there' (-not (Test-Path "$root\without\addons") -and -not (Test-Path "$root\without\devtools") -and [IO.File]::ReadAllText("$root\without\project.godot") -notmatch 'GodotKitDevtools')
		}
	}
} finally {
	$env:APPDATA = $realAppData
	if (-not $Keep) { for ($i = 0; $i -lt 10 -and (Test-Path -LiteralPath $root); $i++) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore; if (Test-Path -LiteralPath $root) { Start-Sleep -Milliseconds 300 } } } else { Write-Output "Kept: $root" }
}
Write-Output "$(if ($script:bad) { "$script:bad of " })$script:done check(s) $(if ($script:bad) { 'FAILED' } else { 'passed' }), $([int]$clock.Elapsed.TotalSeconds)s"
exit [int]($script:bad -gt 0)
