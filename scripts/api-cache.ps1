# Local copies of an engine's API: where they are, whether they fit the installed engine, how they are written and read, and how
# an answer is given. Shared by the API lookups. Each of them knows its own engine; this file starts none.
#
# %LOCALAPPDATA%\GodotKit\api\<engine>\<version>-<id>\      <id> stands for one executable: its path, size and date
#   manifest.json        what it was made from, and the name of the data folder. Written last, in one step.
#   <guid>\scopes.jsonl  one JSON record per line: a class, type, operator or function with its members
#   <guid>\scopes.tsv    name, offset and length of each record, so that a lookup reads one line, not ten megabytes
#   <guid>\symbols.tsv   name, scope, kind, signature, first sentence, keywords: what a search reads
# A refresh writes a new data folder and then points the manifest to it, so readers see the old one or the new one, whole.

$script:schema = 2  # raise it when the files above change, or what they contain
$script:shared = [IO.FileShare]'ReadWrite, Delete'
$script:utf8 = [Text.UTF8Encoding]::new($false)
$script:exitCodes = @{ ok = 0; partial = 0; unknown = 1; problems = 1; cannot_run = 2; no_cache = 3; stale_cache = 3; damaged_cache = 3; ambiguous = 4; build_failed = 5 }

# How a command line writes an argument. In double quotes, which PowerShell, Bash and cmd all read, unless something in it means more to them;
# then as PowerShell's literal string.
function Format-Argument([string]$Text) {
	if ($Text -notmatch '[$`%!"\u201C-\u201E]|^\\\\') { return "`"$Text`"" }
	return "'$([Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Text))'"
}

# This script again with $Switch, for the engine that was asked for: $script:engine is @('-Name', path) if the user named one.
$script:engine = @()
function Format-Command([string]$Switch) {
	return "pwsh -NoProfile -File $(Format-Argument $script:self) $Switch$(if ($script:engine) { " $($script:engine[0]) $(Format-Argument $script:engine[1])" })"
}

# Prints the answer and ends the script. With -Json one object, always with status and exit; otherwise the lines.
# Each script has $Json, and sets $script:about: what every answer says about its source.
$script:about = [ordered]@{}
$script:paths = @()
function Stop-Answer([string]$Status, [string[]]$Lines, [Collections.IDictionary]$Data = @{}) {
	$code = $script:exitCodes[$Status]
	if ($Json) {
		$answer = [ordered]@{ status = $Status; exit = $code }
		foreach ($part in $script:about, $Data) { foreach ($key in $part.Keys) { $answer[$key] = $part[$key] } }
		ConvertTo-Json $answer -Depth 12 -Compress -EscapeHandling EscapeNonAscii
	} else {
		# Pipes on Windows rarely carry more than ASCII: multiplication sign, powers, degree, dots, dashes, quotes, arrow, comparisons, bullet
		foreach ($line in $Lines) {
			if ($script:paths | Where-Object { $line.Contains($_) }) { $line; continue }  # a path stays as it is
			foreach ($pair in (0xD7, 'x'), (0xB2, '^2'), (0xB3, '^3'), (0xB0, ' deg'), (0x2026, '...'), (0x2013, '-'), (0x2014, '-'), (0x2018, "'"), (0x2019, "'"), (0x201C, '"'), (0x201D, '"'), (0x2192, '->'), (0x2265, '>='), (0x2264, '<='), (0x2022, '-')) { $line = $line.Replace([string][char]$pair[0], $pair[1]) }
			$line
		}
	}
	exit $code
}

# No such name. That only says something about the engine if the data has every kind of thing that the name could be, so the answer always tells whether
# it has: coverage (complete or partial), missing (what this engine's data should have and lacks), not_covered (what it never has) and conclusive.
# $What without "there is", $Of what the data is, $Open why it proves nothing for this name.
function Stop-Missing([string]$What, [string]$Of, [string[]]$Similar = @(), [string]$Open = '') {
	$info = $cache.manifest.info
	$lacks = @($info.missing | Where-Object { $_ })
	$never = @($info.not_covered | Where-Object { $_ })
	$Similar = @($Similar | Where-Object { $_ } | Select-Object -Unique)
	if ($lacks) { $Open = "this data is incomplete$(if ($Open) { ", and $Open" })" }
	$message = if ($Open) { "no $What in this data, which doesn't show that there is none: $Open" } else { "no $What in $Of" }
	$lines = @("UNKNOWN$(if ($Open) { ' (inconclusive)' }): $message")
	if ($lacks) { $lines += "  it lacks $($lacks -join '; ')" }
	if ($Open) { $lines += '  Look in the official documentation, or try it in a script' }
	if ($Similar) { $lines += "  similar: $($Similar -join ', ')" }
	Stop-Answer 'unknown' $lines ([ordered]@{ message = $message; conclusive = -not $Open; coverage = $(if ($lacks) { 'partial' } else { 'complete' }); missing = $lacks; not_covered = $never; suggestions = $Similar })
}

# --- Which engine, and which copy ---------------------------------------------------------------------------------------

function Get-CacheRoot {
	$local = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { [Environment]::GetFolderPath('LocalApplicationData') }
	return Join-Path $local 'GodotKit\api'
}

# $Files: the executable first, then whatever else changes with an update of the engine
function Get-EngineId([string[]]$Files) {
	$facts = foreach ($file in $Files) { $item = [IO.FileInfo]::new($file); "$($file.ToLowerInvariant())|$($item.Length)|$($item.LastWriteTimeUtc.Ticks)" }
	$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($script:utf8.GetBytes($facts -join "`n")))
	return [pscustomobject]@{ path = $Files[0]; id = $hash.Substring(0, 10).ToLowerInvariant() }
}

function Read-Manifest([string]$Folder) {
	for ($try = 1; ; $try++) {
		try {
			$reader = [IO.StreamReader]::new([IO.FileStream]::new("$Folder\manifest.json", 'Open', 'Read', $script:shared))
			try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
			break
		} catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { return } catch [IO.IOException], [UnauthorizedAccessException] { if ($try -eq 10) { return }; Start-Sleep -Milliseconds 30 }  # being replaced
	}
	try { $manifest = ConvertFrom-Json $text } catch { return }
	if ($manifest -is [pscustomobject] -and $manifest.PSObject.Properties['schema']) { return $manifest }
}

# Returns status (ok, no_cache, stale_cache or damaged_cache), message, folder and manifest. If ok, the files are open, so a refresh can't
# pull them away.
function Open-Cache([string]$Engine, $Id) {
	$base = Join-Path (Get-CacheRoot) $Engine
	$cache = [pscustomobject]@{ status = 'no_cache'; message = "no API data for $($Id.path) yet"; folder = ''; manifest = $null; scopes = ''; records = $null; symbols = $null }
	$folders = if ([IO.Directory]::Exists($base)) { [IO.Directory]::GetDirectories($base) } else { @() }
	$cache.folder = "$($folders | Where-Object { $_.EndsWith("-$($Id.id)") } | Select-Object -First 1)"
	if (-not $cache.folder) {
		foreach ($folder in $folders) {
			$old = Read-Manifest $folder
			if ($old -and $old.path -eq $Id.path) { $cache.status = 'stale_cache'; $cache.message = "$($Id.path) has changed since its API data was made (that was $($old.version))" }
		}
		return $cache
	}
	for ($try = 1; ; $try++) {
		$cache.manifest = $manifest = Read-Manifest $cache.folder
		if (-not $manifest) { $cache.status = 'damaged_cache'; $cache.message = "$($cache.folder)\manifest.json can't be read"; return $cache }
		if ($manifest.schema -ne $script:schema) { $cache.status = 'stale_cache'; $cache.message = "the API data was made by another version of GodotKit"; return $cache }
		$cache.status = 'damaged_cache'
		$cache.message = "files in $($cache.folder) are missing or incomplete"
		try {
			$data = "$($cache.folder)\$($manifest.data)"
			$streams = foreach ($name in 'scopes.tsv', 'scopes.jsonl', 'symbols.tsv') {
				$stream = [IO.FileStream]::new("$data\$name", 'Open', 'Read', $script:shared)
				if ($stream.Length -ne $manifest.files.$name.bytes) { return $cache }
				$stream
			}
			$cache.scopes = "`n" + [IO.StreamReader]::new($streams[0]).ReadToEnd()
			$cache.records, $cache.symbols = $streams[1], $streams[2]
			$cache.status, $cache.message = 'ok', ''
			return $cache
		} catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
			if ($try -eq 5) { return $cache }  # a refresh may just have replaced it: look at the manifest again
			Start-Sleep -Milliseconds 20
		}
	}
}

