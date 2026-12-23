<#
.SYNOPSIS
  Looks up a class, method, property, signal, constant or enum of the installed Godot, in a few lines and without starting it.
.DESCRIPTION
  -Class Node2D                      what it is, what it inherits, and the names of its members. -Inherited: also those of its ancestors.
  -Class Node -Member add_child      one member, also an inherited one: signature, defaults, first sentence, notes, link. Covers methods, properties,
                                     signals, constants, enums, constructors, operators ("operator *") and theme items. The default of a property is
                                     that of the class you ask for, also if a class in between changes it; the answer says who sets it.
  -Class Node -Signal tree_exiting   the same, signals only
  -Member lerp                       without -Class: global functions, constants and GDScript's own functions and @annotations first
  -Search touch                      names, then first sentences; with -Class only there (-Inherited: and in its ancestors)
  -Detail                            the whole description, examples, every value of an enum, what a GDExtension calls
  -Limit <n>                         how many results or names: 10 for a search, 20 names of each kind for a class
  -Json                              one object: status, exit, version and result or results. Also after an error. If there is no such name, conclusive
                                     says whether that means anything, and missing what this data lacks.
  -Build                             make the data if there is none that fits this Godot (a few seconds, starts Godot headless twice at most)
  -Refresh                           make it again. A failed one leaves the old data in use.
  -Status                            which data there is, whether it is intact, and how old. Goes without a question.
  -Godot <path>                      another Godot than the usual one; each has its own data

  The data comes from the installed Godot itself, never from another version, and is in %LOCALAPPDATA%\GodotKit\api. Classes of your game or its addons
  aren't in it. "UNKNOWN (inconclusive)" means that the data lacks a kind of thing that the name could be, not that Godot lacks the name. Signatures are those of GDScript. If Godot at that path is replaced, the old data is no longer used.
  Exit codes: 0 found or done, 1 no such name, 2 could not run, 3 no data that fits (add -Build), 4 several classes have it, 5 building failed.
.EXAMPLE
  pwsh -File api.ps1 -Build
  pwsh -File api.ps1 -Class CharacterBody2D -Member move_and_slide
  pwsh -File api.ps1 -Class RenderingServer -Search texture -Limit 5
#>
#Requires -Version 7.5
param(
	[string]$Class = '',
	[string]$Member = '',
	[string]$Signal = '',
	[string]$Search = '',
	[switch]$Inherited,
	[int]$Limit = 0,
	[switch]$Detail,
	[switch]$Json,
	[switch]$Build,
	[switch]$Refresh,
	[switch]$Status,
	[string]$Godot = '',
	[int]$TimeoutSec = 120
)

$ErrorActionPreference = 'Stop'
$script:self = $PSCommandPath
. "$PSScriptRoot\api-cache.ps1"
. "$PSScriptRoot\godot-path.ps1"
if ($Build -or $Refresh) { . "$PSScriptRoot\godot-run.ps1" }

# Godot runs in the private folder, and with its own settings and cache folders there: writing the dump also rewrites the editor's docs cache.
$extract = {
	param($staging)
	$home2 = @{ APPDATA = "$staging\user"; LOCALAPPDATA = "$staging\user" }
	foreach ($folder in 'user', 'dump') { [void][IO.Directory]::CreateDirectory("$staging\$folder") }
	$run = Invoke-BoundedProcess $exe @('--headless', '--dump-extension-api-with-docs') $TimeoutSec "$staging\engine.log" "$staging\dump" $home2
	if ($run.timedOut) { return "Godot didn't finish the API dump in ${TimeoutSec}s" }
	if ($run.exit -ne 0 -or -not (Test-Path -LiteralPath "$staging\dump\extension_api.json")) { return "Godot wrote no API dump (exit code $($run.exit))" }
	$docs = "$(Get-ChildItem -LiteralPath "$staging\user" -Recurse -Filter 'editor_doc_cache*.res' | Select-Object -First 1 -ExpandProperty FullName)"
	$run = Invoke-BoundedProcess $exe @('--headless', '--no-header', '--path', "$staging\dump", '--script', "$PSScriptRoot\api_extract.gd", '--', "--docs=$docs", "--dump=$staging\dump\extension_api.json", "--out=$staging\data") $TimeoutSec "$staging\extract.log" "$staging\dump" $home2
	$said = [IO.File]::ReadAllText("$staging\extract.log")
	[IO.File]::AppendAllText("$staging\engine.log", "`n$said")
	if ($run.timedOut) { return "reading the API dump took longer than ${TimeoutSec}s" }
	$problem = @($said -split '\r?\n' | Where-Object { $_ -match '^(SCRIPT |USER )?ERROR:' })
	if ($run.exit -ne 0 -or $problem -or $said -notmatch '(?m)^API DONE') { return "the API dump could not be read$(if ($problem) { ": $($problem[0])" })" }
}

