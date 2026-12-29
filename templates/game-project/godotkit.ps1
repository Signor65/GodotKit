# Runs a script of GodotKit on this game, for Claude Code, Codex and you alike: pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick
# Without arguments it runs doctor, which says what is installed, what the game is made for and what is missing.
# Which copy of GodotKit: GODOTKIT_HOME if that is set, else $development, else the newest release that Claude Code or Codex has downloaded on this PC, that is whole and
# that knows this game's files. So both agents and you get the same one. "godotkit.ps1 where" shows its folder.
$development = ''
# The lowest contract (scripts/kit.json of the kit) that this game's files work with. Copies from before there were contracts have none.
$needs = 1

$ErrorActionPreference = 'Stop'
function Stop-Launch([string]$Reason) { [Console]::Error.WriteLine("GODOTKIT: $Reason"); exit 2 }
if ($PSVersionTable.PSVersion -lt [version]'7.5') { Stop-Launch "this needs PowerShell 7.5 or newer (pwsh), and this is $($PSVersionTable.PSVersion)." }
# One copy: folder, whose it is, version, contract, and what is wrong with it. A copy that can't be read is a reason to take another one, not to fail.
# What belongs to a copy is listed in its own scripts/kit.json, so later ones can have other files. Files are only looked for, never run. The same is in Read-KitCopy (agents.ps1).
function Read-Kit([string]$Folder, [string]$Of) {
	$one = [pscustomobject]@{ folder = $Folder.TrimEnd('\', '/'); of = $Of; version = [version]'0.0'; contract = 0; wrong = '' }
	try {
		$file = "$($one.folder)\.claude-plugin\plugin.json"
		if ((Test-Path -LiteralPath $file) -and [IO.File]::ReadAllText($file) -match '"version"\s*:\s*"(\d+\.\d+\.\d+)') { $one.version = [version]$Matches[1] }
		$file = "$($one.folder)\scripts\kit.json"
		if (-not (Test-Path -LiteralPath $file)) { $one.wrong = if (Test-Path -LiteralPath "$($one.folder)\scripts\verify.ps1") { "that is GodotKit $($one.version), which is too old for this game's files" } else { 'there is no GodotKit' }; return $one }
		$list = ConvertFrom-Json ([IO.File]::ReadAllText($file))
		if ($list.contract -is [long]) { $one.contract = $list.contract }
		$lost = @($list.files | Where-Object { $about = [IO.FileInfo]"$($one.folder)\$_"; -not ($about.Exists -and $about.Length) } | ForEach-Object { "$_".Replace('/', '\') })
		if ($one.contract -lt $needs) { $one.wrong = "that is GodotKit $($one.version), which is too old for this game's files" }
		elseif (-not ($list.files | Where-Object { $_ -is [string] -and $_ })) { $one.wrong = 'it is incomplete, or was never released: its scripts\kit.json does not list its files' }
		elseif ($lost) { $one.wrong = "it is incomplete: $($lost.Count) of its files missing or empty, such as $($lost[0])" }
	} catch { $one.wrong = "it can't be read: $($_.Exception.GetBaseException().Message)" }
	return $one
}
# One text for the scripts of a copy, whatever line endings Git gave them
function Get-Print([string]$Folder) {
	return (Get-ChildItem -LiteralPath "$Folder\scripts" -Recurse -File -Force | Where-Object Extension -in '.ps1', '.gd', '.py', '.json' | Sort-Object FullName | ForEach-Object { $_.FullName.Substring($Folder.Length) + [IO.File]::ReadAllText($_.FullName).Replace("`r", '') }) -join "`n"
}
$kit = $null
foreach ($way in @('GODOTKIT_HOME', $env:GODOTKIT_HOME), @('$development in godotkit.ps1', $development)) {
	if ($kit -or -not $way[1]) { continue }
	$kit = Read-Kit $way[1] $way[0]
	if ($kit.wrong) { Stop-Launch "$($way[0]) names $($kit.folder), and $($kit.wrong). Correct it, or set GODOTKIT_HOME to a folder that has a whole one that is new enough." }
}
if (-not $kit) {
	$claude = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { "$HOME\.claude" }
	$codex = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { "$HOME\.codex" }
	$found = @(foreach ($place in @("$claude\plugins\marketplaces\godotkit", 'Claude Code'), @("$codex\plugins\cache\godotkit\godotkit\*", 'Codex'), @("$codex\.tmp\marketplaces\godotkit", 'Codex')) {
		foreach ($dir in Get-Item $place[0] -Force -ErrorAction Ignore) { Read-Kit $dir.FullName $place[1] }
	})
	$fit = @($found | Where-Object { -not $_.wrong } | Sort-Object version, contract -Descending -Stable)
	if (-not $fit) {
		$old = @($found | ForEach-Object { "$($_.of) has $($_.folder), and $($_.wrong)" })
		if ($old) { Stop-Launch "no GodotKit on this PC fits this game. $($old -join '. '). Update it. Claude Code: claude plugin marketplace update godotkit. Codex: codex plugin marketplace upgrade godotkit.$(if ($found.wrong -match 'incomplete') { ' That does not bring back missing files. Claude Code: git -C "<its folder above>" restore . Codex: codex plugin remove godotkit@godotkit, then codex plugin add godotkit@godotkit.' })" }
		Stop-Launch 'GodotKit is not installed on this PC. Install it for Claude Code or for Codex (see its README, "Install"), or set GODOTKIT_HOME to a copy of it.'
	}
	$kit = $fit[0]
	$twins = @($fit | Where-Object { $_.version -eq $kit.version })
	if ($twins.Count -gt 1) {
		$print = Get-Print $kit.folder
		$other = @($twins | Where-Object { $_ -ne $kit -and (Get-Print $_.folder) -cne $print })[0]
		if ($other) { [Console]::Error.WriteLine("GODOTKIT: note: two copies call themselves $($kit.version) and differ. This runs $($kit.folder) ($($kit.of)), not $($other.folder) ($($other.of)). Update both, or set GODOTKIT_HOME.") }
	}
}
$kit = $kit.folder
if ($args.Count -eq 1 -and $args[0] -eq 'where') { Write-Output $kit; exit 0 }
$name = if ($args.Count) { $args[0] } else { 'doctor' }
$file = "$kit\scripts\$name.ps1"
if ($name -notmatch '^[a-z][a-z-]*$' -or -not (Test-Path -LiteralPath $file)) {
	Stop-Launch "there is no script '$name' in $kit. There are: $((Get-ChildItem -LiteralPath "$kit\scripts" -Filter *.ps1 | Where-Object { [IO.File]::ReadAllText($_.FullName) -match '^\s*<#\s*\.SYNOPSIS' } | ForEach-Object BaseName) -join ', ')"
}
$rest = @($args | Select-Object -Skip 1 | ForEach-Object { if ($_ -is [array]) { $_ -join ',' } else { "$_" } })
if ('-Project' -notin $rest -and (Get-Command -Name ([WildcardPattern]::Escape($file)) -CommandType ExternalScript).Parameters.ContainsKey('Project')) { $rest = @('-Project', $PSScriptRoot) + $rest }
& (Get-Process -Id $PID).Path -NoProfile -File $file @rest
exit $LASTEXITCODE
