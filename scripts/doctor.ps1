<#
.SYNOPSIS
  Says what a game is made for, which GodotKit and Godot it uses, how it is checked, and what is missing on this PC. Read-only.
.DESCRIPTION
  Without -Project only the kit, the engine and the agents. Asks for the tools of a platform only if the game has it as a target: a Windows game needs no
  Android SDK, Java, adb, device or package name, and none is looked for.
  OK is there, MISSING is needed and isn't, NOTE is worth knowing, NO is optional and not there.
  For Android it runs android-doctor.ps1 and shows its lines. -Json prints one JSON object instead.
  What it says about Codex comes from Codex's files. -AskCodex asks Codex itself which skills it has here, offline; that starts it for a moment.
  Exit codes: 0 nothing that is needed is missing, 1 something is, or the profile can't be used, 2 no game there.
.EXAMPLE
  pwsh -File doctor.ps1 -Project C:\Dev\MyGame
#>
#Requires -Version 7.5
param([string]$Project = '', [string]$Godot = '', [switch]$AskCodex, [switch]$Json)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-path.ps1"
. "$PSScriptRoot\game-files.ps1"
$checks = [Collections.Generic.List[object]]::new()
function Add-Check([string]$Group, [string]$State, [string]$Name, [string]$Detail) { $checks.Add([ordered]@{ group = $Group; state = $State; name = $Name; detail = $Detail }) }
if ($Project) {
	if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) { if ($Json) { @{ error = "no project.godot in $Project"; exit = 2 } | ConvertTo-Json -Compress } else { Write-Output "NO GAME: no project.godot in $Project" }; exit 2 }
	$Project = (Resolve-Path -LiteralPath $Project).ProviderPath.TrimEnd('\')
}

# The kit: this copy, the one that the game's godotkit.ps1 takes, and the others on this PC
$mine = Read-KitCopy $kit
$version = $mine.version
$isRelease = Test-ReleasedKit $kit
$used = if ($Project) { Get-GameKit $Project }
$why = if ($used.folder -eq $kit -and $env:GODOTKIT_HOME) { ', chosen by GODOTKIT_HOME' } elseif ($isRelease) { ', the release' } else { ', a development copy' }
Add-Check 'kit' 'OK' 'GodotKit' "$version$why, $kit"
if ($mine.wrong) { Add-Check 'kit' 'MISSING' 'GodotKit' "this copy can't be used: $($mine.wrong)" }
if ($used.wrong) { Add-Check 'kit' 'MISSING' 'GodotKit for this game' "godotkit.ps1 finds none: $($used.wrong)" }
elseif ($used.folder -and $used.folder -ne $kit) { Add-Check 'kit' 'NOTE' 'GodotKit for this game' "godotkit.ps1 takes another copy than this doctor belongs to: $((Read-KitCopy $used.folder).version), $($used.folder). For what the game gets, run doctor through it" }
$count = if ($used.folder) { Read-KitCopy $used.folder } else { $mine }
$others = @(foreach ($other in Get-ReleasedKits | Where-Object { $_.folder -ne $count.folder -and $_.folder -ne $kit }) {
	$newer = try { [version]$other.version -gt [version]$count.version } catch { $false }
	$same = -not $other.wrong -and $other.version -eq $count.version
	$alike = $same -and (Get-KitPrint $other.folder) -ceq (Get-KitPrint $count.folder)
	$say = if ($other.wrong) { "can't be used: $($other.wrong)" } elseif ($other.contract -lt $count.contract) { "too old for the files of a new game, so godotkit.ps1 skips it$(if ($same) { ', although it has the same version number' })" }
	elseif ($alike) { 'the same scripts' } elseif ($same) { 'the same version number, but other scripts. Update both' } elseif ($newer) { 'newer than the copy in use' } else { 'older, and not in use' }
	Add-Check 'kit' $(if ($alike -or -not ($other.wrong -or $same -or $newer -or $other.contract -lt $count.contract)) { 'OK' } else { 'NOTE' }) "Also on this PC, from $($other.agent)" "$($other.version), $($other.folder): $say"
	[ordered]@{ agent = $other.agent; version = $other.version; path = $other.folder; contract = $other.contract; says = $say }
})

# The game's platforms
$game = $null
if ($Project) {
	$game = Get-GameProfile $Project
	Add-Check 'profile' $(if ($game.problems) { 'MISSING' } elseif ($game.source -eq 'file') { 'OK' } else { 'NOTE' }) 'Made for' $(if ($game.problems) { "$($game.file) can't be used" } else { Format-GameProfile $game })
	foreach ($text in $game.problems) { Add-Check 'profile' 'MISSING' 'Profile' $text }
	foreach ($text in $game.notes) { Add-Check 'profile' 'NOTE' 'Profile' $text }
	if (-not $game.problems) {
		foreach ($name in $game.targets.Keys) { $target = $game.targets[$name]; Add-Check 'profile' 'OK' $platforms[$name].label "$(if ($name -eq $game.primary) { 'first, ' })$($target.input -join ' and '), $($target.targetFps) fps, export preset '$($target.exportPreset)'" }
		Add-Check 'profile' 'OK' 'Renderer' "$($game.renderer)$(if ($game.targets.Contains('android')) { ", $($game.orientation)" }), as in project.godot"
	}
}

