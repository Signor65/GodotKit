<#
.SYNOPSIS
  Adds the optional in-game development tools to a Godot game, updates or removes them, or reports their state.
.DESCRIPTION
  -Status        (default) what is installed, whether it is complete, changed or out of date, and what a release would do with it
  -Install       copies addons/godotkit_devtools, adds the autoload and the plugin to project.godot, and makes devtools/adapter.gd and devtools/devtools.json
                 if they aren't there. Run again, it changes nothing.
  -Update        replaces the addon with this kit's version
  -Remove        takes the addon and its two entries out. The game's devtools folder, and presets and captures in user://, stay.
  -CheckPackage  an exported .apk, .aab, .pck, .exe or .zip: are the tools in it? Every release needs a 0 here.
  -Force         also replaces or removes addon files that were changed here. Copies of them go to devtools/backup first.
  Everything is prepared beside the old version and swapped in at the end, so a failure leaves the old one. The folder for that says whose it is; anything
  else with a similar name is left alone and named. An open editor would overwrite project.godot, so close it first.
  Exit codes: 0 done, or all is well; 1 something needs attention, or nothing was changed because of it; 2 could not run.
.EXAMPLE
  pwsh -File devtools.ps1 -Project C:\Dev\MyGame -Install
  pwsh -File devtools.ps1 -Project C:\Dev\MyGame -CheckPackage builds\mygame-release.apk
