# The platforms a game is made for. .gamekit.json beside project.godot says what the engine's own files don't: 2D or 3D, which platform comes first, which others
# it also goes to, and the input, frame rate and export preset of each. Renderer, orientation and engine version stay in project.godot and are read from there.
# Every script that depends on a platform asks here, so that there is one answer. Needs no engine. Load it with a dot; doctor.ps1 shows the result.
. "$PSScriptRoot\devtools-data.ps1"

$script:profileFile = '.gamekit.json'
$script:profileSchema = 1
# A new platform starts here. export: how Godot calls it in export_presets.cfg.
$script:platforms = [ordered]@{
	windows = @{ label = 'Windows'; export = 'Windows Desktop'; preset = 'Windows'; input = @('keyboard-mouse', 'gamepad'); script = 'windows-test' }
	android = @{ label = 'Android'; export = 'Android'; preset = 'Android'; input = @('touch'); script = 'android-test' }
}
$script:inputs = 'keyboard-mouse', 'gamepad', 'touch'
$script:defaultFps = 60

# The presets in export_presets.cfg: name, platform (as Godot calls it), text
function Get-ExportPresets([string]$Project) {
	$file = Join-Path $Project 'export_presets.cfg'
	if (-not (Test-Path -LiteralPath $file)) { return }
	foreach ($block in [IO.File]::ReadAllText($file) -split '(?m)(?=^\[preset\.\d+\]\s*$)') {
		if ($block -notmatch '(?m)^name="(.*)"') { continue }
		$name = $Matches[1]
		if ($block -match '(?m)^platform="(.*)"') { [pscustomobject]@{ name = $name; platform = $Matches[1]; text = $block } }
	}
}

# The preset that a game without a profile means for a platform: the one with the usual name, else one that is runnable, else the first
function Select-ExportPreset([object[]]$Presets, [string]$Platform) {
	$mine = @($Presets | Where-Object platform -eq $script:platforms[$Platform].export)
	return @(@($mine | Where-Object name -eq $script:platforms[$Platform].preset) + @($mine | Where-Object { $_.text -match '(?m)^runnable=true' }) + $mine)[0]
}

# What project.godot and the main scene say: engineVersion, renderer, orientation, and dimension if the main scene's first node shows it
function Get-EngineFacts([string]$Project) {
	$text = [IO.File]::ReadAllText((Join-Path $Project 'project.godot'))
	$features = Read-ProjectSetting $text 'application' 'config/features'
	$renderer = ConvertFrom-GodotString (Read-ProjectSetting $text 'rendering' 'renderer/rendering_method')
	$orientation = Read-ProjectSetting $text 'display' 'window/handheld/orientation'
	$facts = [pscustomobject]@{
		engineVersion = $(if ($features -match '"(\d+\.\d+)"') { $Matches[1] } else { '' })
		renderer = $(if ($renderer) { $renderer } else { 'forward_plus' })
		orientation = $(if (-not $orientation) { 'landscape' } elseif ($orientation -in 'landscape', 'portrait', 'reverse_landscape', 'reverse_portrait', 'sensor_landscape', 'sensor_portrait', 'sensor') { $orientation } elseif ($orientation -match '^[0-6]$') { @('landscape', 'portrait', 'reverse_landscape', 'reverse_portrait', 'sensor_landscape', 'sensor_portrait', 'sensor')[[int]$orientation] } else { $orientation })
		etc2 = (Read-ProjectSetting $text 'rendering' 'textures/vram_compression/import_etc2_astc') -eq 'true'
		dimension = ''
	}
	$scene = (ConvertFrom-GodotString (Read-ProjectSetting $text 'application' 'run/main_scene')) -replace '^res://', ''
	if ($scene -like '*.tscn' -and (Test-Path -LiteralPath (Join-Path $Project $scene)) -and [IO.File]::ReadAllText((Join-Path $Project $scene)) -match '(?m)^\[node .*$' -and $Matches[0] -match '\stype="(\w+)"') {
		$facts.dimension = $(if ($Matches[1] -like '*3D') { '3d' } elseif ($Matches[1] -like '*2D' -or $Matches[1] -eq 'Control') { '2d' } else { '' })
	}
	return $facts
}

