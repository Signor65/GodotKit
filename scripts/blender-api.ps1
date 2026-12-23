<#
.SYNOPSIS
  Looks up a type, operator, node or bmesh/mathutils function of the installed Blender, in a few lines and without starting it. Optional, like the asset workflow.
.DESCRIPTION
  -Type BevelModifier -Member segments                    a property or function, also an inherited one. Without -Member: what it is, and its names.
  -Operator export_scene.gltf -Member export_apply        an argument of an operator. Whether it can run just now is not recorded.
  -Node ShaderNodeMath [-Set operation=SINE] [-Member x]  the sockets of a node, as new or with one setting changed
  -Symbol bmesh.ops.bevel                                 any full name: bmesh, bmesh.ops, mathutils, bpy.props, bpy.types.X.y, bpy.ops.x.y
  -Search triangulate                                     names, then descriptions; with -Type or -Operator only there
  -CheckScript build.py                                   compares a script with the data without running it: syntax, operator names, arguments, fixed enum
                                                          values, node types, sockets. No finding doesn't mean that it works.
  -Capabilities                                           version, Python, importers, exporters, render engines, GPU backends
                                                          One question at a time: -Type, -Operator, -Node or -Symbol, -CheckScript or -Capabilities. Only -Search goes
                                                          together with -Type, -Operator or -Symbol.
  -Detail                                                 whole descriptions, all arguments, every value and every set of sockets
  -Limit <n>                                              how many results or names: 10 for a search, 20 for a list
  -Json                                                   one object: status, exit, version and result or results. Also after an error. If there is no such name,
                                                          conclusive says whether that means anything, and not_covered what this data never has.
  -Build, -Refresh                                        make the data if none fits (about 5 seconds, starts Blender once), or make it again; then answer, if asked
  -Status                                                 which data there is, and whether it is intact. Goes without a question.
  -Blender <path>                                         another Blender than the usual one; each has its own data

  The data comes from the installed Blender itself with factory settings, as asset.ps1 uses it, and is in %LOCALAPPDATA%\GodotKit\api. Your own add-ons and preferences
  aren't in it. Panels, menus and other interface classes are left out, and so are modules other than bpy.types, bpy.ops, bpy.props, bpy.utils, bpy.path, bmesh and
  mathutils. "UNKNOWN (inconclusive)" means that a name may be one of those, not that Blender lacks it. Another blender.exe is noticed by itself; after updating only an add-on that comes with it, use -Refresh.
  Exit codes: 0 found or done, 1 no such name or the script has errors, 2 could not run, 3 no data that fits (add -Build), 4 several fit, 5 building failed.
.EXAMPLE
  pwsh -File blender-api.ps1 -Build
  pwsh -File blender-api.ps1 -Operator export_scene.gltf -Search tangent
  pwsh -File blender-api.ps1 -CheckScript C:\Dev\MyGame-art\dispenser.py
#>
#Requires -Version 7.5
param(
	[string]$Type = '',
	[string]$Operator = '',
	[string]$Node = '',
	[string]$Symbol = '',
	[string]$Member = '',
	[string]$Set = '',
	[string]$Search = '',
	[string]$CheckScript = '',
	[switch]$Capabilities,
	[int]$Limit = 0,
	[switch]$Detail,
	[switch]$Json,
	[switch]$Build,
	[switch]$Refresh,
	[switch]$Status,
	[string]$Blender = '',
	[int]$TimeoutSec = 180
)

$ErrorActionPreference = 'Stop'
$script:self = $PSCommandPath
. "$PSScriptRoot\api-cache.ps1"
. "$PSScriptRoot\blender-path.ps1"
if ($Build -or $Refresh) { . "$PSScriptRoot\godot-run.ps1" }  # for the lock and the process with a time limit