#>
#Requires -Version 7.5
param(
	[string]$Project = '.',
	[switch]$Status,
	[switch]$Install,
	[switch]$Update,
	[switch]$Remove,
	[string]$CheckPackage = '',
	[switch]$Force
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\devtools-data.ps1"
. "$PSScriptRoot\godot-run.ps1"
function Stop-Setup([string]$Reason) { Write-Output "STOPPED: $Reason"; exit 2 }
function Deny([string]$Reason) { Write-Output "NOT CHANGED: $Reason"; exit 1 }

if (@($Status, $Install, $Update, $Remove, [bool]$CheckPackage).Where({ $_ }).Count -gt 1) { Stop-Setup 'pass one of -Status, -Install, -Update, -Remove and -CheckPackage.' }

if ($CheckPackage) {
	. "$PSScriptRoot\package-files.ps1"
	$package = if (Test-Path -LiteralPath $CheckPackage) { $CheckPackage } else { Join-Path $Project $CheckPackage }
	if (-not (Test-Path -LiteralPath $package -PathType Leaf)) { Stop-Setup "there is no file $CheckPackage" }
	try { $content = Read-PackageFiles (Resolve-Path -LiteralPath $package).ProviderPath } catch { Stop-Setup "can't read ${CheckPackage}: $($_.Exception.Message)" }
	$tools = @($content.files | Where-Object { $_ -match '^(addons/godotkit_devtools|devtools)/' })
	$entry = $content.settings.Contains('autoload/GodotKitDevtools')
	Write-Output "$(Split-Path $package -Leaf): $($content.files.Count) files"
	foreach ($other in 'addons/godot_ai/', 'addons/gut/', 'addons/gdUnit4/', 'test/', 'tests/') {
		$count = @($content.files | Where-Object { $_.StartsWith($other) }).Count
		if ($count) { Write-Output "  note: $count file(s) of $other are in it" }
	}
	if ($tools -or $entry) {
		Write-Output "FOUND the development tools: $($tools.Count) file(s)$(if ($entry) { ', and their autoload' }). For a release, export with --export-release and the plugin enabled."
		$tools | Select-Object -First 5 | ForEach-Object { "  $_" }
		exit 1
	}
	if (-not $content.settings) { Stop-Setup 'no readable project.binary in it, so it is unknown whether the autoload is there.' }
	Write-Output 'OK no development tools in it: no files, no autoload'
	exit 0
}

if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot') -PathType Leaf)) { Stop-Setup "no project.godot in $Project" }
$Project = (Resolve-Path -LiteralPath $Project).ProviderPath.TrimEnd('\')
$projectFile = Join-Path $Project 'project.godot'
$source = Join-Path (Split-Path $PSScriptRoot) $addonPath
$addons = Join-Path $Project 'addons'
$here = Join-Path $Project $addonPath
$autoload = 'GodotKitDevtools="*res://addons/godotkit_devtools/devtools.gd"'
$pluginEntry = 'res://addons/godotkit_devtools/plugin.cfg'
if (-not (Test-Path -LiteralPath "$source\plugin.cfg")) { Stop-Setup "this copy of GodotKit is incomplete: $source is missing." }

function Get-AddonVersion([string]$Folder) { if ((Test-Path -LiteralPath "$Folder\plugin.cfg") -and [IO.File]::ReadAllText("$Folder\plugin.cfg") -match '(?m)^version="([^"]*)"') { return $Matches[1] }; return '' }
function Get-FileList([string]$Folder) {
	$list = [ordered]@{}
	foreach ($file in Get-ChildItem -LiteralPath $Folder -Recurse -File -Force | Sort-Object FullName) {
		$name = $file.FullName.Substring($Folder.Length + 1).Replace('\', '/')
		if ($name -ne 'installed.json' -and $name -notmatch '\.(import|part|tmp)$') {
			# Git may change the line endings when it checks files out. That is no change.
			$text = [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes($file.FullName)).Replace("`r`n", "`n")
			$list[$name] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::Latin1.GetBytes($text))).ToLower()
		}
	}
	return $list
}

# What was changed since it was installed: name and how
function Get-LocalChanges([string]$Folder = $here) {
	$record = Read-JsonFile "$Folder\installed.json"
	if (-not $record -or -not $record.files) { return @([pscustomobject]@{ name = 'installed.json'; how = 'missing or damaged, so changes can''t be told' }) }
	$now = Get-FileList $Folder
	foreach ($name in $record.files.Keys) { if (-not $now.Contains($name)) { [pscustomobject]@{ name = $name; how = 'missing' } } elseif ($now[$name] -ne $record.files[$name]) { [pscustomobject]@{ name = $name; how = 'changed' } } }
	# Godot writes .uid files itself
	foreach ($name in $now.Keys) { if (-not $record.files.Contains($name) -and $name -notlike '*.uid') { [pscustomobject]@{ name = $name; how = 'added' } } }
}

# --- project.godot. Only ever adds or takes out the tools' own entries, and leaves every other byte.

function Test-Entries([string]$Text) {
	return [pscustomobject]@{ autoload = Read-ProjectSetting $Text 'autoload' 'GodotKitDevtools'; plugin = [string](Read-ProjectSetting $Text 'editor_plugins' 'enabled') -like "*`"$pluginEntry`"*" }
}
function Add-Line([string]$Text, [string]$Section, [string]$Line, [string]$Eol) {
	$part = Get-ConfigSections $Text | Where-Object name -eq $Section | Select-Object -Last 1
	if (-not $part) { return $Text.TrimEnd() + "$Eol$Eol[$Section]$Eol$Eol$Line$Eol" }
	$at = $part.body + $Text.Substring($part.body, $part.end - $part.body).TrimEnd().Length
	return $Text.Insert($at, $(if ($at -eq $part.body) { "$Eol$Eol$Line" } else { "$Eol$Line" }))
}
function Remove-Line([string]$Text, [string]$Section, [string]$Pattern) {
	foreach ($part in @(Get-ConfigSections $Text | Where-Object name -eq $Section | Sort-Object start -Descending)) {
		$body = $Text.Substring($part.body, $part.end - $part.body)
		$new = [regex]::Replace($body, "(?m)^$Pattern\r?\n?", '')
		if ($new -eq $body) { continue }
		if ($new.Trim()) { $Text = $Text.Substring(0, $part.body) + $new + $Text.Substring($part.end) }
		elseif ($part.end -eq $Text.Length) { $eol = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }; $Text = $Text.Substring(0, $part.start).TrimEnd() + $eol }
		else { $Text = $Text.Substring(0, $part.start) + $Text.Substring($part.end) }
	}
	return $Text
}
function Get-WithEntries([string]$Text) {
	$eol = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
	$has = Test-Entries $Text
	if (-not $has.autoload) { $Text = Add-Line $Text 'autoload' $autoload $eol }
	if (-not $has.plugin) {
		$list = Read-ProjectSetting $Text 'editor_plugins' 'enabled'
		if ($null -eq $list) { $Text = Add-Line $Text 'editor_plugins' "enabled=PackedStringArray(`"$pluginEntry`")" $eol }
		elseif ($list -match '^PackedStringArray\((.*)\)\s*$') {
			$new = "PackedStringArray($(if ($Matches[1].Trim()) { "$($Matches[1]), " })`"$pluginEntry`")"
			$part = Get-ConfigSections $Text | Where-Object name -eq 'editor_plugins' | Select-Object -Last 1
			$at = $Text.IndexOf("enabled=$list", $part.body)
			$Text = $Text.Remove($at, "enabled=$list".Length).Insert($at, "enabled=$new")
		} else { throw "[editor_plugins] in project.godot has an 'enabled' that this script can't read: $list" }
	}
	return $Text
}
function Get-WithoutEntries([string]$Text) {
	$Text = Remove-Line $Text 'autoload' 'GodotKitDevtools=[^\r\n]*'
	$list = Read-ProjectSetting $Text 'editor_plugins' 'enabled'
	if ($list -like "*`"$pluginEntry`"*") {
		$left = @([regex]::Matches($list, '"[^"]*"') | ForEach-Object Value | Where-Object { $_ -ne "`"$pluginEntry`"" })
		if ($left) {
			$part = Get-ConfigSections $Text | Where-Object name -eq 'editor_plugins' | Select-Object -Last 1
			$at = $Text.IndexOf("enabled=$list", $part.body)
			$Text = $Text.Remove($at, "enabled=$list".Length).Insert($at, "enabled=PackedStringArray($($left -join ', '))")
		} else { $Text = Remove-Line $Text 'editor_plugins' "enabled=$([regex]::Escape($list))" }
	}
	return $Text
}

# --- State

# A swap happens in a folder beside the addon, .godotkit_devtools.swap-<id>, with "new", "old" and swap.json. Only a folder whose swap.json has the same id,
# and which holds nothing else, is one of ours.
function Set-Swap([string]$Folder, [string]$State) { Save-Text "$Folder\swap.json" (([ordered]@{ kind = 'godotkit.devtools.swap'; id = (Split-Path $Folder -Leaf) -replace '^.*-'; state = $State } | ConvertTo-Json) + "`n") }
function New-Swap {
	$folder = "$addons\.godotkit_devtools.swap-$([guid]::NewGuid().ToString('N'))"
	[void](New-Item -ItemType Directory $folder)
	try { Set-Swap $folder 'open' } catch { Remove-Item -LiteralPath $folder; throw }
	return $folder
}
function Get-SwapState($Folder) {
	if ($Folder.Name -notmatch '^\.godotkit_devtools\.swap-([0-9a-f]{32})$' -or $Folder.LinkType) { return '' }
	$id = $Matches[1]
	$record = Read-JsonFile "$($Folder.FullName)\swap.json"
	if ($record -isnot [System.Collections.IDictionary] -or $record.kind -cne 'godotkit.devtools.swap' -or $record.id -cne $id) { return '' }
	if (@(Get-ChildItem -LiteralPath $Folder.FullName -Force | Where-Object { $_.LinkType -or -not ($_.PSIsContainer ? $_.Name -in 'new', 'old' : $_.Name -match '^swap\.json(\.[0-9a-f]{32}\.part)?$') })) { return '' }
	return [string]$record.state
}
# What earlier runs left beside the addon: folder, ours, and old, the version that can be put back if the addon is gone. 2.5.0 had no swap.json. Its old version
# counts if every file in it is as it was installed.
function Get-Leftovers {
	foreach ($folder in Get-ChildItem -LiteralPath $addons -Directory -Force -Filter '.godotkit_devtools.*' -ErrorAction Ignore | Sort-Object LastWriteTime -Descending) {
		$state = Get-SwapState $folder
		$old = if ($state -eq 'open' -and (Test-Path -LiteralPath "$($folder.FullName)\old")) { "$($folder.FullName)\old" } elseif (-not $state -and $folder.Name -like '.godotkit_devtools.old-*' -and -not $folder.LinkType -and -not @(Get-LocalChanges $folder.FullName)) { $folder.FullName } else { '' }
		[pscustomobject]@{ folder = $folder.FullName; ours = [bool]$state; old = $old }
	}
}
function Restore-Interrupted {
	foreach ($one in Get-Leftovers) {
		if ($one.old -and -not (Test-Path -LiteralPath $here)) {
			[IO.Directory]::Move($one.old, $here)
			Write-Output 'Put the addon back that an interrupted update had left aside.'
		}
		if ($one.ours) { Remove-Item -LiteralPath $one.folder -Recurse -Force }
		elseif (Test-Path -LiteralPath $one.folder) { Write-Output "NOTE left alone, because it isn't certain whose it is: $($one.folder)" }
	}
}
function Backup-Changes($Changes) {
	$changed = @($Changes | Where-Object how -in 'changed', 'added')
	$all = [bool]@($Changes | Where-Object name -eq 'installed.json')
	if (-not $changed -and -not $all) { return }
	$backup = Join-Path $Project "devtools\backup\$(Get-Date -Format 'yyyyMMdd-HHmmss')"
	for ($n = 2; Test-Path -LiteralPath $backup; $n++) { $backup = "$($backup -replace '_\d+$')_$n" }
	[void](New-Item -ItemType Directory -Force $backup)
	Set-Content -LiteralPath (Join-Path $Project 'devtools\backup\.gdignore') ''
	foreach ($name in $(if ($all) { @((Get-FileList $here).Keys) } else { $changed.name })) {
		[void](New-Item -ItemType Directory -Force (Split-Path "$backup\$name"))
		Copy-Item -LiteralPath "$here\$name" "$backup\$name"
	}
	Write-Output "Copied the changed files to $backup"
}
function Stop-IfEditorOpen {
	$editors = @(Get-CimInstance Win32_Process -Filter "Name LIKE 'Godot%'" | Where-Object { $_.CommandLine -match '--editor|\s-e(\s|$)' -and $_.CommandLine.Replace('\', '/').Contains($Project.Replace('\', '/')) })
	if ($editors) { Deny "Godot has this project open (PID $($editors.ProcessId -join ', ')) and could write its old project.godot over the new one. Close it and run this again." }
}
# Where the game itself mentions the tools. It never should, because then it can't start without them.
function Find-Uses {
	Get-ChildItem -LiteralPath $Project -Recurse -File -Include *.gd, *.cs, *.tscn, *.tres, *.cfg, override.cfg -ErrorAction Ignore | Where-Object {
		$name = $_.FullName.Substring($Project.Length + 1)
		$name -notmatch '^(addons\\godotkit_devtools|devtools|\.godot|android|builds)\\' -and $name -ne 'export_presets.cfg' -and [IO.File]::ReadAllText($_.FullName) -match 'GodotKitDevtools|godotkit_devtools'
	} | ForEach-Object { $_.FullName.Substring($Project.Length + 1) }
}

if (-not ($Install -or $Update -or $Remove)) {
	$text = [IO.File]::ReadAllText($projectFile)
	$has = Test-Entries $text
	$user = Get-GodotUserData $Project
	$id = Get-ProjectId $Project
	$leftovers = @(Get-Leftovers)
	if (@($leftovers | Where-Object old) -and -not (Test-Path -LiteralPath $here)) { Write-Output 'ATTENTION an update was interrupted. -Install or -Update puts it right.'; exit 1 }
	if (-not (Test-Path -LiteralPath $here)) {
		Write-Output "Not installed$(if ($has.autoload -or $has.plugin) { ', but project.godot still has its entries, so the game reports an error at start. -Remove takes them out, -Install puts the addon back.' })"
		if ($id) { Write-Output "The game's own files are there: devtools\ (project $id). Presets and captures: $user\devtools" }
		exit [int]($has.autoload -or $has.plugin)
	}
	$notes = @()
	$leftovers | Where-Object { -not $_.ours } | ForEach-Object { "NOTE beside the addon, and it isn't certain whose it is: $($_.folder)" }
	$version = Get-AddonVersion $here
	$newest = Get-AddonVersion $source
	Write-Output "Installed: $version$(if ($version -ne $newest) { ", and this kit has $newest. -Update brings it in." })"
	$changes = @(Get-LocalChanges)
	if ($changes) { $notes += "$($changes.Count) addon file(s) differ from what was installed: $(($changes | Select-Object -First 6 | ForEach-Object { "$($_.name) ($($_.how))" }) -join ', ')" }
	elseif ($version -eq $newest) {
		$new = Get-FileList $source; $now = Get-FileList $here
		if (@($new.Keys | Where-Object { $new[$_] -ne $now[$_] })) { $notes += "same version number as this kit, but other content. -Update brings it in" }
	}
	if (-not $has.autoload) { $notes += 'the autoload is missing in project.godot. -Install adds it' } elseif ("GodotKitDevtools=$($has.autoload)" -ne $autoload) { $notes += "the autoload GodotKitDevtools points somewhere else: $($has.autoload)" }
	if (-not $has.plugin) { $notes += 'the plugin is not enabled, so RELEASE EXPORTS WOULD CONTAIN THE TOOLS. -Install enables it' }
	if (-not $id) { $notes += 'devtools\devtools.json is missing, damaged or has no project_id. -Install makes a new one if it is missing' }
	if (-not (Test-Path -LiteralPath "$Project\devtools\adapter.gd")) { $notes += 'devtools\adapter.gd is missing, so the tools know nothing about this game' }
	if (Test-Path -LiteralPath "$Project\export_presets.cfg") {
		foreach ($match in [regex]::Matches([IO.File]::ReadAllText("$Project\export_presets.cfg"), '(?m)^exclude_filter="([^"]*)"')) {
			if ($match.Groups[1].Value -match '(^|,)\s*(res://)?addons/(godotkit_devtools/)?\*') { $notes += 'an export preset excludes the addon''s files. Its autoload stays then, and a debug build reports errors at start. Take that filter out: the plugin does this by itself' }
		}
	}
	$uses = @(Find-Uses)
	if ($uses) { $notes += "the game refers to the tools, so it can't run without them: $($uses -join ', ')" }
	Write-Output "Project: $id  Presets and captures: $user\devtools ($(@(Get-ChildItem -LiteralPath "$user\devtools\presets" -Filter *.json -ErrorAction Ignore).Count) presets, $(@(Get-Captures $user $id).Count) captures)"
	if ($notes) { $notes | ForEach-Object { "ATTENTION $_" }; exit 1 }
	Write-Output 'OK complete and unchanged. Release exports leave it out.'
	exit 0
}

Stop-IfEditorOpen
$made = -not (Test-Path -LiteralPath $addons)
if (-not $Remove) { [void](New-Item -ItemType Directory -Force $addons) }
$lock = if (Test-Path -LiteralPath $addons) { Open-Lock (Join-Path $addons '.godotkit_devtools.lock') 5000 }
if (-not $lock -and (Test-Path -LiteralPath $addons)) { Stop-Setup 'another run is changing the tools of this project.' }
# What has happened so far, for the way back: the swap folder, whether the old version is in it and the new one in place, and what was written to project.godot
$swap = $written = ''
$aside = $placed = $done = $false
try {
	Restore-Interrupted
	$before = [IO.File]::ReadAllText($projectFile)
	$has = Test-Entries $before
	$there = Test-Path -LiteralPath $here
	$changes = @(if ($there) { Get-LocalChanges })

	if ($Remove) {
		$uses = @(Find-Uses)
		if ($uses -and -not $Force) { Deny "these files of the game use the tools and would break: $($uses -join ', '). Change them first, or pass -Force." }
		if ($changes -and -not $Force) { Deny "these addon files were changed here: $(($changes | ForEach-Object { "$($_.name) ($($_.how))" }) -join ', '). -Force removes them and keeps copies in devtools\backup." }
		if (-not $there -and -not $has.autoload -and -not $has.plugin) { Write-Output 'Nothing to remove.' }
		else {
			if ($changes) { Backup-Changes $changes }
			$new = Get-WithoutEntries $before
			if ($there) { $swap = New-Swap; [IO.Directory]::Move($here, "$swap\old"); $aside = $true }
			if ($new -ne $before) { Save-Text $projectFile $new; $written = $new }
			Write-Output "Removed the addon and its entries in project.godot.$(if ($uses) { " STILL USED BY: $($uses -join ', ')" })"
		}
		$kept = @(if (Test-Path -LiteralPath "$Project\devtools") { "$Project\devtools" }; if (Test-Path -LiteralPath "$(Get-GodotUserData $Project)\devtools") { "$(Get-GodotUserData $Project)\devtools" })
		if ($kept) { Write-Output "Kept, because they are the game's: $($kept -join ', ')" }
	} else {
		if ($has.autoload -and "GodotKitDevtools=$($has.autoload)" -ne $autoload) { Deny "project.godot already has another autoload called GodotKitDevtools: $($has.autoload)" }
		$version = Get-AddonVersion $source
		$new = Get-FileList $source
		$now = if ($there) { Get-FileList $here } else { @{} }
		$same = $there -and -not @($new.Keys | Where-Object { $new[$_] -ne $now[$_] })
		if ($Update -and -not $there) { Deny 'it isn''t installed. Use -Install.' }
		if ($there -and -not $same -and $Install -and -not $changes) { Write-Output "Addon: $(Get-AddonVersion $here) is there and stays. This kit has $version; -Update brings it in." }
		elseif ($there -and $same -and -not $changes) { Write-Output "Addon: $version, already there" }
		elseif ($there -and $Install) { Deny "addon files were changed here: $(($changes | ForEach-Object { "$($_.name) ($($_.how))" }) -join ', '). -Update -Force brings the original back and keeps copies in devtools\backup." }
		else {
			if ($changes -and -not $Force) { Deny "these addon files were changed here and would be lost: $(($changes | ForEach-Object { "$($_.name) ($($_.how))" }) -join ', '). -Force replaces them and keeps copies in devtools\backup." }
			$swap = New-Swap
			$staging = "$swap\new"
			foreach ($name in $new.Keys) {
				[void](New-Item -ItemType Directory -Force (Split-Path "$staging\$name"))
				Copy-Item -LiteralPath "$source\$name" "$staging\$name"
			}
			$copied = Get-FileList $staging
			if (@($new.Keys | Where-Object { $new[$_] -ne $copied[$_] })) { throw 'the copy differs from the kit' }
			[IO.File]::WriteAllText("$staging\installed.json", ([ordered]@{ version = $version; files = $copied } | ConvertTo-Json) + "`n")
			if ($changes) { Backup-Changes $changes }
			if ($there) { [IO.Directory]::Move($here, "$swap\old"); $aside = $true }
			[IO.Directory]::Move($staging, $here); $placed = $true
			Write-Output "Addon: $version $(if ($there) { "put in place of $(Get-AddonVersion "$swap\old")" } else { 'installed' }), $($new.Count) files"
		}
		$text = Get-WithEntries $before
		if ($text -ne $before) { Save-Text $projectFile $text; $written = $text; Write-Output 'project.godot: added the autoload and the plugin' }
		$mine = @(Get-ChildItem -LiteralPath "$Project\devtools" -ErrorAction Ignore)
		$others = @($mine | Where-Object Name -notin 'adapter.gd', 'adapter.gd.uid', 'devtools.json', 'backup')
		if ($others -and -not (Test-Path -LiteralPath "$Project\devtools\devtools.json")) { Write-Output "NOTE the game already has a devtools folder. Release exports now leave out all of it, also $($others[0].Name)." }
		[void](New-Item -ItemType Directory -Force "$Project\devtools")
		if (-not (Test-Path -LiteralPath "$Project\devtools\devtools.json")) {
			[IO.File]::WriteAllText("$Project\devtools\devtools.json", ([ordered]@{ schema = 1; project_id = [guid]::NewGuid().ToString('N').Substring(0, 16); record = $false; history_seconds = 30 } | ConvertTo-Json) + "`n")
			Write-Output 'Made devtools\devtools.json. Its project_id ties presets and captures to this game, so keep it in Git.'
		}
		if (-not (Test-Path -LiteralPath "$Project\devtools\adapter.gd")) {
			[IO.File]::WriteAllText("$Project\devtools\adapter.gd", [IO.File]::ReadAllText("$(Split-Path $PSScriptRoot)\templates\devtools\adapter.gd").Replace("`r`n", "`n"))
			Write-Output 'Made devtools\adapter.gd, where the game says what the tools may see and change.'
		}
		Write-Output 'In a debug run: F3 panel, F2 capture, F4 metrics, F9 pause, F10 step.'
	}
	if ($swap) { Set-Swap $swap 'done' }
	$done = $true
} catch {
	$why = $_.Exception.Message
	try {
		if ($placed) { [IO.Directory]::Move($here, "$swap\new"); $placed = $false }
		if ($aside) { [IO.Directory]::Move("$swap\old", $here); $aside = $false }
		if ($written -and [IO.File]::ReadAllText($projectFile) -ceq $written) { Save-Text $projectFile $before }
	} catch { Stop-Setup "$why Then putting things back failed: $($_.Exception.Message) Close what uses the addon, and run this again.$(if ($aside) { " The old version is in $swap\old." })" }
	Stop-Setup "$why The addon and project.godot are as they were before."
} finally {
	# Nothing of the old version is needed any more, or it is back in its place. If a file in here is in use, the next run removes the folder.
	if ($swap -and ($done -or -not $aside)) { try { Remove-Item -LiteralPath $swap -Recurse -Force } catch { Write-Output "NOTE couldn't be removed yet, the next run does it: $swap" } }
	if ($lock) { $lock.Dispose() }
	# An addons folder that only the tools needed
	if (($made -or $Remove) -and (Test-Path -LiteralPath $addons) -and -not (Get-ChildItem -LiteralPath $addons -Force | Select-Object -First 1)) { Remove-Item -LiteralPath $addons }
}
Write-Output "Check it: pwsh -File `"$PSScriptRoot\verify.ps1`" -Project `"$Project`" -Mode Quick"
exit 0
