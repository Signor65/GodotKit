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

# JSON as tables, with texts that look like a date left as texts, which needs PowerShell 7.5. Throws an ArgumentException if the text isn't JSON.
function ConvertFrom-JsonText([string]$Text) { return ConvertFrom-Json $Text -AsHashtable -DateKind String }
# Nothing if the file is missing, can't be opened or holds no JSON. Any other trouble is one of this script or shell, and comes through.
function Read-JsonFile([string]$Path) {
	try { return ConvertFrom-JsonText ([IO.File]::ReadAllText($Path)) } catch [ArgumentException], [IO.IOException], [UnauthorizedAccessException] { return $null }
}

# Replaces a file in one step. The new one is written beside it, under a name that nobody else has.
function Save-Text([string]$Path, [string]$Text) {
	$part = "$Path.$([guid]::NewGuid().ToString('N')).part"
	$file = [IO.FileStream]::new($part, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
	try {
		try { $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Text); $file.Write($bytes, 0, $bytes.Length); $file.Flush($true) } finally { $file.Dispose() }
		[IO.File]::Move($part, $Path, $true)
	} catch { [IO.File]::Delete($part); throw }
}
function Get-ProjectId([string]$Project) { $config = Read-JsonFile (Join-Path $Project 'devtools\devtools.json'); return $(if ($config) { [string]$config.project_id } else { '' }) }

# Names of captures and presets become file names, so nothing else gets through. The same rule as files.gd.
function Test-DataName([string]$Name) { return $Name -match '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$' -and $Name -notmatch '^(con|prn|aux|nul|com.|lpt.)$' }

# Captures of this project on this computer, the newest first: id, folder, pulled, report, error. The same rules as judge_report() in captures.gd.
function Get-Captures([string]$Data, [string]$ProjectId) {
	$all = foreach ($place in 'captures', 'pulled') {
		foreach ($folder in Get-ChildItem -LiteralPath "$Data\devtools\$place" -Directory -ErrorAction Ignore | Where-Object { Test-DataName $_.Name }) {
			$report = Read-JsonFile "$($folder.FullName)\report.json"
			$wrong = if ($report -isnot [System.Collections.IDictionary]) { 'report.json is missing or damaged' } elseif ($report.kind -cne 'godotkit.capture') { 'this is no capture' } elseif ($report.schema -is [string] -or $report.schema -ne 1) { "it has schema $($report.schema), and this script reads 1" }
			elseif (-not $ProjectId -or $report.project.id -cne $ProjectId) { "it belongs to another project ($($report.project.name))" } elseif ($report.id -cne $folder.Name) { "its report is that of another capture ($($report.id))" } elseif (-not $report.support -or -not $report.window) { "its report isn't complete" } else { '' }
			[pscustomobject]@{ id = $folder.Name; folder = $folder.FullName; pulled = $place -eq 'pulled'; report = $report; error = $wrong }
		}
	}
	return @($all | Sort-Object id -Descending)
}

# A game in a sandbox gets a user folder of its own (godot-run.ps1), where neither these scripts nor the player would find its presets and captures
$script:noUserFolder = '%APPDATA%\Godot can''t be written here, probably because of a sandbox, and the game''s presets and captures are there. Run this command again outside the sandbox, with the user''s approval.'

function Test-DevtoolsInstalled([string]$Project) { return (Test-Path -LiteralPath (Join-Path $Project "$addonPath\devtools.gd")) }