# --- Reading ------------------------------------------------------------------------------------------------------------

function Get-Chain($Record) {
	$chain = @($Record)
	while ($chain[-1].inherits) { $next = Read-Scope $cache $chain[-1].inherits; if (-not $next) { break }; $chain += $next }
	return $chain
}

# The page of this version in the official docs. Their anchors follow from the names; checked for 4.8.
function Get-Link([string]$Of, $Item) {
	$docs = $cache.manifest.info.docs
	if (-not $docs) { return '' }
	$link = "https://docs.godotengine.org/en/$docs/classes/class_$($Of.ToLowerInvariant()).html"
	if (-not $Item -or $Item.kind -in 'operator', 'class') { return $link }
	$slug = { param($text) ($text.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-') }
	$kind = switch -Wildcard ($Item.kind) { 'singleton' { 'property' } 'theme *' { $Item.kind -replace ' ', '-' -replace '_', '-' } 'method' { if ($Item.name.StartsWith('_')) { 'private-method' } else { 'method' } } default { $Item.kind } }
	if ($Item.kind -eq 'enum') { return "$link#enum-$(& $slug $Of)-$(& $slug $Item.name)" }
	return "$link#class-$(& $slug $Of)-$kind-$(& $slug $Item.name)"
}

# The values of the enum that a type names: Control.FocusMode, or Key and Variant.Type in the global scope
function Get-Values([string]$Type) {
	foreach ($try in @{ of = '@GlobalScope'; name = $Type }, @{ of = ($Type -split '\.', 2)[0]; name = ($Type -split '\.', 2)[1] }) {
		if (-not $try.name) { continue }
		if (-not $script:scopes.ContainsKey($try.of)) { $script:scopes[$try.of] = Read-Scope $cache $try.of }
		$enum = $script:scopes[$try.of].members | Where-Object { $_.kind -eq 'enum' -and $_.name -ceq $try.name } | Select-Object -First 1
		if ($enum) { return $enum }
	}
}
$script:scopes = @{}

# A property as the class that was asked for has it. The nearest class that sets the default counts: MenuButton's 3 comes before BaseButton's 2 and
# Control's own 0. Everything else is told where the property is declared.
function Resolve-Property($Chain, $Hit) {
	if ($Hit.item.kind -ne 'property') { return $Hit }
	$all = @(foreach ($of in $Chain) { foreach ($item in $of.members) { if ($item.kind -eq 'property' -and $item.name -ceq $Hit.item.name) { @{ of = $of; item = $item } } } })
	$declared = $all | Where-Object { -not $_.item.overrides } | Select-Object -First 1
	$setters = @($all | Where-Object { $_.item.overrides })
	if (-not $declared -or -not $setters) { return $Hit }
	$item = $declared.item.PSObject.Copy()
	$item | Add-Member -Force default $setters[0].item.default
	$item.signature = "$($item.name): $($item.type) = $($item.default)"
	return @{ of = $declared.of; item = $item; accessor = $Hit.accessor; declared = $declared.item.default; setters = @($setters | ForEach-Object { [ordered]@{ class = $_.of.name; default = $_.item.default } }) }
}

function Add-Owner([string]$Of, [string]$Signature) { return $Signature -replace '^((?:static |virtual |required )*)', "`$1$Of." }

# One member as an object for JSON and as lines. $For: the class that was asked for, if it only inherits it. $Hit: from Resolve-Property
function Show-Member($Of, $Item, [string]$For, $Hit = @{}) {
	$text = Get-Summary $Item.description -Detail:$Detail
	$out = [ordered]@{ class = $Of.name; kind = $Item.kind; name = $Item.name; signature = $Item.signature }
	foreach ($part in 'returns', 'type', 'default', 'value', 'enum', 'qualifiers', 'setter', 'getter', 'read_only', 'overrides', 'arguments') { if ($Item.PSObject.Properties[$part]) { $out[$part] = $Item.$part } }
	if ($For -and $For -cne $Of.name) { $out.inherited_by = $For }
	if ($Hit.setters) { $out.default_from = $Hit.setters[0].class; $out.declared_default = $Hit.declared; $out.default_overrides = $Hit.setters }
	$lead = if ($Hit.setters) { Add-Owner $For $Item.signature } elseif ($Item.kind -eq 'operator') { $Item.signature } elseif ($Item.kind -eq 'constructor') { $Item.signature } elseif ($Of.name.StartsWith('@')) { $Item.signature } else { Add-Owner $Of.name $Item.signature }
	$what = @($Item.kind) + @(if ($Of.name.StartsWith('@')) { "of $($Of.name)" }) + @(if ($Hit.setters) { "inherited from $($Of.name)" } elseif ($out.inherited_by) { "inherited by $For" }) + @(if ($Item.read_only) { 'read-only' }) + @(if ($Of.editor_only) { 'editor only' }) + @(if ($Item.enum) { "of enum $($Item.enum)" })
	$lines = @("$lead  ($($what -join ', '))")
	if ($Hit.setters) { $lines += "  default set by $(($Hit.setters | ForEach-Object { "$($_.class) ($($_.default))" }) -join ', before that by ')$(if ($null -ne $Hit.declared) { "; $($Of.name) declares $($Hit.declared)" })" }
	foreach ($mark in 'deprecated', 'experimental') { if ($Item.PSObject.Properties[$mark]) { $out[$mark] = $Item.$mark; $lines += "  $($mark.ToUpperInvariant())$(if ($Item.$mark) { ": $($Item.$mark)" })" } }
	if ($text.text) { $out.description = $text.text; $lines += $text.lines | ForEach-Object { "  $_" } } else { $out.description = $null; $lines += '  (the engine has no description of it)' }

	$shown = if ($Detail) { [int]::MaxValue } else { 12 }
	$types = @(if ($Item.kind -eq 'enum') { $Item } else { @($Item.arguments.type) + $Item.type + $Item.returns | Where-Object { $_ } | Select-Object -Unique | ForEach-Object { Get-Values $_ } })
	foreach ($enum in $types | Where-Object { $_ } | Select-Object -First 3) {
		if ($Detail -and $Item.kind -eq 'enum') {
			$lines += foreach ($pair in $enum.values) { "  $($pair[0]) = $($pair[1])  $(Limit-Text (($Of.members | Where-Object { $_.kind -eq 'constant' -and $_.name -ceq $pair[0] }).description -replace '\s+', ' ') 160)" }
		} else {
			$lines += "  $($enum.name): $(Join-Names ($enum.values | ForEach-Object { "$($_[0]) = $($_[1])" }) $shown)"
		}
		if (-not $out.Contains('values')) { $out.values = [ordered]@{} }
		$out.values[$enum.name] = @($enum.values | Select-Object -First $shown | ForEach-Object { "$($_[0]) = $($_[1])" })
		if ($enum.values.Count -gt $shown) { $out.more_values = $enum.values.Count - $shown }
	}
	if ($Detail) {
		if ($Item.setter -or $Item.getter) { $lines += "  setter $($Item.setter)(), getter $($Item.getter)()" -replace '(?:setter|getter) \(\)(, )?', '' -replace ', $', '' }
		if ($Item.native) { $out.native = $Item.native; $lines += "  for a GDExtension: $($Item.native)" }
	}
	$link = Get-Link $Of.name $Item
	if ($link) { $out.docs = $link; $lines += "  $link" }
	if ($text.more -and -not $Detail) { $out.left_out = $text.more; $lines += "  -Detail shows $($text.more) more characters" }
	return @{ data = $out; lines = $lines }
}

# The members with that name in the nearest class that has any, exact case first
function Find-Member($Chain, [string]$Name) {
	foreach ($exact in $true, $false) {
		foreach ($of in $Chain) {
			$hits = @($of.members | Where-Object { $(if ($exact) { $_.name -ceq $Name } else { $_.name -eq $Name }) -and (-not $Signal -or $_.kind -eq 'signal') })
			if ($hits) { return $hits | ForEach-Object { @{ of = $of; item = $_ } } }
		}
	}
	if ($Signal) { return }
	foreach ($of in $Chain) { foreach ($item in $of.members | Where-Object { $_.setter -ceq $Name -or $_.getter -ceq $Name }) { return @{ of = $of; item = $item; accessor = $Name } } }
}

function Show-Class($Chain) {
	$record = $Chain[0]
	$names = if ($Limit) { $Limit } elseif ($Detail) { [int]::MaxValue } else { 20 }
	$text = Get-Summary $record.description -Detail:$Detail
	$out = [ordered]@{ kind = 'class'; name = $record.name; inherits = @($Chain | Select-Object -Skip 1 -ExpandProperty name); brief = $record.brief }
	$lines = @("$($Chain.name -join ' < ')  (class$(if ($record.editor_only) { ', editor only' }))")
	foreach ($mark in 'deprecated', 'experimental') { if ($record.PSObject.Properties[$mark]) { $out[$mark] = $record.$mark; $lines += "  $($mark.ToUpperInvariant())$(if ($record.$mark) { ": $($record.$mark)" })" } }
	if ($Detail) { $out.description = $text.text; $lines += $text.lines | ForEach-Object { "  $_" } } else { $lines += "  $(if ($record.brief) { $record.brief } elseif ($text.lines) { $text.lines[0] } else { '(the engine has no description of it)' })" }
	$out.members = [ordered]@{}
	foreach ($of in $(if ($Inherited) { $Chain } else { , $record })) {
		$out.members[$of.name] = [ordered]@{}
		if ($Inherited) { $lines += "  $($of.name)" }
		# What is used most comes first, and what is only overridden (_ready) last
		foreach ($group in $of.members | Where-Object { -not ($_.kind -eq 'constant' -and $_.enum) } | Group-Object kind | Sort-Object { ('property', 'method', 'signal', 'enum', 'constructor').IndexOf($_.Name) -band 15 }, Name) {
			$all = @($group.Group.name | Select-Object -Unique | Sort-Object { $_.StartsWith('_') } -Stable)
			$out.members[$of.name][$group.Name] = [ordered]@{ count = $all.Count; names = @($all | Select-Object -First $names) }
			$lines += "  $(if ($Inherited) { '  ' })$($group.Name) ($($all.Count)): $(Join-Names $all $names)"
		}
	}
	$link = Get-Link $record.name $null
	if ($link) { $out.docs = $link; $lines += "  $link" }
	return @{ data = $out; lines = $lines }
}

function Show-Results($Found, [string]$What) {
	$lines = @("$($Found.results.Count) of $($Found.total) for $What$(if ($Found.total -gt $Found.results.Count) { '. Narrow it with -Class or another word, or raise -Limit' })")
	$lines += foreach ($one in $Found.results) {
		$place = if ($one.kind -eq 'class') { "$($one.name) ($($one.signature))".Replace(' ()', '') } elseif ($one.kind -in 'operator', 'constructor') { $one.signature } else { Add-Owner $one.scope $one.signature }
		"  $($one.kind) $(Limit-Text $place 130)$(if ($one.default_from) { " (default of $($one.default_from))" })$(if ($one.brief) { "  - $(Limit-Text $one.brief 100)" })"
	}
	return @{ lines = $lines; data = [ordered]@{ total = $Found.total; results = @($Found.results | ForEach-Object { $one = [ordered]@{ kind = $_.kind; class = $_.scope; name = $_.name; signature = $_.signature; brief = $_.brief }; if ($_.default_from) { $one.default_from = $_.default_from }; $one }) } }
}

# A search through a class and its ancestors finds a property once for each class that sets its default. Shown is one, with the default that counts.
function Search-Chain($Chain, [string]$Text, [int]$Count) {
	$found = Search-Symbols $cache $Text 5000 $Chain.name
	$seen = @{}
	$results = foreach ($one in $found.results) {
		if ($one.kind -eq 'property') {
			if ($seen[$one.name]) { continue }
			$seen[$one.name] = $true
			$hit = Resolve-Property $Chain @{ item = $one }
			if ($hit.setters) {
				$one.scope = $hit.of.name; $one.signature = $hit.item.signature
				$one | Add-Member default_from $hit.setters[0].class
				if (-not $one.brief) { $one.brief = ($hit.item.description -split "`n")[0] }
			}
		}
		$one
	}
	return [pscustomobject]@{ total = @($results).Count; results = @($results | Select-Object -First $Count) }
}

function Stop-Unknown([string]$What, [string[]]$Similar, [string]$Name = '') {
	$open = if ($Name -cmatch '^(if|elif|else|for|while|match|when|break|continue|pass|return|class|class_name|extends|is|in|as|and|or|not|self|super|signal|func|static|const|enum|var|breakpoint|await|yield|void|new|true|false|null)$') { "$Name belongs to the GDScript language, not to its class reference" }
	Stop-Missing $What "the class reference of Godot $($cache.manifest.version), which doesn't have the game's own classes and addons" $Similar $open
}

function Stop-Found($Shown, [string[]]$Notes = @()) {
	$tag = "  [Godot $($cache.manifest.version -replace '\.official.*$', '')]"
	$lines = @($Shown | ForEach-Object { $_.lines })
	$lines[0] += $tag
	$missing = @($cache.manifest.info.missing)
	$lines = @($script:built) + $lines + @($Notes | ForEach-Object { "  note: $_" }) + @(if ($missing) { "  partial: this data lacks $($missing -join '; ')" }) | Where-Object { $_ }
	$data = [ordered]@{}
	if ($Shown.Count -gt 1) { $data.results = @($Shown | ForEach-Object { $_.data }) } elseif ($Shown[0].data.Contains('results')) { $data = $Shown[0].data } else { $data.result = $Shown[0].data }
	if ($Notes) { $data.notes = @($Notes) }
	if ($missing) { $data.missing = $missing }
	Stop-Answer $(if ($missing) { 'partial' } else { 'ok' }) $lines $data
}

# --- The question -------------------------------------------------------------------------------------------------------

try {
	$asked = $Class -or $Member -or $Signal -or $Search
	$wrong = if (-not ($asked -or $Build -or $Refresh -or $Status)) { 'pass -Class, -Member, -Signal or -Search, or -Build, -Refresh or -Status' }
	elseif ($Status -and $asked) { '-Status goes without -Class, -Member, -Signal and -Search. To make the data and get an answer, use -Build' }
	elseif ($Member -and $Signal) { 'pass -Member or -Signal, not both' }
	elseif ($Search -and ($Member -or $Signal)) { '-Search goes with -Class, not with -Member or -Signal' }
	elseif ($Inherited -and -not $Class) { '-Inherited needs -Class' }
	elseif ($Limit -lt 0 -or $Limit -gt 1000) { '-Limit is 1 to 1000' }
	if ($wrong) { Stop-Answer 'cannot_run' @("CANNOT RUN: $wrong. More: Get-Help `"$PSCommandPath`" -Full") @{ message = $wrong } }
	$exe = Find-Godot $Godot
	if (-not $exe) { $why = "Godot not found$(if ($Godot) { " at $Godot" }). Pass -Godot <path> or set the GODOT environment variable"; Stop-Answer 'cannot_run' @("CANNOT RUN: $why") @{ message = $why } }
	# The console build only starts the real one next to it, which is what an update may replace
	if ($Godot) { $script:engine = '-Godot', $exe }
	$id = Get-EngineId (@($exe) + @($exe -replace '_console(\.exe)$', '$1' | Where-Object { $_ -ne $exe -and (Test-Path -LiteralPath $_) }))
	$cache = Get-Cache 'godot' 'Godot' $id $extract @('Node', 'Object', 'Vector2', '@GlobalScope')
	if (-not $asked) { Stop-Answer 'ok' @($script:built) ([ordered]@{ message = $script:built; info = $cache.manifest.info }) }

	$name = "$Member$Signal".Trim() -replace '\(\)$', ''
	if ($Class) {
		$record = Read-Scope $cache $Class.Trim()
		if (-not $record) {
			$near = Get-Similar $Class (Get-ScopeNames $cache)
			$elsewhere = @((Search-Symbols $cache $Class 20).results | Where-Object { $_.name -eq $Class } | Select-Object -First 3 | ForEach-Object { "$($_.kind) $($_.scope).$($_.name)" })
			Stop-Unknown "class $Class" ($elsewhere + $near)
		}
		$notes = @(if ($record.name -cne $Class.Trim()) { "the class is written $($record.name), and GDScript minds the case" })
		$chain = @(Get-Chain $record)
		if ($name) {
			$hits = @(Find-Member $chain $name)
			if (-not $hits) { Stop-Unknown "$(if ($Signal) { 'signal' } else { 'member' }) $name of $($record.name) or its ancestors" (Get-Similar $name @($chain.members | Where-Object { -not $Signal -or $_.kind -eq 'signal' } | ForEach-Object name)) $name }
			if ($hits[0].item.name -cne $name -and -not $hits[0].accessor) { $notes += "it is written $($hits[0].item.name), and GDScript minds the case" }
			if ($hits[0].accessor) { $notes += "$name() is the $(if ($hits[0].item.setter -ceq $name) { 'setter' } else { 'getter' }) of this property" }
			Stop-Found @($hits | ForEach-Object { $hit = Resolve-Property $chain $_; Show-Member $hit.of $hit.item $record.name $hit }) $notes
		}
		if ($Search) {
			$count = if ($Limit) { $Limit } else { 10 }
			$found = if ($Inherited) { Search-Chain $chain $Search $count } else { Search-Symbols $cache $Search $count $record.name }
			if (-not $found.total -and -not $Inherited -and $chain.Count -gt 1) { $found = Search-Chain $chain $Search $count; if ($found.total) { $notes += "nothing in $($record.name) itself; these are from its ancestors" } }
			if (-not $found.total) { Stop-Unknown "match for '$Search' in $($record.name) or its ancestors" }
			Stop-Found @(Show-Results $found "'$Search' in $($record.name)") $notes
		}
		Stop-Found @(Show-Class $chain) $notes
	}

	if ($name) {
		foreach ($global in '@GlobalScope', '@GDScript') {
			$of = Read-Scope $cache $global
			if (-not $of) { continue }
			$hits = @($of.members | Where-Object { $_.name -ceq $name -or $_.name -ceq "@$name" } | Where-Object { -not $Signal -or $_.kind -eq 'signal' })
			if ($hits) { Stop-Found @($hits | ForEach-Object { Show-Member $of $_ '' }) }
		}
		$found = Search-Symbols $cache $name 400 @() $(if ($Signal) { 'signal' })
		$found.results = @($found.results | Where-Object kind -ne 'class')
		$same = @($found.results | Where-Object { $_.name -ceq $name })
		$record = if (-not $same -and -not $Signal) { Read-Scope $cache $name }
		if ($record -and $record.name -ceq $name) { Stop-Found @(Show-Class @(Get-Chain $record)) "$name is a class: ask with -Class" }
		if (-not $same) { $same = @($found.results | Where-Object { $_.name -eq $name }) }
		$owners = @($same.scope | Select-Object -Unique)
		if ($owners.Count -eq 1) { $of = Read-Scope $cache $owners[0]; Stop-Found @($of.members | Where-Object { $_.name -ceq $same[0].name } | ForEach-Object { Show-Member $of $_ '' }) }
		if ($owners) {
			$count = if ($Limit) { $Limit } else { 10 }
			$lacks = @($cache.manifest.info.missing | Where-Object { $_ })
			Stop-Answer 'ambiguous' (@("AMBIGUOUS: $($owners.Count) classes have $name. Pass -Class, one of: $(Join-Names $owners $count)") + @(if ($lacks) { "  There may be more, because this data lacks $($lacks -join '; ')" })) ([ordered]@{ message = "$($owners.Count) classes have $name"; total = $owners.Count; classes = @($owners | Select-Object -First $count); coverage = $(if ($lacks) { 'partial' } else { 'complete' }); missing = $lacks })
		}
		if ($record) { Stop-Found @(Show-Class @(Get-Chain $record)) "$($record.name) is a class: ask with -Class" }
		Stop-Unknown "$(if ($Signal) { 'signal' } else { 'member' }) $name of any class" @($found.results | Select-Object -First 5 | ForEach-Object { "$($_.scope).$($_.name)" }) $name
	}

	$found = Search-Symbols $cache $Search $(if ($Limit) { $Limit } else { 10 })
	if (-not $found.total) { Stop-Unknown "match for '$Search'" (Get-Similar $Search (Get-ScopeNames $cache)) }
	Stop-Found @(Show-Results $found "'$Search'")
} catch {
	$why = "$($_.Exception.GetBaseException().Message) ($(Split-Path $_.InvocationInfo.ScriptName -Leaf):$($_.InvocationInfo.ScriptLineNumber))"
	Stop-Answer 'cannot_run' @("CANNOT RUN: $why") @{ message = $why }
}