$extract = {
	param($staging)
	$run = Invoke-Blender $exe "$PSScriptRoot\blender\extract_api.py" "$staging\data" $TimeoutSec "$staging\engine.log" $staging
	if ($run.timedOut) { return "Blender didn't finish in ${TimeoutSec}s" }
	$text = [IO.File]::ReadAllLines("$staging\engine.log")
	if ($run.exit -ne 0 -or $text -cnotcontains 'API DONE') { $why = Get-BlenderError $text; return "Blender ended with exit code $($run.exit)$(if ($why.message) { ": $($why.message)" })" }
}

# --- Reading ------------------------------------------------------------------------------------------------------------

function Get-Link($Record, $Item) {
	$docs = $cache.manifest.info.docs
	if (-not $docs) { return '' }
	$name = $Record.name
	$page = if ($Record.kind -eq 'type') { $name = "bpy.types.$name"; $name } elseif ($Record.kind -eq 'module') { $name } else { $name.Substring(0, $name.LastIndexOf('.')) }
	$anchor = if ($Item -and $Item.kind -ne 'argument') { "$name.$($Item.name)" } else { $name }
	return "https://docs.blender.org/api/$docs/$page.html#$anchor"
}

function Format-Value($Value) { if ($null -eq $Value) { return 'none' }; if ($Value -is [array]) { return "($(($Value | ForEach-Object { Format-Value $_ }) -join ', '))" }; if ($Value -is [bool]) { return "$Value" }; if ($Value -is [string]) { return "'$Value'" }; return ([IFormattable]$Value).ToString($null, [cultureinfo]::InvariantCulture) }

function Format-Range($Item) {
	$one = { param($range) if ($null -eq $range[0]) { "up to $(Format-Value $range[1])" } elseif ($null -eq $range[1]) { "from $(Format-Value $range[0])" } else { "$(Format-Value $range[0]) to $(Format-Value $range[1])" } }
	return @(@(if ($Item.range) { "allowed $(& $one $Item.range)" }) + @(if ($Item.soft_range) { "in the interface $(& $one $Item.soft_range)" })) -join ', '
}

# One property, function or argument as an object for JSON and as lines
function Show-Member($Of, $Item, [string]$For) {
	$text = Get-Summary $Item.description -Detail:$Detail
	$out = [ordered]@{ scope = $Of.name; kind = $Item.kind; name = $Item.name; signature = $Item.signature }
	foreach ($part in 'type', 'of', 'array', 'default', 'required', 'range', 'soft_range', 'subtype', 'unit', 'read_only', 'dynamic', 'flag', 'from_addon', 'deprecated', 'partial', 'defined_in', 'static') { if ($Item.PSObject.Properties[$part] -and "$($Item.$part)" -ne '') { $out[$part] = $Item.$part } }
	if ($For -and $For -cne $Of.name) { $out.inherited_by = $For }
	$what = @($Item.kind) + @(if ($out.inherited_by) { "inherited by $For" }) + @(if ($Item.read_only) { 'read-only' }) + @(if ($Item.required) { 'required' }) + @(if ($Item.from_addon -and $Of.kind -ne 'operator') { 'added by an add-on' }) + @(if ($Item.subtype) { "subtype $($Item.subtype)" }) + @(if ($Item.unit) { "unit $($Item.unit)" })
	$lines = @("$(if ($Item.kind -eq 'argument') { "$($Of.name): $($Item.signature)" } else { "$($Of.name).$($Item.signature)" })  ($($what -join ', '))")
	if ($Item.deprecated) { $lines += "  DEPRECATED: $($Item.deprecated)" }
	$range = Format-Range $Item
	if ($range) { $lines += "  $range" }
	if ($text.text) { $out.description = $text.text; $lines += $text.lines | ForEach-Object { "  $_" } } else { $out.description = $null; $lines += '  (Blender has no description of it)' }
	if ($Item.dynamic) { $lines += '  its values come from a function that looks at the scene or an add-on, so they are not listed here' }
	if ($Item.items) {
		$shown = if ($Limit) { $Limit } elseif ($Detail) { 100 } else { 12 }
		$out.values = @($Item.items | Select-Object -First $shown | ForEach-Object { if ($Detail) { "$($_[0]): $($_[1])" } else { $_[0] } })
		if ($Item.items.Count -gt $shown) { $out.more_values = $Item.items.Count - $shown }
		if ($Detail) { $lines += $out.values | ForEach-Object { "  $_" }; if ($out.more_values) { $lines += "  and $($out.more_values) more: -Limit" } } else { $lines += "  $(if ($Item.flag) { 'any of' } else { 'one of' }): $(Join-Names @($Item.items | ForEach-Object { $_[0] }) $shown)" }
	}
	if ($Item.of -and $Item.type -like 'collection*' -and $Item.of -ne ($Item.type -replace '^collection of ', '')) { $lines += "  the collection itself is $($Item.of): -Type $($Item.of)" }
	Add-Arguments $Item $out ([ref]$lines)
	if ($Item.partial) { $lines += "  partial: $($Item.partial)" }
	$link = Get-Link $Of $Item
	if ($link) { $out.docs = $link; $lines += "  $link" }
	if ($text.more -and -not $Detail) { $out.left_out = $text.more; $lines += "  -Detail shows $($text.more) more characters" }
	return @{ data = $out; lines = $lines }
}

