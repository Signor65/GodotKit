<#
.SYNOPSIS
  Regression tests for scripts/new-game.ps1: makes every template in the temp folder, checks the files, the refusals, and
  runs verify.ps1 on each with no test, a passing test and a failing one. Takes under a minute.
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
	Copy-Item "$PSScriptRoot\..\scripts", "$PSScriptRoot\..\templates" $kit -Recurse
	# Things a template folder can pick up when someone opens it in Godot. None may reach a game, except a valid .uid.
	$junk = "$kit\templates\game-project"
	New-Item -ItemType Directory "$junk\.godot" | Out-Null
	foreach ($file in '.godot\cache.bin', 'gone.gd.uid', '.claude\settings.local.json', 'my.keystore', '.mcp.json', 'kept.gd', 'kept.gd.uid') { Set-Content "$junk\$file" '# x' }
	Set-Content "$kit\scripts\mcp-setup.ps1" "'editor stand-in'; exit 1"
	New-Item -ItemType Directory "$root\bin" | Out-Null
	Set-Content "$root\bin\claude.cmd" "@echo off`r`necho claude %*>>`"$root\claude.txt`"`r`nexit /b 0"

	$plain = "$root\Default Game"
	Assert 'default is 2d-portrait, named after its folder' ((New-Game '-Project', $plain, '-PackageId', 'com.godotkit.plain') -eq 0) $out
	$text = Get-Content "$plain\project.godot" -Raw
	Assert '  720x1280, portrait, Mobile' ($text -match 'viewport_width=720' -and $text -match 'viewport_height=1280' -and $text -match 'orientation=1' -and $text -match 'rendering_method="mobile"' -and $text -match 'config/name="Default Game"')
	Assert '  same project.godot as the shared template, apart from the name' (((Get-Content "$junk\project.godot" -Raw).Replace('<Game name>', 'Default Game')) -ceq $text)
	Assert '  package id, moved kit path' ((Get-Content "$plain\export_presets.cfg" -Raw) -match 'unique_name="com.godotkit.plain"' -and (Get-Content "$plain\CLAUDE.md" -Raw).Contains("-File `"$kit\scripts\verify.ps1`"") -and -not (Get-Content "$plain\CLAUDE.md" -Raw).Contains('/marketplaces/') -and
		(Get-Content "$plain\.claude\settings.json" -Raw | ConvertFrom-Json).extraKnownMarketplaces.godotkit.source.path -eq $kit)
	$files = @(Get-ChildItem $plain -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($plain.Length + 1) })
	Assert '  hidden files there, no caches, secrets or orphaned .uid' ('.gitignore' -in $files -and '.claude\settings.json' -in $files -and 'kept.gd.uid' -in $files -and -not ($files -match 'cache\.bin|gone|local\.json|keystore|mcp\.json|gitignore\.txt')) ($files -join ', ')

	# A skill that a game's CLAUDE.md doesn't name hardly ever starts
	$repo = Split-Path $PSScriptRoot; $skills = @((Get-ChildItem "$repo\skills" -Directory).Name); $rules = Get-Content "$plain\CLAUDE.md" -Raw; $readme = Get-Content "$repo\README.md" -Raw; $guide = Get-Content "$repo\docs\guide.html" -Raw
	$lost = @($skills | Where-Object { $rules -notmatch "(?m)^- .+``godotkit:$_``\r?$" -or $readme -notmatch "(?m)^\| ``$_`` \|" -or $guide -notmatch "<td><code>/godotkit:$_</code></td>" })
	Assert '  every skill of the kit is in its CLAUDE.md, the README and the guide' ($skills.Count -gt 0 -and -not $lost) ($lost -join ', ')
	$words = @([regex]::Matches($readme, '(?m)^(\w+) Claude Code skills|see the (\w+) skills') | ForEach-Object { $_.Groups[1].Value + $_.Groups[2].Value })
	Assert '  and the README counts them right' ($words.Count -eq 2 -and -not ($words | Where-Object { $_ -ne ('zero one two three four five six seven eight nine ten eleven twelve' -split ' ')[$skills.Count] })) ($words -join ', ')

	$stamp = "$plain\sentinel.txt"; Set-Content $stamp 'mine'
	$before = (Get-ChildItem $plain -Recurse -File -Force | Get-FileHash).Hash -join ''
	Assert 'second run refused, nothing touched' ((New-Game '-Project', $plain, '-PackageId', 'com.godotkit.other') -eq 2 -and ((Get-ChildItem $plain -Recurse -File -Force | Get-FileHash).Hash -join '') -eq $before) $out
	foreach ($id in '', 'game', 'com.1abc.game', 'com.my-game', 'com.new.game', 'com..x', 'com.example.mygame"') { Assert "package id '$id' refused" ((New-Game '-Project', "$root\bad", '-PackageId', $id) -eq 2 -and -not (Test-Path "$root\bad")) $out }
	Assert 'unknown template refused' ((New-Game '-Project', "$root\bad", '-PackageId', 'com.a.b', '-Template', '4d') -eq 2 -and -not (Test-Path "$root\bad")) $out
	Assert 'inside another project refused' ((New-Game '-Project', "$plain\sub", '-PackageId', 'com.a.b') -eq 2 -and -not (Test-Path "$plain\sub")) $out
	Assert 'inside the kit refused' ((New-Game '-Project', "$kit\sub", '-PackageId', 'com.a.b') -eq 2) $out

	$wide = "$root\Wide Game"; New-Item -ItemType Directory $wide | Out-Null
	$path = $env:PATH; $env:PATH = "$root\bin;$path"
	try { $code = New-Game '-Project', $wide, '-Name', 'Say "Hi" \ & $1', '-PackageId', 'com.godotkit.wide', '-Template', '2d-landscape', '-Git', '-Plugin', '-Editor' } finally { $env:PATH = $path }
	Assert 'empty folder accepted; a failing extra keeps the game and says how to repeat it' ($code -eq 1 -and (Test-Path "$wide\project.godot") -and (Test-Path "$wide\.git") -and $out -match 'FAILED: editor connection.*mcp-setup' -and $out -match 'Done: GodotKit skills') $out
	Assert '  plugin commands use project scope' ((Get-Content "$root\claude.txt" -Raw) -match 'marketplace add .*moved kit.* --scope project' -and (Get-Content "$root\claude.txt" -Raw) -match 'install godotkit@godotkit --scope project')
	Assert '  code intelligence only when asked for' ((Get-Content "$root\claude.txt" -Raw) -notmatch 'godotkit-gdscript' -and $out -notmatch 'code intelligence') $out
	# Another copy of the kit is registered as the marketplace, so the setup refuses. The setup itself: tests/intelligence.ps1
	New-Item -ItemType Directory "$env:CLAUDE_CONFIG_DIR\plugins" | Out-Null; $registered = "$env:CLAUDE_CONFIG_DIR\plugins\known_marketplaces.json"
	ConvertTo-Json @{ godotkit = @{ source = @{ source = 'directory'; path = "$root\other kit" }; installLocation = "$root\other kit" } } -Depth 5 | Set-Content $registered
	$known = "$root\Known Game"; $own = $env:LOCALAPPDATA; $env:PATH = "$root\bin;$path"; $env:LOCALAPPDATA = "$root\local"
	try { $code = New-Game '-Project', $known, '-PackageId', 'com.godotkit.known', '-Intelligence' } finally { $env:PATH = $path; $env:LOCALAPPDATA = $own }
	Assert '  -Intelligence that did not take: exit 1, the game stays, and the command to repeat it' ($code -eq 1 -and (Test-Path "$known\project.godot") -and $out -match 'not this kit' -and $out -match 'FAILED: code intelligence.*intelligence\.ps1.* -Mode Setup -Project .* -Feature gdscript') $out; Remove-Item $registered
	# The released kit is the marketplace's clone. Its games follow the marketplace. $HOME of the script is a stand-in too.
	$person = "$root\my home"; $config = "$person\.claude"; $clone = "$config\plugins\marketplaces\godotkit"; $cache = "$config\plugins\cache\godotkit\godotkit\2.7.0"; $away = "$root\claude elsewhere"
	foreach ($to in $clone, $cache, "$away\plugins\marketplaces\godotkit") { New-Item -ItemType Directory $to | Out-Null; Copy-Item "$kit\scripts", "$kit\templates" $to -Recurse }
	function New-Released([string]$From, [string]$Folder, [string]$ConfigDir) {
		$was = $env:PATH, $env:CLAUDE_CONFIG_DIR, $env:USERPROFILE; Remove-Item "$root\claude.txt" -ErrorAction Ignore
		$env:PATH = "$root\bin;$env:PATH"; $env:CLAUDE_CONFIG_DIR = $ConfigDir; $env:USERPROFILE = $person
		try { $script:out = @(& $shell -NoProfile -File "$From\scripts\new-game.ps1" -Project $Folder -PackageId com.godotkit.released -Plugin 2>&1 | ForEach-Object { "$_" }) -join "`n"; $script:code = $LASTEXITCODE } finally { $env:PATH, $env:CLAUDE_CONFIG_DIR, $env:USERPROFILE = $was }
		$script:market = (Get-Content "$Folder\.claude\settings.json" -Raw | ConvertFrom-Json).extraKnownMarketplaces.godotkit
		$script:text = Get-Content "$Folder\CLAUDE.md" -Raw; $script:calls = Get-Content "$root\claude.txt" -Raw
	}
	function Test-Channel { return $code -eq 0 -and $market.source.source -eq 'github' -and $market.source.ref -eq 'release' -and $market.autoUpdate -eq $true -and $calls -match 'install godotkit@godotkit --scope project' -and $calls -notmatch 'marketplace add' }
	New-Released $clone "$root\Released Game" ''
	Assert 'from the released kit: follows the release branch, which is not added again as a folder' ((Test-Channel) -and $out -notmatch 'Note: this game uses') "$out $calls"
	$named = @([regex]::Matches($text, '\$HOME(/\.claude/plugins/marketplaces/godotkit/[\w./-]+\w)') | ForEach-Object { $_.Groups[1].Value })
	Assert '  its CLAUDE.md names the clone from the home folder, quoted, and nothing of this PC' ($text.Contains('-File "$HOME/.claude/plugins/marketplaces/godotkit/scripts/verify.ps1"') -and -not $text.Contains($root) -and $text -notmatch '~/\.claude')
	Assert '  every script it names exists' ($named.Count -ge 4 -and -not ($named | Where-Object { $_ -match '/scripts/' -and -not (Test-Path "$person$_") })) ($named -join ', ')
	New-Released $cache "$root\Skill Game" ''
	Assert 'from an installed plugin, as a skill runs it: the same, and no folder of one version' ((Test-Channel) -and $text.Contains('"$HOME/.claude/plugins/marketplaces/godotkit/scripts/verify.ps1"') -and $text -notmatch 'cache') "$out $calls"
	New-Released "$away\plugins\marketplaces\godotkit" "$root\Away Game" $away.Replace('\', '/')
	Assert 'Claude settings elsewhere, with forward slashes: the paths that are really there' ((Test-Channel) -and $text.Contains("-File `"$away\plugins\marketplaces\godotkit\scripts\verify.ps1`"") -and $text -notmatch '\$HOME') "$out $calls"
	ConvertTo-Json @{ godotkit = @{ source = @{ source = 'github'; repo = 'x/y'; ref = 'release' }; installLocation = $clone } } -Depth 5 | Set-Content "$config\plugins\known_marketplaces.json"
	New-Released $kit "$root\Trial Game" ''
	Assert 'from another copy, with the released one registered: that stays, for all other games' ((Test-Channel) -and $text.Contains("-File `"$kit\scripts\verify.ps1`"") -and $out -match 'skills are the released ones.*--plugin-dir') "$out $calls"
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

	$overlay = "$kit\templates\overlays\3d-mobile"
	Rename-Item "$overlay\main.tscn" 'main.bak'
	Assert '3d-mobile refused when its scene is missing' ((New-Game '-Project', "$root\bad", '-PackageId', 'com.a.b', '-Template', '3d-mobile') -eq 2 -and $out -match 'incomplete.*main\.tscn' -and -not (Test-Path "$root\bad")) $out
	Rename-Item $overlay 'gone'
	Assert '  and when its whole folder is' ((New-Game '-Project', "$root\bad2", '-PackageId', 'com.a.b', '-Template', '3d-mobile') -eq 2 -and -not (Test-Path "$root\bad2")) $out
	Assert '  while 2d-landscape needs neither' ((New-Game '-Project', "$root\Flat Game", '-PackageId', 'com.a.b', '-Template', '2d-landscape') -eq 0) $out
	Assert 'no staging folders left' (-not (Get-ChildItem $root -Directory | Where-Object Name -match '\.new-'))

	# The real engine
	$plain, $wide, $deep | ForEach-Object -ThrottleLimit 3 -Parallel {
		$dir = $_
		function Verify([string[]]$With) { $raw = @(& $using:shell -NoProfile -File "$using:kit\scripts\verify.ps1" -Project $dir @With -Json 2>&1) -join "`n"; [pscustomobject]@{ game = Split-Path $dir -Leaf; exit = $LASTEXITCODE; raw = $raw; with = $With -join ' ' } }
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