# One record, by its exact name or else in any case. Nothing if there is none.
function Read-Scope($Cache, [string]$Name) {
	if (-not $Name -or $Name -match "[`t`n]") { return }
	$at = $Cache.scopes.IndexOf("`n$Name`t", [StringComparison]::Ordinal)
	if ($at -lt 0) { $at = $Cache.scopes.IndexOf("`n$Name`t", [StringComparison]::OrdinalIgnoreCase) }
	if ($at -lt 0) { return }
	$start, $length = $Cache.scopes.Substring($at + 1, $Cache.scopes.IndexOf([char]10, $at + 1) - $at - 1).Split("`t")[1, 2]
	$bytes = [byte[]]::new([int]$length)
	[void]$Cache.records.Seek([long]$start, 'Begin')
	$Cache.records.ReadExactly($bytes, 0, $bytes.Length)
	return ConvertFrom-Json $script:utf8.GetString($bytes)
}

function Get-ScopeNames($Cache) { return [regex]::Matches($Cache.scopes, '(?<=\n)[^\t\n]+').Value }

# --- Searching ----------------------------------------------------------------------------------------------------------

# Best first: the exact name, the name in any case, its beginning, a word in it, a part of it, then the first sentence and the keywords.
# Several words must all be there. $Scopes limits it to these. Returns total and results. It jumps from hit to hit, because a regular
# expression over all 28,000 lines takes ten times as long.
function Search-Symbols($Cache, [string]$Text, [int]$Count, [string[]]$Scopes = @(), [string]$Kind = '') {
	[void]$Cache.symbols.Seek(0, 'Begin')
	$all = [IO.StreamReader]::new($Cache.symbols).ReadToEnd()
	$Text = $Text.Trim()
	$words = @($Text -split '\s+' | Where-Object { $_ } | Sort-Object Length -Descending)
	$anyCase = [StringComparison]::OrdinalIgnoreCase
	$wordStart = [regex]::new("(?:[_./: ]|(?<=[a-z0-9])(?=[A-Z]))(?i:$([regex]::Escape($Text)))")
	$keys = [Collections.Generic.List[string]]::new()
	$lines = [Collections.Generic.List[string]]::new()
	$at = if ($words) { $all.IndexOf($words[0], $anyCase) } else { -1 }
	while ($at -ge 0) {
		$start = $all.LastIndexOf([char]10, $at) + 1
		$end = $all.IndexOf([char]10, $at)
		$line = $all.Substring($start, $end - $start)
		$at = $all.IndexOf($words[0], $end, $anyCase)
		$part = $line.Split("`t")
		if (($Scopes -and $part[1] -cnotin $Scopes) -or ($Kind -and $part[2] -ne $Kind)) { continue }
		$name = $part[0]
		$named = $true
		$there = $true
		foreach ($word in $words) { if (-not $name.Contains($word, $anyCase)) { $named = $false; if (-not $line.Contains($word, $anyCase)) { $there = $false; break } } }
		if (-not $there) { continue }
		$isScope = $name -ceq $part[1]
		$short = if ($isScope) { $name.Substring($name.LastIndexOf('.') + 1) } else { $name }  # bevel in bmesh.ops.bevel
		$rank = if (-not $named) { 5 } elseif ($short -ceq $Text -or $name -ceq $Text) { 0 } elseif ($short -eq $Text) { 1 } elseif ($short.StartsWith($Text, $anyCase)) { 2 } elseif ($wordStart.IsMatch($name)) { 3 } else { 4 }
		# Then what is a scope itself, an argument last; not deprecated; for games and not for the editor; and short
		$keys.Add("$rank$(if ($isScope) { 0 } elseif ($part[2] -eq 'argument') { 2 } else { 1 })$(if ($part[4].StartsWith('(deprecated)') -or $part[1].StartsWith('Editor')) { 1 } else { 0 })$($name.Length.ToString('000'))$name $($part[1])")
		$lines.Add($line)
	}
	$order, $sorted = $keys.ToArray(), $lines.ToArray()
	[Array]::Sort($order, $sorted, [StringComparer]::Ordinal)
	$results = @($sorted | Select-Object -First $Count | ForEach-Object { $part = $_.Split("`t"); [pscustomobject]@{ name = $part[0]; scope = $part[1]; kind = $part[2]; signature = $part[3]; brief = $part[4] } })
	return [pscustomobject]@{ total = $sorted.Count; results = $results }
}

