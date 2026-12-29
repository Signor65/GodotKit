# Reads TOML, the format of Codex's settings, and changes such a file without harming it. PowerShell and .NET have no reader for it. Load it with a dot.
# All of TOML 1.0, and what 1.1 adds, since Codex takes that too. tests/agents.ps1 compares it with Python's reader and with Codex itself.
. "$PSScriptRoot\safe-file.ps1"

# The document as dictionaries (names in upper and lower case differ) and lists. Dates and times stay texts. Throws a FormatException that names only the line
# and what is wrong with it, never what is in it: these files can hold secrets.
function ConvertFrom-Toml([string]$Text) {
	$at = [pscustomobject]@{ i = 0 }
	if ($Text.StartsWith([char]0xFEFF)) { $Text = $Text.Substring(1) }
	# How each table came about decides what may still be added to it: 'header', 'implied' (a part of a header's name), 'dotted' (of a key's name) or 'closed' ({ } and [ ])
	$made = [Collections.Generic.Dictionary[object, string]]::new([Collections.Generic.ReferenceEqualityComparer]::Instance)
	function Stop-Toml([string]$Why, [int]$Where = $at.i) { throw [FormatException]::new("line $($Text.Substring(0, [math]::Min($Where, $Text.Length)).Split("`n").Count): $Why") }
	$ready = [Collections.Generic.Dictionary[string, regex]]::new()
	function Read-Next([string]$Pattern) {
		$one = $null
		if (-not $ready.TryGetValue($Pattern, [ref]$one)) { $one = $ready[$Pattern] = [regex]::new("\G(?:$Pattern)", 'Singleline, CultureInvariant') }
		$m = $one.Match($Text, $at.i)
		if ($m.Success) { $at.i += $m.Length; return $m }
	}
	function New-Table([string]$How) { $t = [Collections.Generic.Dictionary[string, object]]::new(); $made[$t] = $How; return , $t }
	function ConvertFrom-Escapes([string]$Raw, [bool]$Lines) {
		$start = $at.i
		return [regex]::Replace($Raw, '(?s)\\(?:([btnfre"\\])|x([0-9A-Fa-f]{2})|u([0-9A-Fa-f]{4})|U([0-9A-Fa-f]{8})|([ \t]*\r?\n[ \t\r\n]*)|(.))', {
			param($m)
			if ($m.Groups[1].Success) { return [string]@{ b = "`b"; t = "`t"; n = "`n"; f = "`f"; r = "`r"; e = "`e"; '"' = '"'; '\' = '\' }[$m.Value.Substring(1)] }
			if ($m.Groups[5].Success -and $Lines) { return '' }
			$hex = "$($m.Groups[2].Value)$($m.Groups[3].Value)$($m.Groups[4].Value)"
			$code = if ($hex) { [Convert]::ToInt64($hex, 16) } else { -1 }
			if ($code -lt 0 -or $code -gt 0x10FFFF -or ($code -ge 0xD800 -and $code -le 0xDFFF)) { Stop-Toml 'an escape that TOML does not have' $start }
			return [char]::ConvertFromUtf32([int]$code)
		})
	}
	function Skip-Space { [void](Read-Next '[ \t]*') }
	function Skip-Lines { [void](Read-Next '(?:[ \t\r\n]+|#[^\n]*)*') }
	function Read-Name {
		$names = [Collections.Generic.List[string]]::new()
		do {
			Skip-Space
			if ($m = Read-Next '[A-Za-z0-9_-]+') { $names.Add($m.Value) }
			elseif ($m = Read-Next '"((?>[^"\\\n]|\\[^\n])*)"') { $names.Add((ConvertFrom-Escapes $m.Groups[1].Value $false)) }
			elseif ($m = Read-Next "'([^'\n]*)'") { $names.Add($m.Groups[1].Value) }
			else { Stop-Toml 'a name was expected' }
			Skip-Space
		} while (Read-Next '\.')
		return , $names
	}
	# Puts a value into a table under a name that can have parts: a.b = 1
	function Add-Value($Table, $Names, $Value, [int]$Where) {
		foreach ($name in @($Names)[0..($Names.Count - 2)]) {
			if ($Names.Count -eq 1) { break }
			if (-not $Table.ContainsKey($name)) { $Table[$name] = New-Table 'dotted' }
			$Table = $Table[$name]
			if ($Table -isnot [Collections.IDictionary] -or $made[$Table] -ne 'dotted') { Stop-Toml 'a name that is already in use' $Where }
		}
		if (-not $Table.TryAdd($Names[-1], $Value)) { Stop-Toml 'a name that is there twice' $Where }
	}
	function Close-Value($Value) { if ($Value -is [Collections.IDictionary]) { $made[$Value] = 'closed'; foreach ($one in $Value.Values) { Close-Value $one } } }
	function Read-Value {
		if ($m = Read-Next '"""(?:\r?\n)?((?>[^"\\]|\\.|""?(?!"))*)"""("{0,2})') { return (ConvertFrom-Escapes $m.Groups[1].Value $true) + $m.Groups[2].Value }
		if ($m = Read-Next "'''(?:\r?\n)?((?>[^']|''?(?!'))*)'''('{0,2})") { return $m.Groups[1].Value + $m.Groups[2].Value }
		if (Read-Next '(?="""|'''''')') { Stop-Toml 'a text that does not end' }
		if ($m = Read-Next '"((?>[^"\\\n]|\\[^\n])*)"') { return ConvertFrom-Escapes $m.Groups[1].Value $false }
		if ($m = Read-Next "'([^'\n]*)'") { return $m.Groups[1].Value }
		$end = '(?=[\s,\]}#]|\z)'
		if ($m = Read-Next "(?:true|false)$end") { return $m.Value -ceq 'true' }
		if ($m = Read-Next "(\d{4}-\d\d-\d\d)?(?:(?<=\d)[Tt ](?=\d))?((?:(?<!\d)|(?<=[Tt ]))\d\d:\d\d(?::\d\d(?:\.\d+)?)?)?((?<=:[\d.]+)(?:[Zz]|[+-]\d\d:\d\d))?(?<=\d[\d:.+Zz-]{4,})$end") {
			$day = [datetime]::MinValue; $hour = $m.Groups[2].Value -replace ':60(\.|$)', ':59$1' -replace '\.\d+$'
			if (($m.Groups[1].Success -and -not [datetime]::TryParseExact($m.Groups[1].Value, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture, 'None', [ref]$day)) -or ($hour -and -not [datetime]::TryParseExact($hour, [string[]]('HH:mm:ss', 'HH:mm'), [cultureinfo]::InvariantCulture, 'None', [ref]$day)) -or ($m.Groups[3].Success -and (-not $m.Groups[1].Success -or $m.Groups[3].Value -match '^.(?:2[4-9]|[3-9])|:[6-9]'))) { Stop-Toml 'no such date or time' }
			return $m.Value
		}
		if ($m = Read-Next "[+-]?(?:0|[1-9](?:_?\d)*)$end") { $n = 0L; if (-not [long]::TryParse($m.Value.Replace('_', ''), [ref]$n)) { Stop-Toml 'a number that is too large' }; return $n }
		if ($m = Read-Next "0(?:x([0-9A-Fa-f](?:_?[0-9A-Fa-f])*)|o([0-7](?:_?[0-7])*)|b([01](?:_?[01])*))$end") { try { return [Convert]::ToInt64(($m.Groups[1].Value + $m.Groups[2].Value + $m.Groups[3].Value).Replace('_', ''), $(if ($m.Groups[1].Success) { 16 } elseif ($m.Groups[2].Success) { 8 } else { 2 })) } catch { Stop-Toml 'a number that is too large' } }
		if ($m = Read-Next "[+-]?(?:0|[1-9](?:_?\d)*)(?:\.\d(?:_?\d)*)?(?:[eE][+-]?\d(?:_?\d)*)?$end") { return [double]::Parse($m.Value.Replace('_', ''), [cultureinfo]::InvariantCulture) }
		if ($m = Read-Next "([+-]?)(inf|nan)$end") { return $(if ($m.Groups[2].Value -ceq 'nan') { [double]::NaN } elseif ($m.Groups[1].Value -eq '-') { [double]::NegativeInfinity } else { [double]::PositiveInfinity }) }
		$list = [Collections.Generic.List[object]]::new()
		if (Read-Next '\[') {
			while ($true) {
				Skip-Lines
				if (Read-Next '\]') { $made[$list] = 'closed'; return , $list }
				$list.Add((Read-Value)); Skip-Lines
				if (-not (Read-Next ',|(?=\])')) { Stop-Toml 'a list needs a comma or its end here' }
			}
		}
		if (Read-Next '\{') {
			$table = New-Table 'dotted'
			while ($true) {
				Skip-Lines
				if (Read-Next '\}') { Close-Value $table; return , $table }
				$where = $at.i; $names = Read-Name
				if (-not (Read-Next '=')) { Stop-Toml 'an equals sign was expected' }
				Skip-Space; Add-Value $table $names (Read-Value) $where; Skip-Lines
				if (-not (Read-Next ',|(?=\})')) { Stop-Toml 'a table in braces needs a comma or its end here' }
			}
		}
		Stop-Toml 'this is no value'
	}

	$bad = [regex]::Match($Text, '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]|\r(?!\n)|[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]')
	if ($bad.Success) { Stop-Toml 'a character that TOML does not allow' $bad.Index }
	$root = New-Table 'header'
	$here = $root
	while ($true) {
		Skip-Lines
		if ($at.i -ge $Text.Length) { return , $root }
		$where = $at.i
		if ($m = Read-Next '\[\[?') {
			$many = $m.Length -eq 2
			$names = Read-Name
			if (-not (Read-Next $(if ($many) { '\]\]' } else { '\]' }))) { Stop-Toml 'the name of a table does not end' }
			$here = $root
			for ($n = 0; $n -lt $names.Count; $n++) {
				$name = $names[$n]; $last = $n -eq $names.Count - 1
				$next = $null
				$there = $here.TryGetValue($name, [ref]$next)
				if ($last -and $many) {
					if (-not $there) { $next = [Collections.Generic.List[object]]::new(); $made[$next] = 'tables'; $here[$name] = $next }
					elseif ($next -isnot [Collections.IList] -or $made[$next] -ne 'tables') { Stop-Toml 'a table that is there twice' $where }
					$new = New-Table 'header'; $next.Add($new); $here = $new
				} elseif (-not $there) { $new = New-Table $(if ($last) { 'header' } else { 'implied' }); $here[$name] = $new; $here = $new }
				else {
					if (-not $last -and $next -is [Collections.IList] -and $made[$next] -eq 'tables') { $next = $next[-1] }
					if ($next -isnot [Collections.IDictionary] -or $made[$next] -eq 'closed' -or ($last -and $made[$next] -ne 'implied')) { Stop-Toml 'a table that is there twice' $where }
					if ($last) { $made[$next] = 'header' }
					$here = $next
				}
			}
		} else {
			$names = Read-Name
			if (-not (Read-Next '=')) { Stop-Toml 'an equals sign was expected' }
			Skip-Space; Add-Value $here $names (Read-Value) $where
		}
		if (-not (Read-Next '[ \t]*(?:#[^\n]*)?(?:\r?\n|\z)')) { Stop-Toml 'something is left at the end of the line' }
	}
}

# The value at a path of names, or nothing
function Get-TomlValue($Table, [string[]]$Path) {
	foreach ($name in $Path) { $next = $null; if ($Table -isnot [Collections.IDictionary] -or -not $Table.TryGetValue($name, [ref]$next)) { return }; $Table = $next }
	return , $Table
}
# One text for one content, whatever it is written like
function Get-TomlContent($Value) {
	if ($Value -is [Collections.IDictionary]) { return "{$(($Value.Keys | Sort-Object -CaseSensitive | ForEach-Object { "$(ConvertTo-Json $_):$(Get-TomlContent $Value[$_])" }) -join ',')}" }
	if ($Value -is [Collections.IList]) { return "[$(($Value | ForEach-Object { Get-TomlContent $_ }) -join ',')]" }
	return "$($Value.GetType().Name) $(ConvertTo-Json $Value)"
}

# Adds the table [<Path>] with the lines $Lines to the end of a TOML file, or makes the file. Whatever else is in it stays as it is, byte for byte.
# Returns why it was not done, or nothing. -Try only says whether it could be done, and writes nothing. $BeforeSwap: see Set-FileSafely.
function Add-TomlTable([string]$File, [string[]]$Path, [string]$Lines, [scriptblock]$BeforeSwap = $null, [switch]$Try) {
	$strict = [Text.UTF8Encoding]::new($false, $true)
	try {
		$old = if (Test-Path -LiteralPath $File) { , [IO.File]::ReadAllBytes($File) }
		$text = if ($null -ne $old) { $strict.GetString($old) } else { '' }
		$before = ConvertFrom-Toml $text
	} catch [Text.DecoderFallbackException] { return "$File is not in UTF-8. Save it as UTF-8 first" }
	catch [FormatException] { return "$File is not valid TOML, $($_.Exception.GetBaseException().Message). Correct that first" }
	catch { return "$File can't be read: $($_.Exception.GetBaseException().Message)" }
	if ($null -ne (Get-TomlValue $before $Path)) { return "$File has $($Path -join '.') already" }
	$eol = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
	$gap = if (-not $text.Trim([char]0xFEFF, ' ', "`t", "`r", "`n") -or $text.EndsWith("$eol$eol")) { '' } elseif ($text.EndsWith("`n")) { $eol } else { "$eol$eol" }
	$add = $gap + $Lines.Replace("`r`n", "`n").Replace("`n", $eol)
	# Read what would be written, and compare: it has to be the new table and nothing else
	$byHand = if ($Try) { "Write what is in $($Path[0]) as tables of their own, [$($Path[0]).<name>], or make the entry by hand" } else { "Add this by hand where it fits:`n$Lines" }
	try { $after = ConvertFrom-Toml ($text + $add) } catch { return "$File is written in a way that takes no table at its end. $byHand" }
	if ($null -eq (Get-TomlValue $after $Path)) { return "$File would not get the entry this way. $byHand" }
	for ($n = $Path.Count; $n -gt 0; $n--) {
		# The table itself, and those above it that are there only because of it
		if ($n -lt $Path.Count -and $null -ne (Get-TomlValue $before $Path[0..($n - 1)])) { break }
		$in = if ($n -eq 1) { $after } else { Get-TomlValue $after $Path[0..($n - 2)] }
		[void]$in.Remove($Path[$n - 1])
	}
	if ((Get-TomlContent $after) -cne (Get-TomlContent $before)) { return "$File would mean something else afterwards. $byHand" }
	if ($Try) { return Get-LinkTrouble $File }
	return Set-FileSafely $File $old ([byte[]](@($old | Where-Object { $null -ne $_ }) + $strict.GetBytes($add))) $BeforeSwap
}
