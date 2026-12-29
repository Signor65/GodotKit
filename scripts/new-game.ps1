<#
.SYNOPSIS
  Creates a new Godot game for Windows, Android or both, in 2D or 3D. Offline: it only writes the new folder.
.DESCRIPTION
  -Project     a folder that doesn't exist yet, or an empty one. Anything else is refused and left alone.
  -Platform    Windows or Android: what the game is made for first. It decides renderer, window, export preset and the instructions for Claude Code and Codex.
  -Dimension   2D or 3D
  -Targets     all platforms it goes to, if more than one: Windows,Android. The one of -Platform has to be among them.
  -Orientation Portrait or Landscape, with Android. Default: portrait for a 2D game made for Android, else landscape.
  -Name        shown to players. Default: the folder's name.
  -PackageId   Android package name, such as com.yourname.mygame. Only with Android, and needed there. One per game, and final once published.
  -Template    the way before there was -Platform, still fine: 2d-portrait, 2d-landscape or 3d-mobile, all for Android. -PackageId alone means 2d-portrait.
  Optional extras, each run after the game is complete. If one fails, the game stays and the command to repeat is shown.
  -Git         git init
  -Plugin      add the GodotKit skills to this game for Claude Code (claude plugin, project scope)
  -Codex       make them available to Codex: checks the installed ones, or links those of a development copy of the kit
  -DevTools    add the in-game development tools: tuning, scenarios, capture and replay (devtools.ps1). Release exports leave them out.
  -Intelligence  let Claude Code look up definitions, references and errors through Godot's own language server (intelligence.ps1). Works offline too.
  -Editor      connect Claude Code to the open Godot editor (mcp-setup.ps1; it has -Agent Codex too). Close Godot first, and use a normal terminal.
  Exit codes: 0 done, 1 the game is there but an extra failed, 2 nothing was created.
.EXAMPLE
  pwsh -File new-game.ps1 -Project C:\Dev\MyPCGame -Platform Windows -Dimension 3D
  pwsh -File new-game.ps1 -Project 'C:\Dev\My Game' -Platform Android -Dimension 2D -Orientation Portrait -PackageId com.yourname.mygame
  pwsh -File new-game.ps1 -Project C:\Dev\Racer -Platform Windows -Targets Windows,Android -Dimension 3D -PackageId com.yourname.racer -Git -Plugin
#>
#Requires -Version 7.5
param(
	[string]$Project = '',
	[string]$Name = '',
	[string]$PackageId = '',
	[string]$Template = '',
	[string]$Platform = '',
	[string]$Dimension = '',
	[string]$Orientation = '',
	[string[]]$Targets = @(),
	[switch]$Git,
	[switch]$Plugin,
	[switch]$Codex,
	[switch]$DevTools,
	[switch]$Intelligence,
	[switch]$Editor
)

$ErrorActionPreference = 'Stop'
function Stop-Setup([string]$Reason) { Write-Output "NOT CREATED: $Reason"; exit 2 }

. "$PSScriptRoot\godot-path.ps1"
. "$PSScriptRoot\game-files.ps1"
$harness = "$kit\templates\tests\harness.gd"
# A copy that an agent keeps is the release. It moves with updates, so no game names its folder: godotkit.ps1 looks for the newest one each time.
$released = Test-ReleasedKit $kit
$mine = (Read-KitCopy $kit).contract
if ($released -and -not (Get-ReleasedKits | Where-Object { -not $_.wrong -and $_.contract -ge $mine })) { Stop-Setup "the new game's godotkit.ps1 would find no GodotKit that knows its files: $claudeClone is missing, incomplete or older than this copy. Get it with: claude plugin marketplace update godotkit" }
# Only what an agent needs can fail because of that agent's files, never the game
$market = Get-Market

