<#
.SYNOPSIS
  Tests that GodotKit is one kit for Claude Code and Codex, and that neither needs the other. Takes under a minute.
.DESCRIPTION
  Everything happens in the temp folder, with settings folders of its own for both agents: the user's are neither read nor changed. Groups:
    skills    what the skills say: no words of one agent only, every file and script they name exists, the shared lines are the same everywhere
    manifests the two manifests and marketplaces agree
    launcher  godotkit.ps1 in a game: which copy it takes, what it passes on, what it says when there is none
    copies    both agents with copies of different age and content, and what doctor.ps1 says about them
    whole     copies that lack files: which one a game takes then, and that doctor.ps1 thinks the same as godotkit.ps1
    alone     a game made and checked with only one of the agents on the PC, from its own copy of the kit
    apart     damaged files of one agent, and extras that can't be set up: the game is made all the same
    states    what doctor.ps1 says about each agent
    toml      the reader for Codex's settings against a list of cases and against Python's, and adding to such a file when something goes wrong
    editor    mcp-setup.ps1 -Agent Codex, with a stand-in for uvx: nothing is downloaded
    codex     which skills Codex itself says it has, by its own list and not by the text it is given, and whether doctor.ps1 agrees. Skipped if there is no Codex
    claude    claude plugin validate. Skipped if there is no Claude Code
  Whether an agent picks the right skill for a request shows only in a live session, not here.
  Exit codes: 0 all passed, 1 a check failed.
.EXAMPLE
  pwsh -File tests/agents.ps1
  pwsh -File tests/agents.ps1 -Only launcher,states -Keep