# The answer for one game. source: 'file', 'inferred' (no profile, but the export presets are for one platform) or 'none'. problems: why it can't be relied on.
# notes: what someone should know. targets: platform -> input, targetFps, exportPreset, the first one first.
function Get-GameProfile([string]$Project) {
	$facts = Get-EngineFacts $Project
	$presets = @(Get-ExportPresets $Project)
	$game = [pscustomobject]@{
		source = 'none'; file = (Join-Path $Project $script:profileFile); dimension = ''; primary = ''; targets = [ordered]@{}
		engineVersion = $facts.engineVersion; renderer = $facts.renderer; orientation = $facts.orientation; problems = @(); notes = @()
	}
	$found = @($script:platforms.Keys | Where-Object { $presets.platform -contains $script:platforms[$_].export })
	if (-not (Test-Path -LiteralPath $game.file)) {
		foreach ($name in $found) { $game.targets[$name] = New-Target $name (Select-ExportPreset $presets $name).name }
		$game.dimension = $facts.dimension
		if ($found.Count -eq 1) { $game.source = 'inferred'; $game.primary = $found[0]; $game.notes += "There is no $($script:profileFile). The platform is the one of the export presets. adopt.ps1 writes it down." }
		elseif ($found) { $game.notes += "There is no $($script:profileFile), and the export presets are for $($found -join ' and '): which one comes first isn't known. adopt.ps1 -Platform <one> writes it down." }
		else { $game.notes += "There is no $($script:profileFile) and no export preset, so the platform isn't known. adopt.ps1 -Platform <one> writes it down." }
		return $game
	}

	$game.source = 'file'
	$problems = [Collections.Generic.List[string]]::new()
	$notes = [Collections.Generic.List[string]]::new()
	$name = $script:profileFile
	$known = $script:platforms.Keys -join ', '
	$text = [IO.File]::ReadAllText($game.file)
	$data = $null
	if (-not $text.Trim()) { $problems.Add("$name is empty") }
	else {
		try { $data = ConvertFrom-Json $text } catch { $problems.Add("$name isn't valid JSON: $($_.Exception.Message)") }
		if (-not $problems.Count -and ($text.TrimStart()[0] -ne '{' -or $data -isnot [pscustomobject])) { $problems.Add("$name must hold one JSON object"); $data = $null }
	}
	if ($data) {
		$keys = @($data.PSObject.Properties.Name)
		if ('schemaVersion' -notin $keys) { $problems.Add("schemaVersion is missing in $name. This GodotKit writes $($script:profileSchema)") }
		elseif (-not (Test-WholeNumber $data.schemaVersion)) { $problems.Add("schemaVersion must be a whole number without quotes in $name. This GodotKit writes $($script:profileSchema)") }
		elseif ($data.schemaVersion -lt $script:profileSchema) { $problems.Add("schemaVersion is $($data.schemaVersion) in $name. Use $($script:profileSchema)") }
		elseif ($data.schemaVersion -ne $script:profileSchema) { $problems.Add("schemaVersion is $($data.schemaVersion) in $name, and this GodotKit reads $($script:profileSchema). Update GodotKit") }
	}
	if ($data -and -not $problems.Count) {
		$odd = @('engine', 'dimension', 'primaryPlatform' | Where-Object { $_ -in $keys -and $data.$_ -isnot [string] })
		foreach ($key in $odd) { $problems.Add("$key must be a text in $name, in quotes") }
		if ('engine' -in $odd) { }
		elseif ("$($data.engine)" -ne 'godot') { $problems.Add("engine is '$($data.engine)' in $name. GodotKit is for 'godot'") }
		if ('dimension' -in $odd) { }
		elseif (-not $data.dimension) { $problems.Add("dimension is missing in ${name}: 2d or 3d") }
		elseif ("$($data.dimension)" -notin '2d', '3d') { $problems.Add("dimension is '$($data.dimension)' in $name. Use 2d or 3d") }
		else { $game.dimension = "$($data.dimension)".ToLower() }
		$first = if ('primaryPlatform' -in $odd) { '' } else { "$($data.primaryPlatform)".ToLower() }
		if ('primaryPlatform' -in $odd) { }
		elseif (-not $first) { $problems.Add("primaryPlatform is missing in $name. Use one of $known") }
		elseif ($first -notin $script:platforms.Keys) { $problems.Add("primaryPlatform is '$($data.primaryPlatform)' in $name, which GodotKit doesn't support. It knows $known") }
		if ('targets' -notin $keys) { $problems.Add("targets is missing in $name. It has an entry for each platform the game goes to, such as `"targets`": { `"windows`": {} }") }
		elseif ($data.targets -isnot [pscustomobject]) { $problems.Add("targets must be an object in $name, with an entry for each platform, such as { `"windows`": {} }") }
		else {
			$listed = @($data.targets.PSObject.Properties)
			if (-not $listed.Count) { $problems.Add("targets is empty in $name. Use one or more of $known") }
			foreach ($entry in @($listed | Where-Object Name -eq $first) + @($listed | Where-Object Name -ne $first)) {
				$platform = $entry.Name.ToLower()
				if ($platform -notin $script:platforms.Keys) { $problems.Add("targets has '$($entry.Name)' in $name, which GodotKit doesn't support. It knows $known"); continue }
				if ($entry.Value -isnot [pscustomobject]) { $problems.Add("targets.$platform must be an object in $name, if only {}"); continue }
				$target = New-Target $platform
				$given = @($entry.Value.PSObject.Properties.Name)
				if ('input' -in $given) {
					# A single one without brackets is as clear as a list
					$raw = @(if ($entry.Value.input -is [array]) { $entry.Value.input } elseif ($entry.Value.input -is [string]) { $entry.Value.input } elseif ($null -ne $entry.Value.input) { , $entry.Value.input })
					$target.input = @($raw | ForEach-Object { "$_".ToLower() } | Select-Object -Unique)
					$strange = @($raw | Where-Object { $_ -isnot [string] -or $_ -notin $script:inputs } | ForEach-Object { if ($null -eq $_) { 'null' } else { "$_" } })
					if ($target.input.Count -lt $raw.Count -and -not $strange.Count) { $notes.Add("targets.$platform.input names something twice in $name") }
					if (-not $raw.Count) { $problems.Add("targets.$platform.input is empty in $name. Use one or more of $($script:inputs -join ', '), or leave it out") }
					elseif ($strange.Count) { $problems.Add("targets.$platform.input has '$($strange[0])' in $name. Use $($script:inputs -join ', ')") }
				}
				if ('targetFps' -in $given) {
					$fps = $entry.Value.targetFps
					if (-not (Test-WholeNumber $fps) -or $fps -lt 10 -or $fps -gt 999) { $problems.Add("targets.$platform.targetFps is $(if ($null -eq $fps) { 'null' } elseif ($fps -is [string]) { "'$fps'" } else { $fps }) in $name. Use a whole number from 10 to 999, without quotes") } else { $target.targetFps = [int]$fps }
				}
				if ('exportPreset' -in $given) {
					if ($entry.Value.exportPreset -isnot [string] -or -not $entry.Value.exportPreset.Trim()) { $problems.Add("targets.$platform.exportPreset must be the name of a preset in $name, or be left out") } else { $target.exportPreset = $entry.Value.exportPreset }
				}
				$game.targets[$platform] = $target
				$same = @($presets | Where-Object name -eq $target.exportPreset)
				if (-not $same) { $notes.Add("export_presets.cfg has no export preset '$($target.exportPreset)' for $platform, so it can't be exported yet") }
				elseif ($same.platform -notcontains $script:platforms[$platform].export) { $problems.Add("the export preset '$($target.exportPreset)' of targets.$platform is for $($same[0].platform), not for $($script:platforms[$platform].export)") }
				foreach ($key in $given | Where-Object { $_ -notin 'input', 'targetFps', 'exportPreset' }) { $notes.Add("'$key' in targets.$platform does nothing.$(Get-Home $key)") }
			}
			if ($first -in $script:platforms.Keys -and $listed.Count -and $first -notin $listed.Name) { $problems.Add("primaryPlatform is '$first', but targets has only $($listed.Name -join ', ') in $name. Add $first to targets, or change primaryPlatform") }
		}
		if ($first -in $script:platforms.Keys) { $game.primary = $first }
		foreach ($key in $keys | Where-Object { $_ -notin 'schemaVersion', 'engine', 'dimension', 'primaryPlatform', 'targets' }) { $notes.Add("'$key' in $name does nothing.$(Get-Home $key)") }
		if (-not $problems.Count) {
			foreach ($platform in $found | Where-Object { $_ -notin $game.targets.Keys }) { $notes.Add("export_presets.cfg has '$(@($presets | Where-Object platform -eq $script:platforms[$platform].export)[0].name)' for $platform, which isn't in targets") }
			if ($facts.dimension -and $facts.dimension -ne $game.dimension) { $notes.Add("the main scene is $($facts.dimension.ToUpper()), and $name says $($game.dimension)") }
			$said = Get-PrimaryInRules $Project
			if ($said -and $said -ne $game.primary) { $notes.Add("AGENTS.md says that the game is made for $($script:platforms[$said].label), and $name has $($game.primary) first. $name counts. Bring AGENTS.md in line: adopt.ps1 -Sync") }
		}
	}
	$game.problems = @($problems)
	$game.notes = @($notes)
	return $game
}
# A number of JSON without a fraction: 60 and 60.0, but not "60", true or 60.5
function Test-WholeNumber($Value) { return $Value -is [long] -or $Value -is [bigint] -or ($Value -is [double] -and [math]::Floor($Value) -eq $Value) }
function New-Target([string]$Platform, [string]$Preset = '') { return [pscustomobject]@{ input = $script:platforms[$Platform].input; targetFps = $script:defaultFps; exportPreset = $(if ($Preset) { $Preset } else { $script:platforms[$Platform].preset }) } }
# Where a setting lives that people look for in the profile
function Get-Home([string]$Key) {
	if ($Key -in 'orientation', 'renderer', 'engineVersion', 'resolution') { return ' That is in project.godot.' }
	if ($Key -in 'packageId', 'package') { return ' That is in export_presets.cfg.' }
	if ($Key -eq 'performance') { return ' The frame rate is targetFps of each target.' }
}
# The platform that the line "Made for **Windows** ..." of AGENTS.md names. Nothing if there is no such line.
function Get-PrimaryInRules([string]$Project) {
	$file = Join-Path $Project 'AGENTS.md'
	if ((Test-Path -LiteralPath $file) -and [IO.File]::ReadAllText($file) -match '(?m)^Made for \*\*(\w+)\*\*') { $said = $Matches[1]; return $script:platforms.Keys | Where-Object { $script:platforms[$_].label -eq $said } }
}

# 'Windows first, also Android, 3D', or 'Android, 2D' with one target
function Format-GameProfile($Game) {
	$others = @($Game.targets.Keys | Where-Object { $_ -ne $Game.primary } | ForEach-Object { $script:platforms[$_].label })
	$words = if ($Game.primary) { "$($script:platforms[$Game.primary].label)$(if ($others) { " first, also $($others -join ', ')" })" } elseif ($others) { "$($others -join ' and '), which one first isn't known" } else { "platform isn't known" }
	return "$words$(if ($Game.dimension) { ", $($Game.dimension.ToUpper())" })$(if ($Game.source -eq 'inferred') { ' (from the export presets)' })"
}

# Why a script for $Platform must not touch this game, or nothing. A game without a profile isn't refused: it works as it did before there were profiles.
function Get-TargetRefusal($Game, [string]$Platform) {
	if ($Game.source -ne 'file') { return }
	if ($Game.problems) { return "$($Game.problems[0]). Correct $($Game.file) first; doctor.ps1 -Project <dir> shows everything that is wrong with it." }
	if ($Platform -notin $Game.targets.Keys) { return "this is a game for $($script:platforms[$Game.primary].label): $($script:profileFile) has no $Platform in targets, only $($Game.targets.Keys -join ', '). To make it a target, add `"$Platform`": {} there and an export preset." }
}
# One line for a target that isn't the first one, so that nobody takes its result for the main platform's. Nothing otherwise.
function Get-SecondTargetNote($Game, [string]$Platform) {
	if ($Game.source -eq 'file' -and $Platform -ne $Game.primary) { return "Target: $($script:platforms[$Platform].label), a second target. $($script:platforms[$Game.primary].label) comes first in this game." }
}

# The text of a new .gamekit.json. $Targets has the first one in it.
function New-GameProfileText([string]$Primary, [string[]]$Targets, [string]$Dimension, [hashtable]$Presets = @{}) {
	$list = [ordered]@{}
	foreach ($name in @($Primary) + @($Targets | Where-Object { $_ -ne $Primary })) {
		$target = New-Target $name $Presets[$name]
		$list[$name] = [ordered]@{ input = @($target.input); targetFps = $target.targetFps; exportPreset = $target.exportPreset }
	}
	return (ConvertTo-Json ([ordered]@{ schemaVersion = $script:profileSchema; engine = 'godot'; dimension = $Dimension; primaryPlatform = $Primary; targets = $list }) -Depth 5).Replace("`r`n", "`n") + "`n"
}
