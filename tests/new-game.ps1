<#
.SYNOPSIS
  Regression tests for scripts/new-game.ps1: makes games for Windows, Android and both in the temp folder, checks the files, the refusals, and
  runs verify on them with no test, a passing test and a failing one. Takes about a minute.
.DESCRIPTION
  Works on a copy of the kit, so it also shows that a moved kit writes its own path. The optional extras run against
  stand-ins: it registers nothing and never starts the real mcp-setup.ps1 or claude.
  Exit codes: 0 all passed, 1 a check failed, 2 no Godot.
.EXAMPLE
  pwsh -File tests/new-game.ps1
#>
#Requires -Version 7.5
param([switch]$Keep)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\scripts\godot-path.ps1"
if (-not (Find-Godot '')) { Write-Output 'CANNOT RUN: Godot not found.'; exit 2 }
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$ownConfig = $env:CLAUDE_CONFIG_DIR  # what is registered on this PC must not matter
$shell = (Get-Process -Id $PID).Path
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit new games $PID"
$kit = "$root\moved kit"
$env:CLAUDE_CONFIG_DIR = "$root\no claude"
$script:bad = 0
function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { Write-Output "$(if ($Ok) { 'PASS' } else { 'FAIL' }) $What"; if (-not $Ok) { $script:bad++; if ($Shown) { Write-Output "    $Shown" } } }
function New-Game([string[]]$With) { $script:out = @(& $shell -NoProfile -File "$kit\scripts\new-game.ps1" @With 2>&1 | ForEach-Object { "$_" }) -join "`n"; return $LASTEXITCODE }