#>
#Requires -Version 7.5
param([string[]]$Only = @(), [switch]$Keep)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path "$PSScriptRoot\..").ProviderPath
$shell = (Get-Process -Id $PID).Path
$clock = [Diagnostics.Stopwatch]::StartNew()
$groups = 'skills', 'manifests', 'launcher', 'copies', 'whole', 'alone', 'apart', 'states', 'toml', 'editor', 'codex', 'claude'
$Only = @($Only -split ',' | Where-Object { $_ })
foreach ($one in $Only) { if ($one -notin $groups) { Write-Output "CANNOT RUN: no group '$one'. There are: $($groups -join ', ')"; exit 2 } }
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit agents $PID"
[void](New-Item -ItemType Directory $root)
$script:bad = $script:done = 0; $script:out = ''
function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { $script:done++; Write-Output "$(if ($Ok) { 'PASS' } else { 'FAIL' }) $What"; if (-not $Ok) { $script:bad++; if ($Shown) { Write-Output "    $($Shown.Substring(0, [math]::Min(1500, $Shown.Length)))" } } }
$saved = @{}; foreach ($name in 'CLAUDE_CONFIG_DIR', 'CODEX_HOME', 'GODOTKIT_HOME', 'USERPROFILE', 'APPDATA', 'PATH', 'CLAUDECODE') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
function Restore-Env { foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) } }
# A PC of its own: no agent on it yet
function Use-Computer([string]$Name) {
	$script:pc = "$root\$Name"; [void](New-Item -ItemType Directory -Force $script:pc)
	$env:CLAUDE_CONFIG_DIR = "$pc\claude"; $env:CODEX_HOME = "$pc\codex"; $env:GODOTKIT_HOME = ''
}
function Invoke-Script([string]$File, [string[]]$With) { $script:out = @(& $shell -NoProfile -File $File @With 2>&1 | ForEach-Object { "$_" }) -join "`n"; return $LASTEXITCODE }
function Copy-Kit([string]$To, [string]$Version = '') {
	[void](New-Item -ItemType Directory -Force $To)
	Copy-Item "$repo\scripts", "$repo\templates", "$repo\.claude-plugin", "$repo\.codex-plugin", "$repo\.agents", "$repo\skills", "$repo\addons" $To -Recurse
	if ($Version) { foreach ($file in "$To\.claude-plugin\plugin.json", "$To\.codex-plugin\plugin.json") { [IO.File]::WriteAllText($file, ([IO.File]::ReadAllText($file) -replace '("version"\s*:\s*")[^"]+', "`${1}$Version")) } }
}
# Folders with links to the kit: the links go first, as links
function Remove-Tree([string]$Folder) {
	Get-ChildItem -LiteralPath $Folder -Recurse -Directory -Force -Attributes ReparsePoint -ErrorAction Ignore | ForEach-Object { [IO.Directory]::Delete($_.FullName) }
	for ($i = 0; $i -lt 10 -and (Test-Path -LiteralPath $Folder); $i++) { try { Remove-Item -LiteralPath $Folder -Recurse -Force -ErrorAction Stop } catch { Start-Sleep -Milliseconds 500 } }
}
# Stands for a kit where only the launcher matters
function New-Stub([string]$To, [string]$Version, [int]$Contract = 1) {
	[void](New-Item -ItemType Directory -Force "$To\scripts", "$To\.claude-plugin")
	if ($Contract) { [IO.File]::WriteAllText("$To\scripts\kit.json", "{ `"contract`": $Contract, `"files`": [`"scripts/verify.ps1`", `"scripts/doctor.ps1`"] }") }
	[IO.File]::WriteAllText("$To\.claude-plugin\plugin.json", "{ `"version`": `"$Version`" }")
	[IO.File]::WriteAllText("$To\scripts\verify.ps1", "param([string]`$Project, [string]`$Mode, [string[]]`$Steps, [switch]`$Json) Write-Output `"$Version|`$Project|`$Mode|`$(`$Steps -join '+')|`$Json`"; exit 7")
	[IO.File]::WriteAllText("$To\scripts\doctor.ps1", "param([string]`$Project) Write-Output `"doctor $Version `$Project`"")
	[IO.File]::WriteAllText("$To\scripts\count.ps1", "param([string]`$Project) Write-Output `"`$(`$args.Count) more`"")
	[IO.File]::WriteAllText("$To\scripts\api.ps1", "param([string]`$Class) Write-Output `"api `$Class`"")
}

try {
	foreach ($group in $groups | Where-Object { -not $Only -or $_ -in $Only }) {
		Write-Output "--- $group"
		Restore-Env
		switch ($group) {
			'skills' {
				$files = @(Get-ChildItem "$repo\skills" -Recurse -Filter *.md | ForEach-Object { [pscustomobject]@{ name = $_.FullName.Substring($repo.Length + 8).Replace('\', '/'); skill = $_.FullName.Substring($repo.Length + 8).Split('\')[0]; text = [IO.File]::ReadAllText($_.FullName).Replace("`r`n", "`n") } })
				$mains = @($files | Where-Object name -like '*/SKILL.md')
				Assert 'there are nine skills' ($mains.Count -eq 9) "$($mains.name)"
				$words = '\$\{?CLAUDE_|\$ARGUMENTS|/godotkit:|\.claude[/\\]|mcp__|Plan Mode|/code-review|Claude session'
				$wrong = @($files | Where-Object { $_.text -match $words } | ForEach-Object { "$($_.name): $([regex]::Match($_.text, $words).Value)" })
				Assert 'none uses something that only one agent has' (-not $wrong) ($wrong -join ', ')
				$wrong = @($files | Where-Object { $_.text -match 'CLAUDE\.md' -and $_.text -match '(?<!`AGENTS\.md` or )`CLAUDE\.md`' } | ForEach-Object name)
				Assert '  and where one looks for a game''s rules, both files are named' (-not $wrong) ($wrong -join ', ')
				foreach ($line in 'Paths: ', '**Platform first.** ') {
					$each = @($mains | ForEach-Object { [pscustomobject]@{ skill = $_.skill; line = ($_.text -split "`n" | Where-Object { $_.StartsWith($line) }) } } | Where-Object line)
					Assert "  the line '$($line.Trim())' is the same in $(if ($line -like 'Paths*') { 'all' } else { 'all but game-puzzle' })" ($each.Count -eq $(if ($line -like 'Paths*') { 9 } else { 8 }) -and @($each.line | Sort-Object -Unique).Count -eq 1) ($each.skill -join ', ')
				}
				$lost = foreach ($file in $files) {
					foreach ($m in [regex]::Matches($file.text, '<kit>/([\w./<>-]+)')) { $path = $m.Groups[1].Value.TrimEnd('.'); if ($path -notmatch '<' -and -not (Test-Path "$repo\$path")) { "$($file.name): <kit>/$path" } }
					foreach ($m in [regex]::Matches($file.text, '`references/([\w-]+\.md)`')) { if (-not (Test-Path "$repo\skills\$($file.skill)\references\$($m.Groups[1].Value)")) { "$($file.name): references/$($m.Groups[1].Value)" } }
					# A file named alone is beside this one, or in the skill that the same line names
					foreach ($line in $file.text -split "`n") { foreach ($m in [regex]::Matches($line, '`([a-z][a-z-]+\.md)`')) { $folders = @($file.skill) + @([regex]::Matches($line, 'game-[a-z]+') | ForEach-Object Value); if (-not ($folders | Where-Object { Test-Path "$repo\skills\$_\references\$($m.Groups[1].Value)" })) { "$($file.name): $($m.Groups[1].Value)" } } }
					foreach ($m in [regex]::Matches($file.text, '`(?:scripts/)?([a-z][a-z-]+\.ps1)')) { if ($m.Groups[1].Value -notin 'run.ps1', 'godotkit.ps1' -and -not (Test-Path "$repo\scripts\$($m.Groups[1].Value)")) { "$($file.name): $($m.Groups[1].Value)" } }
				}
				$lost = @($lost) + @(foreach ($file in $files) { foreach ($m in [regex]::Matches($file.text, '<gk> ([a-z][a-z-]*)')) { if (-not (Test-Path "$repo\scripts\$($m.Groups[1].Value).ps1")) { "$($file.name): $($m.Value)" } } }) | Where-Object { $_ }
				Assert 'every file and script that they name exists' (-not $lost) ($lost -join ', ')
				# Through godotkit.ps1, so that a skill never runs another copy than the game. new-game and adopt come before there is one.
				$direct = @(foreach ($file in $files) { foreach ($line in $file.text -split "`n" | Where-Object { $_ -notlike 'Paths: *' }) { foreach ($m in [regex]::Matches($line, '<kit>/scripts/([\w-]+)\.ps1')) { if ($m.Groups[1].Value -notin 'new-game', 'adopt') { "$($file.name): $($m.Value)" } } } })
				Assert '  and none runs a script of its own copy, past the game''s godotkit.ps1' (-not $direct) ($direct -join ', ')
				$orphans = foreach ($file in $files | Where-Object name -notlike '*/SKILL.md') { $leaf = $file.name.Split('/')[-1]; if (-not ($files | Where-Object { $_.name -ne $file.name -and $_.text.Contains($leaf) })) { $file.name } }
				# PowerShell gives a program 'a','b' as two arguments, so the second one lands in the next parameter
				$lists = @(Get-ChildItem "$repo\skills", "$repo\scripts", "$repo\templates" -Recurse -Include *.md, *.ps1 | Select-String -Pattern "pwsh .*-File .* '[^']*','" | ForEach-Object { "$($_.Filename):$($_.LineNumber)" })
				Assert '  and no example passes a list that pwsh -File would tear apart' (-not $lists) ($lists -join ', ')
				Assert '  and every reference is named somewhere' (-not $orphans) ($orphans -join ', ')
				# What is only for one platform belongs into its reference
				$mobile = 'game-build/references/mobile.md', 'game-polish/references/ui-mobile.md', 'game-verify/references/device.md', 'game-release/references/android.md', 'game-release/references/play-store.md'
				$desktop = 'game-build/references/desktop.md', 'game-polish/references/ui-desktop.md', 'game-verify/references/windows.md', 'game-release/references/windows.md'
				Assert 'each platform has its references, and a skill that has one names the other' (-not ($mobile + $desktop | Where-Object { $_ -notin $files.name }) -and -not ('game-build', 'game-polish', 'game-verify', 'game-release' | Where-Object { $skill = $_; $main = ($mains | Where-Object skill -eq $skill).text; @($mobile + $desktop | Where-Object { $_ -like "$skill/*" -and -not $main.Contains($_.Substring($skill.Length + 1)) }) }))
				$deaf = @($desktop + $mobile | Where-Object { $_ -match 'game-(build|polish)' } | Where-Object { $name = $_; ($files | Where-Object name -eq $name).text -notmatch '`input` \(?.*\.gamekit\.json|`input` count\*\* \(`\.gamekit\.json`\)' })
				Assert '  those for controls and interface go by the inputs of the profile' (-not $deaf) ($deaf -join ', ')
				$leak = @($files | Where-Object { $_.name -in $desktop -and $_.text -match '\b(adb|APK|AAB|safe area|haptic|thumb)\b' }).name + @($files | Where-Object { $_.name -in $mobile -and $_.text -match 'Alt\+Tab|windows-test|ultrawide|WASD' }).name | Where-Object { $_ }
				Assert '  and none has the other''s subjects' (-not $leak) ($leak -join ', ')
				$first = @($mains | Where-Object { $_.text -match 'Android first|540x1200|(?i)phone[^.\n]{0,40} by default' }).name
				Assert '  no skill starts from a phone' (-not $first) ($first -join ', ')
			}
			'manifests' {
				$claude = Get-Content "$repo\.claude-plugin\plugin.json" -Raw | ConvertFrom-Json; $codex = Get-Content "$repo\.codex-plugin\plugin.json" -Raw | ConvertFrom-Json
				$claudeMarket = Get-Content "$repo\.claude-plugin\marketplace.json" -Raw | ConvertFrom-Json; $codexMarket = Get-Content "$repo\.agents\plugins\marketplace.json" -Raw | ConvertFrom-Json
				Assert 'one name and one version for both agents' ($claude.name -ceq $codex.name -and $claude.version -ceq $codex.version -and $claude.name -ceq 'godotkit') "$($claude.version), $($codex.version)"
				Assert 'one name for the marketplace, and the plugin is the whole repository in both' ($claudeMarket.name -ceq $codexMarket.name -and @($codexMarket.plugins).Count -eq 1 -and $codexMarket.plugins[0].source.path -eq './' -and @($claudeMarket.plugins | Where-Object name -eq 'godotkit').source -eq './')
				Assert 'Codex takes the same skills folder' ((Resolve-Path "$repo\$($codex.skills)").ProviderPath.TrimEnd('\') -eq "$repo\skills")
				Assert 'the kit''s own CLAUDE.md takes in AGENTS.md and repeats nothing' ((Get-Content "$repo\CLAUDE.md")[0] -ceq '@AGENTS.md' -and -not (Get-Content "$repo\CLAUDE.md" | Where-Object { $_.Length -gt 40 -and [IO.File]::ReadAllText("$repo\AGENTS.md").Contains($_) }))
				Assert '  and AGENTS.md is small enough for Codex, with paths that exist' ((Get-Item "$repo\AGENTS.md").Length -lt 32000 -and -not ([regex]::Matches([IO.File]::ReadAllText("$repo\AGENTS.md"), '`((?:scripts|tests|templates|addons|docs|skills)/[\w./-]+)`') | Where-Object { -not (Test-Path "$repo\$($_.Groups[1].Value)") }))
			}
			'launcher' {
				Use-Computer 'pc launcher'
				$game = "$pc\My Game"; [void](New-Item -ItemType Directory $game); $file = "$game\godotkit.ps1"
				Copy-Item "$repo\templates\game-project\godotkit.ps1" $file
				$clone = "$pc\claude\plugins\marketplaces\godotkit"; $codexClone = "$pc\codex\.tmp\marketplaces\godotkit"; $cache = "$pc\codex\plugins\cache\godotkit\godotkit"
				Assert 'no kit on the PC: 2, and what to do' ((Invoke-Script $file 'verify') -eq 2 -and $out -match 'not installed' -and $out -match 'Codex') $out
				New-Stub $clone '3.0.0'
				Assert 'only Claude Code''s copy: that one, with the game''s folder, and its exit code' ((Invoke-Script $file 'verify', '-Mode', 'Quick') -eq 7 -and $out -eq "3.0.0|$game|Quick||False") $out
				Assert '  lists, switches and spaces arrive' ((Invoke-Script $file 'verify', '-Steps', 'a,b', '-Json', '-Mode', 'x y') -eq 7 -and $out -eq "3.0.0|$game|x y|a,b|True") $out
				Assert '  a script without -Project gets none, and -Project of one''s own is kept' ((Invoke-Script $file 'api', '-Class', 'Node') -eq 0 -and $out -eq 'api Node' -and (Invoke-Script $file 'verify', '-Project', 'D:\x') -eq 7 -and $out -match '\|D:\\x\|') $out
				Assert '  a script alone gets the game and nothing else, not an empty argument' ((Invoke-Script $file 'count') -eq 0 -and $out -eq '0 more' -and (Invoke-Script $file 'count', 'x') -eq 0 -and $out -eq '1 more') $out
				Assert '  without arguments it is the doctor' ((Invoke-Script $file @()) -eq 0 -and $out -eq "doctor 3.0.0 $game") $out
				Assert '  an unknown script: 2, and which there are' ((Invoke-Script $file 'nope') -eq 2 -and $out -match "no script 'nope'") $out
				Assert '  and nothing outside the scripts folder' ((Invoke-Script $file '..\x') -eq 2) $out
				New-Stub "$cache\3.0.9" '3.0.9'; New-Stub "$cache\3.0.10" '3.0.10'
				Assert 'Codex has a newer one: the newest, by number and not by letters' ((Invoke-Script $file 'verify') -eq 7 -and $out -like '3.0.10|*') $out
				New-Stub $codexClone '3.1.0'
				Assert '  also in its clone' ((Invoke-Script $file 'verify') -eq 7 -and $out -like '3.1.0|*') $out
				Remove-Item -LiteralPath "$pc\claude" -Recurse -Force
				Assert 'only Codex: works as well' ((Invoke-Script $file 'verify') -eq 7 -and $out -like '3.1.0|*') $out
				New-Stub "$pc\dev kit's" '0.0.1'
				$env:GODOTKIT_HOME = "$pc\dev kit's"; Assert 'GODOTKIT_HOME decides' ((Invoke-Script $file 'verify') -eq 7 -and $out -like '0.0.1|*') $out
				Assert '  "where" shows the copy in use' ((Invoke-Script $file 'where') -eq 0 -and $out -eq "$pc\dev kit's") $out
				New-Stub "$pc\old kit" '9.0.0' 0
				$env:GODOTKIT_HOME = "$pc\old kit"; Assert '  and if it names one that is too old for the game: 2, not run and no other copy instead' ((Invoke-Script $file 'verify') -eq 2 -and $out -match 'GODOTKIT_HOME names.*too old') $out
				$env:GODOTKIT_HOME = "$pc\gone"; Assert '  and if it names nothing: 2, no other copy instead' ((Invoke-Script $file 'verify') -eq 2 -and $out -match 'GODOTKIT_HOME names') $out
				$env:GODOTKIT_HOME = ''
				[IO.File]::WriteAllText($file, [IO.File]::ReadAllText($file).Replace("`$development = ''", "`$development = '$pc\dev kit''s'"))
				Assert 'a game of a development copy uses that one, not the release' ((Invoke-Script $file 'verify') -eq 7 -and $out -like '0.0.1|*') $out
				Remove-Item -LiteralPath "$pc\dev kit's" -Recurse -Force
				Assert '  and says so if it is gone' ((Invoke-Script $file 'verify') -eq 2 -and $out -match 'development.*names') $out
			}
			'copies' {
				Use-Computer 'pc copies'
				$game = "$pc\Game"; [void](New-Item -ItemType Directory $game); $file = "$game\godotkit.ps1"; [IO.File]::WriteAllText("$game\project.godot", "config_version=5`n")
				Copy-Item "$repo\templates\game-project\godotkit.ps1" $file
				$clone = "$pc\claude\plugins\marketplaces\godotkit"; $cache = "$pc\codex\plugins\cache\godotkit\godotkit"
				$takes = { param($Folder) (Invoke-Script $file 'where') -eq 0 -and ($out -split "`n")[-1] -eq $Folder }
				New-Stub $clone '3.0.0'; New-Stub "$cache\3.0.0" '3.0.0'
				[IO.File]::WriteAllText("$cache\3.0.0\scripts\api.ps1", [IO.File]::ReadAllText("$cache\3.0.0\scripts\api.ps1") + "`r`n"); [IO.File]::WriteAllText("$clone\scripts\api.ps1", [IO.File]::ReadAllText("$clone\scripts\api.ps1") + "`n")
				Assert 'both agents, the same version and scripts: one of them, silently, whatever the line endings' ((& $takes $clone) -and $out -eq $clone) $out
				[IO.File]::WriteAllText("$cache\3.0.0\scripts\api.ps1", '"other"')
				Assert '  the same version and other scripts: always the same one, and both are named' ((& $takes $clone) -and $out -match 'two copies call themselves 3\.0\.0 and differ' -and $out.Contains("$cache\3.0.0")) $out
				Remove-Item "$clone\scripts\kit.json"
				Assert '  the same version, but one doesn''t know this game''s files: the other one' (& $takes "$cache\3.0.0") $out
				New-Stub $clone '3.5.0' 0
				Assert '  also if that one has the higher version' (& $takes "$cache\3.0.0") $out
				New-Stub $clone '3.5.0'; Assert 'different versions that both fit: the newest' (& $takes $clone) $out
				[IO.File]::WriteAllText("$clone\scripts\kit.json", '{ "contract": 12, "files": ["scripts/verify.ps1", "scripts/doctor.ps1"] }'); Assert '  a copy that can do more than this game needs fits as well' (& $takes $clone) $out
				[IO.File]::WriteAllText("$clone\scripts\kit.json", '{ "contract": "x" '); Assert '  a damaged one is skipped' (& $takes "$cache\3.0.0") $out
				$held = [IO.File]::Open("$clone\.claude-plugin\plugin.json", 'Open', 'ReadWrite', 'None')
				try { Assert '  and so is one that can''t be opened' (& $takes "$cache\3.0.0") $out } finally { $held.Dispose() }
				Remove-Item -LiteralPath "$cache\3.0.0\scripts\kit.json"
				Assert 'only copies that are too old: 2, each with its place, and how to update' ((Invoke-Script $file 'verify') -eq 2 -and $out -match 'too old' -and $out.Contains($clone) -and $out.Contains("$cache\3.0.0") -and $out -match 'claude plugin marketplace update' -and $out -match 'codex plugin marketplace upgrade') $out
				# What was on the reviewer's PC: 2.10.0 as released, and a newer kit with the same number
				Remove-Item -LiteralPath "$pc\claude", "$pc\codex" -Recurse -Force
				$new = "$cache\2.10.0"; Copy-Kit $new '2.10.0'; Copy-Kit $clone '2.10.0'
				foreach ($gone in 'kit.json', 'doctor.ps1', 'profile.ps1', 'adopt.ps1') { Remove-Item "$clone\scripts\$gone" }
				Assert 'the released 2.10.0 beside a newer kit that has the same number: a game is made, and its doctor is the right one' ((Invoke-Script "$new\scripts\new-game.ps1" '-Project', "$pc\Made", '-Platform', 'Windows', '-Dimension', '2D') -eq 0 -and (Invoke-Script "$pc\Made\godotkit.ps1" 'doctor', '-Json') -ge 0 -and (ConvertFrom-Json $out).kit.path -eq $new) $out
				$kit = (ConvertFrom-Json $out).kit
				Assert '  which names the other one, and why it isn''t used' ($kit.usedByGame -eq $new -and @($kit.others).Count -eq 1 -and $kit.others[0].path -eq $clone -and $kit.others[0].says -match 'too old.*same version number') $out
				# A development copy beside released ones
				Copy-Kit "$pc\dev kit" '2.10.0'
				Assert 'a game of a development copy keeps to it, with released ones there' ((Invoke-Script "$pc\dev kit\scripts\new-game.ps1" '-Project', "$pc\Dev", '-Platform', 'Windows', '-Dimension', '2D') -eq 0 -and (Invoke-Script "$pc\Dev\godotkit.ps1" 'where') -eq 0 -and $out -eq "$pc\dev kit") $out
				[void](Invoke-Script "$new\scripts\doctor.ps1" '-Project', "$pc\Dev")
				Assert '  and the doctor of another copy, as a skill could start it, says that the game takes that one' ($out -match 'NOTE\s+GodotKit for this game: .*another copy' -and $out.Contains("$pc\dev kit")) $out
				$env:GODOTKIT_HOME = $new; [void](Invoke-Script "$pc\Dev\godotkit.ps1" 'doctor')
				Assert '  GODOTKIT_HOME is said to be the reason' ($out -match 'chosen by GODOTKIT_HOME') $out
				$env:GODOTKIT_HOME = "$pc\none"; [void](Invoke-Script "$new\scripts\doctor.ps1" '-Project', "$pc\Dev")
				Assert '  and a wrong one is something missing' ($LASTEXITCODE -eq 1 -and $out -match 'MISSING\s+GodotKit for this game: .*GODOTKIT_HOME names') $out
			}
			'whole' {
				Use-Computer 'pc whole'
				$game = "$pc\Game"; [void](New-Item -ItemType Directory $game); $file = "$game\godotkit.ps1"; [IO.File]::WriteAllText("$game\project.godot", "config_version=5`n")
				Copy-Item "$repo\templates\game-project\godotkit.ps1" $file
				$clone = "$pc\claude\plugins\marketplaces\godotkit"; $cache = "$pc\codex\plugins\cache\godotkit\godotkit"
				$takes = { param($Folder) (Invoke-Script $file 'where') -eq 0 -and ($out -split "`n")[-1] -eq $Folder }
				# The list in kit.json is what everything below goes by
				$have = @(Get-ChildItem "$repo\scripts", "$repo\templates", "$repo\addons" -Recurse -File -Force | Where-Object { $_.FullName -notmatch '__pycache__' } | ForEach-Object { $_.FullName.Substring($repo.Length + 1).Replace('\', '/') } | Where-Object { $_ -ne 'scripts/kit.json' }) + '.claude-plugin/plugin.json'
				$listed = @((ConvertFrom-Json ([IO.File]::ReadAllText("$repo\scripts\kit.json"))).files | Where-Object { $_ })
				$off = @(if (-not $listed) { 'no list' } else { Compare-Object $have $listed -CaseSensitive | ForEach-Object { "$($_.InputObject) $(if ($_.SideIndicator -eq '=>') { 'is listed and not there, or listed twice' } else { 'is not listed' })" } })
				Assert 'scripts/kit.json lists every file of scripts, templates and addons, and the version''s' ($listed -and -not $off) ($off -join ', ')
				$tracked = @(& git -C $repo ls-files 2>$null)
				if ($tracked) { $left = @($listed + 'scripts/kit.json' | Where-Object { $_ -notin $tracked -and (& git -C $repo check-ignore $_ 2>$null) }); Assert '  and Git ignores none of them' (-not $left) ($left -join ', ') }
				# What the second outside review found: a copy without doctor.ps1, with the right number and contract, won against a whole one
				Copy-Kit $clone '2.11.1'; Copy-Kit "$cache\2.11.1" '2.11.1'; Remove-Item "$clone\scripts\doctor.ps1"
				Assert 'Claude Code''s copy lacks doctor.ps1, Codex''s is whole: Codex''s' (& $takes "$cache\2.11.1") $out
				$code = Invoke-Script $file 'doctor', '-Json'; $said = try { (ConvertFrom-Json $out).kit } catch { $null }
				Assert '  its doctor runs, and says what is wrong with the other one' ($code -in 0, 1 -and $said.path -eq "$cache\2.11.1" -and @($said.others).Count -eq 1 -and $said.others[0].path -eq $clone -and $said.others[0].says -match 'can''t be used.*incomplete.*scripts\\doctor\.ps1') "$code $out"
				Copy-Item "$repo\scripts\doctor.ps1" "$clone\scripts"; Remove-Item "$cache\2.11.1\scripts\toml.ps1"
				Assert 'the other way round, and it is a file that others load: Claude Code''s' (& $takes $clone) $out
				$code = Invoke-Script $file 'doctor', '-Json'; $said = try { (ConvertFrom-Json $out).kit } catch { $null }
				Assert '  and its doctor says so' ($code -in 0, 1 -and $said.path -eq $clone -and $said.others[0].says -match 'incomplete.*scripts\\toml\.ps1') "$code $out"
				Remove-Item -LiteralPath "$cache\2.11.1" -Recurse -Force; Copy-Kit "$cache\2.12.0" '2.12.0'; Remove-Item -LiteralPath "$cache\2.12.0\templates" -Recurse -Force
				Assert 'a newer one that is incomplete, and an older one that is whole: the older one' (& $takes $clone) $out
				Remove-Item "$clone\scripts\profile.ps1"
				Assert 'both incomplete: 2, each with its place and what it lacks, and how to get it again' ((Invoke-Script $file 'doctor') -eq 2 -and $out.Contains("$clone, and it is incomplete") -and $out -match 'scripts\\profile\.ps1' -and $out.Contains("$cache\2.12.0, and it is incomplete") -and $out -match 'templates\\' -and $out -match 'claude plugin marketplace' -and $out -match 'codex plugin') $out
				# Each one alone, also cut off: no other copy instead of the one that somebody named
				$env:GODOTKIT_HOME = "$cache\2.12.0"; Copy-Item "$repo\scripts\profile.ps1" "$clone\scripts"
				Assert 'GODOTKIT_HOME names an incomplete one: 2 and what is missing, although a whole one is there' ((Invoke-Script $file 'verify') -eq 2 -and $out -match 'GODOTKIT_HOME names.*incomplete.*templates\\') $out
				$env:GODOTKIT_HOME = "$pc\empty"; [void](New-Item -ItemType Directory "$pc\empty")
				Assert '  an empty folder: 2 as well' ((Invoke-Script $file 'verify') -eq 2 -and $out -match 'GODOTKIT_HOME names.*there is no GodotKit') $out
				$env:GODOTKIT_HOME = $clone; Assert '  and a whole one is taken' (& $takes $clone) $out
				$env:GODOTKIT_HOME = ''
				$own = "$pc\Own"; [void](New-Item -ItemType Directory $own); [IO.File]::WriteAllText("$own\godotkit.ps1", [IO.File]::ReadAllText($file).Replace("`$development = ''", "`$development = '$cache\2.12.0'"))
				Assert 'the same for the development copy of a game' ((Invoke-Script "$own\godotkit.ps1" 'verify') -eq 2 -and $out -match 'development.*names.*incomplete') $out
				# One missing or empty file after the other. Read-KitCopy is what doctor.ps1 and new-game.ps1 go by
				. "$repo\scripts\agents.ps1"
				Remove-Item -LiteralPath "$cache\2.12.0" -Recurse -Force; New-Stub "$cache\2.0.0" '2.0.0'; $wrong = @()
				foreach ($part in 'scripts\verify.ps1', 'scripts\adopt.ps1', 'scripts\agents.ps1', 'scripts\godot-run.ps1', 'scripts\safe-file.ps1', 'scripts\load_all.gd', 'scripts\runners\gut.gd', 'templates\game-project\godotkit.ps1', '.claude-plugin\plugin.json') {
					foreach ($how in 'gone', 'empty') {
						if ($how -eq 'gone') { Move-Item "$clone\$part" "$pc\aside" } else { [IO.File]::WriteAllText("$clone\$part", '') }
						if (-not (& $takes "$cache\2.0.0") -or (Read-KitCopy $clone).wrong -notmatch 'incomplete') { $wrong += "$part $how" }
						if ($how -eq 'gone') { Move-Item "$pc\aside" "$clone\$part" } else { Copy-Item "$repo\$part" "$clone\$part" -Force }
					}
				}
				Assert 'any file missing or empty, one of the scripts that others need too: skipped, by the launcher and by the doctor' (-not $wrong) ($wrong -join ', ')
				Assert '  and with all of them there again, both take it' ((& $takes $clone) -and -not (Read-KitCopy $clone).wrong) "$out $((Read-KitCopy $clone).wrong)"
				# The list itself
				$list = "$clone\scripts\kit.json"; $whole = [IO.File]::ReadAllText($list); $wrong = @()
				foreach ($text in '{ "contract": 1 }', '{ "contract": 1, "files": [] }', '{ "contract": 1, "files": "all" }', '{ "contract": 1, "files": [1] }', '{ "contract": true, "files": ["scripts/verify.ps1"] }', '[]', '', $whole.Substring(0, 400)) { [IO.File]::WriteAllText($list, $text); $one = Read-KitCopy $clone; if (-not (& $takes "$cache\2.0.0") -or -not ($one.wrong -or $one.contract -lt 1)) { $wrong += $text } }
				Assert 'a copy that doesn''t say what belongs to it, as snapshots from before the release, or whose list is damaged: skipped by both' (-not $wrong) ($wrong -join ' | ')
				[void](New-Item -ItemType Directory "$clone\new"); [IO.File]::WriteAllText("$clone\new\core.ps1", '1'); Remove-Item "$clone\scripts\toml.ps1"
				[IO.File]::WriteAllText($list, '{ "contract": 2, "about": "later", "files": ["scripts/verify.ps1", "new/core.ps1"], "more": {} }')
				Assert 'a later contract with other files: taken, by its own list' ((& $takes $clone) -and -not (Read-KitCopy $clone).wrong) $out
				# Looking doesn't run anything of a copy
				foreach ($script in Get-ChildItem "$cache\2.0.0\scripts" -Filter *.ps1) { [IO.File]::WriteAllText($script.FullName, "[IO.File]::WriteAllText('$pc\ran', '')") }
				Assert 'no script of a copy runs while one is chosen' ((& $takes $clone) -and -not (Test-Path "$pc\ran")) $out
			}
			'apart' {
				Use-Computer 'pc apart'
				$make = { param([string]$From, [string]$Name, [string[]]$More) $script:made = "$pc\$Name"; Invoke-Script "$From\scripts\new-game.ps1" (@('-Project', $script:made, '-Platform', 'Windows', '-Dimension', '2D') + $More) }
				$whole = { -not ('project.godot', 'AGENTS.md', 'CLAUDE.md', 'godotkit.ps1', '.gamekit.json', '.codex\config.toml', '.claude\settings.json' | Where-Object { -not (Test-Path -LiteralPath "$made\$_") }) }
				Assert 'no agent on the PC: a development copy makes a game' ((& $make $repo 'None') -eq 0 -and (& $whole)) $out
				Assert '  for Codex alone, without Claude Code' ((& $make $repo 'Codex only' '-Codex') -eq 0 -and (& $whole) -and $out -match 'Done: skills for Codex') $out
				[void](New-Item -ItemType Directory -Force "$pc\claude\plugins", "$pc\codex")
				$known = "$pc\claude\plugins\known_marketplaces.json"; $settings = "$pc\codex\config.toml"
				[IO.File]::WriteAllText($known, '{ "godotkit": secret-one'); [IO.File]::WriteAllText($settings, "[projects`ntoken = `"secret-two`"`n")
				Assert 'Claude Code''s list is damaged: a game for Codex is made all the same, with a note' ((& $make $repo 'Torn Claude' '-Codex') -eq 1 -and (& $whole) -and $out -match 'Note: Claude Code''s .*known_marketplaces\.json can''t be read') $out
				Assert '  where Codex''s own file is damaged too, that is said, and the link is there' ($out -match 'the skills are linked, but .*config\.toml can''t be read, line 1' -and (Test-Path "$made\.agents\skills\godotkit\skills\game-build\SKILL.md")) $out
				Assert '  nothing of what is in those files is shown' ($out -notmatch 'secret') $out
				[void](New-Item -ItemType Directory -Force "$pc\bin"); [IO.File]::WriteAllText("$pc\bin\claude.cmd", "@echo %* >> `"$pc\claude.txt`"`r`n"); $env:PATH = "$pc\bin;$($saved.PATH)"
				Assert '  -Plugin, which needs that list: the game is there, 1, and what to repeat. Claude Code isn''t started on a damaged file' ((& $make $repo 'Torn plugin' '-Plugin') -eq 1 -and (& $whole) -and $out -match 'FAILED: GodotKit skills\. The game itself is complete.*claude plugin install' -and -not (Test-Path "$pc\claude.txt")) $out
				Assert '  adopt.ps1 as well adds its files' ((Invoke-Script "$repo\scripts\adopt.ps1" '-Project', $made, '-Apply') -eq 0 -and $out -match 'Note: Claude Code''s') $out
				Assert '  and no file of an agent was touched' ([IO.File]::ReadAllText($known) -eq '{ "godotkit": secret-one' -and [IO.File]::ReadAllText($settings) -eq "[projects`ntoken = `"secret-two`"`n")
				Remove-Item $known
				Assert 'Codex''s settings are damaged: a game for Claude Code, with its plugin' ((& $make $repo 'Torn Codex' '-Plugin') -eq 0 -and (& $whole) -and $out -match 'Done: GodotKit skills' -and (Get-Content "$pc\claude.txt" -Raw) -match 'plugin install') $out
				# The same from the copies that the agents keep
				$clone = "$pc\claude\plugins\marketplaces\godotkit"; $cache = "$pc\codex\plugins\cache\godotkit\godotkit\9.9.9"; Copy-Kit $clone '9.9.9'
				Assert 'released, Codex damaged: Claude Code''s copy makes a game' ((& $make $clone 'Claude alone') -eq 0 -and (& $whole) -and (Invoke-Script "$made\godotkit.ps1" 'verify', '-Mode', 'Quick') -eq 0) $out
				Assert '  and -Codex there says why it can''t tell' ((& $make $clone 'Claude alone 2' '-Codex') -eq 1 -and (& $whole) -and $out -match 'FAILED: skills for Codex' -and $out -match 'config\.toml can''t be read') $out
				Remove-Item -LiteralPath $clone -Recurse -Force; Copy-Kit $cache '9.9.9'; [IO.File]::WriteAllText($known, '{'); [IO.File]::WriteAllText($settings, '')
				Assert 'released, Claude Code damaged: Codex''s copy makes one' ((& $make $cache 'Codex alone') -eq 0 -and (& $whole) -and (Invoke-Script "$made\godotkit.ps1" 'verify', '-Mode', 'Quick') -eq 0) $out
				[void](Invoke-Script "$made\godotkit.ps1" 'doctor')
				Assert '  and the doctor says that it can''t tell about Claude Code, not that the skills are off' ($out -match 'NOTE\s+Claude Code: .*can''t be read' -and $out -notmatch 'NO\s+Claude Code') $out
			}
			'alone' {
				foreach ($who in 'Claude Code', 'Codex') {
					Use-Computer "pc $who"
					Copy-Kit $(if ($who -eq 'Codex') { "$pc\codex\plugins\cache\godotkit\godotkit\9.9.9" } else { "$pc\claude\plugins\marketplaces\godotkit" }) '9.9.9'
					$from = if ($who -eq 'Codex') { "$pc\codex\plugins\cache\godotkit\godotkit\9.9.9" } else { "$pc\claude\plugins\marketplaces\godotkit" }
					Assert "only $who on the PC: a game is made from its copy" ((Invoke-Script "$from\scripts\new-game.ps1" '-Project', "$pc\Game", '-Platform', 'Windows', '-Dimension', '2D') -eq 0 -and [IO.File]::ReadAllText("$pc\Game\godotkit.ps1").Contains("`$development = ''")) $out
					Assert '  no file in it names that copy' (-not (Get-ChildItem "$pc\Game" -Recurse -File -Force | Where-Object { [IO.File]::ReadAllText($_.FullName).Contains($pc) }))
					Assert '  it has the files of both agents' (-not ('AGENTS.md', 'CLAUDE.md', '.codex\config.toml', '.claude\settings.json' | Where-Object { -not (Test-Path "$pc\Game\$_") }))
					Assert '  and is checked through its launcher, by that copy' ((Invoke-Script "$pc\Game\godotkit.ps1" 'verify', '-Mode', 'Full') -eq 0) $out
					[void](Invoke-Script "$pc\Game\godotkit.ps1" 'doctor', '-Json')
					Assert '  the doctor names version and folder' ((ConvertFrom-Json $out).kit.version -eq '9.9.9' -and (ConvertFrom-Json $out).kit.path -eq $from) $out
				}
			}
			'states' {
				Use-Computer 'pc states'
				. "$repo\scripts\agents.ps1"
				$game = "$pc\Game"; [void](New-Item -ItemType Directory "$game\.codex", "$game\.claude")
				Assert 'PowerShell only from the Microsoft Store is said, any other one on PATH is enough' ((Get-StorePowerShellNote @('C:\Users\x\AppData\Local\Microsoft\WindowsApps\pwsh.exe')) -match 'Store' -and -not (Get-StorePowerShellNote @('C:\Users\x\AppData\Local\Microsoft\WindowsApps\pwsh.exe', 'C:\Program Files\PowerShell\7\pwsh.exe')))
				Assert 'neither agent on the PC' ((Get-ClaudeState $game).state -eq 'off' -and (Get-CodexState $game).state -eq 'off' -and -not (Get-ReleasedKits))
				[void](New-Item -ItemType Directory -Force "$pc\claude\plugins"); Copy-Kit "$pc\codex\plugins\cache\godotkit\godotkit\9.9.9" '9.9.9'
				[IO.File]::WriteAllText("$game\.codex\config.toml", "[plugins.`"godotkit@godotkit`"]`nenabled = true`n")
				Assert 'Codex: installed and wanted, but the folder isn''t trusted' ((Get-CodexState $game).state -eq 'off' -and (Get-CodexState $game).detail -match 'trust') (Get-CodexState $game).detail
				$off = "[plugins.`"godotkit@godotkit`"]`nenabled = false`n`n"
				foreach ($way in "[projects.'$($game.ToLower())']", "[projects.`"$($game.Replace('\', '\\'))`"]") {
					[IO.File]::WriteAllText("$pc\codex\config.toml", "$off$way`ntrust_level = `"trusted`"`n")
					Assert "  trusted, as $($way.Substring(0, 11))...: on" ((Get-CodexState $game).state -eq 'on' -and -not (Get-CodexState $game).note) "$(Get-CodexState $game)"
				}
				[IO.File]::WriteAllText("$pc\codex\config.toml", $off.Replace('false', 'true') + "[projects.'$game']`ntrust_level = `"trusted`"`n")
				Assert '  on everywhere: said, with the setting to change' ((Get-CodexState $game).state -eq 'on' -and (Get-CodexState $game).note -match 'every other folder.*enabled = false') "$(Get-CodexState $game)"
				Remove-Item -LiteralPath "$pc\codex\plugins\cache\godotkit\godotkit\9.9.9\skills\game-build" -Recurse
				Assert '  a skill is missing in the installed copy: not on, and which' ((Get-CodexState $game).state -eq 'off' -and (Get-CodexState $game).detail -match 'lacks game-build') "$(Get-CodexState $game)"
				Remove-Item -LiteralPath "$pc\codex\plugins" -Recurse -Force
				Assert '  not installed: the commands' ((Get-CodexState $game).state -eq 'off' -and (Get-CodexState $game).detail -match 'codex plugin marketplace add \S+ --ref release, then codex plugin add') (Get-CodexState $game).detail
				[IO.File]::WriteAllText("$game\.claude\settings.json", '{"enabledPlugins": {"godotkit@godotkit": true}}')
				Assert 'Claude Code: on in the game, not downloaded yet' ((Get-ClaudeState $game).state -eq 'unknown') (Get-ClaudeState $game).detail
				[IO.File]::WriteAllText("$pc\claude\plugins\known_marketplaces.json", '{"godotkit": {"source": {"source": "github", "repo": "a/b", "ref": "release"}}}')
				Assert '  and downloaded, but never installed for this game: Claude Code doesn''t load it, so it is off, with the command' ((Get-ClaudeState $game).state -eq 'off' -and (Get-ClaudeState $game).detail -match 'claude plugin install godotkit@godotkit --scope project') (Get-ClaudeState $game).detail
				ConvertTo-Json @{ plugins = @{ 'godotkit@godotkit' = @(@{ scope = 'project'; projectPath = $game; version = '2.10.0'; installPath = "$pc\none" }) } } -Depth 5 | Set-Content "$pc\claude\plugins\installed_plugins.json"
				Assert '  and installed: on' ((Get-ClaudeState $game).state -eq 'on') (Get-ClaudeState $game).detail
				$list = "$pc\claude\plugins\installed_plugins.json"; $whole = [IO.File]::ReadAllText($list); [IO.File]::WriteAllText($list, '{ "plugins": ')
				Assert '  the list of installed plugins is damaged: not known, instead of not installed' ((Get-ClaudeState $game).state -eq 'unknown' -and (Get-ClaudeState $game).detail -match 'installed_plugins\.json') (Get-ClaudeState $game).detail
				[IO.File]::WriteAllText($list, $whole)
				[IO.File]::WriteAllText("$game\.claude\settings.local.json", '{"enabledPlugins": {"godotkit@godotkit": false}}')
				Assert '  the local settings win' ((Get-ClaudeState $game).state -eq 'off') (Get-ClaudeState $game).detail
				[IO.File]::WriteAllText("$game\.claude\settings.local.json", '{"enabledPlugins": ')
				Assert '  damaged settings: not known, instead of off' ((Get-ClaudeState $game).state -eq 'unknown' -and (Get-ClaudeState $game).detail -match 'settings\.local\.json') (Get-ClaudeState $game).detail
				Remove-Item "$game\.claude\settings.local.json"; Copy-Kit "$pc\old" '2.10.0'; Remove-Item "$pc\old\scripts\kit.json"
				[IO.File]::WriteAllText("$pc\claude\plugins\installed_plugins.json", (ConvertTo-Json @{ plugins = @{ 'godotkit@godotkit' = @(@{ scope = 'project'; projectPath = $game; installPath = "$pc\old"; version = '2.10.0' }) } } -Depth 6))
				Assert '  skills that are older than the game''s files: said, with the command' ((Get-ClaudeState $game).state -eq 'on' -and (Get-ClaudeState $game).note -match '2\.10\.0, are older.*claude plugin update') "$(Get-ClaudeState $game)"
			}
			'toml' {
				. "$repo\scripts\toml.ps1"
				$cases = Get-Content "$repo\tests\fixtures\toml-cases.json" -Raw | ConvertFrom-Json
				$wrong = @(foreach ($text in $cases.good) { try { [void](ConvertFrom-Toml $text) } catch { "$(ConvertTo-Json $text): $($_.Exception.Message)" } })
				Assert "all $($cases.good.Count) good documents are read" (-not $wrong) ($wrong -join "`n")
				$wrong = @(foreach ($text in $cases.bad) { try { [void](ConvertFrom-Toml $text); ConvertTo-Json $text } catch { if ($_.Exception.GetBaseException() -isnot [FormatException]) { "$(ConvertTo-Json $text): $($_.Exception.GetType())" } } })
				Assert "all $($cases.bad.Count) bad ones are refused" (-not $wrong) ($wrong -join "`n")
				$python = (Get-Command python -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
				# Both write what they read in one plain way: texts in hex, numbers by their bits
				[IO.File]::WriteAllText("$root\read.py", @("import json,sys,struct,tomllib", "def h(s): return s.encode().hex()", "def c(v):", "    if isinstance(v,dict): return '{'+','.join(sorted(h(k)+':'+c(x) for k,x in v.items()))+'}'", "    if isinstance(v,list): return '['+','.join(map(c,v))+']'", "    if isinstance(v,bool): return str(v).lower()", "    if isinstance(v,str): return 's'+h(v)", "    if isinstance(v,(int,float)): return 'n'+struct.pack('>d',v).hex()", "    return 'time'", "def r(t):", "    try: return c(tomllib.loads(t))", "    except Exception as e: return 'refused: '+str(e)", "print(json.dumps([r(t) for t in json.load(open(sys.argv[1],encoding='utf-8'))['good']]))") -join "`n")
				function Get-Hex([string]$Text) { return [Convert]::ToHexString([Text.Encoding]::UTF8.GetBytes($Text)).ToLower() }
				function Get-Plain($Value) {
					if ($Value -is [Collections.IDictionary]) { $each = [string[]]@($Value.Keys | ForEach-Object { "$(Get-Hex $_):$(Get-Plain $Value[$_])" }); [Array]::Sort($each, [StringComparer]::Ordinal); return "{$($each -join ',')}" }
					if ($Value -is [Collections.IList]) { return "[$(@($Value | ForEach-Object { Get-Plain $_ }) -join ',')]" }
					if ($Value -is [bool]) { return "$Value".ToLower() }
					if ($Value -is [string]) { return $(if ($Value -match '^(\d{4}-\d\d-\d\d|\d\d:\d\d)') { 'time' } else { "s$(Get-Hex $Value)" }) }
					return "n$([BitConverter]::DoubleToInt64Bits([double]$Value).ToString('x16'))"
				}
				$theirs = if ($python) { & $python -I "$root\read.py" "$repo\tests\fixtures\toml-cases.json" 2>$null }
				if (-not $theirs) { Write-Output 'SKIP the comparison with Python: no Python 3.11 or newer' } else {
					$theirs = @(ConvertFrom-Json $theirs); $n = 0
					$wrong = @(foreach ($text in $cases.good) { $his = $theirs[$n++]; $my = Get-Plain (ConvertFrom-Toml $text); if ($his -cne $my) { "$(ConvertTo-Json $text): $his, not $my" } })
					Assert '  with the same content as Python''s own reader finds' (-not $wrong -and $theirs.Count -eq $cases.good.Count) ($wrong -join "`n")
				}
				try { [void](ConvertFrom-Toml "a = 1`ntoken = `"hunter2`" x"); $said = '' } catch { $said = $_.Exception.GetBaseException().Message }
				Assert 'an error names the line and nothing that is in it' ($said -match '^line 2: ' -and $said -notmatch 'hunter2|token') $said

				# Adding to a file
				$file = "$root\add\config.toml"; [void](New-Item -ItemType Directory (Split-Path $file)); $block = "[a.b]`nx = 1`n"
				$add = { param([string]$Before, [scriptblock]$Swap) [IO.File]::WriteAllText($file, $Before); Add-TomlTable $file 'a', 'b' $block $Swap }
				$now = { [IO.File]::ReadAllText($file) }; $clean = { -not (Get-ChildItem (Split-Path $file) -Force | Where-Object Name -ne 'config.toml') }
				foreach ($text in '', "# only words", "z = 1", "z = 1`n", "z = 1`n`n", "z = 1`r`n[c]`r`ny = 2`r`n", "[a]`nq = 1 # c", "[[l]]`n[[l]]`n", "s = '''`n[a.b]`n'''`n") {
					$why = & $add $text
					Assert "added to $(ConvertTo-Json $text)" (-not $why -and (& $now).StartsWith($text) -and (Get-TomlContent (Get-TomlValue (ConvertFrom-Toml (& $now)) 'a', 'b')) -eq '{"x":Int64 1}' -and (& $clean) -and ((& $now).Contains("`r`n") -eq ($text.Contains("`r`n"))) -and ($text -notlike "*`r`n*" -or (& $now) -notmatch '(?<!\r)\n')) "$why $(& $now)"
				}
				foreach ($case in @("a = { c = 1 }`n", 'by hand'), @("a.c = 1`n", ''), @("a = 5`n", 'by hand'), @("[a.b] # there`nx = 9`n", 'already'), @("a.b.x = 9`n", 'already'), @("a = { b = { x = 9 } }`n", 'already'), @("[ `"a`" . 'b' ]`n", 'already'), @("[a", 'not valid TOML, line 1')) {
					$why = & $add $case[0]
					Assert "$(ConvertTo-Json $case[0]): $(if ($case[1]) { "left as it is, '$($case[1])'" } else { 'added' })" ($(if ($case[1]) { $why -match $case[1] -and (& $now) -ceq $case[0] } else { -not $why }) -and (& $clean)) "$why $(& $now)"
				}
				[IO.File]::WriteAllBytes($file, [byte[]](0x61, 0x3D, 0x22, 0xE9, 0x22)); $why = Add-TomlTable $file 'a', 'b' $block
				Assert 'not UTF-8: left as it is' ($why -match 'UTF-8' -and [IO.File]::ReadAllBytes($file).Length -eq 5) $why
				$why = & $add "z = 1`n" { [IO.File]::WriteAllText($file, "z = 2 # somebody else`n") }
				Assert 'somebody else writes at the last moment: theirs stays' ($why -match 'changed by something else' -and (& $now) -ceq "z = 2 # somebody else`n" -and (& $clean)) "$why $(& $now)"
				$why = & $add "z = 1`n" { Remove-Item $file }
				Assert '  or removes it: it stays removed' ($why -match 'changed by something else' -and -not (Test-Path $file) -and (& $clean)) $why
				$why = Add-TomlTable $file 'a', 'b' $block { [IO.File]::WriteAllText($file, "new = 1`n") }
				Assert '  or makes it: theirs stays' ($why -match 'changed by something else' -and (& $now) -ceq "new = 1`n" -and (& $clean)) $why
				$why = & $add "z = 1`n" { throw 'power cut' }
				Assert 'stopped before the swap: the old file is whole' ($why -match 'as it was: power cut' -and (& $now) -ceq "z = 1`n" -and (& $clean)) $why
				[IO.File]::WriteAllText($file, "z = 1`n"); $held = [IO.File]::Open($file, 'Open', 'Read', 'Read')
				try { $why = Add-TomlTable $file 'a', 'b' $block } finally { $held.Dispose() }
				Assert 'another program holds the file: left as it is, and said' ($why -match 'could not be written' -and (& $now) -ceq "z = 1`n" -and (& $clean)) $why
				$real = "$root\real.toml"; [IO.File]::WriteAllText($real, "z = 1`n"); $linked = "$(Split-Path $file)\linked.toml"
				try { [void](New-Item -ItemType SymbolicLink -Path $linked -Target $real -ErrorAction Stop) } catch { Write-Output 'SKIP a linked file: Windows lets this user make no links' }
				if (Test-Path $linked) { $why = Add-TomlTable $linked 'a', 'b' $block; Assert 'a link to a file elsewhere: neither is touched, and said' ($why -match 'is a link' -and (Get-Item $linked).LinkType -and [IO.File]::ReadAllText($real) -ceq "z = 1`n") $why; Remove-Item $linked }
				Set-ItemProperty $file IsReadOnly $true; $why = Add-TomlTable $file 'a', 'b' $block; Set-ItemProperty $file IsReadOnly $false
				Assert 'a write-protected file: left as it is, and said' ($why -match 'could not be written' -and (& $now) -ceq "z = 1`n" -and (& $clean)) $why
			}
			'editor' {
				Use-Computer 'pc editor'
				$game = "$pc\Game"; [void](New-Item -ItemType Directory "$game\addons\godot_ai", "$game\.codex", "$pc\bin", "$pc\appdata")
				[IO.File]::WriteAllText("$game\project.godot", "config_version=5`n"); [IO.File]::WriteAllText("$game\addons\godot_ai\plugin.cfg", "[plugin]`nversion=`"4.6.2`"`ndependency_cutoff=`"2026-12-01T00:00:00Z`"`npython_request=`"3.13`"`n")
				[IO.File]::WriteAllText("$game\.codex\config.toml", "[plugins.`"godotkit@godotkit`"]`nenabled = true")
				[IO.File]::WriteAllText("$pc\bin\uvx.cmd", "@echo uvx 0.14.0`r`n")
				$env:PATH = "$pc\bin;$env:SystemRoot\System32"; $env:APPDATA = "$pc\appdata"
				$code = Invoke-Script "$repo\scripts\mcp-setup.ps1" '-Project', $game, '-Agent', 'Codex'
				$text = [IO.File]::ReadAllText("$game\.codex\config.toml")
				Assert 'the editor is registered for Codex, in the game, without Claude Code on the PC' ($code -eq 0 -and $text -match '(?m)^\[mcp_servers\.godot-ai\]$' -and $text -match '(?m)^command = "uvx"$' -and $text -match '"godot-ai==4\.6\.2"') "$out`n$text"
				Assert '  what was in the file is still there, and no folder of this PC' ($text.StartsWith("[plugins.`"godotkit@godotkit`"]`nenabled = true`n") -and -not $text.Contains($pc)) $text
				Assert '  a second time changes nothing' ((Invoke-Script "$repo\scripts\mcp-setup.ps1" '-Project', $game, '-Agent', 'Codex') -eq 0 -and $out -match 'already registered' -and [IO.File]::ReadAllText("$game\.codex\config.toml") -ceq $text) $out
				Assert '  its status needs no Claude Code, and that of Claude Code says it is missing' ((Invoke-Script "$repo\scripts\mcp-setup.ps1" '-Project', $game, '-Agent', 'Codex', '-Status') -eq 0 -and (Invoke-Script "$repo\scripts\mcp-setup.ps1" '-Project', $game, '-Status') -eq 1 -and $out -match 'MISSING\s+Registered for Claude Code') $out
				$setup = { param([string]$Settings) [IO.File]::WriteAllText("$game\.codex\config.toml", $Settings); Invoke-Script "$repo\scripts\mcp-setup.ps1" '-Project', $game, '-Agent', 'Codex' }
				$now = { [IO.File]::ReadAllText("$game\.codex\config.toml") }
				foreach ($there in "[mcp_servers.godot-ai] # existing`ncommand = `"uvx`"`n", "[mcp_servers.`"godot-ai`"]`ncommand = `"mine`"`n", "[ mcp_servers . 'godot-ai' ]`t# x`ncommand = 'mine'`n", "mcp_servers.godot-ai.command = 'mine'`n", "mcp_servers = { godot-ai = { command = 'mine' } }`n", "[mcp_servers]`ngodot-ai = { command = 'mine' }`n", "[mcp_servers.godot-ai]`r`ncommand = 'mine'`r`n") {
					Assert "there already, as $(ConvertTo-Json ($there -split '\r?\n')[0]): found, and not one byte changed" ((& $setup $there) -eq 0 -and $out -match 'already registered' -and (& $now) -ceq $there) "$out`n$(& $now)"
				}
				$other = "# mine`n[mcp_servers.other] # keep`ncommand = `"x`"`nenv = { TOKEN = `"hunter2`" }`n`n[plugins.`"godotkit@godotkit`"] # this game`nenabled = true`n"
				Assert 'another server and the skills'' entry stay' ((& $setup $other) -eq 0 -and (& $now).StartsWith($other) -and [regex]::Matches((& $now), '(?m)^\[mcp_servers\.godot-ai\]').Count -eq 1 -and $out -notmatch 'hunter2') $out
				$torn = "[mcp_servers.other`ntoken = `"hunter2`"`n"; Remove-Item -LiteralPath "$game\addons" -Recurse -Force; [IO.File]::WriteAllText("$game\project.godot", "config_version=5`n")
				Assert 'not valid TOML: 2 before anything is done, with the line and no content' ((& $setup $torn) -eq 2 -and $out -match 'line 1' -and $out -match 'Nothing was changed' -and $out -notmatch 'hunter2' -and (& $now) -ceq $torn -and -not (Test-Path "$game\addons") -and [IO.File]::ReadAllText("$game\project.godot") -eq "config_version=5`n") $out
				$inline = "mcp_servers = { other = { command = `"x`" } }`n"
				Assert 'valid, but written so that nothing can be added: 2 before anything is done, and what to change' ((& $setup $inline) -eq 2 -and $out -match 'tables of their own' -and $out -match 'Nothing was changed' -and (& $now) -ceq $inline -and -not (Test-Path "$game\addons") -and [IO.File]::ReadAllText("$game\project.godot") -eq "config_version=5`n") $out
				[void](& $setup $torn)
				Assert '  and the state names a damaged one' ((Invoke-Script "$repo\scripts\mcp-setup.ps1" '-Project', $game, '-Agent', 'Codex', '-Status') -eq 1 -and $out -match 'Registered for Codex: .*line 1' -and $out -notmatch 'hunter2') $out
				Assert '  and for Claude Code it stops, naming the other way' ((Invoke-Script "$repo\scripts\mcp-setup.ps1" '-Project', $game) -eq 2 -and $out -match '-Agent Codex') $out
			}
			'codex' {
				Use-Computer 'pc with Codex itself'; $env:CLAUDECODE = $null
				. "$repo\scripts\agents.ps1"
				$exe = Find-Codex
				if (-not $exe) { Write-Output 'SKIP Codex is not installed on this PC'; continue }
				[void](New-Item -ItemType Directory "$pc\codex", "$pc\elsewhere")
				$settings = "$pc\codex\config.toml"
				$trust = "[projects.'$pc\Dev Game']`ntrust_level = `"trusted`"`n[projects.'$pc\elsewhere']`ntrust_level = `"trusted`"`n[projects.'$pc\Release Game']`ntrust_level = `"trusted`"`n"
				[IO.File]::WriteAllText($settings, $trust)
				# Codex's list of skills (skills/list), never the text it is given, in which the game's own instructions name all nine. $answer and $seen keep the last one.
				function Read-List([string]$Folder) { $script:answer = Read-CodexSkills $Folder $exe; $script:seen = Compare-CodexSkills $answer; $script:shown = "$($answer.wrong) $(ConvertTo-Json $seen -Compress) $(ConvertTo-Json (Get-CodexState $Folder) -Compress)" }
				# All nine, each once, each from this copy, with the files that this copy has
				function Test-Nine([string]$From) {
					if ($answer.wrong -or $seen.found -ne 9 -or $seen.missing -or $seen.twice -or $seen.lost -or @($seen.from).Count -ne 1 -or $seen.from[0] -ne $From) { return $false }
					foreach ($skill in $answer.skills | Where-Object name -like 'godotkit:*') { $folder = Split-Path $skill.path; foreach ($m in [regex]::Matches([IO.File]::ReadAllText($skill.path), '`references/([\w-]+\.md)`')) { if (-not (Test-Path -LiteralPath "$folder\references\$($m.Groups[1].Value)")) { return $false } } }
					return Test-Path -LiteralPath "$From\scripts\verify.ps1"
				}
				# What doctor.ps1 works out from the files is what Codex has
				function Test-Agrees([string]$Folder) { $state = Get-CodexState $Folder; return -not $answer.wrong -and $state.state -eq $(if ($seen.found) { 'on' } else { 'off' }) -and [bool]$seen.twice -eq ($state.note -match 'twice') }

				Assert 'a game of this development copy, with -Codex' ((Invoke-Script "$repo\scripts\new-game.ps1" '-Project', "$pc\Dev Game", '-Platform', 'Windows', '-Dimension', '2D', '-Git', '-Codex') -eq 0) $out
				$dev = "$pc\Dev Game"; $link = "$dev\.agents\skills\godotkit"
				Read-List $dev
				Assert '  Codex lists all nine, once each, from this copy, with their references' (Test-Nine $repo) $shown
				Assert '  and doctor.ps1 agrees' (Test-Agrees $dev) $shown
				Push-Location -LiteralPath $dev; try { $text = @(& $exe debug prompt-input 'hello' 2>$null) -join "`n" } finally { Pop-Location }
				Assert '  it is given the instructions of the game, with the engine' ($text -match 'Made for \*\*Windows\*\*' -and $text -match 'This is a Godot game')
				[IO.Directory]::Delete($link); Read-List $dev
				Assert 'without the link: the instructions still name all nine, and none is found' (-not $answer.wrong -and $seen.found -eq 0 -and $seen.missing.Count -eq 9 -and -not (Test-Nine $repo) -and -not ($seen.missing | Where-Object { -not [IO.File]::ReadAllText("$dev\AGENTS.md").Contains("godotkit:$_") })) $shown
				Assert '  doctor.ps1 agrees' (Test-Agrees $dev) $shown
				Copy-Kit "$pc\part"; Remove-Item -LiteralPath "$pc\part\skills\game-puzzle", "$pc\part\skills\game-asset" -Recurse -Force; Remove-Item -LiteralPath "$pc\part\skills\game-critic\SKILL.md"
				[void](New-Item -ItemType Junction -Path $link -Target "$pc\part"); Read-List $dev
				Assert 'a copy with some skills only, and one without its file: the three are missing' (($seen.missing | Sort-Object) -join ',' -eq 'game-asset,game-critic,game-puzzle' -and -not (Test-Nine "$pc\part")) $shown
				Assert '  doctor.ps1 names them' ((Get-CodexState $dev).state -eq 'off' -and (Get-CodexState $dev).detail -match 'lacks game-asset, game-critic, game-puzzle') $shown
				Rename-Item "$pc\part" 'moved'; Read-List $dev
				Assert 'a link to a folder that is gone: none' ($seen.found -eq 0 -and -not $answer.wrong) $shown
				Assert '  doctor.ps1 agrees, and says how to repair it' ((Test-Agrees $dev) -and (Get-CodexState $dev).detail -match 'gone.*rmdir') $shown
				[IO.Directory]::Delete($link); [void](New-Item -ItemType Junction -Path $link -Target $repo)
				Read-List "$pc\elsewhere"; Assert 'another project, which is no game: none' ($seen.found -eq 0 -and (Test-Agrees "$pc\elsewhere")) $shown

				# As a release: a marketplace in a folder, since nothing may be fetched
				Copy-Kit "$pc\market"
				$said = @(& $exe plugin marketplace add "$pc\market" 2>&1) + @(& $exe plugin add godotkit@godotkit 2>&1) -join "`n"
				$copy = @(Get-Item "$pc\codex\plugins\cache\godotkit\godotkit\*" -ErrorAction Ignore)[-1].FullName
				Assert 'Codex installs the kit as a plugin of its own' ([bool]$copy -and (Test-Path "$copy\scripts\kit.json") -and -not (Get-LostSkills $copy)) $said
				if (-not $copy) { continue }
				$wide = [IO.File]::ReadAllText($settings); $off = $wide -replace '(?s)(\[plugins\."godotkit@godotkit"\]\s*enabled = )true', '${1}false'
				Read-List "$pc\elsewhere"; Assert '  which turns the skills on everywhere, and doctor.ps1 says so' ((Test-Nine $copy) -and (Get-CodexState "$pc\elsewhere").note -match 'every other folder') $shown
				Read-List $dev; Assert '  not in the development game, whose file turns the installed ones off' ((Test-Nine $repo) -and (Test-Agrees $dev)) $shown
				$own = "$dev\.codex\config.toml"; $was = [IO.File]::ReadAllText($own); [IO.File]::WriteAllText($own, ''); Read-List $dev
				Assert 'linked and installed at once: each skill twice, which counts as wrong' ($seen.twice.Count -eq 9 -and $seen.from.Count -eq 2 -and -not (Test-Nine $repo)) $shown
				Assert '  doctor.ps1 agrees' (Test-Agrees $dev) $shown
				[IO.File]::WriteAllText($own, $was); [IO.File]::WriteAllText($settings, $off)
				Assert 'a game made by the installed copy' ((Invoke-Script "$copy\scripts\new-game.ps1" '-Project', "$pc\Release Game", '-Platform', 'Android', '-Dimension', '2D', '-PackageId', 'com.godotkit.codex') -eq 0) $out
				$game = "$pc\Release Game"; $own = "$game\.codex\config.toml"; $on = [IO.File]::ReadAllText($own)
				Read-List $game; Assert '  has all nine, turned on by its own file, without Git' ((Test-Nine $copy) -and (Test-Agrees $game)) $shown
				Read-List "$pc\elsewhere"; Assert '  other folders have none' ($seen.found -eq 0 -and (Test-Agrees "$pc\elsewhere")) $shown
				[void](Invoke-Script "$game\godotkit.ps1" 'doctor', '-AskCodex')
				Assert '  doctor.ps1 says so, from the files and from Codex' ($out -match '(?m)^OK\s+Codex: the skills are on' -and $out -match '(?m)^OK\s+Codex, asked itself: 9 skill') $out
				# The same game with other settings: is doctor.ps1 right each time?
				$here = "[projects.'$game']`ntrust_level = "; $base = $off.Replace($trust, ''); $entry = '[plugins."godotkit@godotkit"]'
				$cases = @(
					@('turned off in the game', $off, "$entry`nenabled = false`n", 0), @('a comment behind the header', $off, "$entry # this game`nenabled = true`n", 9), @('in braces', $off, "plugins = { 'godotkit@godotkit' = { enabled = true } }`n", 9), @('with dots', $off, "plugins.`"godotkit@godotkit`".enabled = true # yes`n", 9)
					@('an entry without "enabled", off for the user', $off, "$entry`n", 0), @('an entry without "enabled", and none of the user', $trust, "$entry`n", 9), @('named only in a text', $off, "note = `"`"`"`n$entry`nenabled = true`n`"`"`"`n", 0), @('plugins switched off altogether', "$off`n[features]`nplugins = false`n", $on, 0)
					@('no decision about trust', $base, $on, 0), @('trust refused', "$base$here`"untrusted`"`n", $on, 0), @('only the folder above is trusted', "$base[projects.'$pc']`ntrust_level = `"trusted`"`n", $on, 0), @('trusted in braces', "projects = { '$game' = { trust_level = 'trusted' } }`n$base", $on, 9), @('trusted, in capitals', "$base$($here.Replace($pc, $pc.ToUpper()))`"trusted`"`n", $on, 9), @('trusted with slashes the other way, which Codex doesn''t take', "$base$($here.Replace('\', '/'))`"trusted`"`n", $on, 0)
				)
				foreach ($case in $cases) { [IO.File]::WriteAllText($settings, $case[1]); [IO.File]::WriteAllText($own, $case[2]); Read-List $game; Assert "  $($case[0]): $($case[3]), and doctor.ps1 agrees" ($seen.found -eq $case[3] -and (Test-Agrees $game)) $shown }
				[IO.File]::WriteAllText($own, $on); git init -q $pc
				$above = "[projects.'$pc']`ntrust_level = `"trusted`"`n"
				foreach ($case in @('in a repository that is trusted', "$base$above", 9), @('  but the game itself is not', "$base$above$here`"untrusted`"`n", 0), @('in one that is refused, the game trusted', "$base$($above.Replace('trusted"', 'untrusted"'))$here`"trusted`"`n", 9)) { [IO.File]::WriteAllText($settings, $case[1]); Read-List $game; Assert "  $($case[0]): $($case[2]), and doctor.ps1 agrees" ($seen.found -eq $case[2] -and (Test-Agrees $game)) $shown }
				Remove-Item -LiteralPath "$pc\.git" -Recurse -Force
				foreach ($case in @('the game''s file', $off, "[a`n"), @('the user''s file', "[a`n", $on)) {
					[IO.File]::WriteAllText($settings, $case[1]); [IO.File]::WriteAllText($own, $case[2]); Read-List $game
					Assert "  $($case[0]) isn't TOML: Codex gives no list, which is not an empty one, and doctor.ps1 doesn't know" ($answer.wrong -and (Get-CodexState $game).state -eq 'unknown') $shown
				}
				Assert 'no answer in time is said, too' ((Read-CodexSkills $game $exe 0).wrong -match 'no answer') ''

				# The editor's entry: Codex reads what mcp-setup.ps1 leaves, and what was there before still counts
				[IO.File]::WriteAllText($settings, $off); [void](New-Item -ItemType Directory -Force "$game\addons\godot_ai", "$pc\bin", "$pc\appdata")
				[IO.File]::WriteAllText("$game\addons\godot_ai\plugin.cfg", "[plugin]`nversion=`"4.6.2`"`ndependency_cutoff=`"2026-12-01T00:00:00Z`"`npython_request=`"3.13`"`n"); [IO.File]::WriteAllText("$pc\bin\uvx.cmd", "@echo uvx 0.14.0`r`n")
				foreach ($case in @('beside the skills'' entry', $on, 'uvx'), @('beside one with a comment', "$on`n[mcp_servers.godot-ai] # mine`ncommand = `"my-own`"`n", 'my-own'), @('beside another server', "$on`n[mcp_servers.`"other`"]`ncommand = `"other`"`n", 'uvx')) {
					[IO.File]::WriteAllText($own, $case[1])
					$was = $env:PATH, $env:APPDATA; $env:PATH = "$pc\bin;$env:SystemRoot\System32"; $env:APPDATA = "$pc\appdata"
					try { $code = Invoke-Script "$repo\scripts\mcp-setup.ps1" '-Project', $game, '-Agent', 'Codex' } finally { $env:PATH, $env:APPDATA = $was }
					Push-Location -LiteralPath $game; try { $list = @(& $exe mcp list --json 2>$null) -join "`n" } finally { Pop-Location }
					$servers = try { @(ConvertFrom-Json $list) } catch { @() }; Read-List $game
					Assert "the editor's entry $($case[0]): Codex reads the file, has '$($case[2])', and the skills" ($code -eq 0 -and @($servers | Where-Object name -eq 'godot-ai').Count -eq 1 -and ($servers | Where-Object name -eq 'godot-ai').transport.command -eq $case[2] -and ($case[1] -notmatch 'other' -or $servers.name -contains 'other') -and (Test-Nine $copy)) "$out`n$list`n$shown"
				}
			}
			'claude' {
				if (-not (Get-Command claude -ErrorAction Ignore)) { Write-Output 'SKIP Claude Code is not installed on this PC'; continue }
				$said = @(claude plugin validate $repo 2>&1) -join "`n"
				Assert 'claude plugin validate' ($LASTEXITCODE -eq 0) $said
			}
		}
	}
} finally {
	Restore-Env
	if ($Keep) { Write-Output "Kept: $root" } else {
		Remove-Tree $root
	}
}
Write-Output "$(if ($bad) { "$bad of $done check(s) FAILED" } else { "All $done checks passed" }), $([int]$clock.Elapsed.TotalSeconds)s"
exit [int]($bad -gt 0)
