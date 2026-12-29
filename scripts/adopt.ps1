<#
.SYNOPSIS
  Gives an existing game what a new one gets: its platforms written down, instructions for both agents, and the launcher. Adds files, and never changes one,
  except for -Sync, which renews GodotKit's own lines in AGENTS.md after a change to .gamekit.json.
.DESCRIPTION
  Without -Apply it only shows what it would add. Safe to run again: what is there stays as it is, also if it is of an older kind.
  Adds, if missing: .gamekit.json (the platforms), godotkit.ps1 (finds GodotKit for either agent), AGENTS.md, CLAUDE.md, .codex/config.toml and .claude/settings.json.
  -Platform    Windows or Android. Needed only if the export presets don't tell, because there are none or for both
  -Dimension   2D or 3D. Needed only if the main scene doesn't tell
  -Targets     all platforms, if more than the presets have: Windows,Android
  -Codex       also makes the skills available to Codex, as new-game.ps1 -Codex does. Links a development copy, which adds a line to .gitignore
  -Sync        only this: the lines in AGENTS.md between "<!-- godotkit:platform" and "<!-- /godotkit:platform -->" are made again from .gamekit.json. Everything around
               them stays as it is, and so do they if somebody has changed them by hand. Then the new ones are shown, to put in by hand
  A game that works as it is needs none of this. Its own CLAUDE.md stays as it is and keeps the last word: AGENTS.md then sends the reader there.
  Exit codes: 0 shown, added or nothing to add, 1 -Codex didn't take, or -Sync leaves lines to put in by hand, 2 nothing was written.
.EXAMPLE
  pwsh -File adopt.ps1 -Project C:\Dev\MyGame
  pwsh -File adopt.ps1 -Project C:\Dev\MyGame -Platform Windows -Apply
  pwsh -File adopt.ps1 -Project C:\Dev\MyGame -Sync -Apply
