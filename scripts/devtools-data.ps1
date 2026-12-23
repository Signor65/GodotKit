# What devtools.ps1, play.ps1 and capture.ps1 share: settings of a project, its user data folder, and the evidence in it. Needs no Godot.
$script:addonPath = 'addons\godotkit_devtools'

# Finds the parts of a project.godot without being misled by text inside strings or comments. Returns name, start (of the header) and end.
function Get-ConfigSections([string]$Text) {
	$found = @([regex]::Matches($Text, '(?m)^[ \t]*;.*$|"(?:\\[\s\S]|[^"\\])*"|^\[([^\]\r\n]+)\]') | Where-Object { $_.Groups[1].Success })
	for ($i = 0; $i -lt $found.Count; $i++) {
		[pscustomobject]@{ name = $found[$i].Groups[1].Value; start = $found[$i].Index; body = $found[$i].Index + $found[$i].Length; end = $(if ($i + 1 -lt $found.Count) { $found[$i + 1].Index } else { $Text.Length }) }
	}
}

# The raw value of section/key, such as '"My Game"' or 'true'. A value for Windows wins, as in Godot. Nothing if there is none.
function Read-ProjectSetting([string]$Text, [string]$Section, [string]$Key) {
	foreach ($part in Get-ConfigSections $Text | Where-Object name -eq $Section) {
		$body = $Text.Substring($part.body, $part.end - $part.body)
		foreach ($name in "$Key.windows", $Key) {
			if ($body -match "(?m)^$([regex]::Escape($name))=(`"(?:\\[\s\S]|[^`"\\])*`"|[^\r\n]*)") { return $Matches[1] }
		}
	}
}
function ConvertFrom-GodotString([string]$Raw) {
	if ($Raw -notmatch '^"([\s\S]*)"$') { return '' }
	return [regex]::Replace($Matches[1], '\\(.)', { param($m) switch ($m.Groups[1].Value) { 'n' { "`n" } 't' { "`t" } default { $m.Groups[1].Value } } })
}

# Where user:// is on this computer, worked out as Godot does it. tests/devtools.ps1 compares it with the engine's answer.
function Get-GodotUserData([string]$Project) {
	$text = [IO.File]::ReadAllText((Join-Path $Project 'project.godot'))
	$name = ConvertFrom-GodotString (Read-ProjectSetting $text 'application' 'config/name')
	if ((Read-ProjectSetting $text 'application' 'config/use_custom_user_dir') -eq 'true') {
		$own = (ConvertFrom-GodotString (Read-ProjectSetting $text 'application' 'config/custom_user_dir_name')).Replace('\', '/') -replace '[:*?"<>|]', '-'
		if ($own) { return Join-Path $env:APPDATA $own.Replace('/', '\') }
		if ($name) { return Join-Path $env:APPDATA (Get-SafeName $name) }
	}
	return Join-Path $env:APPDATA "Godot\app_userdata\$(if ($name) { Get-SafeName $name } else { '[unnamed project]' })"
}
function Get-SafeName([string]$Name) { return ($Name.Trim() -replace '[:*?"<>|/\\]', '-') }

function Read-JsonFile([string]$Path) {
	try { return [IO.File]::ReadAllText($Path) | ConvertFrom-Json -AsHashtable -DateKind String } catch { return $null }
}
function Get-ProjectId([string]$Project) { $config = Read-JsonFile (Join-Path $Project 'devtools\devtools.json'); return $(if ($config) { [string]$config.project_id } else { '' }) }

# Names of captures and presets become file names, so nothing else gets through. The same rule as files.gd.
function Test-DataName([string]$Name) { return $Name -match '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$' -and $Name -notmatch '^(con|prn|aux|nul|com.|lpt.)$' }

# Captures of this project on this computer, the newest first: id, folder, pulled, report, error
function Get-Captures([string]$Data, [string]$ProjectId) {
	$all = foreach ($place in 'captures', 'pulled') {
		foreach ($folder in Get-ChildItem -LiteralPath "$Data\devtools\$place" -Directory -ErrorAction Ignore | Where-Object { Test-DataName $_.Name }) {
			$report = Read-JsonFile "$($folder.FullName)\report.json"
			$wrong = if (-not $report) { 'report.json is missing or damaged' } elseif ($report.kind -ne 'godotkit.capture') { 'this is no capture' } elseif ($report.schema -ne 1) { "it has schema $($report.schema), and this script reads 1" } elseif ($report.project.id -ne $ProjectId) { "it belongs to another project ($($report.project.name))" } else { '' }
			[pscustomobject]@{ id = $folder.Name; folder = $folder.FullName; pulled = $place -eq 'pulled'; report = $report; error = $wrong }
		}
	}
	return @($all | Sort-Object id -Descending)
}

function Test-DevtoolsInstalled([string]$Project) { return (Test-Path -LiteralPath (Join-Path $Project "$addonPath\devtools.gd")) }

# Starts the game with arguments for the tools and returns their answer, the DEVTOOLS line, as a table. The caller has run Initialize-GodotRun.
function Invoke-Devtools([string]$Name, [string[]]$With, [int]$TimeoutSec) {
	$stage = Invoke-GodotStage $Name (@('--') + $With) $TimeoutSec -OutputOnly
	$line = @($stage.lines | Where-Object { $_ -like 'DEVTOOLS {*' })[-1]
	$answer = if ($line) { try { $line.Substring(9) | ConvertFrom-Json -AsHashtable -DateKind String } catch { $null } }
	if (-not $answer) { $answer = @{ error = $(if ($stage.timedOut) { "the game took longer than $TimeoutSec s" } else { 'the game ended without an answer from the tools' }); exit = 2 } }
	$answer.log = $stage.log
	$answer.engine_errors = @($stage.errors)
	return $answer
}