# Starts the game with arguments for the tools and returns their answer, the DEVTOOLS line, as a table. The caller has run Initialize-GodotRun.
function Invoke-Devtools([string]$Name, [string[]]$With, [int]$TimeoutSec, [switch]$Window) {
	$stage = Invoke-GodotStage $Name (@('--') + $With) $TimeoutSec -OutputOnly -AsPlayed:$Window
	$line = @($stage.lines | Where-Object { $_ -like 'DEVTOOLS {*' })[-1]
	$answer = if ($line) { try { ConvertFrom-JsonText $line.Substring(9) } catch [ArgumentException] { $null } }
	if ($answer) {
		# The game answers before it has ended. What went wrong after that, or before the tools were there, only shows in the process and its log.
		$said = "$(([string]$answer.verdict).ToUpper().Replace('_', ' ')): $($answer.text ?? $answer.error)"
		$ended = if ($stage.timedOut) { "the game answered, but didn't end within $TimeoutSec s" } elseif ($stage.exit -ne $answer.exit) { "the game answered with $($answer.exit), and then ended with exit code $($stage.exit)" }
		if ($ended) {
			if ($answer.verdict) { $answer.engine_verdict = $answer.verdict; $answer.verdict = 'broke_off'; $answer.text = "$ended. Its answer was $said" }
			$answer.error = $ended
			$answer.exit = 2
		} elseif ($stage.errors -and $answer.exit -eq 0 -and $With -contains '--devtools-run') {
			if ($answer.verdict) { $answer.engine_verdict = $answer.verdict; $answer.verdict = 'inconclusive'; $answer.text = "The log has $(@($stage.errors).Count) error(s) that the answer doesn't know of. Its answer was $said" }
			$answer.exit = 1
		}
	} else { $answer = @{ error = $(if ($stage.timedOut) { "the game took longer than $TimeoutSec s" } else { 'the game ended without an answer from the tools' }); exit = 2 } }
	$answer.log = $stage.log
	$answer.engine_errors = @($stage.errors)
	return $answer
}

# One measured run of a scenario, the same on a PC and on a phone: what it was worth, and the numbers behind it. Rounds them in the answer too.
function Get-MeasurementNote($Answer) {
	if ($Answer.stopped -eq 'game' -and $Answer.asked_ticks -gt $Answer.all_ticks) { "the game was over at tick $($Answer.all_ticks) of $($Answer.asked_ticks), and nothing after that was measured" }
	if ($Answer.missing_settings) { "the preset has settings that the game doesn't: $($Answer.missing_settings -join ', ')" }
	if ($Answer.errors) { "$(@($Answer.errors).Count) error(s) in the game, first: $($Answer.errors[0].text)" }
}
function Format-Measurement($Answer, [string]$What, [string[]]$Notes, [string]$Also = '') {
	foreach ($key in 'fps', 'worst_second_fps', 'late_percent', 'speed_percent', 'memory_mb', 'seconds', 'paused_seconds') { if ($null -ne $Answer[$key]) { $Answer[$key] = [math]::Round($Answer[$key], 2) } }
	foreach ($group in @($Answer.frame_ms, $Answer.render_cpu_ms, $Answer.gpu_ms) + @($Answer.parts_ms.Values)) { foreach ($key in @($group.Keys)) { $group[$key] = [math]::Round($group[$key], 2) } }
	$parts = @($Answer.parts_ms.Keys | Sort-Object | Where-Object { $Answer.parts_ms[$_].Count } | ForEach-Object { "$_ $($Answer.parts_ms[$_].p95) (max $($Answer.parts_ms[$_].max))" })
	"$($Answer.verdict) ${What}: $($Answer.fps) fps, worst second $($Answer.worst_second_fps ?? '-'), late $($Answer.late_percent)%, longest frame $($Answer.frame_ms.max) ms, speed $(if ($null -ne $Answer.speed_percent) { "$($Answer.speed_percent)%" } else { 'not measured' }), $($Answer.seconds) s$(if ($Answer.paused_seconds) { " with $($Answer.paused_seconds) s of pauses" })"
	$Notes | Where-Object { $_ } | ForEach-Object { "       $_" }
	"       p95 in ms: $((@("render cpu $($Answer.render_cpu_ms.p95)", "gpu $($Answer.gpu_ms.p95 ?? 'n/a')") + $parts) -join ', '); screen $(@($Answer.refresh_hz | ForEach-Object { [math]::Round($_) } | Select-Object -Unique) -join ' to ') Hz$Also"
}
function ConvertTo-SettingArgument([string]$Set) { return @($Set -split '\+' | Where-Object { $_ } | ForEach-Object { $_ -replace '^([^=]+)=', '$1:' }) }