# What a function takes and returns. With -Detail each on its own line.
function Add-Arguments($Item, $Out, [ref]$Lines) {
	if (-not $Item.arguments -and -not $Item.returns) { return }
	$brief = { param($a) $one = [ordered]@{ name = $a.name; type = $(if ($a.signature) { $a.signature.Substring($a.name.Length + 2) } else { $a.type }) }; if ($a.required) { $one.required = $true }; if ($a.description) { $one.description = Limit-Text $a.description $(if ($Detail) { 400 } else { 100 }) }; if ($a.items.Count -gt 6) { $one.one_of = @($a.items | Select-Object -First $(if ($Detail) { 100 } else { 12 }) | ForEach-Object { $_[0] }) }; $one }
	$Out.arguments = @($Item.arguments | Where-Object { $_ } | ForEach-Object { & $brief $_ })
	$Out.returns = @($Item.returns | Where-Object { $_ } | ForEach-Object { & $brief $_ })
	if ($Detail) {
		$Lines.Value += foreach ($a in $Out.arguments) { "  $($a.name)$(if ($a.type) { ": $($a.type)" })$(if ($a.required) { ', required' })$(if ($a.description) { "  - $($a.description)" })$(if ($a.one_of) { "  (one of $(Join-Names $a.one_of 30))" })" }
		$Lines.Value += foreach ($r in $Out.returns) { "  returns $(if ($r.name) { "$($r.name): " })$($r.type)$(if ($r.description) { "  - $($r.description)" })" }
	} elseif ($Out.arguments) { $Lines.Value += "  -Detail describes the $($Out.arguments.Count) argument(s)" }
}

