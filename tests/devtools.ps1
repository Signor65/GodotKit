<#
.SYNOPSIS
  Regression tests for the in-game development tools: the addon, and scripts/devtools.ps1, play.ps1 and capture.ps1. Takes about a minute.
.DESCRIPTION
  Everything happens in copies of tests/fixtures/devtools-game in the temp folder, with a user folder of their own. Groups, side by side:
    engine    settings, presets, metrics, scenarios, history, replay and captures, inside the running game without a window
    window    who gets which input, focus, sizes and pictures, in two real windows outside the screen
    install   adding, updating and removing, with changed files, other addons and an open editor; where user:// is
    swap      updates from an older version, cut off at each step, several at once, and other people's files with similar names
    play      play.ps1: scenarios, seeds, presets, refusals
    proof     a defect of the fixture: captured after the history wrapped, replayed, fixed, replayed again, kept as a test, and the tools removed
    verdicts  what a replay may claim: 21 changes to the code, the adapter or the recording, through capture.ps1, as text and as JSON
    release   Windows and Android exports, what is in them, and whether they start
    starters  new-game.ps1 -DevTools for the three templates of Android, and for Windows
    overhead  only with -Only: what the tools cost in a frame, absent, idle, with metrics, with the panel and recording. Run it with nothing else going on.
  The phone side needs a device: tests/devtools-android.ps1.
  -Pictures <folder> keeps the pictures of the windows. Exit codes: 0 all passed, 1 a check failed, 2 no Godot.
.EXAMPLE
  pwsh -File tests/devtools.ps1
  pwsh -File tests/devtools.ps1 -Only install -Keep
#>
#Requires -Version 7.5
param([string]$Only = '', [string]$Pictures = '', [switch]$Keep)