# Names that look like $Name: the same letters in another case, one inside the other, or many letter pairs in common
function Get-Similar([string]$Name, [string[]]$Among, [int]$Count = 5) {
	$Among = @($Among | Where-Object { $_ })
	if (-not $Among) { return }
	$wanted = $Name.ToLowerInvariant()
	$pairs = @(for ($i = 0; $i -lt $wanted.Length - 1; $i++) { $wanted.Substring($i, 2) }) | Select-Object -Unique
	$scored = foreach ($other in [Collections.Generic.HashSet[string]]::new($Among)) {
		if ([Math]::Abs($other.Length - $wanted.Length) -gt 25) { continue }
		$text = $other.ToLowerInvariant()
		$both = 0
		foreach ($pair in $pairs) { if ($text.Contains($pair)) { $both++ } }
		$score = if ($text -eq $wanted) { 2 } else { 2 * $both / [Math]::Max(1, $text.Length - 1 + $pairs.Count) }
		if ($wanted.Length -ge 4 -and $text.Contains($wanted)) { $score += 0.3 }
		if ($score -ge 0.5) { [pscustomobject]@{ name = $other; score = $score } }
	}
	return @($scored | Sort-Object @{ Expression = 'score'; Descending = $true }, name | Select-Object -First $Count -ExpandProperty name)
}