function Show-Record($Record, $Chain) {
	$text = Get-Summary $Record.description -Detail:$Detail
	$names = if ($Limit) { $Limit } elseif ($Detail) { [int]::MaxValue } else { 20 }
	$out = [ordered]@{ kind = $Record.kind; name = $Record.name }
	foreach ($part in 'signature', 'idname', 'defined_in', 'partial') { if ($Record.$part) { $out[$part] = $Record.$part } }
	if ($Record.kind -eq 'type') { $out.inherits = @($Chain | Select-Object -Skip 1 -ExpandProperty name) }
	$lead = switch ($Record.kind) { 'type' { $Chain.name -join ' < ' } 'operator' { $Record.name } 'module' { $Record.name } default { "$($Record.name.Substring(0, $Record.name.LastIndexOf('.'))).$($Record.signature)" } }
	$what = @($Record.kind) + @(if ($Record.kind -eq 'operator') { "$($Record.members.Count) arguments"; if ($Record.defined_in -ne 'Blender') { "from $($Record.defined_in)" } })
	$lines = @("$lead  ($($what -join ', '))")
	if ($text.text) { $out.description = $text.text; $lines += $text.lines | ForEach-Object { "  $_" } } else { $out.description = $null; $lines += '  (Blender has no description of it)' }
	Add-Arguments $Record $out ([ref]$lines)
	if ($Record.kind -eq 'module') { $out.names = @($Record.names); $lines += "  $(Join-Names $Record.names $names)" }
	elseif ($Record.kind -eq 'operator') {
		$all = @($Record.members | ForEach-Object signature)
		$out.count = $all.Count
		$out.members = @($Record.members | Select-Object -First $names | ForEach-Object { if ($Detail) { "$($_.signature)  - $(Limit-Text $_.description 160)" } else { $_.signature } })
		$lines += $out.members | ForEach-Object { "  $_" }
		if ($all.Count -gt $names) { $lines += "  and $($all.Count - $names) more: -Search <word> or -Limit" }
		$lines += '  Registered; whether it can run now depends on mode, selection and context, which this data does not say.'
	} else {
		$out.members = [ordered]@{}
		foreach ($group in $Record.members | Where-Object kind -ne 'argument' | Group-Object kind) { $out.members[$group.Name] = [ordered]@{ count = $group.Count; names = @($group.Group.name | Select-Object -First $names) }; if ($group.Name -ne 'swizzle') { $lines += "  $($group.Name) ($($group.Count)): $(Join-Names $group.Group.name $names)" } }
	}
	if ($Record.node) { $lines += "  a node, with $($Record.node.inputs.Count) inputs and $($Record.node.outputs.Count) outputs: -Node $($Record.name)" }
	if ($Record.partial) { $lines += "  partial: $($Record.partial)" }
	$link = Get-Link $Record $null
	if ($link) { $out.docs = $link; $lines += "  $link" }
	if ($text.more -and -not $Detail) { $out.left_out = $text.more; $lines += "  -Detail shows $($text.more) more characters" }
	return @{ data = $out; lines = $lines }
}