#>
#Requires -Version 7.5
param([string]$Project = '.', [string]$Platform = '', [string]$Dimension = '', [string[]]$Targets = @(), [switch]$Codex, [switch]$Sync, [switch]$Apply)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-path.ps1"
. "$PSScriptRoot\game-files.ps1"
function Stop-Setup([string]$Reason) { Write-Output "NOTHING WRITTEN: $Reason"; exit 2 }
if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) { Stop-Setup "no project.godot in $Project. For a new game: new-game.ps1." }
$Project = (Resolve-Path -LiteralPath $Project).ProviderPath.TrimEnd('\')
if ("$Project\".StartsWith("$kit\", [StringComparison]::OrdinalIgnoreCase)) { Stop-Setup 'this is a folder of GodotKit itself.' }
$names = @($platforms.Keys | ForEach-Object { $platforms[$_].label }) -join ' or '
$Platform = $Platform.Trim().ToLower(); $Dimension = $Dimension.Trim().ToLower()
$goals = @($Targets -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ } | Select-Object -Unique)
foreach ($one in @($Platform) + $goals | Where-Object { $_ -and $_ -notin $platforms.Keys }) { Stop-Setup "'$one' isn't supported. Use $names." }
if ($Dimension -and $Dimension -notin '2d', '3d') { Stop-Setup "-Dimension '$Dimension' isn't 2D or 3D." }

$game = Get-GameProfile $Project
if ($game.problems) { Stop-Setup "$($game.problems -join '. '). Correct $($game.file) first." }
if ($Sync) {
	if ($Platform -or $Dimension -or $goals -or $Codex) { Stop-Setup '-Sync goes by .gamekit.json alone. Leave out the others.' }
	if ($game.source -ne 'file') { Stop-Setup "there is no $($game.file). First: adopt.ps1 -Apply." }
	$file = "$Project\AGENTS.md"
	if (-not (Test-Path -LiteralPath $file)) { Stop-Setup "there is no $file. First: adopt.ps1 -Apply." }
	$old = [IO.File]::ReadAllBytes($file)
	try { $text = [Text.UTF8Encoding]::new($false, $true).GetString($old) } catch { Stop-Setup "$file is not in UTF-8." }
	$new = Get-PlatformPart $game.primary @($game.targets.Keys) $game.dimension
	$part = Read-PlatformPart $text
	if ($part -and $part.text -ceq $new) { Write-Output "In line: AGENTS.md says what .gamekit.json says ($(Format-GameProfile $game))."; exit 0 }
	if (-not $part -or -not $part.intact) {
		Write-Output "NOT CHANGED: $(if ($part) { 'the lines of GodotKit in AGENTS.md were changed by hand' } else { 'AGENTS.md has no lines of GodotKit (or has them twice), so it is yours' }). .gamekit.json counts in any case. To have these there, put them in by hand, with both marks:`n`n$new"
		exit 1
	}
	Write-Output "$(if ($Apply) { 'Lines of GodotKit in AGENTS.md, before' } else { 'WOULD CHANGE in AGENTS.md' }):`n$($part.body.TrimEnd())`n`nto:`n$((Read-PlatformPart $new).body.TrimEnd())`n"
	if (-not $Apply) { Write-Output 'Nothing was changed. To do it, run this again with -Apply.'; exit 0 }
	# Found with one kind of line ending, and put back with the file's own
	$crlf = $text.Contains($part.text.Replace("`n", "`r`n"))
	if (-not $crlf -and -not $text.Contains($part.text)) { Stop-Setup 'AGENTS.md mixes two kinds of line endings there. Save it with one of them.' }
	$text = $text.Replace($(if ($crlf) { $part.text.Replace("`n", "`r`n") } else { $part.text }), $(if ($crlf) { $new.Replace("`n", "`r`n") } else { $new }))
	$wrong = Set-FileSafely $file $old ([Text.UTF8Encoding]::new($false).GetBytes($text))
	if ($wrong) { Stop-Setup $wrong }
	Write-Output 'CHANGED AGENTS.md. Nothing else in it was touched.'
	exit 0
}
if ($game.source -eq 'file') {
	if (($Platform -and $Platform -ne $game.primary) -or ($Dimension -and $Dimension -ne $game.dimension) -or ($goals | Where-Object { $_ -notin $game.targets.Keys })) { Stop-Setup "$($game.file) says $(Format-GameProfile $game). This script never changes it: edit it, then run adopt.ps1 -Sync for AGENTS.md." }
} else {
	if (-not $Platform) { $Platform = $game.primary }
	if (-not $Platform -and $goals.Count -eq 1) { $Platform = $goals[0] }
	if (-not $Platform) { Stop-Setup "$(if ($game.targets.Count) { "the export presets are for $($game.targets.Keys -join ' and ')" } else { 'there is no export preset' }), so it isn't clear what the game is made for first. Pass -Platform $names." }
	if (-not $Dimension) { $Dimension = $game.dimension }
	if (-not $Dimension) { Stop-Setup 'the main scene doesn''t tell whether this is a 2D or a 3D game. Pass -Dimension 2D or 3D.' }
	if ($goals -and $Platform -notin $goals) { Stop-Setup "-Platform is $Platform, but -Targets has only $($goals -join ', ')." }
	$goals = @($Platform) + @(@($goals) + @($game.targets.Keys) | Where-Object { $_ -ne $Platform } | Select-Object -Unique)
}
$primary = if ($game.source -eq 'file') { $game.primary } else { $Platform }
$all = @(if ($game.source -eq 'file') { $game.targets.Keys } else { $goals })
$shape = if ($game.source -eq 'file') { $game.dimension } else { $Dimension }

$text = [IO.File]::ReadAllText("$Project\project.godot")
$title = ConvertFrom-GodotString (Read-ProjectSetting $text 'application' 'config/name')
if (-not $title) { $title = Split-Path $Project -Leaf }
$presets = @{}
foreach ($name in $all) { $presets[$name] = if ($game.targets.Contains($name)) { $game.targets[$name].exportPreset } else { $platforms[$name].preset } }
$own = Test-Path -LiteralPath "$Project\CLAUDE.md"
$rules = Get-RulesText $title $primary $all $shape $(if ($game.engineVersion) { $game.engineVersion } else { '4.8' }) (Find-Godot '')
if ($own) { $rules = $rules.Replace('<One-sentence pitch.>', 'This game''s own rules are in `CLAUDE.md`. Read them first: where they say something else than this file, they win.') }

$wanted = [ordered]@{
	'.gamekit.json' = @((New-GameProfileText $primary $all $shape $presets), 'the platforms of the game')
	'godotkit.ps1' = @((Get-LauncherText), 'runs GodotKit''s scripts, for either agent')
	'AGENTS.md' = @($rules, $(if ($own) { 'instructions for Codex, which send it to your CLAUDE.md first' } else { 'instructions for both agents' }))
	'CLAUDE.md' = @((Read-Template 'game-project\CLAUDE.md'), 'takes in AGENTS.md, for Claude Code')
	'.codex\config.toml' = @((Get-CodexText), 'turns the skills on for Codex, in this game')
	'.claude\settings.json' = @((Get-ClaudeText), 'turns the skills on for Claude Code, in this game')
}
$missing = @($wanted.Keys | Where-Object { -not (Test-Path -LiteralPath "$Project\$_") })
$written = @()
try {
	foreach ($name in $missing) {
		if ($Apply) {
			[void][IO.Directory]::CreateDirectory((Split-Path "$Project\$name"))
			$stream = [IO.FileStream]::new("$Project\$name", [IO.FileMode]::CreateNew)  # never over one that came in between
			$written += $name
			try { $bytes = [Text.UTF8Encoding]::new($false).GetBytes($wanted[$name][0]); $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
		}
		Write-Output "$(if ($Apply) { 'ADDED' } else { 'WOULD ADD' }) ${name}: $($wanted[$name][1])"
	}
} catch {
	$reason = $_.Exception.GetBaseException().Message
	$written | ForEach-Object { Remove-Item -LiteralPath "$Project\$_" -Force -ErrorAction Ignore }
	Stop-Setup "$reason What was added has been taken back."
}
if (-not $missing) { Write-Output 'Nothing to add: every file is there.' }
$words = "$($platforms[$primary].label)$(if ($all.Count -gt 1) { " first, also $(@($all | Where-Object { $_ -ne $primary } | ForEach-Object { $platforms[$_].label }) -join ', ')" }), $($shape.ToUpper())"
Write-Output "Made for: $words"
$have = @(Get-ExportPresets $Project)
foreach ($name in $all) { if (-not ($have | Where-Object platform -eq $platforms[$name].export)) { Write-Output "Note: there is no export preset '$($presets[$name])' for $name. $kit\templates\platforms\$name\export_preset.cfg is one to copy into export_presets.cfg." } }
if (-not $Apply) { if ($missing) { Write-Output 'Nothing was changed. To add them, run this again with -Apply.' }; exit 0 }
$market = Get-Market
if ($market.wrong) { Write-Output "Note: $($market.wrong). Everything for the game is there." }
if ($Codex) { $wrong = Add-CodexLink $Project; Write-Output $(if ($wrong) { "FAILED: skills for Codex: $wrong" } else { 'Done: skills for Codex' }); if ($wrong) { exit 1 } }
exit 0