# --- Short texts --------------------------------------------------------------------------------------------------------

function Limit-Text([string]$Text, [int]$Max) {
	if ($Text.Length -le $Max) { return $Text }
	$cut = $Text.Substring(0, $Max)
	$end = $cut.LastIndexOf('. ')
	if ($end -gt $Max / 3) { return $cut.Substring(0, $end + 1) }
	$end = $cut.LastIndexOf(' ')
	return $cut.Substring(0, $(if ($end -gt 0) { $end } else { $Max })) + '...'
}

# The first paragraph and the notes and warnings, shortened; or with -Detail all of it, up to a limit. more: how many characters were left out.
function Get-Summary([string]$Text, [switch]$Detail) {
	if ($Detail) { $lines = (Limit-Text $Text 6000) -split "`n" }
	else {
		$paragraphs = ($Text -replace '(?s)```.*?```', '') -split "`n" | Where-Object { $_.Trim() }
		$lines = @($paragraphs | Select-Object -First 1 | ForEach-Object { Limit-Text $_ 320 }) + @($paragraphs | Select-Object -Skip 1 | Where-Object { $_ -match '^\W*(Note|Warning|Important|Caution)\b' } | Select-Object -First 2 | ForEach-Object { Limit-Text $_ 220 })
	}
	$short = $lines -join "`n"
	return [pscustomobject]@{ text = $short; lines = @($lines | Where-Object { $_ -ne '' }); more = [Math]::Max(0, $Text.Length - $short.Length) }
}

# "a, b, c and 14 more"
function Join-Names([string[]]$Names, [int]$Count) {
	$Names = @($Names | Where-Object { $_ })
	return ($(($Names | Select-Object -First $Count) -join ', ') + $(if ($Names.Count -gt $Count) { " and $($Names.Count - $Count) more" }))
}

# --- Building -----------------------------------------------------------------------------------------------------------