# Check everything before touching the disk. First what the game is for: said, or clear from what was said, but never guessed.
$oldNames = [ordered]@{ '2d-portrait' = '2d', 'portrait'; '2d-landscape' = '2d', 'landscape'; '3d-mobile' = '3d', 'landscape' }
$asked = @{ Platform = $Platform.Trim().ToLower(); Dimension = $Dimension.Trim().ToLower(); Orientation = $Orientation.Trim().ToLower() }
$goals = @($Targets -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ } | Select-Object -Unique)
$names = @($platforms.Keys | ForEach-Object { $platforms[$_].label }) -join ' or '
if ($Template -and $Template -notin $oldNames.Keys) { Stop-Setup "no template '$Template'. Use -Platform and -Dimension, or one of $($oldNames.Keys -join ', ')." }
if ($asked.Platform -and $asked.Platform -notin $platforms.Keys) { Stop-Setup "-Platform '$Platform' isn't supported. Use $names." }
if ($asked.Dimension -and $asked.Dimension -notin '2d', '3d') { Stop-Setup "-Dimension '$Dimension' isn't 2D or 3D." }
if ($asked.Orientation -and $asked.Orientation -notin 'portrait', 'landscape') { Stop-Setup "-Orientation '$Orientation' isn't Portrait or Landscape." }
foreach ($one in $goals | Where-Object { $_ -notin $platforms.Keys }) { Stop-Setup "-Targets has '$one', which isn't supported. Use $names." }
if (-not $Template -and -not $asked.Platform) {
	if ($goals.Count -eq 1) { $asked.Platform = $goals[0] }
	elseif ($goals) { Stop-Setup "-Targets has $($goals -join ' and '). Say with -Platform which one comes first." }
	elseif ($PackageId) { $asked.Platform = 'android'; if (-not $asked.Dimension) { $asked.Dimension = '2d' } }
	else { Stop-Setup "say what the game is for: -Platform $names, and -Dimension 2D or 3D. Android also needs -PackageId." }
}
if ($Template) {
	foreach ($pair in @('Platform', 'android'), @('Dimension', $oldNames[$Template][0]), @('Orientation', $oldNames[$Template][1])) {
		if ($asked[$pair[0]] -and $asked[$pair[0]] -ne $pair[1]) { Stop-Setup "-Template $Template is $($pair[1]), and -$($pair[0]) says $($asked[$pair[0]]). Leave out -Template." }
		$asked[$pair[0]] = $pair[1]
	}
}
if (-not $asked.Dimension) { Stop-Setup 'say whether it is a 2D or a 3D game: -Dimension 2D or -Dimension 3D.' }
if ($goals -and $asked.Platform -notin $goals) { Stop-Setup "-Platform is $($asked.Platform), but -Targets has only $($goals -join ', '). The first platform must be one of the targets." }
$goals = @($asked.Platform) + @($goals | Where-Object { $_ -ne $asked.Platform })
$android = 'android' -in $goals
if (-not $android -and $asked.Orientation) { Stop-Setup '-Orientation is for Android. A Windows game runs in a window or on the whole screen.' }
if (-not $android -and $PackageId) { Stop-Setup '-PackageId is for Android, and this game is for Windows only. Leave it out, or add -Targets Windows,Android.' }
if (-not $asked.Orientation) { $asked.Orientation = if ($asked.Platform -eq 'android' -and $asked.Dimension -eq '2d') { 'portrait' } else { 'landscape' } }

