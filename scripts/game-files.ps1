# The files that new-game.ps1 puts into a new game and adopt.ps1 into an old one, so that both write the same. Load it with a dot.
. "$PSScriptRoot\profile.ps1"
. "$PSScriptRoot\agents.ps1"
$script:kit = (Resolve-Path -LiteralPath "$PSScriptRoot\..").ProviderPath.TrimEnd('\')
$script:base = "$kit\templates\game-project"
# Git may have given the templates Windows line endings. Games get the others, as their .gitattributes says.
function Read-Template([string]$Path) { return [IO.File]::ReadAllText("$kit\templates\$Path").Replace("`r`n", "`n") }
$script:renderers = @{ forward_plus = 'Forward Plus'; mobile = 'Mobile'; gl_compatibility = 'GL Compatibility' }

# What a platform and its shape need in project.godot, beside what all games share: the renderer, and the lines that go to the places marked in the template
function Get-ProjectSettings([string]$Primary, [string[]]$Targets, [string]$Dimension, [string]$Orientation) {
	$display = [ordered]@{}; $handheld = [ordered]@{}; $rendering = [ordered]@{}
	if ($Primary -eq 'windows') {
		# The window starts smaller than the design size, so that it fits on a laptop, and can be resized. 2D takes the renderer that runs on the most PCs, also on Android, so that both look the same.
		$display = [ordered]@{ 'window/size/viewport_width' = 1920; 'window/size/viewport_height' = 1080; 'window/size/window_width_override' = 1280; 'window/size/window_height_override' = 720 }
		$renderer = if ($Dimension -eq '3d') { 'forward_plus' } else { 'gl_compatibility' }
		if ($renderer -ne 'forward_plus') { $rendering['renderer/rendering_method'] = "`"$renderer`""; $rendering['renderer/rendering_method.mobile'] = "`"$renderer`"" }
	} else {
		$size = if ($Orientation -eq 'portrait') { 720, 1280, 540, 960 } else { 1280, 720, 960, 540 }
		$display = [ordered]@{ 'window/size/viewport_width' = $size[0]; 'window/size/viewport_height' = $size[1]; 'window/size/window_width_override' = $size[2]; 'window/size/window_height_override' = $size[3] }
		$renderer = 'mobile'
		$rendering['renderer/rendering_method'] = '"mobile"'
	}
	if ('android' -in $Targets) {
		$handheld['window/handheld/orientation'] = [int]($Orientation -eq 'portrait')
		$rendering['textures/vram_compression/import_etc2_astc'] = 'true'
	}
	return [pscustomobject]@{ renderer = $renderer; display = $display; handheld = $handheld; rendering = $rendering }
}
function Get-ProjectText([string]$Name, $Settings) {
	$text = Read-Template 'game-project\project.godot'
	foreach ($part in 'display', 'handheld', 'rendering') {
		$lines = @($Settings.$part.Keys | ForEach-Object { "$_=$($Settings.$part[$_])`n" }) -join ''
		if (-not $text.Contains("; <$part>`n")) { throw "project.godot in the template has no place for the settings of $part" }
		$text = $text.Replace("; <$part>`n", $lines)
	}
	return $text.Replace('<Renderer>', $renderers[$Settings.renderer]).Replace('<Game name>', $Name.Replace('\', '\\').Replace('"', '\"'))
}

# One preset for each target, the first platform's first
function Get-PresetText([string[]]$Targets, [string]$PackageId) {
	$index = 0
	return (@(foreach ($name in $Targets) { (Read-Template "platforms\$name\export_preset.cfg").Replace('[preset.0', "[preset.$index").Replace('com.example.game', $PackageId).TrimEnd("`n"); $index++ }) -join "`n`n") + "`n"
}

# The part of AGENTS.md that follows from .gamekit.json: platforms and dimension, no input, since that is only in the profile. It stands between two marks, and the
# first one has a print of what is between them. So adopt.ps1 -Sync can renew it, sees if somebody has changed it by hand, and touches nothing around it.
$script:partEnd = '<!-- /godotkit:platform -->'
function Get-TextPrint([string]$Text) { return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).Substring(0, 8).ToLower() }
# text (with its marks), body, and intact: false if it was changed by hand. Nothing if there is no such part, or more than one.
function Read-PlatformPart([string]$Rules) {
	$found = [regex]::Matches($Rules.Replace("`r`n", "`n"), "(?s)<!-- godotkit:platform ?([0-9a-f]*)[^\n]*-->\n(.*?)$([regex]::Escape($partEnd))")
	if ($found.Count -eq 1) { return [pscustomobject]@{ text = $found[0].Value; body = $found[0].Groups[2].Value; intact = $found[0].Groups[1].Value -eq (Get-TextPrint $found[0].Groups[2].Value) } }
}
# Lines of the template that start with {windows}, {android}, {several} or {single} are only for games it is true of.
function Get-PlatformPart([string]$Primary, [string[]]$Targets, [string]$Dimension) {
	$others = @($Targets | Where-Object { $_ -ne $Primary } | ForEach-Object { $platforms[$_].label })
	$for = "**$($platforms[$Primary].label)**$(if ($others) { ", also for $($others -join ' and ')" })"
	$fits = @($Targets) + $(if ($others) { 'several' } else { 'single' })
	$lines = foreach ($line in (Read-PlatformPart (Read-Template 'game-project\AGENTS.md')).body.Split("`n")) { if ($line -notmatch '^\{(\w+)\} (.*)$') { $line } elseif ($Matches[1] -in $fits) { $Matches[2] } }
	$body = ($lines -join "`n").Replace('<Platforms>', $for).Replace('<Dimension>', $Dimension.ToUpper())
	return "<!-- godotkit:platform $(Get-TextPrint $body) from .gamekit.json. After a change there: pwsh -NoProfile -File godotkit.ps1 adopt -Sync -Apply -->`n$body$partEnd"
}
# AGENTS.md for a game
function Get-RulesText([string]$Name, [string]$Primary, [string[]]$Targets, [string]$Dimension, [string]$Version, [string]$Godot) {
	$text = Read-Template 'game-project\AGENTS.md'
	$text = $text.Replace((Read-PlatformPart $text).text, (Get-PlatformPart $Primary $Targets $Dimension)).Replace('<Version>', $Version)
	$text = if ($Godot) { $text.Replace('<Godot>', $Godot) } else { [regex]::Replace($text, '(?m)^Godot: `<Godot>`.*\n', '') }
	return $text.Replace('<Game name>', $Name)
}
# The launcher. From a copy of the kit that isn't a release, it names that copy.
function Get-LauncherText {
	$text = Read-Template 'game-project\godotkit.ps1'
	if (Test-ReleasedKit $kit) { return $text }
	if (-not $text.Contains("`$development = ''")) { throw 'godotkit.ps1 in the template has no $development' }
	return $text.Replace("`$development = ''", "`$development = '$($kit.Replace("'", "''"))'")
}
# Claude Code knows one marketplace of each name, for all games. If that is the released one, a game made from another copy must not replace it.
# own: this copy may be its marketplace. wrong: Claude Code's list can't be read, so nobody knows. A game then gets the settings for the release, and is complete.
function Get-Market {
	$wrong = $null
	$source = (Read-AgentJson "$claudeDir\plugins\known_marketplaces.json" ([ref]$wrong)).godotkit.source.source
	return [pscustomobject]@{ own = -not $wrong -and -not (Test-ReleasedKit $kit) -and (-not $source -or $source -eq 'directory'); wrong = $(if ($wrong) { "Claude Code's $wrong can't be read. Correct it, or let Claude Code do so; GodotKit doesn't touch it" }) }
}
function Get-ClaudeText {
	$text = Read-Template 'game-project\.claude\settings.json'
	if (-not (Get-Market).own) { return $text }
	if ($text -notmatch '"source": \{\s*"source": "github"[^}]*\},\s*"autoUpdate": true') { throw 'settings.json in the template has no marketplace to replace' }
	return $text.Replace($Matches[0], "`"source`": { `"source`": `"directory`", `"path`": $(ConvertTo-Json $kit) }")
}
# For Codex. A game made with another copy than the release gets that copy's skills through a link (Add-CodexLink), and not the installed ones beside them.
function Get-CodexText {
	$text = Read-Template 'game-project\.codex\config.toml'
	if (Test-ReleasedKit $kit) { return $text }
	return "# For Codex, which reads this file only in a folder that you trust.`n# This game works with a development copy of GodotKit. Its skills come through the link .agents/skills/godotkit, so the installed release stays off here.`n[plugins.`"godotkit@godotkit`"]`nenabled = false`n"
}

# Makes the skills available to Codex in one game. Returns what is wrong, or nothing. What it did is then still there, and doing it again harms nothing.
function Add-CodexLink([string]$Project) {
	if (Test-ReleasedKit $kit) { $state = Get-CodexState $Project; if ($state.state -ne 'on') { return $state.detail }; return }
	$place = "$Project\.agents\skills\godotkit"
	$there = Get-Item -LiteralPath $place -Force -ErrorAction Ignore
	$unsure = { $state = Get-CodexState $Project; if ($state.state -eq 'unknown') { "the skills are linked, but $($state.detail)" } }
	if ($there) {
		if ($there.LinkType -and "$($there.Target)".TrimEnd('\') -eq $kit) { return & $unsure }
		if (-not $there.LinkType) { return "$place is there already, and is a folder of yours" }
		$gone = if (-not (Test-Path -LiteralPath "$($there.Target)")) { ', which is gone' }
		return "$place is there already, and is a link to $($there.Target)$gone. To use this copy instead, remove the link first: cmd /c rmdir `"$place`""
	}
	# Without this line Git would take the whole kit into the game
	$ignore = "$Project\.gitignore"
	$old = if (Test-Path -LiteralPath $ignore) { , [IO.File]::ReadAllBytes($ignore) }
	$text = if ($null -ne $old) { [Text.Encoding]::UTF8.GetString($old) } else { '' }
	if ($text -notmatch '(?m)^/?\.agents/skills/godotkit/?\s*$') {
		$add = [Text.Encoding]::UTF8.GetBytes("$(if ($text -and -not $text.EndsWith("`n")) { "`n" })/.agents/skills/godotkit`n")
		$wrong = Set-FileSafely $ignore $old ([byte[]](@($old | Where-Object { $null -ne $_ }) + $add))
		if ($wrong) { return $wrong }
	}
	[void][IO.Directory]::CreateDirectory("$Project\.agents\skills")
	[void](New-Item -ItemType Junction -Path ([WildcardPattern]::Escape($place)) -Target $kit)
	return & $unsure
}