try {
	New-Item -ItemType Directory $kit | Out-Null
	Copy-Item "$PSScriptRoot\..\scripts", "$PSScriptRoot\..\templates", "$PSScriptRoot\..\addons", "$PSScriptRoot\..\.claude-plugin" $kit -Recurse
	# Things a template folder can pick up when someone opens it in Godot. None may reach a game, except a valid .uid.
	$junk = "$kit\templates\game-project"
	New-Item -ItemType Directory "$junk\.godot" | Out-Null
	foreach ($file in '.godot\cache.bin', 'gone.gd.uid', '.claude\settings.local.json', 'my.keystore', '.mcp.json', 'kept.gd', 'kept.gd.uid') { Set-Content "$junk\$file" '# x' }
	Set-Content "$kit\scripts\mcp-setup.ps1" "'editor stand-in'; exit 1"
	New-Item -ItemType Directory "$root\bin" | Out-Null
	Set-Content "$root\bin\claude.cmd" "@echo off`r`necho claude %*>>`"$root\claude.txt`"`r`nexit /b 0"

	$plain = "$root\Default Game"
	Assert 'a package name alone still means an Android game, 2D and portrait, named after its folder' ((New-Game '-Project', $plain, '-PackageId', 'com.godotkit.plain') -eq 0 -and $out -match 'Android, 2D.*portrait') $out
	$text = Get-Content "$plain\project.godot" -Raw
	# What 2.10.0 wrote, before there were platforms
	$was = "$PSScriptRoot\fixtures\project-2.10.0.godot"
	Assert '  the same project.godot as 2.10.0 made' (([IO.File]::ReadAllText($was).Replace("`r`n", "`n").Replace('<Game name>', 'Default Game')) -ceq $text) $text
	Assert '  package id, and the launcher names the moved kit' ((Get-Content "$plain\export_presets.cfg" -Raw) -match 'unique_name="com.godotkit.plain"' -and (Get-Content "$plain\godotkit.ps1" -Raw).Contains("`$development = '$kit'") -and
		(Get-Content "$plain\.claude\settings.json" -Raw | ConvertFrom-Json).extraKnownMarketplaces.godotkit.source.path -eq $kit)
	$files = @(Get-ChildItem $plain -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($plain.Length + 1) })
	Assert '  hidden files there, no caches, secrets or orphaned .uid' ('.gitignore' -in $files -and '.claude\settings.json' -in $files -and '.codex\config.toml' -in $files -and '.gamekit.json' -in $files -and 'kept.gd.uid' -in $files -and -not ($files -match 'cache\.bin|gone|local\.json|keystore|mcp\.json|gitignore\.txt')) ($files -join ', ')
	# The same instructions for both agents
	$rules = Get-Content "$plain\AGENTS.md" -Raw; $claude = Get-Content "$plain\CLAUDE.md"
	Assert '  CLAUDE.md takes in AGENTS.md and repeats nothing of it' ($claude[0] -ceq '@AGENTS.md' -and -not ($claude | Where-Object { $_.Length -gt 40 -and $rules.Contains($_) }) -and $rules -match 'Made for \*\*Android\*\*, 2D\.' -and $rules -match 'A Godot 4\.8 project' -and $rules -match 'other engines, such as Unity') ($claude -join "`n")
	Assert '  AGENTS.md is for any agent, small enough for Codex, and names no folder of the kit' ($rules -notmatch 'Claude|Codex|\.claude|Plan Mode|/code-review' -and $rules.Length -lt 16000 -and -not $rules.Contains($root) -and $rules -notmatch '(?m)^\{') $rules

	# A skill that a game's instructions don't name hardly ever starts
	$repo = Split-Path $PSScriptRoot; $skills = @((Get-ChildItem "$repo\skills" -Directory).Name); $readme = Get-Content "$repo\README.md" -Raw; $guide = Get-Content "$repo\docs\guide.html" -Raw
	$lost = @($skills | Where-Object { $rules -notmatch "(?m)^- .+``godotkit:$_``\r?$" -or $readme -notmatch "(?m)^\| ``$_`` \|" -or $guide -notmatch "<td><code>/godotkit:$_</code></td>" })
	Assert '  every skill of the kit is in its AGENTS.md, the README and the guide' ($skills.Count -gt 0 -and -not $lost) ($lost -join ', ')
	$words = @([regex]::Matches($readme, '(?m)^(\w+) skills for|see the (\w+) skills') | ForEach-Object { $_.Groups[1].Value + $_.Groups[2].Value })
	Assert '  and the README counts them right' ($words.Count -eq 2 -and -not ($words | Where-Object { $_ -ne ('zero one two three four five six seven eight nine ten eleven twelve' -split ' ')[$skills.Count] })) ($words -join ', ')
	$scripts = @([regex]::Matches($rules, 'godotkit\.ps1 ([a-z][a-z-]*)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
	Assert '  every script it names exists' ($scripts.Count -ge 4 -and -not ($scripts | Where-Object { -not (Test-Path "$repo\scripts\$_.ps1") })) ($scripts -join ', ')

	# Windows, with nothing of Android
	$pc2 = "$root\PC Flat"; $pc3 = "$root\PC Solid"
	Assert 'Windows 2D, without a package name' ((New-Game '-Project', $pc2, '-Platform', 'Windows', '-Dimension', '2D') -eq 0 -and $out -match 'Windows, 2D') $out
	Assert 'Windows 3D' ((New-Game '-Project', $pc3, '-Platform', 'Windows', '-Dimension', '3D') -eq 0 -and (Get-Content "$pc3\main.tscn" -Raw) -match 'type="Node3D"') $out
	foreach ($game in @($pc2, 'GL Compatibility', 'gl_compatibility'), @($pc3, 'Forward Plus', '')) {
		$text = Get-Content "$($game[0])\project.godot" -Raw; $leaf = Split-Path $game[0] -Leaf
		Assert "  ${leaf}: 1920x1080 in a window of 1280x720, renderer $($game[1])" ($text -match 'viewport_width=1920' -and $text -match 'window_width_override=1280' -and $text.Contains("`"4.8`", `"$($game[1])`"") -and [bool]$game[2] -eq ($text -match "rendering_method=`"$($game[2])`"") -and $text -notmatch 'orientation|etc2') $text
		$json = Get-Content "$($game[0])\.gamekit.json" -Raw | ConvertFrom-Json; $rules = Get-Content "$($game[0])\AGENTS.md" -Raw
		Assert '  its profile, preset and instructions are for Windows only' ($json.primaryPlatform -eq 'windows' -and @($json.targets.PSObject.Properties.Name) -join ',' -eq 'windows' -and (Get-Content "$($game[0])\export_presets.cfg" -Raw) -match 'platform="Windows Desktop"' -and $rules -match 'Made for \*\*Windows\*\*, \dD' -and $rules -match 'windows-test')
		$named = @(Get-ChildItem $game[0] -Recurse -File -Force | Where-Object { $_.Name -notin '.gitignore', 'settings.json' -and [IO.File]::ReadAllText($_.FullName) -match 'android|touch|phone' }); Assert '  and no file speaks of Android or touch' (-not $named) ($named.FullName -join ', ')
	}
	# Android by name, the same as by template
	$phone = "$root\Phone Game"
	Assert 'Android by name' ((New-Game '-Project', $phone, '-Platform', 'Android', '-Dimension', '2D', '-Orientation', 'Portrait', '-PackageId', 'com.godotkit.plain') -eq 0) $out
	$same = 'project.godot', 'export_presets.cfg', '.gamekit.json', 'AGENTS.md', 'main.tscn' | Where-Object { (Get-Content "$plain\$_" -Raw).Replace('Default Game', 'Phone Game') -cne (Get-Content "$phone\$_" -Raw) }
	Assert '  the same game as from the old command' (-not $same) ($same -join ', ')
	foreach ($case in @('2D', 'Landscape', '2d-landscape', 0), @('3D', 'Landscape', '3d-mobile', 0), @('3D', 'Portrait', '', 1)) {
		$new = "$root\Phone $($case[0]) $($case[1])"
		$code = New-Game '-Project', $new, '-Platform', 'android', '-Dimension', $case[0], '-Orientation', $case[1], '-PackageId', 'com.godotkit.shape'
		$text = Get-Content "$new\project.godot" -Raw
		Assert "Android $($case[0]) $($case[1])" ($code -eq 0 -and $text -match "orientation=$($case[3])" -and $text -match "viewport_width=$(if ($case[3]) { 720 } else { 1280 })\D" -and $text -match 'rendering_method="mobile"' -and $text -match 'etc2_astc=true' -and [bool]((Get-Content "$new\main.tscn" -Raw) -match 'Node3D') -eq ($case[0] -eq '3D')) $out
		if ($case[2]) { $old = "$new old"; Assert "  the same as -Template $($case[2])" ((New-Game '-Project', $old, '-Name', (Split-Path $new -Leaf), '-Template', $case[2], '-PackageId', 'com.godotkit.shape') -eq 0 -and -not (Compare-Object (Get-ChildItem $new -Recurse -File -Force | Get-FileHash).Hash (Get-ChildItem $old -Recurse -File -Force | Get-FileHash).Hash)) $out }
	}
	# Both, one of them first
	$both = "$root\Both Game"
	Assert 'Windows first, and Android' ((New-Game '-Project', $both, '-Platform', 'Windows', '-Targets', 'Windows,Android', '-Dimension', '3D', '-PackageId', 'com.godotkit.both') -eq 0 -and $out -match 'Windows first, also Android') $out
	$text = Get-Content "$both\project.godot" -Raw; $presets = Get-Content "$both\export_presets.cfg" -Raw; $rules = Get-Content "$both\AGENTS.md" -Raw
	Assert '  the window of a Windows game, with what Android needs beside it, and a preset for each' ($text -match 'viewport_width=1920' -and $text -match 'orientation=0' -and $text -match 'etc2_astc=true' -and $text -notmatch 'rendering_method' -and $presets -match '(?s)\[preset\.0\].*Windows Desktop.*\[preset\.1\].*platform="Android".*\[preset\.1\.options\]')
	Assert '  instructions for both, and which one decides' ($rules -match 'Made for \*\*Windows\*\*, also for Android, 3D' -and $rules -match 'windows-test' -and $rules -match 'android-test' -and $rules -match 'The first platform sets the design' -and $rules -notmatch 'Bring in nothing for other platforms')

	# Never guessed, never contradictory
	$refusals = [ordered]@{
		'nothing about the platform' = @(@(), '-Platform Windows or Android'); 'only a dimension' = @(@('-Dimension', '3D'), '-Platform Windows or Android'); 'no dimension' = @(@('-Platform', 'Windows'), '2D or a 3D'); 'an unknown platform' = @(@('-Platform', 'iOS', '-Dimension', '2D'), "'iOS' isn't supported")
		'Android without a package name' = @(@('-Platform', 'Android', '-Dimension', '2D'), 'PackageId'); 'Windows with a package name' = @(@('-Platform', 'Windows', '-Dimension', '2D', '-PackageId', 'com.a.b'), 'Windows only'); 'Windows with an orientation' = @(@('-Platform', 'Windows', '-Dimension', '2D', '-Orientation', 'Portrait'), 'for Android')
		'a first platform that is no target' = @(@('-Platform', 'Windows', '-Targets', 'Android', '-Dimension', '2D', '-PackageId', 'com.a.b'), 'must be one of the targets'); 'two targets and none first' = @(@('-Targets', 'Windows,Android', '-Dimension', '2D', '-PackageId', 'com.a.b'), 'which one comes first')
		'a template that says otherwise' = @(@('-Template', '2d-portrait', '-Platform', 'Windows', '-PackageId', 'com.a.b'), 'Leave out -Template'); 'an unknown target' = @(@('-Platform', 'Windows', '-Targets', 'Windows,Web', '-Dimension', '2D'), "'web'")
	}
	foreach ($id in 'game', 'com.1abc.game', 'com.my-game', 'com.new.game', 'com..x', 'com.example.mygame"') { $refusals["package id '$id'"] = @(@('-PackageId', $id), "'$id'") }
	$refusals.Keys | ForEach-Object -ThrottleLimit 6 -Parallel {
		$one = ($using:refusals)[$_]; $with = $one[0]; $new = "$using:root\bad $([guid]::NewGuid())"
		$said = @(& $using:shell -NoProfile -File "$using:kit\scripts\new-game.ps1" -Project $new @with 2>&1 | ForEach-Object { "$_" }) -join "`n"
		[pscustomobject]@{ name = $_; ok = $LASTEXITCODE -eq 2 -and $said -match [regex]::Escape($one[1]) -and -not (Test-Path $new); said = $said }
	} | Sort-Object name | ForEach-Object { Assert "refused: $($_.name)" $_.ok $_.said }

	$stamp = "$plain\sentinel.txt"; Set-Content $stamp 'mine'
	$before = (Get-ChildItem $plain -Recurse -File -Force | Get-FileHash).Hash -join ''
	Assert 'second run refused, nothing touched' ((New-Game '-Project', $plain, '-PackageId', 'com.godotkit.other') -eq 2 -and ((Get-ChildItem $plain -Recurse -File -Force | Get-FileHash).Hash -join '') -eq $before) $out
	Assert 'unknown template refused' ((New-Game '-Project', "$root\bad", '-PackageId', 'com.a.b', '-Template', '4d') -eq 2 -and -not (Test-Path "$root\bad")) $out
	Assert 'inside another project refused' ((New-Game '-Project', "$plain\sub", '-PackageId', 'com.a.b') -eq 2 -and -not (Test-Path "$plain\sub")) $out
	Assert 'inside the kit refused' ((New-Game '-Project', "$kit\sub", '-PackageId', 'com.a.b') -eq 2) $out

	$wide = "$root\Wide Game"; New-Item -ItemType Directory $wide | Out-Null
	$path = $env:PATH; $env:PATH = "$root\bin;$path"
	try { $code = New-Game '-Project', $wide, '-Name', 'Say "Hi" \ & $1', '-PackageId', 'com.godotkit.wide', '-Template', '2d-landscape', '-Git', '-Plugin', '-Codex', '-Editor' } finally { $env:PATH = $path }
	Assert 'empty folder accepted; a failing extra keeps the game and says how to repeat it' ($code -eq 1 -and (Test-Path "$wide\project.godot") -and (Test-Path "$wide\.git") -and $out -match 'FAILED: editor connection.*mcp-setup' -and $out -match 'Done: GodotKit skills') $out
	$link = Get-Item "$wide\.agents\skills\godotkit" -Force -ErrorAction Ignore
	Assert '  -Codex links this copy of the kit, turns the installed skills off here, and Git ignores the link' ($link.LinkType -eq 'Junction' -and $link.Target -eq $kit -and (Get-Content "$wide\.codex\config.toml" -Raw) -match 'enabled = false' -and -not (git -C $wide status --porcelain --untracked-files=all | Select-String '\.agents')) $out
	Assert '  plugin commands use project scope' ((Get-Content "$root\claude.txt" -Raw) -match 'marketplace add .*moved kit.* --scope project' -and (Get-Content "$root\claude.txt" -Raw) -match 'install godotkit@godotkit --scope project')
	Assert '  code intelligence only when asked for' ((Get-Content "$root\claude.txt" -Raw) -notmatch 'godotkit-gdscript' -and $out -notmatch 'code intelligence') $out
	# Another copy of the kit is registered as the marketplace, so the setup refuses. The setup itself: tests/intelligence.ps1
	New-Item -ItemType Directory "$env:CLAUDE_CONFIG_DIR\plugins" | Out-Null; $registered = "$env:CLAUDE_CONFIG_DIR\plugins\known_marketplaces.json"
	ConvertTo-Json @{ godotkit = @{ source = @{ source = 'directory'; path = "$root\other kit" }; installLocation = "$root\other kit" } } -Depth 5 | Set-Content $registered
	$known = "$root\Known Game"; $own = $env:LOCALAPPDATA; $env:PATH = "$root\bin;$path"; $env:LOCALAPPDATA = "$root\local"
	try { $code = New-Game '-Project', $known, '-PackageId', 'com.godotkit.known', '-Intelligence' } finally { $env:PATH = $path; $env:LOCALAPPDATA = $own }
	Assert '  -Intelligence that did not take: exit 1, the game stays, and the command to repeat it' ($code -eq 1 -and (Test-Path "$known\project.godot") -and $out -match 'not this kit' -and $out -match 'FAILED: code intelligence.*godotkit\.ps1 intelligence -Mode Setup -Feature gdscript') $out; Remove-Item $registered
	# The released kit is the marketplace's clone. Its games follow the marketplace. $HOME of the script is a stand-in too.
	$person = "$root\my home"; $config = "$person\.claude"; $clone = "$config\plugins\marketplaces\godotkit"; $cache = "$config\plugins\cache\godotkit\godotkit\2.7.0"; $away = "$root\claude elsewhere"
	foreach ($to in $clone, $cache, "$away\plugins\marketplaces\godotkit") { New-Item -ItemType Directory $to | Out-Null; Copy-Item "$kit\scripts", "$kit\templates", "$kit\addons", "$kit\.claude-plugin" $to -Recurse }
	function New-Released([string]$From, [string]$Folder, [string]$ConfigDir) {
		$was = $env:PATH, $env:CLAUDE_CONFIG_DIR, $env:USERPROFILE; Remove-Item "$root\claude.txt" -ErrorAction Ignore
		$env:PATH = "$root\bin;$env:PATH"; $env:CLAUDE_CONFIG_DIR = $ConfigDir; $env:USERPROFILE = $person
		try { $script:out = @(& $shell -NoProfile -File "$From\scripts\new-game.ps1" -Project $Folder -PackageId com.godotkit.released -Plugin 2>&1 | ForEach-Object { "$_" }) -join "`n"; $script:code = $LASTEXITCODE } finally { $env:PATH, $env:CLAUDE_CONFIG_DIR, $env:USERPROFILE = $was }
		$script:market = (Get-Content "$Folder\.claude\settings.json" -Raw | ConvertFrom-Json).extraKnownMarketplaces.godotkit
		$script:text = Get-Content "$Folder\godotkit.ps1" -Raw; $script:calls = Get-Content "$root\claude.txt" -Raw
	}
	function Test-Channel { return $code -eq 0 -and $market.source.source -eq 'github' -and $market.source.ref -eq 'release' -and $market.autoUpdate -eq $true -and $calls -match 'install godotkit@godotkit --scope project' -and $calls -notmatch 'marketplace add' }
	New-Released $clone "$root\Released Game" ''
	Assert 'from the released kit: follows the release branch, which is not added again as a folder' ((Test-Channel) -and $out -notmatch 'Note: this game uses') "$out $calls"
	function Test-Launcher([string]$Folder, [string]$ConfigDir, [string]$CodexDir = "$root\no codex") {
		$was = $env:CLAUDE_CONFIG_DIR, $env:USERPROFILE, $env:CODEX_HOME; $env:CLAUDE_CONFIG_DIR = $ConfigDir; $env:USERPROFILE = $person; $env:CODEX_HOME = $CodexDir
		try { $script:out = @(& $shell -NoProfile -File "$Folder\godotkit.ps1" no-such-script 2>&1 | ForEach-Object { "$_" }) -join "`n"; return $LASTEXITCODE } finally { $env:CLAUDE_CONFIG_DIR, $env:USERPROFILE, $env:CODEX_HOME = $was }
	}
	Assert '  nothing in it names a folder of this PC, and it finds the clone' ($text.Contains("`$development = ''") -and -not ((Get-ChildItem "$root\Released Game" -Recurse -File -Force | Where-Object { [IO.File]::ReadAllText($_.FullName).Contains($root) })) -and (Test-Launcher "$root\Released Game" '') -eq 2 -and $out.Contains("in $clone.")) $out
	Assert '  Codex takes the installed skills there' ((Get-Content "$root\Released Game\.codex\config.toml" -Raw) -match '(?m)^enabled = true')
	New-Released $cache "$root\Skill Game" ''
	Assert 'from an installed plugin, as a skill runs it: the same, and no folder of one version' ((Test-Channel) -and $text.Contains("`$development = ''") -and -not ((Get-ChildItem "$root\Skill Game" -Recurse -File -Force | Where-Object { [IO.File]::ReadAllText($_.FullName) -match 'plugins.cache.godotkit.godotkit.\d' }))) "$out $calls"
	New-Released "$away\plugins\marketplaces\godotkit" "$root\Away Game" $away.Replace('\', '/')
	Assert 'Claude settings elsewhere, with forward slashes: the kit that is really there' ((Test-Channel) -and (Test-Launcher "$root\Away Game" $away.Replace('\', '/')) -eq 2 -and $out.Replace('/', '\').Contains("in $away\plugins\marketplaces\godotkit.")) "$out $calls"
	ConvertTo-Json @{ godotkit = @{ source = @{ source = 'github'; repo = 'x/y'; ref = 'release' }; installLocation = $clone } } -Depth 5 | Set-Content "$config\plugins\known_marketplaces.json"
	New-Released $kit "$root\Trial Game" ''
	Assert 'from another copy, with the released one registered: that stays, for all other games' ((Test-Channel) -and $text.Contains("`$development = '$kit'") -and $out -match 'skills are the released ones.*--plugin-dir') "$out $calls"
	$deep = "$root\Deep Game"
	Assert '3d-mobile created, with its own scene' ((New-Game '-Project', $deep, '-PackageId', 'com.godotkit.deep', '-Template', '3d-mobile') -eq 0 -and (Get-Content "$deep\main.tscn" -Raw) -match 'type="Node3D"') $out
	foreach ($dir in $wide, $deep) { $text = Get-Content "$dir\project.godot" -Raw; Assert "  $(Split-Path $dir -Leaf): 1280x720, landscape" ($text -match 'viewport_width=1280' -and $text -match 'viewport_height=720' -and $text -match 'orientation=0') }
	Assert '  special characters in the name survive' ((Get-Content "$wide\project.godot" -Raw).Contains('config/name="Say \"Hi\" \\ & $1"'))

	# A folder that happens to have the staging name of an older version belongs to someone else. Run inside this process, so that $PID is known.
	$mine = "$root\Taken Game.new-$PID"; New-Item -ItemType Directory $mine | Out-Null; Set-Content "$mine\mine.txt" 'mine'
	$out = @(& "$kit\scripts\new-game.ps1" -Project "$root\Taken Game" -PackageId com.godotkit.taken) -join "`n"
	Assert 'a folder with a staging-like name is left alone' ($LASTEXITCODE -eq 0 -and (Test-Path "$mine\mine.txt") -and @(Get-ChildItem $mine -Force).Count -eq 1 -and (Test-Path "$root\Taken Game\project.godot") -and -not (Test-Path "$root\Taken Game\mine.txt")) $out
	Remove-Item $mine -Recurse -ErrorAction Ignore
	Assert 'brackets in the path' ((New-Game '-Project', "$root\Game [1]", '-PackageId', 'com.godotkit.one') -eq 0 -and (Test-Path -LiteralPath "$root\Game [1]\test\harness.gd")) $out

	$given = "$root\Given [2]"; [void][IO.Directory]::CreateDirectory($given)
	Assert '  also when the folder exists' ((New-Game '-Project', $given, '-PackageId', 'com.godotkit.two') -eq 0 -and (Test-Path -LiteralPath "$given\test\harness.gd")) $out

	# Folders can be made here but files can't, so the last step stops halfway
	$locked = "$root\Locked Game"; New-Item -ItemType Directory $locked | Out-Null
	icacls $locked /deny "*$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value):(WD)" | Out-Null
	try { $code = New-Game '-Project', $locked, '-PackageId', 'com.godotkit.locked' } finally { icacls $locked /reset | Out-Null }
	Assert 'a move that stops halfway leaves the folder empty' ($code -eq 2 -and (Test-Path $locked) -and -not (Get-ChildItem $locked -Force)) "$code $out $(Get-ChildItem $locked -Force -Name)"

	$overlay = "$kit\templates\overlays\3d"
	Rename-Item "$overlay\main.tscn" 'main.bak'
	Assert '3d-mobile refused when its scene is missing' ((New-Game '-Project', "$root\bad", '-PackageId', 'com.a.b', '-Template', '3d-mobile') -eq 2 -and $out -match 'incomplete.*main\.tscn' -and -not (Test-Path "$root\bad")) $out
	Rename-Item $overlay 'gone'
	Assert '  and when its whole folder is' ((New-Game '-Project', "$root\bad2", '-PackageId', 'com.a.b', '-Template', '3d-mobile') -eq 2 -and -not (Test-Path "$root\bad2")) $out
	Assert '  while 2d-landscape needs neither' ((New-Game '-Project', "$root\Flat Game", '-PackageId', 'com.a.b', '-Template', '2d-landscape') -eq 0) $out
	# The games below are checked through their launcher, which takes only a whole kit
	Rename-Item "$kit\templates\overlays\gone" '3d'; Rename-Item "$overlay\main.bak" 'main.tscn'
	Assert 'no staging folders left' (-not (Get-ChildItem $root -Directory | Where-Object Name -match '\.new-'))

	# The real engine
	$plain, $wide, $deep, $pc2, $pc3, $both | ForEach-Object -ThrottleLimit 4 -Parallel {
		$dir = $_
		function Verify([string[]]$With) { $raw = @(& $using:shell -NoProfile -File "$dir\godotkit.ps1" verify @With -Json 2>&1) -join "`n"; [pscustomobject]@{ game = Split-Path $dir -Leaf; exit = $LASTEXITCODE; raw = $raw; with = $With -join ' ' } }
		$test = "extends `"res://test/harness.gd`"`n`nfunc test_x() -> void:`n`tequal(1, 1, `"one`")`n"
		Verify '-Mode', 'Quick' | Add-Member want 0 -PassThru
		Verify '-Mode', 'Full' | Add-Member want 0 -PassThru
		Verify '-Mode', 'Full', '-RequireTests' | Add-Member want 2 -PassThru
		Set-Content "$dir\test\test_x.gd" $test
		Verify '-Mode', 'Full', '-RequireTests' | Add-Member want 0 -PassThru
		Set-Content "$dir\test\test_x.gd" $test.Replace('1, 1', '1, 2')
		Verify '-Mode', 'Full', '-RequireTests' | Add-Member want 1 -PassThru
	} | Sort-Object game | ForEach-Object -Begin { $n = 0 } { $n++; Assert "$($_.game): verify $($_.with) exits $($_.want)$(if (($n - 1) % 5 -ge 3) { ', with a test' })" ($_.exit -eq $_.want) $_.raw }
} finally {
	$env:CLAUDE_CONFIG_DIR = $ownConfig
	if (-not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore }
}
Write-Output "$(if ($bad) { "$bad check(s) FAILED" } else { 'All passed' }), $([math]::Round($clock.Elapsed.TotalSeconds))s$(if ($Keep) { ", games in $root" })"
exit [int]($bad -gt 0)