# Makes the data for $Id with $Extract, unless there is some that fits; with -Force always. $Extract gets a folder of its own, starts the
# engine, writes the three data files and info.json into <folder>\data, and returns nothing, or why it failed. $Needs: records that have to be there.
# Whatever goes wrong, the data that was there stays. Needs godot-run.ps1, for the lock.
function Update-Cache([string]$Engine, $Id, [scriptblock]$Extract, [string[]]$Needs, [int]$WaitSec, [switch]$Force) {
	$base = Join-Path (Get-CacheRoot) $Engine
	[void][IO.Directory]::CreateDirectory($base)
	$log = "$base\$($Id.id).log"
	$lock = Open-Lock "$base\.$($Id.id).lock" ($WaitSec * 1000)
	if (-not $lock) { return [pscustomobject]@{ done = $false; why = "another build for this engine is still running after ${WaitSec}s, or $base is read-only"; log = '' } }
	$staging = "$base\.build-$([guid]::NewGuid().ToString('N'))"
	$fresh = ''
	try {
		if (-not $Force) {
			$there = Open-Cache $Engine $Id
			if ($there.status -eq 'ok') { Close-Cache $there; return [pscustomobject]@{ done = $true; built = $false; seconds = 0 } }
		}
		$clock = [Diagnostics.Stopwatch]::StartNew()
		[void][IO.Directory]::CreateDirectory("$staging\data")
		$why = & $Extract $staging
		if (Test-Path -LiteralPath "$staging\engine.log") { Copy-Item -LiteralPath "$staging\engine.log" $log -Force }
		if (-not $why) { $why = Test-Data "$staging\data" $Needs }
		if ($why) { return [pscustomobject]@{ done = $false; why = "$why"; log = $(if (Test-Path -LiteralPath $log) { $log }) } }

		$info = Get-Content -LiteralPath "$staging\data\info.json" -Raw | ConvertFrom-Json
		$folder = "$base\$($info.version -replace '[^\w.+-]', '_')-$($Id.id)"
		$manifest = [ordered]@{ schema = $script:schema; engine = $Engine; version = $info.version; path = $Id.path; created = (Get-Date -Format 'yyyy-MM-dd HH:mm'); data = [guid]::NewGuid().ToString('N'); files = [ordered]@{} }
		foreach ($name in 'scopes.tsv', 'scopes.jsonl', 'symbols.tsv') { $manifest.files[$name] = [ordered]@{ bytes = (Get-Item -LiteralPath "$staging\data\$name").Length; sha256 = (Get-FileHash -LiteralPath "$staging\data\$name").Hash } }
		$manifest.info = $info
		$before = if (Test-Path -LiteralPath "$folder\manifest.json") { Read-Manifest $folder }
		[void][IO.Directory]::CreateDirectory($folder)
		$fresh = "$folder\$($manifest.data)"
		[IO.Directory]::Move("$staging\data", $fresh)
		[IO.File]::WriteAllText("$staging\manifest.json", (ConvertTo-Json $manifest -Depth 12))
		for ($try = 1; ; $try++) {
			try { [IO.File]::Move("$staging\manifest.json", "$folder\manifest.json", $true); break } catch { if ($try -eq 20) { throw }; Start-Sleep -Milliseconds 100 }  # someone is reading it
		}
		$fresh = ''
		# The data that this build replaced. Whoever still reads it has it open.
		if ($before -and "$($before.data)" -match '^[0-9a-f]{32}$') { Remove-Item -LiteralPath "$folder\$($before.data)" -Recurse -Force -ErrorAction Ignore }
		return [pscustomobject]@{ done = $true; built = $true; seconds = [Math]::Round($clock.Elapsed.TotalSeconds, 1) }
	} catch {
		return [pscustomobject]@{ done = $false; why = $_.Exception.GetBaseException().Message; log = '' }
	} finally {
		foreach ($mine in $staging, $fresh) { if ($mine -and (Test-Path -LiteralPath $mine)) { Remove-Item -LiteralPath $mine -Recurse -Force -ErrorAction Ignore } }
		$lock.Dispose()
	}
}

function Close-Cache($Cache) { foreach ($stream in $Cache.records, $Cache.symbols) { if ($stream) { $stream.Dispose() } } }

# Why the extracted files can't be used, or nothing
function Test-Data([string]$Folder, [string[]]$Needs) {
	foreach ($name in 'info.json', 'scopes.tsv', 'scopes.jsonl', 'symbols.tsv') { if (-not (Test-Path -LiteralPath "$Folder\$name") -or -not (Get-Item -LiteralPath "$Folder\$name").Length) { return "the engine wrote no $name" } }
	try { $info = Get-Content -LiteralPath "$Folder\info.json" -Raw | ConvertFrom-Json } catch { return 'info.json is not JSON' }
	if (-not $info.version) { return 'the engine did not say which version it is' }
	$cache = [pscustomobject]@{ scopes = "`n" + [IO.File]::ReadAllText("$Folder\scopes.tsv"); records = [IO.File]::OpenRead("$Folder\scopes.jsonl"); symbols = $null }
	try {
		$last = $cache.scopes.TrimEnd("`n").Split("`n")[-1].Split("`t")
		if ([long]$last[1] + [long]$last[2] -ne $cache.records.Length) { return 'the records and their index do not fit together' }
		foreach ($need in @($Needs) + $last[0]) {
			$record = Read-Scope $cache $need
			if (-not $record -or $record.name -cne $need) { return "$need is missing" }
		}
	} catch { return "the records can't be read: $($_.Exception.GetBaseException().Message)" } finally { Close-Cache $cache }
}

# --- Common to all lookups ------------------------------------------------------------------------------------------------

