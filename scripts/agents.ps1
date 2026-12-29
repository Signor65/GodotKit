# What Claude Code and Codex know of GodotKit on this PC, read from their files. Changes nothing, needs neither of them, and a damaged file of one agent is only ever
# a fact about that agent. Load it with a dot.
. "$PSScriptRoot\toml.ps1"
$script:claudeDir = [IO.Path]::GetFullPath($(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { "$HOME\.claude" }))
$script:codexDir = [IO.Path]::GetFullPath($(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { "$HOME\.codex" }))
$script:claudeClone = "$claudeDir\plugins\marketplaces\godotkit"

# A copy of the kit: folder, agent, version, contract (scripts/kit.json; 0 = from before there was one), and in 'wrong' why it can't be used, if so.
# Judges as Read-Kit in a game's godotkit.ps1 does, which can't load this file: change both. tests/agents.ps1 (whole) compares them.
function Read-KitCopy([string]$Folder, [string]$Agent = '') {
	$one = [pscustomobject]@{ folder = $Folder.TrimEnd('\', '/'); agent = $Agent; version = ''; contract = 0; wrong = '' }
	try {
		$file = "$($one.folder)\.claude-plugin\plugin.json"
		if ((Test-Path -LiteralPath $file) -and [IO.File]::ReadAllText($file) -match '"version"\s*:\s*"(\d+\.\d+\.\d+)') { $one.version = $Matches[1] }
		$file = "$($one.folder)\scripts\kit.json"
		if (-not (Test-Path -LiteralPath $file)) { if (-not (Test-Path -LiteralPath "$($one.folder)\scripts\verify.ps1")) { $one.wrong = 'it has no scripts' }; return $one }
		$list = ConvertFrom-Json ([IO.File]::ReadAllText($file))
		if ($list.contract -is [long]) { $one.contract = $list.contract }
		$lost = @($list.files | Where-Object { $about = [IO.FileInfo]"$($one.folder)\$_"; -not ($about.Exists -and $about.Length) } | ForEach-Object { "$_".Replace('/', '\') })
		if (-not ($list.files | Where-Object { $_ -is [string] -and $_ })) { $one.wrong = 'it is incomplete, or was never released: its scripts\kit.json does not list its files' }
		elseif ($lost) { $one.wrong = "it is incomplete: $($lost.Count) of its files missing or empty, such as $($lost[0])" }
	} catch { $one.wrong = "it can't be read: $($_.Exception.GetBaseException().Message)" }
	return $one
}
function Get-KitVersion([string]$Folder) { return (Read-KitCopy $Folder).version }

# The copies of the release that the two agents keep up to date. Which one a game takes, only its godotkit.ps1 decides (Get-GameKit).
function Get-ReleasedKits {
	foreach ($place in @('Claude Code', $script:claudeClone), @('Codex', "$codexDir\plugins\cache\godotkit\godotkit\*"), @('Codex', "$codexDir\.tmp\marketplaces\godotkit")) {
		foreach ($dir in Get-Item $place[1] -Force -ErrorAction Ignore) { Read-KitCopy $dir.FullName $place[0] }
	}
}
# One text for all scripts of a copy, to compare two of them, whatever line endings Git gave them
function Get-KitPrint([string]$Folder) {
	return (Get-ChildItem -LiteralPath "$Folder\scripts" -Recurse -File -Force | Where-Object Extension -in '.ps1', '.gd', '.py', '.json' | Sort-Object FullName | ForEach-Object { $_.FullName.Substring($Folder.Length) + [IO.File]::ReadAllText($_.FullName).Replace("`r", '') }) -join "`n"
}
# The copy that a game's own godotkit.ps1 runs: folder, or in 'wrong' why it finds none. Nothing if the game has no launcher, or one that can't tell.
function Get-GameKit([string]$Project) {
	$file = "$Project\godotkit.ps1"
	if (-not (Test-Path -LiteralPath $file) -or -not [IO.File]::ReadAllText($file).Contains("-eq 'where'")) { return }
	$said = @(& (Get-Process -Id $PID).Path -NoProfile -File $file where 2>&1)
	if ($LASTEXITCODE -eq 0) { return [pscustomobject]@{ folder = "$($said | Where-Object { $_ -is [string] } | Select-Object -Last 1)"; wrong = '' } }
	return [pscustomobject]@{ folder = ''; wrong = ($said -join ' ') -replace '^GODOTKIT: ' }
}
# Is this copy of the kit one that an agent keeps? Then it can move with the next update, and no game may name its folder.
function Test-ReleasedKit([string]$Folder) {
	foreach ($top in $script:claudeClone, "$claudeDir\plugins\cache", "$codexDir\.tmp\marketplaces", "$codexDir\plugins\cache") { if ("$Folder\".StartsWith("$top\", [StringComparison]::OrdinalIgnoreCase)) { return $true } }
	return $false
}

# A JSON file of an agent, or nothing. $Wrong gets the name of one that is there and can't be used.
function Read-AgentJson([string]$Path, [ref]$Wrong = ([ref]$null)) {
	if (-not (Test-Path -LiteralPath $Path)) { return }
	try { return ConvertFrom-Json ([IO.File]::ReadAllText($Path)) } catch { $Wrong.Value = $Path }
}
# The skills folders that a copy of the kit has too few of, compared with this one
function Get-LostSkills([string]$Folder) { return @((Get-ChildItem -LiteralPath "$PSScriptRoot\..\skills" -Directory -ErrorAction Ignore).Name | Where-Object { -not (Test-Path -LiteralPath "$Folder\skills\$_\SKILL.md") }) }

# state: 'on', 'off' or 'unknown', in words why, and in 'note' what else is worth knowing. 'unknown' means that a file can't be read, not that the skills are missing.
function New-State([string]$State, [string]$Detail, [string]$Note = '') { return [pscustomobject]@{ state = $State; detail = $Detail; note = $Note } }

function Get-ClaudeState([string]$Project) {
	if (-not (Test-Path -LiteralPath $script:claudeDir)) { return New-State 'off' 'Claude Code is not set up on this PC' }
	$on = $null; $wrong = $null
	foreach ($file in "$claudeDir\settings.json", "$Project\.claude\settings.json", "$Project\.claude\settings.local.json") { $value = (Read-AgentJson $file ([ref]$wrong)).enabledPlugins.'godotkit@godotkit'; if ($null -ne $value) { $on = $value } }
	$market = (Read-AgentJson "$claudeDir\plugins\known_marketplaces.json" ([ref]$wrong)).godotkit
	if ($wrong) { return New-State 'unknown' "$wrong can't be read, so whether the skills are on isn't known. Correct that file; GodotKit doesn't touch it" }
	if (-not $on) { return New-State 'off' 'the skills are not on in this game: claude plugin install godotkit@godotkit --scope project' }
	if (-not $market) { return New-State 'unknown' 'on in this game, and not downloaded yet: Claude Code offers that when you open the folder' }
	$from = if ($market.source.path) { $market.source.path } elseif ($market.source.repo) { "$($market.source.repo), $($market.source.ref)" }
	# Each game has its own installed version, which can be behind the scripts
	$installed = @((Read-AgentJson "$claudeDir\plugins\installed_plugins.json" ([ref]$wrong)).plugins.'godotkit@godotkit' | Where-Object { $_.scope -eq 'user' -or "$($_.projectPath)".TrimEnd('\') -eq $Project })[-1]
	if ($wrong) { return New-State 'unknown' "$wrong can't be read, so whether the skills are installed for this game isn't known. GodotKit doesn't touch that file" }
	# Claude Code doesn't load a plugin that a game's settings only turn on
	if (-not $installed) { return New-State 'off' 'turned on in this game, but not installed for it. In this folder: claude plugin install godotkit@godotkit --scope project' }
	$old = if ($installed.installPath -and (Test-Path -LiteralPath $installed.installPath) -and (Read-KitCopy $installed.installPath).contract -lt (Read-KitCopy "$PSScriptRoot\..").contract) { "The skills that Claude Code has for this game, $($installed.version), are older than its files. In this folder: claude plugin marketplace update godotkit, then claude plugin update godotkit@godotkit --scope $($installed.scope)" }
	return New-State 'on' "the skills are on, $(if ($installed.version) { "version $($installed.version), " })from $from" $old
}

# Does Codex read the .codex/config.toml of this folder? It looks for a decision about the folder itself, then about the top of its project, then of its Git
# repository, and the first one counts. A folder above without .git doesn't. Names are compared as Codex does: whole, with backslashes, in any case.
function Test-CodexTrust([string]$Project, $User) {
	$markers = Get-TomlValue $User 'project_root_markers'
	$markers = @(if ($null -ne $markers) { $markers } else { '.git' })
	$top = $git = ''
	for ($up = $Project; $up; $up = Split-Path $up) {
		if (-not $top -and ($markers | Where-Object { $_ -is [string] -and $_ -and (Test-Path -LiteralPath (Join-Path $up $_)) })) { $top = $up }
		if (-not $git -and (Test-Path -LiteralPath "$up\.git")) { $git = $up }
	}
	# In a worktree .git is a file, and the repository is the main one
	if ($git -and (Test-Path -LiteralPath "$git\.git" -PathType Leaf) -and [IO.File]::ReadAllText("$git\.git") -match '(?m)^gitdir:\s*(.+?)[\\/]\.git[\\/]worktrees[\\/]') { $git = [IO.Path]::GetFullPath($Matches[1], $git) }
	$all = Get-TomlValue $User 'projects'
	if ($all -isnot [Collections.IDictionary]) { return $false }
	foreach ($folder in $Project, $top, $git | Where-Object { $_ }) {
		foreach ($name in $all.Keys) { if ($name -eq $folder) { $level = Get-TomlValue $all $name, 'trust_level'; if ($level) { return $level -ceq 'trusted' } } }
	}
	return $false
}

# From Codex's files. Of its settings, which can hold secrets, only what is asked for here is ever shown. Read-CodexSkills asks Codex itself.
function Get-CodexState([string]$Project) {
	# Skills that lie in the game, or above it up to the top of the repository. They load without trust.
	$linked = @(); $broken = ''
	$above = @(for ($up = $Project; $up; $up = Split-Path $up) { $up; if (Test-Path -LiteralPath "$up\.git") { break } })
	foreach ($up in $(if (Test-Path -LiteralPath "$($above[-1])\.git") { $above } else { $Project })) {
		$link = Get-Item -LiteralPath "$up\.agents\skills\godotkit" -Force -ErrorAction Ignore
		if ($link) {
			$to = if ($link.LinkType) { "$($link.Target)" } else { $link.FullName }
			$lost = @(Get-LostSkills $to)
			if (-not (Test-Path -LiteralPath $to)) { $broken = "$($link.FullName) leads to $to, which is gone. Remove the link (cmd /c rmdir `"$($link.FullName)`"), then: adopt.ps1 -Codex -Apply" }
			elseif ($lost) { $broken = "$($link.FullName) leads to $to, which lacks $(if ($lost -contains 'game-build') { 'the skills' } else { $lost -join ', ' })" } else { $linked += $to }
		}
	}
	if (-not $linked -and $broken) { return New-State 'off' $broken }
	if (-not (Test-Path -LiteralPath $script:codexDir)) { return New-State 'off' "Codex is not set up on this PC$(if ($linked) { "; the skills are linked from $($linked[0])" })" }
	$user = $own = $null
	foreach ($file in "$codexDir\config.toml", "$Project\.codex\config.toml") {
		if (-not (Test-Path -LiteralPath $file)) { continue }
		$first = $file -eq "$codexDir\config.toml"
		if (-not $first -and -not (Test-CodexTrust $Project $user)) { continue }
		try { $read = ConvertFrom-Toml ([IO.File]::ReadAllText($file)) }
		catch { return New-State 'unknown' "$file can't be read$(if ($_.Exception.GetBaseException() -is [FormatException]) { ", $($_.Exception.GetBaseException().Message)" }), so whether the skills are on isn't known. Codex doesn't start with a file that is not valid TOML. Correct it; GodotKit doesn't touch it" }
		if ($first) { $user = $read } else { $own = $read }
	}
	$trusted = Test-CodexTrust $Project $user
	# Codex lays the game's settings over the user's. An entry without 'enabled' is on.
	$path = 'plugins', 'godotkit@godotkit'
	$general = Get-TomlValue $user ($path + 'enabled'); $special = Get-TomlValue $own ($path + 'enabled')
	$everywhere = $null -ne (Get-TomlValue $user $path) -and $general -isnot [bool] -or $general -eq $true
	$here = if ($special -is [bool]) { $special } elseif ($general -is [bool]) { $general } else { $everywhere -or $null -ne (Get-TomlValue $own $path) }
	if ((Get-TomlValue $own 'features', 'plugins') -eq $false -or ($null -eq (Get-TomlValue $own 'features', 'plugins') -and (Get-TomlValue $user 'features', 'plugins') -eq $false)) { $here = $everywhere = $false }
	$copy = @(Get-Item "$codexDir\plugins\cache\godotkit\godotkit\*" -ErrorAction Ignore | Sort-Object { try { [version]$_.Name } catch { [version]'0.0' } })[-1]
	$notes = @()
	if ($everywhere) { $notes += "Codex has the skills in every other folder too: below [plugins.`"godotkit@godotkit`"] in $codexDir\config.toml, set enabled = false. Games turn them on themselves" }
	if ($linked) {
		if ($here -and $copy) { $notes = @("Codex has each skill twice here, linked from $($linked[0]) and installed: $(if ($trusted) { 'set enabled = false below [plugins."godotkit@godotkit"] in .codex/config.toml' } else { 'trust this folder in Codex, so that it reads .codex/config.toml, or turn the installed ones off in its own settings' })") + $notes }
		if ($linked.Count -gt 1) { $notes += "Codex finds linked skills in $($linked.Count) places above each other: $($linked -join ', ')" }
		return New-State 'on' "the skills are linked from $($linked[0])" ($notes -join '. ')
	}
	if (-not $here) {
		if (-not $trusted -and (Test-Path -LiteralPath "$Project\.codex\config.toml")) { return New-State 'off' "$(if ($copy) { "installed ($($copy.Name)), but " })Codex reads .codex/config.toml only in a folder that you trust. Open this one in Codex and say so" }
		return New-State 'off' 'the skills are not on in this game: .codex/config.toml needs [plugins."godotkit@godotkit"] with enabled = true'
	}
	if (-not $copy) { return New-State 'off' "on in this game, but not installed on this PC: codex plugin marketplace add $(Get-ReleaseSource), then codex plugin add godotkit@godotkit" }
	if ($lost = @(Get-LostSkills $copy.FullName)) { return New-State 'off' "$($copy.FullName) is on, but lacks $($lost -join ', '). Get it again: codex plugin marketplace upgrade godotkit" }
	if ((Read-KitCopy $copy.FullName).contract -lt (Read-KitCopy "$PSScriptRoot\..").contract) { $notes += "The skills that Codex has, $($copy.Name), are older than this copy of GodotKit: codex plugin marketplace upgrade godotkit" }
	return New-State 'on' "the skills are on, version $($copy.Name)" ($notes -join '. ')
}

function Find-Codex {
	$exe = (Get-Command codex -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
	if ($exe) { return $exe }
	try { return (Get-AppxPackage OpenAI.Codex -ErrorAction Stop | ForEach-Object { "$($_.InstallLocation)\app\resources\codex.exe" } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -Last 1) } catch { return }
}
# Codex's own list of the skills it has in a folder: name, path, enabled. Works offline and without a login. 'wrong' says why there is no answer: no list is not an empty one.
# This starts Codex for a moment, with its settings folder, where it keeps its logs as at every start.
function Read-CodexSkills([string]$Folder, [string]$Exe = (Find-Codex), [int]$Seconds = 30) {
	$answer = [pscustomobject]@{ skills = @(); errors = @(); wrong = '' }
	if (-not $Exe) { $answer.wrong = 'Codex is not on this PC'; return $answer }
	$about = [Diagnostics.ProcessStartInfo]::new($Exe, [string[]]@('app-server'))
	$about.RedirectStandardInput = $about.RedirectStandardOutput = $about.RedirectStandardError = $true; $about.UseShellExecute = $false; $about.CreateNoWindow = $true; $about.WorkingDirectory = $Folder
	$run = $null
	try {
		$run = [Diagnostics.Process]::Start($about)
		$noise = $run.StandardError.ReadToEndAsync(); [void]$noise
		foreach ($line in '{"id":1,"method":"initialize","params":{"clientInfo":{"name":"godotkit","version":"1"}}}', '{"method":"initialized"}', (ConvertTo-Json @{ id = 2; method = 'skills/list'; params = @{ cwds = @($Folder); forceReload = $true } } -Depth 5 -Compress)) { $run.StandardInput.WriteLine($line) }
		$run.StandardInput.Flush()
		$until = [DateTime]::UtcNow.AddSeconds($Seconds); $said = $null
		while (-not $said) {
			$next = $run.StandardOutput.ReadLineAsync()
			$left = [int]($until - [DateTime]::UtcNow).TotalMilliseconds
			if ($left -le 0 -or -not $next.Wait($left)) { $answer.wrong = "Codex gave no answer in $Seconds s"; return $answer }
			if ($null -eq $next.Result) { $answer.wrong = 'Codex ended without an answer'; return $answer }
			$message = try { ConvertFrom-Json $next.Result -Depth 60 } catch { $null }
			if ($message.id -eq 2) { $said = $message }
		}
		if ($said.error) { $answer.wrong = "Codex says: $(("$($said.error.message)" -split "`n")[0])"; return $answer }
		$entry = @($said.result.data)[0]
		if (-not $entry -or 'skills' -notin $entry.PSObject.Properties.Name -or @($entry.skills | Where-Object { -not $_.name -or -not $_.path -or $_.enabled -isnot [bool] })) { $answer.wrong = 'Codex answered in a form that this GodotKit doesn''t know (skills/list)'; return $answer }
		$answer.skills = @($entry.skills | ForEach-Object { [pscustomobject]@{ name = $_.name; path = $_.path; enabled = $_.enabled } })
		# Only the first line of each: more would show what is in a settings file
		$answer.errors = @($entry.errors | ForEach-Object { ("$($_.message)" -split "`n")[0] })
		if (-not $answer.skills -and $answer.errors) { $answer.wrong = "Codex says: $($answer.errors[0])" }
	} catch { $answer.wrong = "Codex could not be asked: $($_.Exception.GetBaseException().Message)" }
	finally { if ($run) { try { $run.StandardInput.Close(); if (-not $run.WaitForExit(3000)) { $run.Kill($true) } } catch { } finally { $run.Dispose() } } }
	return $answer
}
# What that list says of GodotKit: which of its skills are missing, there twice, or lead nowhere, and the folders they come from. All empty but 'from' when it is right.
function Compare-CodexSkills($Answer) {
	$mine = @($Answer.skills | Where-Object { $_.enabled -and $_.name -like 'godotkit:*' })
	$want = @((Get-ChildItem -LiteralPath "$PSScriptRoot\..\skills" -Directory).Name)
	return [pscustomobject]@{
		found = $mine.Count
		missing = @($want | Where-Object { "godotkit:$_" -notin $mine.name })
		twice = @($mine | Group-Object name | Where-Object Count -gt 1 | ForEach-Object Name)
		lost = @($mine | Where-Object { -not (Test-Path -LiteralPath $_.path -PathType Leaf) } | ForEach-Object path)
		from = @($mine | ForEach-Object { Split-Path (Split-Path (Split-Path $_.path)) } | Sort-Object -Unique)
	}
}
# Codex runs commands as another Windows user, who can't start an app of the Microsoft Store. $Found: every pwsh.exe on PATH
function Get-StorePowerShellNote([string[]]$Found = @((Get-Command pwsh.exe -All -CommandType Application -ErrorAction Ignore).Source)) {
	if ($Found -and -not ($Found | Where-Object { $_ -notlike '*\WindowsApps\*' })) { return "PowerShell 7 is here only from the Microsoft Store, and Codex's sandbox can't start that one. Codex then asks to run each script outside of it. The README has a way around that, under Troubleshooting" }
}
# 'owner/repo --ref release', as the template for games has it
function Get-ReleaseSource {
	$source = (Read-AgentJson "$PSScriptRoot\..\templates\game-project\.claude\settings.json").extraKnownMarketplaces.godotkit.source
	return "$($source.repo) --ref $($source.ref)"
}