# The sockets of a node. An index counts every socket, also those that are switched off, as Blender does.
function Show-Node($Record) {
	$about = $Record.node
	$settings = [ordered]@{}
	foreach ($one in $about.settings.PSObject.Properties) { $settings[$one.Name] = $one.Value }
	$now = $about
	if ($Set) {
		if ($Set -notmatch '^\s*(\w+)\s*=\s*(.+?)\s*$') { Stop-Answer 'cannot_run' @("CANNOT RUN: -Set takes one setting=value") @{ message = '-Set takes one setting=value' } }
		$key, $value = $Matches[1], $Matches[2]
		if (-not $settings.Contains($key)) { Stop-Unknown "setting $key of $($Record.name) that could change its sockets" @($settings.Keys) }
		$setting = $Record.members | Where-Object name -ceq $key | Select-Object -First 1
		$allowed = if ($setting.type -eq 'bool') { 'True', 'False' } else { @($setting.items | ForEach-Object { $_[0] }) }
		$value = $allowed | Where-Object { $_ -eq $value } | Select-Object -First 1
		if (-not $value) { Stop-Unknown "value $($Matches[2]) for $key of $($Record.name)" (Get-Similar $Matches[2] $allowed) }
		$settings[$key] = $value
		if ($about.changes.$key.$value) { $now = $about.changes.$key.$value }
	}
	$out = [ordered]@{ kind = 'node'; name = $Record.name; label = $about.label; tree = $about.tree; settings = $settings; dynamic = [bool]$about.dynamic }
	$lines = @("$($Record.name) `"$($about.label)`" in a $($about.tree)$(if ($settings.Count) { ", $(($settings.Keys | ForEach-Object { "$_ = $($settings[$_])" }) -join ', ')" })  (node)")
	$many = if ($Limit) { $Limit } else { 60 }
	foreach ($side in 'inputs', 'outputs') {
		$all = @($now.$side)
		$out[$side] = @($all | Where-Object { -not $Member -or $_.name -eq $Member -or $_.id -eq $Member } | Select-Object -First $many)
		$on = @($out[$side] | Where-Object active)
		if ($on) { $lines += "  $side" }
		$lines += foreach ($s in $on) {
			$range = Format-Range $s
			"    [$($s.index)] $($s.name)$(if (@($all | Where-Object { $_.active -and $_.name -ceq $s.name }).Count -gt 1) { " (id $($s.id))" }): $($s.type -replace '^NodeSocket', '')$(if ($s.PSObject.Properties['default']) { " = $(Format-Value $s.default)" })$(if ($range) { ", $range" })$(if ($s.items) { ", one of $(Join-Names $s.items 12)" })$(if ($s.multi) { ', takes several links' })"
		}
		$off = @($out[$side] | Where-Object { -not $_.active })
		if ($off) { $lines += "    switched off: $(Join-Names @($off | ForEach-Object { "[$($_.index)] $($_.name) (id $($_.id))" }) 12)" }
	}
	if ($Member -and -not $out.inputs -and -not $out.outputs) {
		# With another setting it may be there
		$with = @(foreach ($one in $about.changes.PSObject.Properties) { foreach ($value in $one.Value.PSObject.Properties) { if (@($value.Value.inputs) + @($value.Value.outputs) | Where-Object { $_.name -eq $Member -or $_.id -eq $Member }) { "-Set $($one.Name)=$($value.Name)" } } })
		Stop-Unknown "socket $Member of $($Record.name) as it is set here" $(if ($with) { $with | Select-Object -First 5 } else { Get-Similar $Member (@($now.inputs.name) + @($now.outputs.name)) }) $(if ($about.dynamic) { 'its sockets also depend on a node group or on items that a script adds' })
	}
	# Blender finds a socket by name only if it is switched on, and then the first one with that name
	$double = @($now.inputs, $now.outputs | ForEach-Object { $_ | Where-Object active | Group-Object name -CaseSensitive | Where-Object Count -gt 1 | ForEach-Object Name } | Select-Object -Unique)
	if ($double) { $out.same_name = $double; $lines += "  more than one is called $($double -join ', '): the name gives the first, so use the index for the others" }
	$changes = @($about.changes.PSObject.Properties)
	if ($changes) {
		$out.changes_with = [ordered]@{}
		foreach ($one in $changes) { $out.changes_with[$one.Name] = @($one.Value.PSObject.Properties.Name) }
		$lines += "  other sockets with: $(($changes | ForEach-Object { "$($_.Name) = $(Join-Names $_.Value.PSObject.Properties.Name $(if ($Detail) { 100 } else { 6 }))" }) -join '; '). See -Set $($changes[0].Name)=$($changes[0].Value.PSObject.Properties.Name | Select-Object -First 1). Only one setting at a time is recorded."
	}
	$menus = @($now.inputs | Where-Object { $_.active -and $_.items } | ForEach-Object name)
	if ($menus) { $lines += "  which inputs count also depends on the menu $($menus -join ', ')" }
	if ($about.dynamic) { $lines += '  its sockets also depend on a node group or on items that a script adds; this is a new, empty one' }
	$link = Get-Link $Record $null
	if ($link) { $out.docs = $link; $lines += "  $link" }
	return @{ data = $out; lines = $lines }
}

function Stop-Unknown([string]$What, [string[]]$Similar, [string]$Open = '') { Stop-Missing $What "Blender $($cache.manifest.version) with factory settings" $Similar $Open }

# Why it proves nothing that this name isn't in the data, or nothing
function Get-Gap([string]$Name) {
	if ($Name -match '_(PT|MT|HT|UL|AST|FH|GGT|GT|KSI)_') { return 'panels, menus and other interface classes are left out of it' }
	if ($Name -match '_OT_') { return 'operators are in it as -Operator, not as types' }
	$modules = @('bpy.types', 'bpy.ops') + @($cache.manifest.info.modules)
	if ($Name.Contains('.') -and -not ($modules | Where-Object { $Name.StartsWith("$_.") })) { return "it has only the modules $((@($modules | Where-Object { $_ -match '^bpy' }) + 'bmesh', 'mathutils') -join ', ')" }
}

function Stop-Found($Shown, [string[]]$Notes = @()) {
	$lines = @($Shown.lines)
	$lines[0] += "  [Blender $($cache.manifest.version -replace '-\w+$', '')]"
	$data = if ($Shown.data.Contains('results')) { $Shown.data } else { [ordered]@{ result = $Shown.data } }
	if ($Notes) { $data.notes = @($Notes) }
	if ($Shown.data.partial) { $data.missing = @($Shown.data.partial) }
	Stop-Answer $(if ($Shown.data.partial) { 'partial' } else { 'ok' }) (@($script:built) + $lines + @($Notes | ForEach-Object { "  note: $_" }) | Where-Object { $_ }) $data
}

function Stop-Capabilities {
	$about = $cache.manifest.info.capabilities
	$when = if ($script:fresh) { 'measured just now' } else { "measured $($cache.manifest.created), not now" }
	$lines = @("Blender $($about.blender) ($($about.cycle), build $($about.build)), Python $($about.python)  [$when]", "  $($cache.manifest.path)")
	$lines += "  profile: $($cache.manifest.info.profile -join ' '), the same as asset.ps1. Your own preferences and add-ons aren't in it."
	$lines += "  add-ons that are on: $(($about.addons.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value)".Trim() }) -join ', ')"
	$lines += "  import: $($about.import -join ', ')", "  export: $($about.export -join ', ')", "  render engines: $($about.engines -join ', ')"
	if ($about.cycles.compiled) {
		$found = @($about.cycles.found.PSObject.Properties | Where-Object { $_.Value })
		$lines += "  Cycles: this build supports $($about.cycles.compiled -join ', '). $(if ($found) { "A device was found for $(($found | ForEach-Object { "$($_.Name) ($($_.Value -join ', '))" }) -join ', ')" } else { 'No GPU device was found' }). Chosen in this profile: $($about.cycles.chosen)$(if ($about.cycles.chosen -eq 'NONE') { ', so it renders on the CPU' }). Nothing was rendered to test a device."
	}
	Stop-Answer 'ok' (@($script:built) + $lines | Where-Object { $_ }) ([ordered]@{ measured = $(if ($script:fresh) { 'live' } else { 'cached' }); path = $cache.manifest.path; profile = $cache.manifest.info.profile; same_profile_as_asset_workflow = $true; device_tested = $false; result = $about })
}

# --- The question -------------------------------------------------------------------------------------------------------

try {
	$targets = @($Type, $Operator, $Node, $Symbol | Where-Object { $_ })
	$asked = $targets -or $Search -or $CheckScript -or $Capabilities
	$questions = @(@{ '-Type' = $Type; '-Operator' = $Operator; '-Node' = $Node; '-Symbol' = $Symbol; '-CheckScript' = $CheckScript; '-Capabilities' = [bool]$Capabilities }.GetEnumerator() | Where-Object Value | ForEach-Object Key | Sort-Object)
	$wrong = if (-not ($asked -or $Build -or $Refresh -or $Status)) { 'pass -Type, -Operator, -Node, -Symbol, -Search, -CheckScript or -Capabilities, or -Build, -Refresh or -Status' }
	elseif ($questions.Count -gt 1) { "$($questions -join ' and ') are separate questions: ask one at a time" }
	elseif ($Status -and $asked) { "-Status goes without $(@($questions + @(if ($Search) { '-Search' }))[0]). To make the data and get an answer, use -Build" }
	elseif ($Member -and -not $targets) { '-Member needs -Type, -Operator, -Node or -Symbol' }
	elseif ($Set -and -not $Node) { '-Set needs -Node' }
	elseif ($Search -and ($Member -or $Node -or $CheckScript -or $Capabilities)) { '-Search goes alone or with -Type, -Operator or -Symbol, not with -Member, -Node, -CheckScript or -Capabilities' }
	elseif ($Limit -lt 0 -or $Limit -gt 1000) { '-Limit is 1 to 1000' }
	if ($wrong) { Stop-Answer 'cannot_run' @("CANNOT RUN: $wrong. More: Get-Help `"$PSCommandPath`" -Full") @{ message = $wrong } }
	$found = Find-Blender $Blender
	if (-not $found.path) { Stop-Answer 'cannot_run' @("CANNOT RUN: $($found.problem)") @{ message = $found.problem } }
	$exe = $found.path
	if ($Blender) { $script:engine = '-Blender', $exe }
	$cache = Get-Cache 'blender' 'Blender' (Get-EngineId $exe) $extract @('Object', 'bpy.ops.export_scene.gltf', 'bmesh.ops.bevel', 'mathutils.Vector', 'ShaderNodeBsdfPrincipled')
	if ($Capabilities) { Stop-Capabilities }
	if (-not $asked) { Stop-Answer 'ok' @($script:built) ([ordered]@{ message = $script:built; info = $cache.manifest.info }) }

	if ($CheckScript) {
		$file = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($CheckScript)
		$python = $cache.manifest.info.python_exe
		$why = if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { "no file $file" } elseif (-not (Test-Path -LiteralPath $python -PathType Leaf)) { "Blender's own Python isn't at $python" }
		if ($why) { Stop-Answer 'cannot_run' @("CANNOT RUN: $why") @{ message = $why } }
		. "$PSScriptRoot\bounded-process.ps1"
		$log = [IO.Path]::GetTempFileName()
		try {
			$run = Invoke-BoundedProcess $python @('-I', '-S', '-B', '-X', 'utf8', "$PSScriptRoot\blender\check_script.py", "$($cache.folder)\$($cache.manifest.data)", $file) 60 $log
			$said = [IO.File]::ReadAllText($log)
		} finally { Remove-Item -LiteralPath $log -ErrorAction Ignore }
		if ($run.exit -ne 0) { $why = "the check stopped: $(($said -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -Last 1))"; Stop-Answer 'cannot_run' @("CANNOT RUN: $why") @{ message = $why } }
		$report = ConvertFrom-Json $said
		$by = { param($level) @($report.findings | Where-Object level -eq $level) }
		$errors = @(& $by 'error'); $warnings = @(& $by 'warning'); $rest = @(& $by 'unchecked')
		$many = if ($Limit) { $Limit } else { 20 }
		$lines = @("$(if ($errors) { 'FAIL' } else { 'PASS' }) check: $(Split-Path $file -Leaf): $($errors.Count) error(s), $($warnings.Count) warning(s), $($rest.Count) not checked, $($report.checked) places compared  [Blender $($cache.manifest.version -replace '-\w+$', '')]")
		$lines += @($errors + $warnings + $rest | Select-Object -First $many | ForEach-Object { "  line $($_.line): $(if ($_.level -eq 'unchecked') { 'not checked' } else { $_.level }): $($_.text)" })
		if ($report.findings.Count -gt $many) { $lines += "  and $($report.findings.Count - $many) more: -Limit" }
		$lines += '  The script was not run. Values that are computed, and whether an operator can run, are not covered.'
		Stop-Answer $(if ($errors) { 'problems' } else { 'ok' }) $lines ([ordered]@{ file = $file; errors = $errors.Count; warnings = $warnings.Count; unchecked = $rest.Count; compared = $report.checked; total = $report.findings.Count; findings = @($errors + $warnings + $rest | Select-Object -First $many) })
	}

	$notes = @()
	if ($targets) {
		$name = $targets[0].Trim() -replace '\(\)$', '' -replace '^bpy\.types\.', ''
		if ($Operator) { $name = 'bpy.ops.' + ($name -replace '^bpy\.ops\.', '' -replace '^(\w+)_OT_(\w+)$', { "$($_.Groups[1].Value.ToLowerInvariant()).$($_.Groups[2].Value)" }) }
		$record = Read-Scope $cache $name
		if (-not $record -and $Symbol -and $name.Contains('.') -and -not $Member) {  # Vector.slerp, Object.location
			$above = Read-Scope $cache $name.Substring(0, $name.LastIndexOf('.'))
			if ($above) { $record = $above; $Member = $name.Substring($name.LastIndexOf('.') + 1) }
		}
		if (-not $record) {
			$all = Get-ScopeNames $cache
			$among = if ($Operator) { @($all | Where-Object { $_.StartsWith('bpy.ops.') }) } elseif ($Node) { @($all | Where-Object { $_ -cmatch 'Node[A-Z]' }) } elseif ($Type) { @($all | Where-Object { -not $_.Contains('.') }) } else { $all }
			Stop-Unknown "$(if ($Operator) { 'operator ' } elseif ($Node) { 'node ' } elseif ($Type) { 'type ' })$name" (Get-Similar $name $among) $(if (-not $Operator) { Get-Gap $targets[0].Trim() })
		}
		if ($record.name -cne $name -and -not $record.name.Equals($name.Substring(0, [Math]::Max(0, $name.LastIndexOf('.'))))) { $notes += "it is written $($record.name)" }
		if ($Node) {
			if (-not $record.node) { Stop-Unknown "node $($record.name) that can be added to a tree" (Get-Similar $name @(Get-ScopeNames $cache | Where-Object { $_ -cmatch 'Node[A-Z]' })) }
			Stop-Found (Show-Node $record) $notes
		}
		$chain = @($record)
		while ($chain[-1].base) { $next = Read-Scope $cache $chain[-1].base; if (-not $next) { break }; $chain += $next }
		if ($Member) {
			$name = $Member.Trim() -replace '\(\)$', ''
			foreach ($exact in $true, $false) { foreach ($of in $chain) { $hit = $of.members | Where-Object { if ($exact) { $_.name -ceq $name } else { $_.name -eq $name } } | Select-Object -First 1; if ($hit) { break } }; if ($hit) { break } }
			if (-not $hit) {
				if ($record.node -and @($record.node.inputs + $record.node.outputs | Where-Object { $_.name -eq $name -or $_.id -eq $name })) { $Member = $name; Stop-Found (Show-Node $record) @('that is a socket, not a property') }
				Stop-Unknown "$(if ($record.kind -eq 'operator' -or $record.name -like 'bmesh.ops.*') { 'argument' } else { 'member' }) $name of $($record.name)" (Get-Similar $name @($chain.members | ForEach-Object name))
			}
			if ($hit.name -cne $name) { $notes += "it is written $($hit.name)" }
			Stop-Found (Show-Member $of $hit $record.name) $notes
		}
		if (-not $Search) { Stop-Found (Show-Record $record $chain) $notes }
	}

	$scopes = @(if ($targets) { $chain.name })
	$found = Search-Symbols $cache $Search $(if ($Limit) { $Limit } else { 10 }) $scopes
	$where = if ($targets) { " in $($record.name)" } else { '' }
	if (-not $found.total) { Stop-Unknown "match for '$Search'$where" $(if (-not $targets) { Get-Similar $Search (Get-ScopeNames $cache) }) $(if (-not $targets) { 'it leaves out panels, menus and modules such as bpy.app, gpu and bpy_extras' }) }
	$lines = @("$($found.results.Count) of $($found.total) for '$Search'$where$(if ($found.total -gt $found.results.Count) { '. Narrow it with another word, or raise -Limit' })")
	$lines += foreach ($one in $found.results) { "  $($one.kind) $(Limit-Text $(if ($one.name -ceq $one.scope) { "$($one.name)$(if ($one.signature) { " ($($one.signature))" })" } elseif ($one.kind -eq 'argument') { "$($one.scope): $($one.signature)" } else { "$($one.scope).$($one.signature)" }) 130)$(if ($one.brief) { "  - $(Limit-Text $one.brief 100)" })" }
	Stop-Found @{ lines = $lines; data = [ordered]@{ total = $found.total; results = @($found.results | ForEach-Object { [ordered]@{ kind = $_.kind; scope = $_.scope; name = $_.name; signature = $_.signature; brief = $_.brief } }) } } $notes
} catch {
	$why = "$($_.Exception.GetBaseException().Message) ($(Split-Path $_.InvocationInfo.ScriptName -Leaf):$($_.InvocationInfo.ScriptLineNumber))"
	Stop-Answer 'cannot_run' @("CANNOT RUN: $why") @{ message = $why }
}