if (-not $Project) { Stop-Setup 'pass -Project <new folder>.' }
try { $target = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Project)).TrimEnd('\') } catch { Stop-Setup "'$Project' is not a usable path." }
if (-not $Name) { $Name = Split-Path $target -Leaf }
$Name = $Name.Trim()
if (-not $Name -or $Name -match '[\p{Cc}]') { Stop-Setup '-Name must be one line of text.' }
if ($android) {
	$javaWords = 'abstract|assert|boolean|break|byte|case|catch|char|class|const|continue|default|do|double|else|enum|extends|false|final|finally|float|for|goto|if|implements|import|instanceof|int|interface|long|native|new|null|package|private|protected|public|return|short|static|strictfp|super|switch|synchronized|this|throw|throws|transient|true|try|void|volatile|while'
	if ($PackageId -cnotmatch '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$') { Stop-Setup "-PackageId '$PackageId' is not an Android package name. It needs two or more parts with dots between them, each starting with a letter, then letters, digits or _: com.yourname.mygame" }
	if ($PackageId.Split('.') -cmatch "^($javaWords)$") { Stop-Setup "-PackageId '$PackageId' has a part that is a Java keyword, which Android builds refuse." }
}
if (Test-Path -LiteralPath $target -PathType Leaf) { Stop-Setup "$target is a file." }
if ((Test-Path -LiteralPath $target) -and (Get-ChildItem -LiteralPath $target -Force | Select-Object -First 1)) { Stop-Setup "$target is not empty. For an existing game: adopt.ps1, and 'An existing game' in $kit\README.md." }
if ("$target\".StartsWith("$kit\", [StringComparison]::OrdinalIgnoreCase)) { Stop-Setup 'a game belongs outside the GodotKit folder.' }
for ($up = Split-Path $target; $up; $up = Split-Path $up) { if (Test-Path -LiteralPath (Join-Path $up 'project.godot')) { Stop-Setup "$up is already a Godot project, and a game inside it would be ignored." } }
# Without the scene of its overlay, a 3D game would quietly be the 2D one
$overlay = "$kit\templates\overlays\3d"
foreach ($need in @("$base\project.godot", "$base\AGENTS.md", "$base\godotkit.ps1", $harness) + @($goals | ForEach-Object { "$kit\templates\platforms\$_\export_preset.cfg" }) + @(if ($asked.Dimension -eq '3d') { "$overlay\main.tscn" })) { if (-not (Test-Path -LiteralPath $need)) { Stop-Setup "this copy of GodotKit is incomplete: $need is missing." } }

# Copies a template folder without caches, builds, secrets, machine settings, or .uid and .import files whose source is gone
function Copy-Template([string]$From, [string]$To) {
	foreach ($file in Get-ChildItem -LiteralPath $From -Recurse -File -Force) {
		$path = $file.FullName.Substring($From.Length + 1)
		if ($path -match '^(\.godot|android|builds|\.git)\\|\.(keystore|jks|p12|tmp)$|(^|\\)(settings\.local\.json|export_credentials\.cfg|\.mcp\.json)$') { continue }
		if ($path -match '\.(uid|import)$' -and -not (Test-Path -LiteralPath ($file.FullName -replace '\.(uid|import)$', ''))) { continue }
		$new = Join-Path $To $path
		[void](New-Item -ItemType Directory -Force (Split-Path $new))
		Copy-Item -LiteralPath $file.FullName $new
	}
}
function Save-File([string]$Path, [string]$Text) { [IO.File]::WriteAllText((Join-Path $staging $Path), $Text) }

# Built next to the target and moved into place when it is right, so a failure leaves nothing half done. Only what this
# run made itself is ever removed: $staging is set once New-Item, which refuses an existing folder, has made it.
$staging = ''
$placed = @()
try {
	$fresh = "$target.new-$([IO.Path]::GetRandomFileName())"
	[void](New-Item -ItemType Directory $fresh)
	$staging = $fresh
	Copy-Template $base $staging
	if ($asked.Dimension -eq '3d') { Copy-Template $overlay $staging }
	Move-Item -LiteralPath "$staging\gitignore.txt" "$staging\.gitignore"
	[void](New-Item -ItemType Directory -Force "$staging\test")
	Copy-Item -LiteralPath $harness "$staging\test\harness.gd"

	Save-File 'project.godot' (Get-ProjectText $Name (Get-ProjectSettings $asked.Platform $goals $asked.Dimension $asked.Orientation))
	Save-File 'export_presets.cfg' (Get-PresetText $goals $PackageId)
	Save-File '.gamekit.json' (New-GameProfileText $asked.Platform $goals $asked.Dimension)
	Save-File 'AGENTS.md' (Get-RulesText $Name $asked.Platform $goals $asked.Dimension '4.8' (Find-Godot ''))
	Save-File 'godotkit.ps1' (Get-LauncherText)
	Save-File '.codex\config.toml' (Get-CodexText)
	Save-File '.claude\settings.json' (Get-ClaudeText)

	# Is it whole?
	foreach ($need in '.claude\settings.json', '.codex\config.toml', '.gitignore', '.gitattributes', '.editorconfig', '.gamekit.json', 'AGENTS.md', 'CLAUDE.md', 'godotkit.ps1', 'project.godot', 'export_presets.cfg', 'main.tscn', 'test\harness.gd') {
		if (-not (Test-Path -LiteralPath "$staging\$need")) { throw "$need is missing" }
	}
	[void](Get-Content -LiteralPath "$staging\.claude\settings.json" -Raw | ConvertFrom-Json)
	foreach ($file in 'project.godot', 'export_presets.cfg', 'AGENTS.md') {
		$text = [IO.File]::ReadAllText("$staging\$file")
		if ($text.Contains('<Game name>') -and -not $Name.Contains('<Game name>') -or $text -cmatch '(?m)^\{\w+\} |<(Platforms|Dimension|Version|Godot|Renderer|display|handheld|rendering)>' -and $Name -notmatch '<' -or $text.Contains('"com.example.game"') -and $PackageId -ne 'com.example.game') { throw "$file still has a placeholder" }
	}
	$made = Get-GameProfile $staging
	if ($made.problems -or $made.notes) { throw "the new profile doesn't fit the game: $((@($made.problems) + @($made.notes)) -join '; ')" }
	foreach ($file in Get-ChildItem -LiteralPath $staging -Recurse -File -Force -Include *.tscn, *.tres, project.godot) {
		foreach ($match in [regex]::Matches([IO.File]::ReadAllText($file.FullName), '"\*?res://([^"]+)"')) {
			if (-not (Test-Path -LiteralPath (Join-Path $staging $match.Groups[1].Value))) { throw "$($file.Name) refers to res://$($match.Groups[1].Value), which isn't there" }
		}
	}
	if (Test-Path -LiteralPath $target) {
		if (Get-ChildItem -LiteralPath $target -Force | Select-Object -First 1) { throw "$target is no longer empty." }
		foreach ($item in Get-ChildItem -LiteralPath $staging -Force) {
			Move-Item -LiteralPath $item.FullName $target
			$placed += Join-Path $target $item.Name
		}
	} else { [IO.Directory]::Move($staging, $target) }
} catch {
	$reason = $_.Exception.Message
	$placed | ForEach-Object { Remove-Item -LiteralPath $_ -Recurse -Force -ErrorAction Ignore }
	$left = @($placed | Where-Object { Test-Path -LiteralPath $_ })
	Stop-Setup "$reason$(if ($left) { " Could not remove: $($left -join ', ')" })"
} finally {
	if ($staging -and (Test-Path -LiteralPath $staging)) { Remove-Item -LiteralPath $staging -Recurse -Force }
}
Write-Output "Created $target ($(Format-GameProfile $made)$(if ($android) { ", $($asked.Orientation), $PackageId" }))"
if (-not $released) {
	$skills = if ($market.own) { 'Its skills too.' } else { "In Claude Code its skills are the released ones; for those in that folder: claude --plugin-dir '$kit'." }
	Write-Output "Note: this game uses the scripts in $kit, with every edit made there. $skills$(if (-not $Codex) { ' In Codex it has skills only with -Codex, which links them.' }) For a game on the released kit, run new-game.ps1 of the installed one."
}
if ($market.wrong) { Write-Output "Note: $($market.wrong). The game is complete; it has the settings for the released GodotKit." }
if ($PackageId -like 'com.example.*') { Write-Output 'Note: Google Play refuses com.example names. Change package/unique_name in export_presets.cfg before you publish.' }

$failed = $false
function Invoke-Extra([string]$What, [string]$Repeat, [scriptblock]$Do) {
	Push-Location -LiteralPath $target
	try { $global:LASTEXITCODE = 0; & $Do | Out-Host; $ok = $LASTEXITCODE -eq 0 } catch { Write-Output "  $($_.Exception.Message)"; $ok = $false } finally { Pop-Location }
	if ($ok) { Write-Output "Done: $What" } else { $script:failed = $true; Write-Output "FAILED: $What. The game itself is complete. To repeat only this, in ${target}: $Repeat" }
}
if ($Git) { Invoke-Extra 'git init' 'git init -b main' { git init -q -b main } }
if ($Plugin) {
	$add = if ($market.own) { "claude plugin marketplace add `"$kit`" --scope project; " }
	Invoke-Extra 'GodotKit skills' "${add}claude plugin install godotkit@godotkit --scope project" {
		if ($market.wrong) { throw $market.wrong }
		if ($market.own) { claude plugin marketplace add $kit --scope project }
		if (-not $LASTEXITCODE) { claude plugin install godotkit@godotkit --scope project }
	}
}
if ($Codex) { Invoke-Extra 'skills for Codex' 'pwsh -File godotkit.ps1 adopt -Codex -Apply' { $wrong = Add-CodexLink $target; if ($wrong) { throw $wrong } } }
if ($DevTools) { Invoke-Extra 'development tools' 'pwsh -File godotkit.ps1 devtools -Install' { & (Get-Process -Id $PID).Path -NoProfile -File "$kit\scripts\devtools.ps1" -Project . -Install } }
if ($Intelligence) { Invoke-Extra 'code intelligence' 'pwsh -File godotkit.ps1 intelligence -Mode Setup -Feature gdscript' { & (Get-Process -Id $PID).Path -NoProfile -File "$kit\scripts\intelligence.ps1" -Mode Setup -Project . -Feature gdscript } }
if ($Editor) { Invoke-Extra 'editor connection' 'pwsh -File godotkit.ps1 mcp-setup' { & (Get-Process -Id $PID).Path -NoProfile -File "$kit\scripts\mcp-setup.ps1" -Project . } }

Write-Output "Check it: pwsh -File `"$target\godotkit.ps1`" verify -Mode Full"
Write-Output 'Next: write the one-sentence pitch at the top of AGENTS.md, then import the folder in Godot''s Project Manager.'
exit [int]$failed
