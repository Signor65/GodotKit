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
#Requires -Version 7
param([switch]$Keep)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\scripts\godot-path.ps1"
if (-not (Find-Godot '')) { Write-Output 'CANNOT RUN: Godot not found.'; exit 2 }
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$shell = (Get-Process -Id $PID).Path
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit new games $PID"
$kit = "$root\moved kit"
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
	Assert '  package id, moved kit path' ((Get-Content "$plain\export_presets.cfg" -Raw) -match 'unique_name="com.godotkit.plain"' -and (Get-Content "$plain\CLAUDE.md" -Raw).Contains("$kit\scripts\verify.ps1") -and
		(Get-Content "$plain\.claude\settings.json" -Raw | ConvertFrom-Json).extraKnownMarketplaces.godotkit.source.path -eq $kit)
	$files = @(Get-ChildItem $plain -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($plain.Length + 1) })
	Assert '  hidden files there, no caches, secrets or orphaned .uid' ('.gitignore' -in $files -and '.claude\settings.json' -in $files -and 'kept.gd.uid' -in $files -and -not ($files -match 'cache\.bin|gone|local\.json|keystore|mcp\.json|gitignore\.txt')) ($files -join ', ')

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
	$deep = "$root\Deep Game"
	Assert '3d-mobile created' ((New-Game '-Project', $deep, '-PackageId', 'com.godotkit.deep', '-Template', '3d-mobile') -eq 0) $out
	foreach ($dir in $wide, $deep) { $text = Get-Content "$dir\project.godot" -Raw; Assert "  $(Split-Path $dir -Leaf): 1280x720, landscape" ($text -match 'viewport_width=1280' -and $text -match 'viewport_height=720' -and $text -match 'orientation=0') }
	Assert '  special characters in the name survive' ((Get-Content "$wide\project.godot" -Raw).Contains('config/name="Say \"Hi\" \\ & $1"'))
	Assert 'no staging folders left' (-not (Get-ChildItem $root -Directory -Filter '*.new-*'))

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
	if (-not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore }
}
Write-Output "$(if ($bad) { "$bad check(s) FAILED" } else { 'All passed' }), $([math]::Round($clock.Elapsed.TotalSeconds))s$(if ($Keep) { ", games in $root" })"
exit [int]($bad -gt 0)