# The engine
$exe = Find-Godot $Godot
$engine = ''
if ($exe) {
	# A busy PC can swallow one answer
	for ($try = 0; $try -lt 2 -and -not $engine; $try++) { $engine = "$(& $exe --version | Select-Object -Last 1)".Trim() }
	if ($engine) { Add-Check 'engine' 'OK' 'Godot' "$engine, $exe" } else { Add-Check 'engine' 'MISSING' 'Godot' "$exe gave no version, so neither it nor its export templates could be checked. It has to be the console build" }
	if ($engine -and $game.engineVersion -and -not $engine.StartsWith("$($game.engineVersion).")) { Add-Check 'engine' 'NOTE' 'Godot' "the game was last saved by $($game.engineVersion). Opening it with another version can change its files" }
} else { Add-Check 'engine' 'MISSING' 'Godot' "not found$(if ($env:GODOT) { ": GODOT names $env:GODOT, which isn't there" } else { '. Set GODOT to the console build, or put it into C:\DevTools\Godot' })" }

# What each target needs to be built
if ($game -and -not $game.problems) {
	if ($game.targets.Contains('windows') -and $engine) {
		$folder = Join-Path $env:APPDATA "Godot\export_templates\$(($engine -split '\.official|\.custom')[0])"
		foreach ($kind in 'debug', 'release') { $there = Test-Path -LiteralPath "$folder\windows_${kind}_x86_64.exe"; Add-Check 'tools' $(if ($there) { 'OK' } else { 'MISSING' }) "Windows $kind export" $(if ($there) { 'export template is there' } else { "no export template in $folder. With a project open: Editor > Manage Export Templates" }) }
	}
	if ($game.targets.Contains('android')) {
		$lines = @(& (Get-Process -Id $PID).Path -NoProfile -File "$PSScriptRoot\android-doctor.ps1" -Project $Project -Godot $Godot 2>&1 | ForEach-Object { "$_" -replace '\x1b\[[0-9;]*m' })
		foreach ($line in $lines) {
			if ($line -match '^(OK|WARN|MISSING)\s+([^:]+): (.*)$' -and $Matches[2] -ne 'Godot') { Add-Check 'tools' $(if ($Matches[1] -eq 'WARN') { 'NOTE' } else { $Matches[1] }) "Android, $($Matches[2])" $Matches[3] }
		}
		# It ends with its verdict, or after Godot is missing. Anything else means that it broke off, and what it didn't get to isn't fine
		if (-not ($lines -match '^(NOT )?READY|^MISSING\s+Godot:')) { Add-Check 'tools' 'MISSING' 'Android check' "it broke off$(if ($lines) { ": $(($lines | Where-Object { $_.Trim() } | Select-Object -Last 2) -join ' ')" }). All of it: android-doctor.ps1" }
	}
}

# What is optional
if ($Project) {
	$codexState = Get-CodexState $Project
	$claudeState = Get-ClaudeState $Project
	foreach ($one in @('Claude Code', $claudeState), @('Codex', $codexState)) { Add-Check 'agents' $(if ($one[1].state -eq 'on') { 'OK' } elseif ($one[1].state -eq 'off') { 'NO' } else { 'NOTE' }) $one[0] $one[1].detail }
	foreach ($one in @('Claude Code', $claudeState), @('Codex', $codexState)) { if ($one[1].note) { Add-Check 'agents' 'NOTE' $one[0] $one[1].note } }
	if ($AskCodex) {
		$answer = Read-CodexSkills $Project
		$seen = Compare-CodexSkills $answer
		$say = if ($answer.wrong) { "no answer, so this isn't known: $($answer.wrong)" } elseif (-not $seen.found) { 'it has none of GodotKit''s skills here' }
		else { "$($seen.found) skill(s) from $($seen.from -join ' and ')$(if ($seen.missing) { ", without $($seen.missing -join ', ')" })$(if ($seen.twice) { ', some of them twice' })$(if ($seen.lost) { ', some of which lead to no file' })" }
		Add-Check 'agents' $(if (-not $answer.wrong -and $seen.found -and -not ($seen.missing + $seen.twice + $seen.lost)) { 'OK' } elseif ($answer.wrong -or $seen.found) { 'NOTE' } else { 'NO' }) 'Codex, asked itself' $say
	}
	if ($codexState.state -eq 'on' -and ($note = Get-StorePowerShellNote)) { Add-Check 'agents' 'NOTE' 'PowerShell for Codex' $note }
	$rules = @('AGENTS.md', 'CLAUDE.md' | Where-Object { Test-Path -LiteralPath "$Project\$_" })
	$joined = $rules -contains 'CLAUDE.md' -and [IO.File]::ReadAllText("$Project\CLAUDE.md") -match '(?m)^@AGENTS\.md\s*$'
	Add-Check 'agents' $(if ($rules.Count -eq 2) { 'OK' } else { 'NOTE' }) 'Instructions' $(if ($rules.Count -eq 2 -and $joined) { 'AGENTS.md for both, CLAUDE.md takes it in' } elseif ($rules.Count -eq 2) { 'AGENTS.md for Codex and CLAUDE.md for Claude Code, each with its own text' } else { "$(if ($rules) { "only $rules is there" } else { 'neither AGENTS.md nor CLAUDE.md is there' }). adopt.ps1 adds what is missing" })
	if ($rules -contains 'AGENTS.md' -and $game.source -eq 'file' -and -not $game.problems) {
		$text = [IO.File]::ReadAllText("$Project\AGENTS.md"); $part = Read-PlatformPart $text
		if ($part -and $part.text -cne (Get-PlatformPart $game.primary @($game.targets.Keys) $game.dimension)) { Add-Check 'agents' 'NOTE' 'Instructions' "AGENTS.md no longer says what .gamekit.json says: '$(($part.body -split "`n")[0])', and the profile is '$(Format-GameProfile $game)'. .gamekit.json counts. To renew those lines: adopt.ps1 -Sync" }
		elseif (-not $part -and -not $text.Contains('.gamekit.json')) { Add-Check 'agents' 'NOTE' 'Instructions' 'AGENTS.md doesn''t name .gamekit.json, which has the platforms and their input. adopt.ps1 -Sync shows lines to put in' }
	}
	$file = "$Project\addons\godotkit_devtools\plugin.cfg"
	$have = if ((Test-Path -LiteralPath $file) -and [IO.File]::ReadAllText($file) -match '(?m)^version="(.*)"') { $Matches[1] }
	$new = if ([IO.File]::ReadAllText("$kit\addons\godotkit_devtools\plugin.cfg") -match '(?m)^version="(.*)"') { $Matches[1] }
	Add-Check 'optional' $(if ($have) { 'OK' } else { 'NO' }) 'In-game tools' $(if ($have) { "$have$(if ($have -ne $new) { ", this kit has $new`: devtools.ps1 -Update" })" } else { 'not in the game: devtools.ps1 -Install' })
	$file = "$Project\addons\godot_ai\plugin.cfg"
	$have = if ((Test-Path -LiteralPath $file) -and [IO.File]::ReadAllText($file) -match '(?m)^version="(.*)"') { $Matches[1] }
	Add-Check 'optional' $(if ($have) { 'OK' } else { 'NO' }) 'Live editor (MCP)' $(if ($have) { "addon $have. Who is connected: mcp-setup.ps1 -Status" } else { 'not in the game: mcp-setup.ps1' })
	$local = Read-AgentJson "$Project\.claude\settings.local.json"
	Add-Check 'optional' $(if ($local.enabledPlugins.'godotkit-gdscript@godotkit') { 'OK' } else { 'NO' }) 'Code intelligence' $(if ($local.enabledPlugins.'godotkit-gdscript@godotkit') { 'on for Claude Code. Details: intelligence.ps1' } else { 'off: intelligence.ps1 -Mode Setup -Feature gdscript. Claude Code only' })
}
. "$PSScriptRoot\blender-path.ps1"
$blender = Find-Blender ''
Add-Check 'optional' $(if ($blender.path) { 'OK' } else { 'NO' }) 'Blender' $(if ($blender.path) { $blender.path } else { "$($blender.problem) Only game-asset needs it" })

# How this game is checked and built
$workflow = @()
if ($game -and -not $game.problems) {
	$workflow += 'any change: verify -Mode Quick, Test or Full. Pictures: shot'
	foreach ($name in $game.targets.Keys) { $workflow += "$($platforms[$name].label) build$(if ($name -ne $game.primary -and $game.primary) { ', the second target' }): $($platforms[$name].script)" }
}
$code = [int][bool]($checks | Where-Object { $_.state -eq 'MISSING' })
if ($Json) {
	$about = if ($game) { [ordered]@{ source = $game.source; words = Format-GameProfile $game; dimension = $game.dimension; primary = $game.primary; targets = $game.targets; engineVersion = $game.engineVersion; renderer = $game.renderer; orientation = $game.orientation; problems = $game.problems; notes = $game.notes } }
	[ordered]@{ exit = $code; kit = [ordered]@{ version = $version; path = $kit; release = $isRelease; contract = $mine.contract; usedByGame = "$($used.folder)"; others = $others }; engine = [ordered]@{ version = $engine; path = "$exe" }; profile = $about; workflow = $workflow; checks = $checks } | ConvertTo-Json -Depth 8
	exit $code
}
$checks | ForEach-Object { '{0,-8} {1}: {2}' -f $_.state, $_.name, $_.detail }
if ($workflow) { "`nHow this game is checked, with pwsh -File godotkit.ps1 <script>:"; $workflow | ForEach-Object { "  $_" } }
"`n$(if ($code) { "NOT READY: $(@($checks | Where-Object { $_.state -eq 'MISSING' }).Count) thing(s) needed are missing or wrong." } else { 'READY: everything that is needed is there.' })"
exit $code