$ErrorActionPreference = 'Stop'
$kit = (Resolve-Path "$PSScriptRoot\..").Path
. "$kit\scripts\godot-path.ps1"
. "$kit\scripts\bounded-process.ps1"
$godot = Find-Godot ''
if (-not $godot) { Write-Output 'CANNOT RUN: Godot not found.'; exit 2 }
$shell = (Get-Process -Id $PID).Path
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$groups = 'engine', 'window', 'install', 'swap', 'play', 'proof', 'verdicts', 'release', 'starters'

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
# In a type, a game's class_name wins over a script's own constant, and an inner class can't share its name. So the addon's names start with Dev, and this gives the game classes with the plain names.
function Add-PlainNames([string]$Project) {
	$text = (Get-ChildItem "$kit\addons\godotkit_devtools" -Recurse -Filter *.gd | Get-Content -Raw) -join "`n"
	$own = @([regex]::Matches($text, '(?m)^(?:const (?=\w+ := preload)|class )(\w+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
	Assert 'every script and class of the addon has a name that starts with Dev' ($own.Count -gt 10 -and -not ($own -cnotmatch '^Dev[A-Z]')) ($own -join ', ')
	[void](New-Item -ItemType Directory "$Project\names")
	foreach ($name in $own -creplace '^Dev', '') { Set-Content "$Project\names\$($name.ToLower()).gd" "class_name $name`nextends Node" }
}
function Use-UserFolder([string]$Name) { $env:APPDATA = "$root\user $Name"; [void](New-Item -ItemType Directory -Force $env:APPDATA) }
function Get-Tree([string]$Folder) { (Get-ChildItem -LiteralPath $Folder -Recurse -File -Force | Where-Object FullName -notmatch '\\\.godot\\' | Sort-Object FullName | ForEach-Object { "$($_.FullName.Substring($Folder.Length)) $((Get-FileHash -LiteralPath $_.FullName).Hash)" }) -join "`n" }
function Start-Godot([string[]]$With, [string]$Log) { return Start-Process $godot (($With | ForEach-Object { ConvertTo-Argument $_ }) -join ' ') -PassThru -WindowStyle Hidden -RedirectStandardOutput $Log -RedirectStandardError "$Log.err" }
# Prints the checks of a script that ran in Godot, and counts them. Errors that the engine reports are failures, except those that the test makes itself.
function Read-Checks([string]$Title, $Process, [string]$Log, [int]$Seconds = 90) {
	if (-not $Process.WaitForExit($Seconds * 1000)) { & taskkill.exe /T /F /PID $Process.Id 2>&1 | Out-Null; Assert "$Title ended" $false "not within $Seconds s"; return }
	$text = [IO.File]::ReadAllText($Log) + [IO.File]::ReadAllText("$Log.err")
	foreach ($line in $text -split '\r?\n' | Where-Object { $_ -match '^(PASS|FAIL) ' }) { $script:done++; if ($line -like 'FAIL*') { $script:bad++ }; Write-Output "$($line.Substring(0, 5))$Title, $($line.Substring(5))" }
	$errors = @([regex]::Matches($text, '(?m)^(SCRIPT |USER )?ERROR: .*') | ForEach-Object Value | Where-Object { $_ -notmatch "of the test|didn't report it through command|check (odd|rule)( isn't used|:)|JSON-compliant|type prefix is not recognized|Invalid type|dict\.has" })
	Assert "$Title ran to its end without engine errors" ($Process.ExitCode -eq 0 -and $text -match '(?m)^CHECKED \d+, 0 wrong' -and -not $errors) (($errors + ($text -split '\r?\n' | Select-Object -Last 3)) -join "`n")
}

try {
	switch ($Only) {
		'engine' {
			$project = New-Fixture 'game'
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
			Add-PlainNames $project
			$import = Start-Godot @('--headless', '--path', $project, '--import') "$root\import.log"; $import.WaitForExit()
			Assert 'the addon imports without errors or warnings' ((Get-Content "$root\import.log", "$root\import.log.err" -Raw) -join '' -cnotmatch '(^|\W)(ERROR|WARNING):') ((Get-Content "$root\import.log", "$root\import.log.err" -Raw) -join '')
			$parts = 'values', 'presets', 'metrics', 'bench', 'scenarios', 'recording', 'payloads', 'replay', 'evidence', 'captures', 'retention'
			$running = foreach ($part in $parts) { Use-UserFolder $part; Start-Godot @('--headless', '--no-header', '--path', $project, '--script', "$kit\tests\devtools\checks.gd", '--', "--part=$part") "$root\$part.log" }
			for ($i = 0; $i -lt $parts.Count; $i++) { Read-Checks $parts[$i] $running[$i] "$root\$($parts[$i]).log" }
		}
		'window' {
			$project = New-Fixture 'game'
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
			Add-PlainNames $project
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

			$aged = New-Fixture 'aged'; [void](Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Install')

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
		'swap' {
			Use-UserFolder 'swap'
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
			# The same script, but it dies right after a certain step, as in a power failure
			function Invoke-Dying([string]$After, [string[]]$With) {
				$file = "$old\scripts\devtools.ps1"; $text = [IO.File]::ReadAllText("$kit\scripts\devtools.ps1")
				if ($text.IndexOf($After) -lt 0) { throw "devtools.ps1 has no '$After'" }
				[IO.File]::WriteAllText($file, $text.Replace($After, "$After; [Diagnostics.Process]::GetCurrentProcess().Kill()"))
				& $shell -NoProfile -File $file @With | Out-Null
			}
			$aside = '[IO.Directory]::Move($here, "$swap\old"); $aside = $true'
			$addon = "$aged\addons\godotkit_devtools"
			$whole = Get-Tree $addon
			Remove-Item "$old\addons\godotkit_devtools\gone.gd"
			Invoke-Dying $aside '-Project', $aged, '-Update'
			Assert 'cut off in the middle of an update: the addon is gone, and status says so' (-not (Test-Path $addon) -and (Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 1 -and $out -match 'interrupted') $out
			Assert '  and the next run puts it right' ((Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Update') -eq 0 -and $out -match 'Put the addon back' -and (Get-Tree $addon) -eq $whole -and (Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 0 -and -not (Get-ChildItem "$aged\addons" -Force -Filter '.godotkit*')) $out
			Invoke-Dying '$placed = $true' '-Project', $aged, '-Update'
			Assert 'cut off after the swap: the new version stays, and what is left over goes' ((Test-Path "$addon\plugin.cfg") -and @(Get-ChildItem "$aged\addons" -Force -Filter '.godotkit*').Count -eq 1 -and (Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Update') -eq 0 -and (Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 0 -and -not (Get-ChildItem "$aged\addons" -Force -Filter '.godotkit*')) $out
			Rename-Item $addon '.godotkit_devtools.old-abcdefgh.ijk'
			Assert 'cut off by 2.5.0, whose folder says nothing about itself: put back, if no file in it was changed' ((Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Install') -eq 0 -and $out -match 'Put the addon back' -and (Get-Tree $addon) -eq $whole) $out

			# Things with such names that aren't ours
			$id = 'a' * 32
			$foreign = [ordered]@{ "$aged\project.godot.godotkit-new" = 'mine'; "$aged\addons\.godotkit_devtools.old-notes\mine.txt" = 'mine'; "$aged\addons\.godotkit_devtools.new-idea\mine.txt" = 'mine'; "$aged\addons\.godotkit_devtools.swap-$id\mine.txt" = 'no swap.json'
				"$aged\addons\.godotkit_devtools.swap-$('b' * 32)\swap.json" = "{`"kind`": `"godotkit.devtools.swap`", `"id`": `"$id`", `"state`": `"open`"}"; "$aged\addons\.godotkit_devtools.swap-$('c' * 32)\swap.json" = "{`"kind`": `"godotkit.devtools.swap`", `"id`": `"$('c' * 32)`", `"state`": `"open`"}"; "$aged\addons\.godotkit_devtools.swap-$('c' * 32)\mine.txt" = 'beside a real swap.json' }
			foreach ($path in $foreign.Keys) { [void](New-Item -ItemType Directory -Force (Split-Path $path)); [IO.File]::WriteAllText($path, $foreign[$path]) }
			$kept = { @($foreign.Keys | Where-Object { -not (Test-Path -LiteralPath $_) -or [IO.File]::ReadAllText($_) -cne $foreign[$_] }).Count -eq 0 }
			Assert 'files and folders with such names that somebody else made: named, and left alone by status' ((Invoke-Kit 'devtools.ps1' '-Project', $aged) -eq 0 -and [regex]::Matches($out, '(?m)^NOTE beside').Count -eq 5 -and (& $kept)) $out
			Add-Content "$addon\clock.gd" '# mine'
			Assert '  by an update' ((Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Update', '-Force') -eq 0 -and [regex]::Matches($out, '(?m)^NOTE left alone').Count -eq 5 -and (& $kept)) $out
			Assert '  by a removal, and an installation, which edit project.godot' ((Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Remove') -eq 0 -and (& $kept) -and (Invoke-Kit 'devtools.ps1' '-Project', $aged, '-Install') -eq 0 -and (& $kept) -and (Get-Tree $addon) -eq $whole) $out
			foreach ($path in $foreign.Keys) { if (Test-Path -LiteralPath $path) { if ($path -like '*.txt' -or $path -like '*swap.json') { Remove-Item -LiteralPath (Split-Path $path) -Recurse } else { Remove-Item -LiteralPath $path } } }

			# A way back at the last step: project.godot can't be written
			$fresh = New-Fixture 'fresh'; $before = Get-Tree $fresh
			(Get-Item "$fresh\project.godot").IsReadOnly = $true
			$code = Invoke-Kit 'devtools.ps1' '-Project', $fresh, '-Install'
			(Get-Item "$fresh\project.godot").IsReadOnly = $false
			Assert 'an installation that can''t change project.godot leaves nothing behind' ($code -eq 2 -and $out -match 'as they were before' -and (Get-Tree $fresh) -eq $before) "$code $out"

			# Several at once
			$running = foreach ($n in 1..4) { Start-Process $shell ('-NoProfile', '-File', "`"$kit\scripts\devtools.ps1`"", '-Project', "`"$fresh`"", '-Install') -PassThru -WindowStyle Hidden -RedirectStandardOutput "$root\at once $n.txt" }
			$running | ForEach-Object { $_.WaitForExit() }
			Assert 'four installations at once: one does it, and all agree' (@($running | Where-Object ExitCode -ne 0).Count -eq 0 -and @(Select-String -Path "$root\at once *.txt" -Pattern ', already there').Count -eq 3 -and [regex]::Matches([IO.File]::ReadAllText("$fresh\project.godot"), 'GodotKitDevtools=').Count -eq 1 -and (Invoke-Kit 'devtools.ps1' '-Project', $fresh) -eq 0 -and -not (Get-ChildItem "$fresh\addons" -Force -Filter '.godotkit*')) ((Get-Content "$root\at once *.txt" -Raw) -join "`n")
		}
		'play' {
			Use-UserFolder 'play'
			$told = @(Select-String -Path "$kit\scripts\*.ps1", "$kit\tests\*.ps1" -Pattern '^#requires -version (.*)$')
			Assert 'every script that needs a PowerShell version names the same one, 7.5' ($told.Count -ge 14 -and -not ($told | Where-Object { $_.Matches[0].Groups[1].Value.Trim() -ne '7.5' })) "$told"
			# JSON
			. "$kit\scripts\devtools-data.ps1"
			$text = '{"time": "2026-12-23T16:19:07+02:00", "day": "2026-01-01", "id": "20261223-163703-838-7256", "big": 9007199254740993, "huge": 123456789012345678901234567890, "part": 0.1, "one": [7], "none": [], "deep": {"a": [[1, "2020-02-02"], {}], "A": null}, "yes": true, "ü": "ß"}'
			[IO.File]::WriteAllText("$root\some.json", $text)
			$read = Read-JsonFile "$root\some.json"
			Assert 'JSON: texts that look like dates stay texts' ($read.time -ceq '2026-12-23T16:19:07+02:00' -and $read.day -is [string] -and $read.id -is [string] -and $read.deep.a[0][1] -ceq '2020-02-02') "$($read.time)"
			Assert '  numbers keep every digit' ($read.big -is [long] -and "$($read.big) $($read.huge)" -eq '9007199254740993 123456789012345678901234567890' -and $read.part -eq 0.1)
			Assert '  lists of one and of none stay lists, and names differ by case' ($read.one -is [array] -and $read.one.Count -eq 1 -and $read.none -is [array] -and $read.none.Count -eq 0 -and $read.deep.a[1].Count -eq 0 -and $null -eq $read.deep.A -and $read.deep.Contains('A') -and $read.'ü' -ceq 'ß')
			Assert '  written again it is the same' (((ConvertTo-Json $read -Depth 9 -Compress) -replace '\s') -ceq ($text -replace '\s')) (ConvertTo-Json $read -Depth 9 -Compress)
			[IO.File]::WriteAllText("$root\bad.json", '{"a": ')
			Assert '  damaged and missing files give nothing' ($null -eq (Read-JsonFile "$root\bad.json") -and $null -eq (Read-JsonFile "$root\no.json"))
			& { function ConvertFrom-JsonText { throw [Management.Automation.ParameterBindingException]::new('no such switch') }; $said = try { [void](Read-JsonFile "$root\some.json"); '' } catch { $_.Exception.Message }; Assert '  but trouble with the shell isn''t taken for a damaged file' ($said -match 'no such switch') $said }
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
			# Measuring on this PC, in a window. Which verdict it gives depends on what else is running, so only that it is one, and what it is made of.
			foreach ($wrong in @('-Scenario', 'empty', '-Fps', '60'), @('-Measure'), @('-Scenario', 'empty', '-Measure', '-Headless'), @('-Scenario', 'empty', '-Measure', '-Seconds', 'x'), @('-Scenario', 'empty', '-Measure', '-Set', 'a b')) { Assert "refused: play $($wrong -join ' ')" ((Invoke-Kit 'play.ps1' (@('-Project', $project) + $wrong)) -eq 2 -and $out -match 'CANNOT RUN') $out }
			[IO.File]::WriteAllText("$project\.gamekit.json", '{"schemaVersion": 1, "engine": "godot", "dimension": "2d", "primaryPlatform": "windows", "targets": {"windows": {"targetFps": 30}}}')
			$code = Invoke-Kit 'play.ps1' '-Project', $project, '-Scenario', 'empty', '-Measure', '-Seconds', '5', '-Set', 'sim.fall_every=9', '-Json'
			$answer = try { $out | ConvertFrom-Json } catch { $null }
			Assert 'a scenario is measured in a window, at the frame rate of the profile' ($answer.verdict -in 'HOLDS', 'CLOSE', 'MISSES' -and $code -eq [int]($answer.verdict -ne 'HOLDS') -and $answer.target_fps -eq 30 -and $answer.seconds -ge 3 -and $answer.window[0] -gt 64) $out
			Assert '  and the same to read' ((Invoke-Kit 'play.ps1' '-Project', $project, '-Scenario', 'empty', '-Measure', '-Seconds', '4', '-Fps', '20') -in 0, 1 -and $out -match '(?m)^(HOLDS|CLOSE|MISSES) empty at 20 fps: .* worst second ' -and $out -match 'engine on this PC') $out
			# Errors count, however fast it ran. One from before the tools are there is only in the log
			$broken = New-Fixture 'loud'; [void](Invoke-Kit 'devtools.ps1' '-Project', $broken, '-Install'); [IO.File]::WriteAllText("$broken\loud.gd", "extends Node`nfunc _init() -> void:`n`tpush_error(`"loud on purpose`")`n")
			$text = [IO.File]::ReadAllText("$broken\project.godot"); [IO.File]::WriteAllText("$broken\project.godot", ($text -replace '(?m)^\[autoload\]\r?$', "[autoload]`n`nLoud=`"*res://loud.gd`""))
			Assert '  a game that reports errors meanwhile: not 0, and they are shown' ($text -match '(?m)^\[autoload\]' -and (Invoke-Kit 'play.ps1' '-Project', $broken, '-Scenario', 'empty', '-Measure', '-Seconds', '4', '-Fps', '10') -eq 1 -and $out -match 'loud on purpose') $out
			# Where Godot would make its folder there is a file, as in tests/platform.ps1
			$own = $env:APPDATA; $env:APPDATA = "$root\sealed"; [void](New-Item -ItemType Directory $env:APPDATA); [IO.File]::WriteAllText("$env:APPDATA\Godot", '')
			try { $sealed = @(foreach ($with in @('-Scenario', 'empty', '-Headless'), @('-Scenario', 'empty', '-Measure')) { (Invoke-Kit 'play.ps1' (@('-Project', $project) + $with)) -eq 2 -and $out -match 'outside the sandbox' }); $code = Invoke-Kit 'play.ps1' '-Project', $project, '-ListScenarios' } finally { $env:APPDATA = $own }
			Assert 'in a sandbox, where presets and captures would end up in another folder: 2, and to run it outside; the list of scenarios works' ($sealed -notcontains $false -and $code -eq 0) $out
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
		'verdicts' {
			Use-UserFolder 'verdicts'
			$project = New-Fixture 'game'
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $project, '-Install') -eq 0) $out
			$number = '"hash": func() -> int: return hash(sim.save()), '
			$check = 'tools.check("mass", {"get": sim.lost_grains})'
			function Edit-Text([string]$File, [string]$From, [string]$To) { $text = [IO.File]::ReadAllText($File); if (-not $text.Contains($From)) { throw "$File has no '$From'" }; [IO.File]::WriteAllText($File, $text.Replace($From, $To)) }
			Edit-Text "$project\sim.gd" 'const DEFECT := false' 'const DEFECT := true'
			# Two captures of the same failure: with a number for every tick, and with a checkpoint a second only
			$ids = @()
			foreach ($kind in 'full', 'sparse') {
				if ($kind -eq 'sparse') { Edit-Text "$project\devtools\adapter.gd" $number '' }
				$code = Invoke-Kit 'play.ps1' '-Project', $project, '-Scenario', 'two_drops', '-Headless', '-Json'
				$answer = $out | ConvertFrom-Json
				Assert "the failure is captured, $kind" ($code -eq 1 -and $answer.failure.tick -eq 362 -and $answer.capture.id) $out
				$ids += $answer.capture.id
			}
			Edit-Text "$project\devtools\adapter.gd" '"rate": 60' "$number`"rate`": 60"
			$user = $env:APPDATA
			$fix = { Edit-Text 'sim.gd' 'const DEFECT := true' 'const DEFECT := false' }
			$around = { Edit-Text 'sim.gd' "func _spawn(at: int) -> void:`n" "func _spawn(at: int) -> void:`n`tif tick == 361: return`n" }
			$no = { Edit-Text 'devtools/adapter.gd' $number '' }
			function Edit-Recording([scriptblock]$Do) { $file = "$capture\replay.json"; $data = Read-JsonFile $file; & $Do $data; [IO.File]::WriteAllText($file, (ConvertTo-Json $data -Depth 50 -Compress)) }
			. "$kit\scripts\devtools-data.ps1"
			$cases = @(
				@{ n = 'the correction'; do = $fix; v = 'fixed'; x = 0; t = 'up to tick 361, every tick compared' }
				@{ n = 'nothing changed'; do = {}; v = 'reproduced'; x = 1; t = 'fails again at tick 362' }
				@{ n = 'nothing changed, stopped one tick before'; do = {}; with = '-StopAtTick', '361'; v = 'same_so_far'; x = 0; t = 'Every tick agrees' }
				@{ n = 'the check taken out'; do = { Edit-Text 'devtools/adapter.gd' $check 'pass' }; v = 'inconclusive'; x = 1; t = "no check 'mass'" }
				@{ n = 'the check renamed'; do = { Edit-Text 'devtools/adapter.gd' '"mass"' '"weight"' }; v = 'other_failure|inconclusive'; x = 1; t = 'weight|no check' }
				@{ n = 'the check every 3 ticks'; do = { Edit-Text 'devtools/adapter.gd' $check $check.Replace('})', ', "every": 3})') }; v = 'inconclusive'; x = 1; t = 'only runs every 3 ticks' }
				@{ n = 'the check every 0 ticks'; do = { Edit-Text 'devtools/adapter.gd' $check $check.Replace('})', ', "every": 0})') }; v = 'inconclusive'; x = 1; t = "no check 'mass'" }
				@{ n = 'the check breaks off with an error'; do = { Edit-Text 'devtools/adapter.gd' $check 'tools.check("mass", {"get": func() -> String: return sim.nothing.more})' }; v = 'inconclusive'; x = 1; t = "'mass' can't run" }
				@{ n = 'the check always content'; do = { Edit-Text 'devtools/adapter.gd' $check 'tools.check("mass", {"get": func() -> String: return ""})' }; v = 'inconclusive'; x = 1; t = 'the check judges it differently' }
				@{ n = 'the first of the two drops avoided'; do = $around; v = 'inconclusive'; x = 1; t = 'another way before tick 362' }
				@{ n = 'the same, with checkpoints only'; do = { & $no; & $around }; sparse = $true; v = 'inconclusive'; x = 1; t = 'nothing was compared' }
				@{ n = 'the correction, with checkpoints only'; do = { & $no; & $fix }; sparse = $true; v = 'inconclusive'; x = 1; t = 'nothing was compared.*give the simulation a `hash`' }
				@{ n = 'the correction, and numbers that end early'; do = { & $fix; Edit-Recording { param($d) $d.tick_hashes.values = @($d.tick_hashes.values | Select-Object -First 100) } }; v = 'inconclusive'; x = 1; t = 'nothing was compared' }
				@{ n = 'the correction, and a recording that doesn''t name its code'; do = { & $fix; Edit-Recording { param($d) $d.code = @{} } }; v = 'inconclusive'; x = 1; t = 'unknown whether the code changed' }
				@{ n = 'the correction, and a tolerance'; do = { & $fix; Edit-Text 'devtools/adapter.gd' '"rate": 60' '"tolerance": 0.5, "rate": 60' }; v = 'incompatible'; x = 2; t = 'recorded with exact' }
				@{ n = 'the correction, and a warning'; do = { & $fix; Edit-Text 'sim.gd' "func step() -> void:`n" "func step() -> void:`n`tif tick == 200: push_warning(`"only a warning`")`n" }; v = 'fixed'; x = 0; t = 'holds there now' }
				@{ n = 'the correction, and an error at tick 200'; do = { & $fix; Edit-Text 'sim.gd' "func step() -> void:`n" "func step() -> void:`n`tif tick == 200: push_error(`"injected error`")`n" }; v = 'inconclusive'; x = 1; t = '1 error\(s\), the first: injected error' }
				@{ n = 'the correction, and a setting that is gone at tick 200'; do = { & $fix; Edit-Recording { param($d) $d.entries = @($d.entries | Where-Object { $_[0] -lt 200 }) + , @(200, 'value', 'gone.setting', 123) + @($d.entries | Where-Object { $_[0] -ge 200 }) } }; v = 'broke_off'; x = 2; t = 'for tick 200, failed: the setting gone\.setting' }
				@{ n = 'the correction, and an error after the answer'; do = { & $fix; Edit-Text 'devtools/adapter.gd' "func setup(tools: Object) -> void:`n" "func setup(tools: Object) -> void:`n`ttools.tree_exiting.connect(func() -> void: push_error(`"too late`"))`n" }; v = 'inconclusive'; x = 1; t = 'answer doesn''t know of.*FIXED' }
				@{ n = 'the correction, and a crash after the answer'; do = { & $fix; Edit-Text 'devtools/adapter.gd' "func setup(tools: Object) -> void:`n" "func setup(tools: Object) -> void:`n`ttools.tree_exiting.connect(func() -> void: OS.crash(`"in the test`"))`n" }; v = 'broke_off'; x = 2; t = 'then ended with exit code' }
				@{ n = 'a game that hangs'; do = { & $fix; Edit-Text 'sim.gd' "func step() -> void:`n" "func step() -> void:`n`tif tick == 200: OS.delay_msec(6000)`n" }; with = '-TimeoutSec', '3'; v = 'broke_off'; x = 2; t = 'longer than 3' }
			)
			# Each in a project and a user folder of its own, six at a time
			$waiting = [System.Collections.Generic.Queue[object]]::new()
			for ($i = 0; $i -lt $cases.Count; $i++) {
				$case = $cases[$i]
				$case.place = "$root\case $i"; $case.id = $ids[[int][bool]$case.sparse]
				Copy-Item $project $case.place -Recurse
				$case.user = "$root\user case $i"
				$capture = "$($case.user)\Godot\app_userdata\Devtools Fixture\devtools\captures\$($case.id)"
				[void](New-Item -ItemType Directory -Force (Split-Path $capture)); Copy-Item "$user\Godot\app_userdata\Devtools Fixture\devtools\captures\$($case.id)" $capture -Recurse
				Push-Location $case.place; [Environment]::CurrentDirectory = $case.place
				try { & $case.do } finally { Pop-Location; [Environment]::CurrentDirectory = $kit }
				$waiting.Enqueue($case)
			}
			$active = @()
			while ($waiting.Count -or $active) {
				$active = @($active | Where-Object { -not $_.process.HasExited })
				while ($waiting.Count -and $active.Count -lt 6) {
					$case = $waiting.Dequeue()
					$env:APPDATA = $case.user
					$with = @('-NoProfile', '-Command', "`"& '$kit\scripts\capture.ps1' -Project '$($case.place)' -Id $($case.id) -Replay -Json $($case.with -join ' ') > '$($case.place).json'; exit `$LASTEXITCODE`"")
					$case.process = Start-Process $shell $with -PassThru -WindowStyle Hidden; [void]$case.process.Handle
					$active += $case
				}
				Start-Sleep -Milliseconds 100
			}
			$env:APPDATA = $user
			foreach ($case in $cases) {
				$shown = [IO.File]::ReadAllText("$($case.place).json")
				$answer = try { ConvertFrom-JsonText $shown } catch { @{} }
				Assert "$($case.n): $($case.v), exit $($case.x). $($answer.text ?? $answer.error)" ($answer.verdict -match "^($($case.v))$" -and $case.process.ExitCode -eq $case.x -and $answer.exit -eq $case.x -and "$($answer.text) $($answer.error)" -match $case.t) "exit $($case.process.ExitCode) $shown"
				# What the engine itself said and ended with, where nothing happened after it
				$raw = if ($answer.log) { [regex]::Match([IO.File]::ReadAllText($answer.log), '(?m)^DEVTOOLS (.*)$').Groups[1].Value.Trim() }
				if ($raw -and -not $answer.engine_verdict) { $line = ConvertFrom-JsonText $raw; if ($line.verdict -cne $answer.verdict -or $line.exit -ne $answer.exit) { Assert '  the engine''s own line says the same' $false $raw } }
			}
			# As text it is the same
			foreach ($i in 0, 3, 16, 18) { $case = $cases[$i]; $env:APPDATA = $case.user; $code = Invoke-Kit 'capture.ps1' '-Project', $case.place, '-Id', $case.id, '-Replay'; Assert "  as text: $($case.n)" ($code -eq $case.x -and $out -cmatch "^$($case.v.ToUpper().Replace('_', ' ')): " -and $out -match $case.t) "$code $out" }
			$env:APPDATA = $cases[18].user
			Assert 'play.ps1 doesn''t overlook an error after the answer either' ((Invoke-Kit 'play.ps1' '-Project', $cases[18].place, '-Scenario', 'two_drops', '-Headless') -eq 1 -and $out -match 'too late') $out
			$env:APPDATA = $user
		}
		'overhead' {
			$with = New-Fixture 'with'
			Assert 'install' ((Invoke-Kit 'devtools.ps1' '-Project', $with, '-Install') -eq 0) $out
			$without = New-Fixture 'without'
			foreach ($project in $with, $without) { (Start-Godot @('--headless', '--path', $project, '--import') "$root\import.log").WaitForExit() }
			Use-UserFolder 'overhead'
			$results = foreach ($round in 1..3) {
				foreach ($state in 'absent', 'idle', 'metrics', 'panel', 'recording', 'recording hash', 'recording touch', 'recording large') {
					$log = "$root\$state $round.log"
					$process = Start-Godot (@('--no-header', '--path', $(if ($state -eq 'absent') { $without } else { $with }), '--resolution', '540x960', '--position', '-4000,-4000', '--script', "$kit\tests\devtools\overhead.gd", '--', "--state=$($state.Split(' ')[0])") + $(if ($state -match 'large') { '--cells=20000' } elseif ($state -match 'hash') { '--hash' } elseif ($state -match 'touch') { '--touch' })) $log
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
			Assert 'every state was measured three times' (@($results).Count -eq 24)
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
			Assert 'a Windows game with -DevTools is made' ((Invoke-Kit 'new-game.ps1' '-Project', "$root\pc", '-Platform', 'Windows', '-Dimension', '3D', '-DevTools') -eq 0 -and (Test-Path "$root\pc\devtools\adapter.gd")) $out
			Assert '  imports, loads and runs' ((Invoke-Kit 'verify.ps1' '-Project', "$root\pc", '-Mode', 'Quick') -eq 0) $out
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