# -Build, -Refresh and -Status, then the opened data. Ends the script if there is none that fits. $Title is the engine's name for people.
function Get-Cache([string]$Engine, [string]$Title, $Id, [scriptblock]$Extract, [string[]]$Needs) {
	$script:paths = @($script:self, $Id.path, (Get-CacheRoot))
	$script:about = [ordered]@{ engine = $Engine }
	if ($Build -or $Refresh) {
		$made = Update-Cache $Engine $Id $Extract $Needs $TimeoutSec -Force:$Refresh
		if (-not $made.done) {
			$old = Open-Cache $Engine $Id
			$kept = if ($old.status -eq 'ok') { "The API data of $($old.manifest.created) is still there and in use." } else { 'There is no earlier API data for this engine.' }
			Stop-Answer 'build_failed' (@("FAIL build: $($made.why)", "  $kept") + @(if ($made.log) { "  log: $($made.log)" })) @{ message = "$($made.why)"; kept = ($old.status -eq 'ok'); log = "$($made.log)" }
		}
	}
	$cache = Open-Cache $Engine $Id
	$script:about = [ordered]@{ engine = $Engine; version = "$($cache.manifest.version)"; cached = "$($cache.manifest.created)" }
	# -Build leaves data alone that looks whole, and only -Status looks at every byte
	$repair = { if ($cache.status -eq 'damaged_cache') { '-Refresh' } else { '-Build' } }
	if ($Status) {
		$lines = @("$($cache.status.ToUpperInvariant().Replace('_', ' ')): $Title at $($Id.path)$(if ($cache.message) { ". $($cache.message)" })")
		$data = [ordered]@{ path = $Id.path; folder = "$($cache.folder)"; root = (Get-CacheRoot); message = "$($cache.message)" }
		if ($cache.status -eq 'ok') {
			$folder = "$($cache.folder)\$($cache.manifest.data)"
			$bad = @($cache.manifest.files.PSObject.Properties | Where-Object { (Get-FileHash -LiteralPath "$folder\$($_.Name)").Hash -ne $_.Value.sha256 }).Name
			if ($bad) { $cache.status = 'damaged_cache'; $lines = @("DAMAGED CACHE: $($bad -join ', ') in $folder changed after it was made"); $data.message = $lines[0] }
			$data.info = $cache.manifest.info
			$data.megabytes = [Math]::Round(($cache.manifest.files.PSObject.Properties.Value.bytes | Measure-Object -Sum).Sum / 1MB, 1)
			$lines += "  $($cache.manifest.version), made $($cache.manifest.created) from $($cache.manifest.info.source), schema $($cache.manifest.schema)"
			$lines += "  $(($cache.manifest.info.counts.PSObject.Properties | ForEach-Object { "$($_.Value) $($_.Name.Replace('_', ' '))" }) -join ', '), $($data.megabytes) MB in $($cache.folder)"
			if ($cache.manifest.info.missing) { $lines += "  the engine doesn't tell: $($cache.manifest.info.missing -join '; ')" }
		}
		# Nothing else is deleted by itself, so say what is there
		$base = Join-Path (Get-CacheRoot) $Engine
		$data.others = @(if ([IO.Directory]::Exists($base)) {
				Get-ChildItem -LiteralPath $base -Directory -Force | Where-Object FullName -ne $cache.folder | ForEach-Object { $_.FullName }
				if ($cache.manifest) { Get-ChildItem -LiteralPath $cache.folder -Directory | Where-Object Name -ne $cache.manifest.data | ForEach-Object { $_.FullName } }
			})
		foreach ($other in $data.others) { $old = Read-Manifest $other; $lines += "  also there: $other ($(if ($old) { "$($old.version), for $($old.path)" } else { 'left over from a build that was stopped, unless one is running' }))" }
		if ($cache.status -ne 'ok') { $data.command = Format-Command (& $repair); $lines += "  $($data.command)" }
		Stop-Answer $cache.status $lines $data
	}
	if ($cache.status -ne 'ok') {
		$command = Format-Command (& $repair)
		Stop-Answer $cache.status @("$($cache.status.ToUpperInvariant().Replace('_', ' ')): $($cache.message)", "  Add $(& $repair) to this command, or run: $command") @{ message = $cache.message; command = $command }
	}
	if ($Build -or $Refresh) {
		$script:fresh = $made.built
		$script:built = if ($made.built) { "PASS build: $Title $($cache.manifest.version) in $($made.seconds)s, $(($cache.manifest.info.counts.PSObject.Properties | ForEach-Object { "$($_.Value) $($_.Name.Replace('_', ' '))" }) -join ', ')" } else { "PASS build: the data for $Title $($cache.manifest.version) of $($cache.manifest.created) fits, nothing to do" }
	}
	return $cache
}
