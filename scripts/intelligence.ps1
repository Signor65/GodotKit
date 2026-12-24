<#
.SYNOPSIS
  Code intelligence for Claude Code: sets up, checks, tries out and removes the language tools for GDScript, Python, Blender scripts and PowerShell.
.DESCRIPTION
  Everything is optional and per folder. Only Setup downloads or installs; the other modes work offline.
  -Mode Setup    needs -Feature. Safe to run again. Settings go to .claude/settings.local.json of the folder, which Git ignores.
  -Mode Doctor   what is set up and in which state. Starts nothing, changes nothing. The default.
  -Mode Smoke    starts the real tools and checks that an error is found, goes away when fixed, and that definitions are found. Writes nothing into
                 the project. Without -Project, in a small game in the temp folder.
  -Mode Lint     PSScriptAnalyzer for the PowerShell files that Git sees as changed, staged or new; with -Full for all.
  -Mode Remove   needs -Feature. Takes back what Setup did, and nothing that was there before.
  -Feature       gdscript     definitions, references, hover and errors from the installed Godot (plugin godotkit-gdscript, gdscript-lsp.ps1)
                 python       Pyright, through the official plugin pyright-lsp. Needs uv if Pyright isn't there yet
                 blender      types of the installed Blender's bpy for Pyright, if there are any for exactly its version. Includes python
                 powershell   PSScriptAnalyzer, for -Mode Lint. For this user, not for one folder
  -Godot         with Setup for gdscript: this game always uses this Godot, on this PC, whatever GODOT says. "default" takes that back, and so does Remove.
                 With Smoke, only for this try
  -Stubs         with Setup for blender: where the types come from. fake-bpy-module is the usual one. blender-python-stubs is there for more versions of
                 Blender, but calls more of what works in Blender an error, so it is only used where you ask for it. The folder keeps the choice
  -WaitSec       how long Setup and Remove wait while another one is at work, which could need or remove the same tools
  -Project       the game, or for the others any folder. Default: this kit for python, blender, powershell and Lint. In a worktree, run Setup there too.
  Exit codes: 0 fine. 1 something failed, is missing, or Lint found errors. 2 could not run. 3 nothing failed, but something is degraded (Doctor,
  Setup) or was skipped (Smoke).
.EXAMPLE
  pwsh -File intelligence.ps1 -Mode Setup -Project C:\Dev\MyGame -Feature gdscript
  pwsh -File intelligence.ps1 -Mode Setup -Project C:\Dev\MyGame -Feature gdscript -Godot "D:\Other Godot\Godot_console.exe"
  pwsh -File intelligence.ps1 -Mode Doctor -Project C:\Dev\MyGame -Json
  pwsh -File intelligence.ps1 -Mode Smoke -Project C:\Dev\MyGame -Feature gdscript
  pwsh -File intelligence.ps1 -Mode Setup -Project C:\Dev\MyGame-art -Feature blender -Stubs blender-python-stubs
  pwsh -File intelligence.ps1 -Mode Lint
#>
#Requires -Version 7.5
param(
	[ValidateSet('Setup', 'Doctor', 'Smoke', 'Lint', 'Remove')][string]$Mode = 'Doctor',
	[string]$Project = '',
	[string[]]$Feature = @(),
	[string]$Godot = '',
	[string]$Blender = '',
	[ValidateSet('', 'fake-bpy-module', 'blender-python-stubs')][string]$Stubs = '',
	[int]$WaitSec = 120,
	[switch]$Full,
	[switch]$Json
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-path.ps1"
. "$PSScriptRoot\bounded-process.ps1"
. "$PSScriptRoot\blender-path.ps1"
. "$PSScriptRoot\api-cache.ps1"
. "$PSScriptRoot\lsp-frames.ps1"

# Reviewed versions. After raising one: -Mode Setup, -Mode Smoke, tests/intelligence.ps1.
$pyrightVersion = '1.1.414'
$analyzerVersion = '1.25.0'
$stubIndex = if ($env:GODOTKIT_STUB_INDEX) { $env:GODOTKIT_STUB_INDEX.TrimEnd('/') } else { 'https://pypi.org/pypi' }

$features = 'gdscript', 'python', 'blender', 'powershell'
$plugins = @{ gdscript = 'godotkit-gdscript@godotkit'; python = 'pyright-lsp@claude-plugins-official' }
$kit = Get-RealPath "$PSScriptRoot\.."
$store = Join-Path $env:LOCALAPPDATA 'GodotKit'
$ledgerFile = "$store\intelligence.json"
$env:PYRIGHT_PYTHON_IGNORE_WARNINGS = '1'  # otherwise its launcher asks the network for a newer version

# --- Answers ------------------------------------------------------------------------------------------------------------

$items = [Collections.Generic.List[object]]::new()
$badStates = 'failed', 'missing', 'wrong project', 'error'
function Add-Item([string]$Name, [string]$State, [string]$Detail, [Collections.IDictionary]$Facts = @{}) {
	$item = [ordered]@{ name = $Name; state = $State; detail = $Detail }
	foreach ($key in $Facts.Keys) { $item[$key] = $Facts[$key] }
	$items.Add($item)
	if (-not $Json) { Write-Output ('{0,-13} {1}: {2}' -f $State.ToUpperInvariant(), $Name, $Detail) }
}
function Stop-Mode([int]$Code) {
	if ($Json) { ConvertTo-Json ([ordered]@{ mode = $Mode; exit = $Code; project = $Project; items = $items }) -Depth 8 -EscapeHandling EscapeNonAscii }
	exit $Code
}
function Stop-Setup([string]$Reason) {
	if ($Json) { ConvertTo-Json ([ordered]@{ mode = $Mode; exit = 2; project = $Project; reason = $Reason; items = $items }) -Depth 8 -EscapeHandling EscapeNonAscii } else { Write-Output "CANNOT RUN: $Reason" }
	exit 2
}
function Get-Verdict([string[]]$Soft) {
	if ($items.state | Where-Object { $_ -in $badStates }) { return 1 }
	if ($items.state | Where-Object { $_ -in $Soft }) { return 3 }
	return 0
}

# --- What Setup did, so that Remove takes back that and nothing else ----------------------------------------------------

# Setup and Remove hold this from before they read the record until they end: a decision like "nobody else uses Pyright" is only right as long as
# nobody writes. Windows closes the file with the process, also a killed one. The other modes only read, and don't wait.
$gate = $null
function Open-Gate {
	[void][IO.Directory]::CreateDirectory($store)
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	while (-not $script:gate) {
		try { $script:gate = [IO.FileStream]::new("$store\intelligence.lock", 'OpenOrCreate', 'ReadWrite', 'Read') }
		catch [IO.IOException], [UnauthorizedAccessException] {
			if ($clock.Elapsed.TotalSeconds -lt $WaitSec) { Start-Sleep -Milliseconds 100; continue }
			$who = try { $file = [IO.StreamReader]::new([IO.FileStream]::new("$store\intelligence.lock", 'Open', 'Read', 'ReadWrite')); try { $file.ReadToEnd() } finally { $file.Dispose() } } catch { 'unknown' }
			Stop-Setup "another Setup or Remove has been at work for $WaitSec seconds ($who). Nothing was changed. Try again when it has ended, or with a longer -WaitSec."
		}
	}
	$note = [Text.Encoding]::UTF8.GetBytes("$Mode of $($chosen -join ', ') for $Project, process $PID")
	$gate.SetLength(0); $gate.Write($note); $gate.Flush()
	# Nobody else writes now, so these are of one that was killed
	foreach ($half in [IO.Directory]::GetFiles($store, 'intelligence.json.*.new')) { [IO.File]::Delete($half) }
}
function Close-Gate { if ($script:gate) { $script:gate.Dispose(); $script:gate = $null } }

# A record that can't be right is not replaced by an empty one: then nobody would know any more what Remove may take back.
function Read-Ledger {
	for ($try = 1; [IO.File]::Exists($ledgerFile); $try++) {
		try {
			$file = [IO.StreamReader]::new([IO.FileStream]::new($ledgerFile, 'Open', 'Read', 'ReadWrite, Delete'))
			try { $text = $file.ReadToEnd() } finally { $file.Dispose() }
			$read = ConvertFrom-Json $text -AsHashtable -DateKind String
			if ($read -isnot [Collections.IDictionary] -or $read.tools -isnot [Collections.IDictionary] -or $read.projects -isnot [Collections.IDictionary]) { throw 'it is not a record of this script' }
			if ($read.schema -ne 1) { throw "it was written by a newer GodotKit (schema $($read.schema))" }
			if (-not $read.typings) { $read.typings = @{} }  # not in a record of 2.7.0: the folders of types that Setup made
			return $read
		} catch {
			if ($_.Exception.GetBaseException() -is [IO.IOException] -and $try -lt 20) { Start-Sleep -Milliseconds 50; continue }  # being replaced
			Stop-Setup "$ledgerFile, the record of what Setup did, can't be used: $($_.Exception.Message). It was not changed. Repair it, or move it away and run Setup again in each folder; Remove then leaves alone what was set up before."
		}
	}
	return @{ schema = 1; tools = @{}; typings = @{}; projects = @{} }
}
function Save-Ledger {
	$new = "$ledgerFile.$PID-$([IO.Path]::GetRandomFileName()).new"
	try {
		$file = [IO.File]::Create($new)
		try { $file.Write([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $ledger -Depth 8))); $file.Flush($true) } finally { $file.Dispose() }
		for ($try = 1; ; $try++) {
			try { [IO.File]::Move($new, $ledgerFile, $true); break }
			catch [IO.IOException], [UnauthorizedAccessException] { if ($try -ge 40) { throw }; Start-Sleep -Milliseconds 50 }  # somebody reads it
		}
	} finally { [IO.File]::Delete($new) }
}
function Get-Entry([string]$Folder) {
	$key = $Folder.ToLowerInvariant()
	if (-not $ledger.projects[$key]) { $ledger.projects[$key] = @{ folder = $Folder } }
	return $ledger.projects[$key]
}

# --- Claude Code's plugins, read from its files, so that Doctor starts nothing -------------------------------------------

$claudeDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { "$HOME\.claude" }
function Read-JsonFile([string]$Path) { if ([IO.File]::Exists($Path)) { try { return ConvertFrom-Json ([IO.File]::ReadAllText($Path)) -AsHashtable -DateKind String } catch { } } }

# Every enabled plugin that brings a language server: id, scope, the extensions, and whether it is installed for this folder
function Get-Providers([string]$Folder) {
	$enabled = [ordered]@{}
	foreach ($source in @('user', "$claudeDir\settings.json"), @('project', "$Folder\.claude\settings.json"), @('local', "$Folder\.claude\settings.local.json")) {
		$settings = Read-JsonFile $source[1]
		if ($settings.enabledPlugins) { foreach ($id in $settings.enabledPlugins.Keys) { $enabled[$id] = @{ on = $settings.enabledPlugins[$id] -eq $true; scope = $source[0] } } }
	}
	$installed = (Read-JsonFile "$claudeDir\plugins\installed_plugins.json").plugins
	$markets = Read-JsonFile "$claudeDir\plugins\known_marketplaces.json"
	foreach ($id in $enabled.Keys) {
		if (-not $enabled[$id].on) { continue }
		$name, $market = $id -split '@', 2
		$here = @($(if ($installed) { $installed[$id] }) | Where-Object { $_ -and ($_.scope -eq 'user' -or ($_.projectPath -and (Get-RealPath $_.projectPath) -eq $Folder)) })
		$base = if ($markets -and $markets[$market]) { $markets[$market].installLocation }
		$entry = if ($base) { @((Read-JsonFile "$base\.claude-plugin\marketplace.json").plugins | Where-Object { $_.name -eq $name })[0] }
		$dirs = @(if ($base -and $entry.source -is [string]) { Join-Path $base $entry.source }) + @($here.installPath) | Where-Object { $_ }
		$servers = @($entry.lspServers) + @($dirs | ForEach-Object { (Read-JsonFile "$_\.claude-plugin\plugin.json").lspServers; Read-JsonFile "$_\.lsp.json" }) | Where-Object { $_ -is [Collections.IDictionary] }
		$extensions = @($servers | ForEach-Object { $_.Values } | ForEach-Object { $_.extensionToLanguage.Keys } | Select-Object -Unique)
		if ($extensions) { [pscustomobject]@{ id = $id; scope = $enabled[$id].scope; extensions = $extensions; installed = [bool]$here } }
	}
}

function Invoke-Claude([string[]]$Arguments, [string]$Folder) {
	$log = [IO.Path]::GetTempFileName()
	Push-Location -LiteralPath $Folder
	try { $global:LASTEXITCODE = 0; $said = @(& claude @Arguments 2>&1 | ForEach-Object { "$_" }) -join ' ' } finally { Pop-Location; Remove-Item -LiteralPath $log }
	return @{ ok = $LASTEXITCODE -eq 0; said = $said.Trim() }
}

# Turns a plugin on for one folder, unless something there already does the job. Returns whether it is on.
function Add-Plugin([string]$Name, [string]$Extension) {
	$id = $plugins[$Name]
	$providers = @(Get-Providers $Project | Where-Object { $Extension -in $_.extensions })
	$other = @($providers | Where-Object id -ne $id)
	if ($other) { Add-Item $Name 'failed' "$($other[0].id) ($($other[0].scope) scope) already serves $Extension files. Two at once give double and conflicting answers: turn that one off here first, or keep it."; return }
	if ($providers -and $providers[0].installed) { Add-Item $Name 'configured' "$id was already on ($($providers[0].scope) scope), not changed" @{ scope = $providers[0].scope }; return }
	if (-not (Get-Command claude -ErrorAction Ignore)) { Add-Item $Name 'missing' 'the claude command is not on PATH'; return }
	$entry = Get-Entry $Project
	if (-not $entry.ContainsKey('localSettings')) { $entry.localSettings = [IO.File]::Exists("$Project\.claude\settings.local.json") }
	if ($Name -eq 'gdscript') {
		$market = (Read-JsonFile "$claudeDir\plugins\known_marketplaces.json").godotkit
		if ($market -and (Get-RealPath "$($market.installLocation)") -ne $kit) { Add-Item $Name 'failed' "the marketplace godotkit is $($market.installLocation), not this kit. Run this script from there, or remove that marketplace first."; return }
		# One from GitHub is known already. Adding its clone as a folder would end its updates.
		$remote = $market.source.source -and $market.source.source -ne 'directory'
		if (-not $remote -and (-not $market -or -not (Read-JsonFile "$Project\.claude\settings.json").extraKnownMarketplaces.godotkit)) {
			$done = Invoke-Claude @('plugin', 'marketplace', 'add', $kit, '--scope', 'local') $Project
			if (-not $done.ok) { Add-Item $Name 'failed' "claude plugin marketplace add: $($done.said)"; return }
			$entry.marketplace = $kit
			if (-not $market) { $ledger.tools.marketplace = $true }
			Save-Ledger
		}
	}
	$done = Invoke-Claude @('plugin', 'install', $id, '--scope', 'local') $Project
	if (-not $done.ok) { Add-Item $Name 'failed' "claude plugin install ${id}: $($done.said)"; return }
	$entry[$Name] = $true
	Save-Ledger
	Add-Item $Name 'configured' "$id on for this folder (local scope). Start a new Claude Code session, or type /reload-plugins" @{ scope = 'local' }
}

# --- Tools --------------------------------------------------------------------------------------------------------------

function Find-Pyright {
	$server = Get-Command pyright-langserver -CommandType Application -ErrorAction Ignore | Select-Object -First 1
	if (-not $server) { return }
	$dir = Split-Path $server.Source
	$version = ''
	$receipt = Get-ChildItem -Path "$(if ($env:UV_TOOL_DIR) { $env:UV_TOOL_DIR } else { "$env:APPDATA\uv\tools" })\pyright\Lib\site-packages\pyright-*.dist-info" -ErrorAction Ignore | Select-Object -First 1
	if ([IO.Path]::GetExtension($server.Source) -eq '.exe' -and $receipt) { $version = $receipt.Name -replace '^pyright-|\.dist-info$', '' }
	elseif ($package = Read-JsonFile "$dir\node_modules\pyright\package.json") { $version = $package.version }
	return [pscustomobject]@{ path = $server.Source; version = $version; cli = "$dir\pyright$([IO.Path]::GetExtension($server.Source))" }
}
function Find-Analyzer { return Get-Module -ListAvailable PSScriptAnalyzer | Sort-Object Version -Descending | Select-Object -First 1 }

function Add-Pyright {
	$found = Find-Pyright
	if ($found) { Add-Item 'pyright' 'configured' "$($found.version) already at $($found.path)"; return $true }
	if (-not (Get-Command uv -CommandType Application -ErrorAction Ignore)) { Add-Item 'pyright' 'missing' 'not installed, and uv to install it with is not either: winget install astral-sh.uv'; return $false }
	$said = @(& uv tool install "pyright==$pyrightVersion" 2>&1 | ForEach-Object { "$_" }) -join ' '
	if ($LASTEXITCODE) { Add-Item 'pyright' 'failed' "uv tool install: $said"; return $false }
	$ledger.tools.pyright = $pyrightVersion
	Save-Ledger
	$found = Find-Pyright
	if (-not $found) { Add-Item 'pyright' 'failed' "installed, but its folder $(& uv tool dir --bin) is not on PATH, so Claude Code can't start it. Add it (uv tool update-shell) and open a new terminal."; return $false }
	Add-Item 'pyright' 'configured' "$($found.version) installed at $($found.path)"
	return $true
}

# --- Blender's types ----------------------------------------------------------------------------------------------------

# The version of the installed Blender, from the file. Its executable names major and minor.
function Get-BlenderSeries([string]$Exe) { if ([System.Diagnostics.FileVersionInfo]::GetVersionInfo($Exe).FileVersion -match '^(\d+\.\d+)') { return $Matches[1] } }

function Get-BlenderFacts([string]$Exe) {
	$temp = [IO.Directory]::CreateTempSubdirectory('godotkit-blender-').FullName
	try {
		[IO.File]::WriteAllText("$temp\ask.py", "import bpy, json, sys`nprint('GODOTKIT ' + json.dumps({'version': list(bpy.app.version), 'python': list(sys.version_info[:3]), 'bpy': bpy.__file__}))`n")
		$run = Invoke-Blender $Exe "$temp\ask.py" 'ask' 60 "$temp\log" $temp
		$text = [IO.File]::ReadAllText("$temp\log")
		if ($text -match '(?m)^GODOTKIT (\{.*\})') { return ConvertFrom-Json $Matches[1] }
		throw $(if ($run.timedOut) { 'no answer in 60 seconds' } else { "exit code $($run.exit), no version" })
	} finally { Remove-Item -LiteralPath $temp -Recurse -Force }
}

# Where types can come from, and the file that proves that a package has them. The first one is used unless -Stubs names another.
$typeSources = [ordered]@{ 'fake-bpy-module' = 'bpy-stubs\__init__.pyi'; 'blender-python-stubs' = 'bpy\__init__.pyi' }

function Get-IndexEntry([string]$Name) {
	try { $data = Invoke-RestMethod "$stubIndex/$Name/json" -TimeoutSec 30 } catch {
		if ($_.Exception.Response.StatusCode.value__ -eq 404) { return }
		throw "$stubIndex could not be asked for ${Name}: $($_.Exception.Message)"
	}
	if (($data.info.name -replace '[_.]', '-') -ne ($Name -replace '[_.]', '-')) { throw "$stubIndex answered with $($data.info.name), not with $Name" }
	return $data
}

# Whether a package's "requires_python", such as ">=3.11,<4", takes this Python. Not if it says something that this can't read.
function Test-PythonFits([string]$Needs, [int[]]$Python) {
	$have = [version]($Python[0..2] -join '.')
	foreach ($part in $Needs.Split(',').Trim() | Where-Object { $_ }) {
		if ($part -notmatch '^(>=|<=|==|!=|~=|>|<)\s*(\d+(?:\.\d+){0,2})(\.\*)?$') { return $false }
		$sign, $text, $any = $Matches[1], $Matches[2], $Matches[3]
		$numbers = $text.Split('.')
		$than = [version]((@($numbers) + '0', '0')[0..2] -join '.')
		$within = { param([int]$Count) ($Python[0..($Count - 1)] -join '.') -eq (($numbers | Select-Object -First $Count) -join '.') }
		$same = if ($any) { & $within $numbers.Count } else { $have -eq $than }
		$ok = switch ($sign) { '>=' { $have -ge $than } '<=' { $have -le $than } '>' { $have -gt $than } '<' { $have -lt $than } '==' { $same } '!=' { -not $same } '~=' { $numbers.Count -gt 1 -and $have -ge $than -and (& $within ($numbers.Count - 1)) } }
		if (-not $ok) { return $false }
	}
	return $true
}

# The provider's stubs for exactly this Blender, or nothing if there are none. Throws if that can't be found out.
function Get-StubRelease([string]$Provider, [string]$Series, [int[]]$Python) {
	if ($Provider -eq 'fake-bpy-module') {  # a package for each Blender, with a date as its version
		$name = "$Provider-$Series"; $made = $Series
		$data = Get-IndexEntry $name
		if (-not $data) { return }
		$version = "$($data.info.version)"
		$wheel = @($data.urls | Where-Object packagetype -eq 'bdist_wheel')[0]
		if (-not $wheel) { throw "$stubIndex has no wheel of $name" }
	} else {  # one package: 5.3.0.3 is its fourth for Blender 5.3.0
		$name = $Provider
		$data = Get-IndexEntry $name
		if (-not $data) { return }
		if (-not $data.releases) { throw "$stubIndex did not say which versions of $name there are" }  # not the same as none
		$fits = @($data.releases.PSObject.Properties | Where-Object { $_.Name -match "^$([regex]::Escape($Series))\.\d+\.\d+$" } | Sort-Object { [version]$_.Name } -Descending | ForEach-Object {
				$file = @($_.Value | Where-Object { $_.packagetype -eq 'bdist_wheel' -and -not $_.yanked -and (Test-PythonFits $_.requires_python $Python) })[0]
				if ($file) { [pscustomobject]@{ version = $_.Name; wheel = $file } }
			})
		if (-not $fits) { return }
		$version, $wheel = $fits[0].version, $fits[0].wheel
		$made = $version -replace '\.\d+$', ''
	}
	return [pscustomobject]@{ provider = $Provider; name = $name; version = $version; made = $made; url = $wheel.url; sha256 = "$($wheel.digests.sha256)" }
}

function Save-Stubs($Release, [string]$To) {
	$proof = $typeSources[$Release.provider]
	if ([IO.File]::Exists("$To\$proof")) { return }
	if ([IO.Directory]::Exists($To) -and (Get-ChildItem -LiteralPath $To -Force | Select-Object -First 1)) { throw "$To has files, but not the types that belong there. Look at it, move it away and run Setup again" }
	$temp = "$To.new-$([IO.Path]::GetRandomFileName())"
	[void][IO.Directory]::CreateDirectory($temp)
	try {
		$ProgressPreference = 'SilentlyContinue'
		Invoke-WebRequest $Release.url -OutFile "$temp\stubs.zip" -TimeoutSec 120
		if ((Get-FileHash -LiteralPath "$temp\stubs.zip").Hash -ne $Release.sha256) { throw 'the download does not match its published checksum' }
		try { [IO.Compression.ZipFile]::ExtractToDirectory("$temp\stubs.zip", "$temp\files") } catch { throw "the package $($Release.name) $($Release.version) can't be unpacked: $($_.Exception.GetBaseException().Message)" }
		if (-not [IO.File]::Exists("$temp\files\$proof")) { throw "the package has no $($proof.Split('\')[0])" }
		if ($Release.provider -eq 'blender-python-stubs') {
			$about = "$temp\files\blender_python_stubs-$($Release.version).dist-info\METADATA"
			if (-not [IO.File]::Exists($about) -or [IO.File]::ReadAllText($about) -notmatch "(?m)^Version: $([regex]::Escape($Release.version))\r?$") { throw "the package doesn't say that it is blender-python-stubs $($Release.version)" }
			Add-Overlay "$temp\files"
		}
		if ([IO.Directory]::Exists($To)) { [IO.Directory]::Delete($To) }
		[IO.Directory]::Move("$temp\files", $To)
	} finally { Remove-Item -LiteralPath $temp -Recurse -Force }
}

# A module of which nothing is checked: everything in it may be anything. Pyright takes <module>-stubs before <module>, and then nothing of the latter.
function Save-Placeholder([string]$To, [string]$Module, [string]$Why, [string[]]$Parts = @()) {
	foreach ($part in @('__init__') + $Parts) {
		$file = "$To\$Module-stubs\$part.pyi"
		if ([IO.File]::Exists($file)) { continue }
		[void][IO.Directory]::CreateDirectory("$To\$Module-stubs")
		[IO.File]::WriteAllText($file, "# Written by GodotKit: $Why, so nothing here is checked.`nfrom typing import Any`n`ndef __getattr__(name: str) -> Any: ...`n")
	}
}
# Without stubs, every "import bpy" would be an error.
function Save-Placeholders([string]$To) {
	foreach ($module in 'bpy', 'bmesh', 'mathutils', 'bpy_extras', 'gpu', 'gpu_extras', 'blf', 'imbuf', 'aud', 'idprop', 'addon_utils') { Save-Placeholder $To $module 'there are no stubs for this Blender version' }
}
# What blender-python-stubs 5.3.0.3 lacks or gets wrong in a whole module, beside its files, which stay as they are. Its bmesh says that bm.verts can't
# be looped over and that every bmesh.ops function returns None. A later version with neither needs no overlay, and gets none.
function Add-Overlay([string]$To) {
	if (-not [IO.Directory]::Exists("$To\addon_utils")) { Save-Placeholder $To 'addon_utils' 'the package has no stubs for this module' }
	$wrong = @{ types = 'def __iter__\(self\) -> None'; ops = '(?s)def create_cube\([^)]*\) -> None' }
	if ($wrong.Keys | Where-Object { [IO.File]::Exists("$To\bmesh\$_\__init__.pyi") -and [IO.File]::ReadAllText("$To\bmesh\$_\__init__.pyi") -match $wrong[$_] }) { Save-Placeholder $To 'bmesh' 'the stubs of the package contradict Blender' @('ops', 'types', 'utils', 'geometry') }
}
function Test-Types([string]$Folder) { return [bool]($typeSources.Values | Where-Object { [IO.File]::Exists("$Folder\$_") }) }
function Get-Untyped([string]$Folder) { return @(foreach ($module in 'addon_utils', 'bmesh') { $file = "$Folder\$module-stubs\__init__.pyi"; if ([IO.File]::Exists($file) -and [IO.File]::ReadAllText($file).StartsWith('# Written by GodotKit')) { $module } }) }

# Stands for what is in a folder of types: names, sizes and times. The record has the one from when Setup made it.
function Get-Print([string]$Folder) {
	$facts = Get-ChildItem -LiteralPath $Folder -Recurse -Force | ForEach-Object { "$($_.FullName.Substring($Folder.Length))|$(if ($_.LinkType) { $_.LinkType } elseif (-not $_.PSIsContainer) { "$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" })" } | Sort-Object
	return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($facts -join "`n"))).Substring(0, 20)
}

# Deletes a folder of types if nobody needs it any more and it still is as Setup made it. Returns why it stays, if it does.
function Remove-Stubs([string]$Folder) {
	if (-not [IO.Directory]::Exists($Folder) -or ($ledger.projects.Values | Where-Object { $_.blender.folder -eq $Folder })) { return }
	$link = Get-Link
	if ($link -and $link.target -eq $Folder) { return "$($link.path) still points to it" }
	$top = Get-RealPath "$store\typings"
	$real = Get-RealPath $Folder
	if ($real -eq $top -or -not (Test-Inside $real $top)) { return 'it is not in the folder that Setup uses' }
	if ($ledger.typings[$Folder] -ne (Get-Print $Folder)) { return "it isn't as Setup made it, or Setup made it before it wrote that down" }
	# Under another name first. Windows refuses that while a file in it is open, so it goes as a whole or not at all: half of it could pass for all of it later
	$gone = "$Folder.old-$([IO.Path]::GetRandomFileName())"
	try { [IO.Directory]::Move($Folder, $gone) } catch { return "it can't be moved away now ($($_.Exception.GetBaseException().Message))" }
	$ledger.typings.Remove($Folder)
	try { Remove-Item -LiteralPath $gone -Recurse -Force } catch { return "it is now $gone, and not all of it could be deleted ($($_.Exception.Message))" }
}

$stubLink = '.godot/godotkit/typings'  # relative, so that the setting in pyproject.toml fits every machine

# What is in the link's place, looked at itself and never followed, also if its target is gone. It is ours only if the record has it, with this
# target and time, and it leads into the folder that Setup uses. That it is a junction, or leads to the right types, proves nothing.
function Get-Link {
	$at = "$Project\$($stubLink.Replace('/', '\'))"
	$item = Get-Item -LiteralPath $at -Force -ErrorAction Ignore
	if (-not $item) { return }
	$target = "$($item.Target)".TrimEnd('\')
	$made = $ledger.projects[$Project.ToLowerInvariant()].link
	return [pscustomobject]@{ item = $item; path = $at; target = $target
		ours = $item.LinkType -eq 'Junction' -and $made -and $made.target -eq $target -and $made.created -eq "$($item.CreationTimeUtc.Ticks)" -and (Test-Inside $target "$store\typings")
		kind = $(if ($item.LinkType) { "a link to $target" } elseif ($item.PSIsContainer) { 'a folder of yours' } else { 'a file of yours' })
		fix = $(if ($item.LinkType) { "To remove only the link, and nothing behind it: cmd /c rmdir `"$at`"" } else { 'Move it away' }) }
}
# Looked at again right before, so that what was put there in the meantime stays
function Remove-Link { $link = Get-Link; if ($link -and $link.ours) { $link.item.Delete() } elseif ($link) { throw "$($link.path) is now $($link.kind)" } }

# Pyright's settings go into pyproject.toml: a pyrightconfig.json would be a resource to Godot, and end up in the game's exports.
# Pyright itself reads pyrightconfig.json first, and then not the other one. Returns file, the two settings that matter for Blender's types (as they
# are written: nothing if missing), and unsure: why they can't be told from the text.
function Get-PyrightSettings {
	$set = [pscustomobject]@{ file = ''; extraPaths = $null; pythonVersion = $null; unsure = '' }
	$values = @{}
	if ([IO.File]::Exists("$Project\pyrightconfig.json")) {
		$set.file = 'pyrightconfig.json'
		try { $values = ConvertFrom-Json ([IO.File]::ReadAllText("$Project\pyrightconfig.json")) -AsHashtable } catch { $set.unsure = 'it is not valid JSON' }
		if ($null -eq $values) { $values = @{} } elseif ($values -isnot [Collections.IDictionary]) { $set.unsure = 'it has no settings'; $values = @{} }
	} elseif ([IO.File]::Exists("$Project\pyproject.toml")) {
		$set.file = 'pyproject.toml'
		try { $values = Read-PyrightToml ([IO.File]::ReadAllText("$Project\pyproject.toml")) } catch { $set.unsure = $_.Exception.Message }
	} else { return }
	$set.extraPaths = $values['extraPaths']
	$set.pythonVersion = $values['pythonVersion']
	if (-not $set.unsure) { foreach ($key in 'extends', 'executionEnvironments') { if ($values.Contains($key)) { $set.unsure = "its $key can change them" } } }
	return $set
}

# The keys of [tool.pyright], as texts and lists of texts; anything else is an object with raw, as it is written. Reads just enough
# TOML to know what is a comment, a text, a section and the end of a value. Throws at what it doesn't understand.
function Read-PyrightToml([string]$Text) {
	$string = '"""(?:\\.|[^\\])*?"""|''''''.*?''''''|"(?:\\.|[^"\\\n])*"|''[^''\n]*'''
	$parts = [regex]::Matches($Text.Replace("`r`n", "`n"), "\G(?:(?<note>#[^\n]*)|(?<text>$string)|(?<open>[\[{])|(?<close>[\]}])|(?<end>\n)|(?<rest>[^#`"'\[\]{}\n]+))", 'Singleline')
	if ([int]($parts | Measure-Object Length -Sum).Sum -ne $Text.Replace("`r`n", "`n").Length) { throw 'it is not valid TOML' }
	$depth = 0
	$line = ''
	$lines = @(foreach ($part in $parts) {
			if ($part.Groups['note'].Success) { continue }
			if ($part.Groups['open'].Success) { $depth++ } elseif ($part.Groups['close'].Success) { $depth-- }
			if ($part.Groups['end'].Success) { if ($depth) { $line += ' ' } else { $line.Trim(); $line = '' } } else { $line += $part.Value }
		}) + $line.Trim() | Where-Object { $_ }
	if ($depth) { throw 'it is not valid TOML: a bracket is not closed' }
	$name = { param($Key) (([regex]::Matches($Key, '"(?:\\.|[^"\\])*"|''[^'']*''|[^\s."'']+').Value | ForEach-Object { $_.Trim('"', "'") }) -join '.') }
	$values = @{}
	$section = ''
	foreach ($line in $lines) {
		if ($line -match '^\[\[?([^\[\]]+)\]?\]$') {
			$section = & $name $Matches[1]
			if ($section.StartsWith('tool.pyright.')) { $values[$section.Split('.')[2]] = $line }
			continue
		}
		if ($line -notmatch '(?s)^((?:"(?:\\.|[^"\\])*"|''[^'']*''|[^="''])+?)\s*=\s*(.+)$') { throw "this script can't read '$line'" }
		$raw = $Matches[2]
		$key = "$section.$(& $name $Matches[1])".Trim('.')
		if ($key -in 'tool', 'tool.pyright') { throw 'its Pyright settings are written on one line' }
		if (-not $key.StartsWith('tool.pyright.')) { continue }
		$key = $key.Substring('tool.pyright.'.Length)
		if ($values.ContainsKey($key)) { throw "it is not valid TOML: $key is there twice" }
		$texts = @([regex]::Matches($raw, $string, 'Singleline').Value | Where-Object { $_ } | ForEach-Object { if ($_[0] -eq "'") { $_.Trim("'") } else { try { ConvertFrom-Json $_ } catch { throw "$key has a text that can't be read: $_" } } })
		$values[$key] = if ($raw -match "(?s)^\[\s*(?:(?:$string)\s*(?:,\s*(?:$string)\s*)*,?\s*)?\]$") { , $texts } elseif ($raw -match "(?s)^(?:$string)$") { $texts[0] } else { [pscustomobject]@{ raw = $raw } }  # a number, for example, which Pyright doesn't take for a text
	}
	return $values
}

# Why Pyright doesn't take Blender's types with these settings, and the change that is needed. Nothing if it does.
function Get-TypingProblem($Was) {
	$set = Get-PyrightSettings
	if (-not $set) { return "no pyproject.toml that names $stubLink, so Pyright doesn't see the types: run Setup again" }
	if ($set.unsure) { return "whether Pyright sees the types can't be told from your $($set.file): $($set.unsure). -Mode Smoke -Feature blender tries it out" }
	$json = $set.file -like '*.json'
	$paths = @($set.extraPaths | Where-Object { $_ -is [string] } | ForEach-Object { try { [IO.Path]::GetFullPath($_, $Project).TrimEnd('\') } catch { } })
	$wrong = @(
		$list = if ($json) { "`"extraPaths`": [`"$stubLink`"]" } else { "extraPaths = [`"$stubLink`"]" }
		$version = if ($json) { "`"pythonVersion`": `"$($Was.python)`"" } else { "pythonVersion = `"$($Was.python)`"" }
		if ($null -eq $set.extraPaths) { "add $list" }
		elseif ($set.extraPaths -isnot [array]) { "make extraPaths a list: $list" }
		elseif ("$Project\$($stubLink.Replace('/', '\'))" -notin $paths) { "add `"$stubLink`" to extraPaths" }
		if ($null -eq $set.pythonVersion) { "add $version" }
		elseif ($set.pythonVersion -isnot [string]) { "make pythonVersion a text in quotes: $version" }
		elseif ($set.pythonVersion -notmatch "^$([regex]::Escape($Was.python))(\.|$)") { "change pythonVersion from `"$($set.pythonVersion)`" to `"$($Was.python)`"" }
	)
	if ($wrong) { return "Pyright doesn't fit Blender $($Was.version) with Python $($Was.python) by your $($set.file), which is not changed. In it$(if (-not $json) { ', under [tool.pyright]' }): $($wrong -join ', and ')" }
}

function Add-BlenderTypes {
	$found = Find-Blender $Blender
	if (-not $found.path) { Add-Item 'blender' 'missing' $found.problem; return }
	try { $facts = Get-BlenderFacts $found.path } catch { Add-Item 'blender' 'failed' "$($found.path): $($_.Exception.Message)"; return }
	$series = "$($facts.version[0]).$($facts.version[1])"
	$python = "$($facts.python[0]).$($facts.python[1])"
	try {
		$old = $ledger.projects[$Project.ToLowerInvariant()].blender
		# As written above, not as typed: it becomes part of a path, which the record finds only in the same spelling
		$provider = if ($Stubs) { @($typeSources.Keys | Where-Object { $_ -eq $Stubs })[0] } elseif ($old.provider) { $old.provider } else { @($typeSources.Keys)[0] }
		$release = Get-StubRelease $provider $series $facts.python
		# Withdrawn since: what is here fits as well as before, and couldn't be downloaded again
		$from = if ($old.provider) { $old.provider } else { 'fake-bpy-module' }
		if (-not $release -and $old.stubs -and $from -eq $provider -and $old.series -eq $series -and $old.python -eq $python -and (Test-Types $old.folder)) {
			$name, $version = $old.stubs.Split(' ')
			$release = [pscustomobject]@{ provider = $provider; name = $name; version = $version; made = "$(if ($old.made) { $old.made } else { $series })"; url = ''; sha256 = $old.sha256 }
			Add-Item 'types' 'kept' "$provider no longer offers any for Blender $series with this Python, so $($old.stubs) stays"
		}
		$folder = "$store\typings\blender-$series\$(if ($release) { "$($release.name)-$($release.version)" } else { 'untyped' })"
		$link = Get-Link
		if ($link -and -not $link.ours -and $link.target -ne $folder) { Add-Item 'blender' 'failed' "$($link.path) is $($link.kind), and nothing shows that Setup made it, so nothing was changed. $($link.fix), then run Setup again."; return }
		$asMade = -not [IO.Directory]::Exists($folder) -or ($ledger.typings[$folder] -and $ledger.typings[$folder] -eq (Get-Print $folder))
		if ($release) { Save-Stubs $release $folder } else { Save-Placeholders $folder }
		if ($asMade) { $ledger.typings[$folder] = Get-Print $folder; Save-Ledger }
		$entry = Get-Entry $Project
		if (-not $link -or $link.target -ne $folder) {
			if ($link) { Remove-Link }
			$at = "$Project\$($stubLink.Replace('/', '\'))"
			[void][IO.Directory]::CreateDirectory((Split-Path $at))
			if (Get-Item -LiteralPath $at -Force -ErrorAction Ignore) { throw "something else has just been put at $at" }
			$new = New-Item -ItemType Junction -Path $at -Value $folder
			$entry.link = @{ target = $folder; created = "$($new.CreationTimeUtc.Ticks)" }
			Save-Ledger
		} elseif (-not $link.ours) {
			Add-Item 'typings link' 'kept' "$($link.path) leads to the right types, but nothing shows that Setup made it. It is used, and Setup and Remove won't change it. $($link.fix), then run Setup again."
		}
	} catch { Add-Item 'blender' 'failed' $_.Exception.Message; return }
	$wrote = "# Written by GodotKit's intelligence.ps1. The folder in extraPaths is a link that Setup makes on each PC.`n[tool.pyright]`nextraPaths = [`"$stubLink`"]`npythonVersion = `"$python`"`nreportMissingModuleSource = `"none`"  # bpy is only inside Blender`nexclude = [`"**/node_modules`", `"**/__pycache__`", `"**/.*`", `"**/.venv`", `"**/venv`", `"addons`", `"android`", `"builds`"]`n"
	if (-not (Get-PyrightSettings) -or ($entry.settingsHash -and $entry.settingsHash -eq (Get-FileHash -LiteralPath "$Project\pyproject.toml" -ErrorAction Ignore).Hash)) {
		[IO.File]::WriteAllText("$Project\pyproject.toml", $wrote)
		if ($Project -ne $kit) { $entry.settingsHash = (Get-FileHash -LiteralPath "$Project\pyproject.toml").Hash }  # the kit's is in Git
	}
	$entry.blender = @{ provider = $provider; made = "$($release.made)"; exe = $found.path; id = (Get-EngineId @($found.path)).id; version = $facts.version -join '.'; series = $series; python = $python; folder = $folder
		stubs = $(if ($release) { "$($release.name) $($release.version)" } else { '' }); sha256 = "$($release.sha256)" }
	Save-Ledger
	# After another provider, version or Blender, unless another folder still uses the old ones
	if ($old.folder -and $old.folder -ne $folder) {
		$why = Remove-Stubs $old.folder
		Save-Ledger
		if ($why) { Add-Item 'old types' 'kept' "$($old.folder) stays: $why. Delete it yourself if you don't need it" }
	}
	Show-Blender  # the same judgement as Doctor's
}

# --- Doctor -------------------------------------------------------------------------------------------------------------

# The bridges that ran last, and which still do: a running one holds its .active file open.
function Get-Bridges {
	foreach ($dir in Get-ChildItem -LiteralPath "$store\lsp" -Directory -ErrorAction Ignore | Sort-Object Name -Descending) {
		$state = Read-JsonFile "$($dir.FullName)\state.json"
		if (-not $state) { continue }
		$live = $false
		if ([IO.File]::Exists("$($dir.FullName)\.active")) { try { [IO.File]::Open("$($dir.FullName)\.active", 'Open', 'Read', 'ReadWrite').Dispose() } catch [IO.IOException] { $live = $true } }
		$state.live = $live; $state.folder = $dir.FullName
		[pscustomobject]$state
	}
}

function Show-Gdscript {
	if (-not [IO.File]::Exists("$Project\project.godot")) { Add-Item 'gdscript' $(if ($chosen -contains 'gdscript') { 'wrong project' } else { 'off' }) "no project.godot in $Project"; return }
	$providers = @(Get-Providers $Project | Where-Object { '.gd' -in $_.extensions })
	$found = Resolve-Godot $Godot $Project
	$exe = $found.path
	$runs = Get-DirectGodot $exe
	$idle = Get-IdleMinutes
	$bridges = @(Get-Bridges)
	$mine = @($bridges | Where-Object { $_.project -and $_.project -eq $Project })
	$about = [ordered]@{ provider = "$($providers.id -join ', ')"; scope = "$($providers.scope -join ', ')"; transport = 'stdio to a loopback port of its own editor'; engine = "$exe"; engine_from = $found.from; engine_runs = "$runs"
		engine_version = $(if ($exe) { [System.Diagnostics.FileVersionInfo]::GetVersionInfo($runs).ProductVersion })
		worktree = [IO.File]::Exists("$Project\.git"); idle_minutes = $idle.minutes; running = @($mine | Where-Object live | Select-Object state, port, godot, bridge, engine, idle_minutes) }
	$what = "$($about.provider) ($($about.scope) scope), Godot $($about.engine_version)$(if ($found.from -notin 'GODOT', 'found') { " ($($found.from): $exe)" })$(if ($idle.problem) { ". $($idle.problem)" } elseif ($idle.minutes -ne 30) { ", stops after $($idle.minutes) min without a question" })"
	if (-not $providers) { Add-Item 'gdscript' $(if ($chosen -contains 'gdscript') { 'missing' } else { 'off' }) 'not set up for this folder: -Mode Setup -Feature gdscript' $about; return }
	if ($providers.Count -gt 1) { Add-Item 'gdscript' 'failed' "$($about.provider) all serve .gd files; keep one" $about; return }
	if ($providers[0].id -ne $plugins.gdscript) { Add-Item 'gdscript' 'configured' "$what. Not GodotKit's, so nothing else is known about it" $about; return }
	if (-not $exe) { Add-Item 'gdscript' 'missing' $found.problem $about; return }
	if (-not $providers[0].installed) { Add-Item 'gdscript' 'degraded' "$($plugins.gdscript) is turned on, but not installed for this folder. Run Setup here" $about; return }
	$only = $env:GODOTKIT_LSP_PROJECT
	if ($only -and (Get-RealPath $only) -ne $Project) { Add-Item 'gdscript' 'wrong project' "GODOTKIT_LSP_PROJECT names $only, so files of $Project aren't served" $about; return }
	$native = @(Get-ChildItem -LiteralPath $Project -Recurse -Filter '*.gdextension' -ErrorAction Ignore).Count
	if ($native) { Add-Item 'gdscript' 'degraded' "$what. $native native extension(s): the language server doesn't load them, so it calls their classes unknown. verify.ps1 does load them" $about; return }
	$last = $mine | Select-Object -First 1
	$live = @($mine | Where-Object live)
	if ($live) {
		$first = $live[0]
		$other = @($live | Where-Object { $_.engine -and $_.engine -ne $runs } | Select-Object -First 1)
		$state = if ($first.state -in 'running', 'idle', 'failed', 'missing') { $first.state } else { 'idle' }
		Add-Item 'gdscript' $state "$what; $($live.Count) session(s), $(if ($first.port) { "own editor PID $($first.godot) on 127.0.0.1:$($first.port)" } else { $first.note })$(if ($other) { ". One still runs $($other.engine): start a new session there" })" $about
	} elseif ($last.state -eq 'failed') { Add-Item 'gdscript' 'failed' "$what. The last session ended with: $($last.note). Log: $($last.folder)\bridge.log. -Mode Smoke tries it again" $about }
	else { Add-Item 'gdscript' 'configured' "$what; starts with the first .gd file of a session" $about }
}

function Show-Python {
	$providers = @(Get-Providers $Project | Where-Object { '.py' -in $_.extensions })
	$found = Find-Pyright
	$about = [ordered]@{ provider = "$($providers.id -join ', ')"; scope = "$($providers.scope -join ', ')"; server = "$($found.path)"; version = "$($found.version)"; settings = "$((Get-PyrightSettings).file)" }
	if (-not $providers) { Add-Item 'python' $(if ($chosen -contains 'python') { 'missing' } else { 'off' }) "not set up for this folder: -Mode Setup -Feature python$(if ($found) { " (Pyright $($found.version) is there)" })" $about }
	elseif ($providers.Count -gt 1) { Add-Item 'python' 'failed' "$($about.provider) all serve .py files; keep one" $about }
	elseif (-not $found) { Add-Item 'python' 'missing' "$($about.provider) is on, but there is no pyright-langserver on PATH: -Mode Setup -Feature python" $about }
	elseif (-not $providers[0].installed) { Add-Item 'python' 'degraded' "$($about.provider) is turned on, but not installed for this folder. Run Setup here" $about }
	elseif ($found.path -notlike '*.exe') { Add-Item 'python' 'degraded' "$($found.path) is a script. Whether Claude Code can start one was not verified; -Mode Setup installs a program if this isn't on PATH" $about }
	else { Add-Item 'python' 'configured' "$($about.provider) ($($about.scope) scope), Pyright $($found.version) at $($found.path)" $about }
}

function Show-Blender {
	$was = $ledger.projects[$Project.ToLowerInvariant()].blender
	if (-not $was) { Add-Item 'blender' $(if ($chosen -contains 'blender') { 'missing' } else { 'off' }) 'types not set up for this folder: -Mode Setup -Feature blender'; return }
	$from = if ($was.provider) { $was.provider } else { 'fake-bpy-module' }  # 2.7.1 and older knew no other
	$untyped = @(if ($was.stubs) { Get-Untyped $was.folder })
	$about = [ordered]@{ blender = $was.version; python = $was.python; provider = $from; stubs = $was.stubs; made_for = "$(if ($was.made) { $was.made } elseif ($was.stubs) { $was.series })"
		typing = $(if (-not $was.stubs) { 'untyped' } elseif ($untyped) { 'partial' } else { 'typed' }); untyped = $untyped; folder = $was.folder }
	$found = Find-Blender $Blender
	$link = Get-Link
	$problem = Get-TypingProblem $was
	if (-not $found.path) { Add-Item 'blender' 'missing' $found.problem $about }
	elseif ((Get-EngineId @($found.path)).id -ne $was.id) { Add-Item 'blender' 'degraded' "set up for Blender $($was.version), but now it is $($found.path) ($(Get-BlenderSeries $found.path)). The types may not fit: run Setup again" $about }
	elseif ($link -and $link.target -ne $was.folder) { Add-Item 'blender' 'degraded' "$($link.path) is $($link.kind), not the link to Blender's types. $(if (-not $link.ours) { "$($link.fix), then run" } else { 'Run' }) Setup again" $about }
	elseif (-not $link -or -not (Test-Types $was.folder)) { Add-Item 'blender' 'degraded' "the stubs are gone (.godot was cleared?): run Setup again" $about }
	elseif ($problem) { Add-Item 'blender' 'degraded' $problem $about }
	elseif (-not $was.stubs) { Add-Item 'blender' 'degraded' "Blender $($was.version) with Python $($was.python). $from has no stubs for Blender $($was.series) with this Python, and those of other versions aren't used instead, so bpy is untyped. blender-api.ps1 has its real API. Run Setup again later$(if ($from -eq 'fake-bpy-module') { ", or try -Stubs blender-python-stubs: it is there for more versions, but calls more of what works in Blender an error" } else { ', or with -Stubs fake-bpy-module' })" $about }
	else { Add-Item 'blender' 'configured' "Blender $($was.version) with Python $($was.python): $($was.stubs), made for Blender $($about.made_for)$(if ($untyped) { ". Untyped: $($untyped -join ', ')" })$(if ($from -eq 'blender-python-stubs') { '. It calls some things an error that work in Blender: asset.ps1 and blender-api.ps1 decide' })" $about }
}

function Show-Powershell {
	$module = Find-Analyzer
	if ($module) { Add-Item 'powershell' 'configured' "PSScriptAnalyzer $($module.Version) at $($module.ModuleBase)" @{ version = "$($module.Version)" } }
	else { Add-Item 'powershell' $(if ($chosen -contains 'powershell') { 'missing' } else { 'off' }) 'PSScriptAnalyzer is not installed: -Mode Setup -Feature powershell' }
}

# --- Smoke --------------------------------------------------------------------------------------------------------------

function Test-Step([string]$Name, [bool]$Ok, [string]$Shown) { Add-Item $Name $(if ($Ok) { 'pass' } else { 'failed' }) $Shown }
function Show-Problems($Result) { if (-not $Result) { return 'no answer' }; $text = @($Result.items | ForEach-Object { "$($_.range.start.line + 1): $("$($_.message)".Split("`n")[0])" }); return $(if ($text) { ($text | Select-Object -First 3) -join ' | ' } else { 'no problems' }) }
function Get-ErrorCount($Result) { return @($Result.items | Where-Object { $_.severity -eq 1 }).Count }

function Test-Gdscript([string]$Temp) {
	$game = $Project
	if (-not $given) {
		$game = "$Temp\Smoke G$([char]0xE4)me"  # paths with spaces and more than ASCII are common
		[void][IO.Directory]::CreateDirectory($game)
		[IO.File]::WriteAllText("$game\project.godot", "config_version=5`n`n[application]`n`nconfig/name=`"Smoke`"`nconfig/features=PackedStringArray(`"4.8`")`n")
		[IO.File]::WriteAllText("$game\rules.gd", "class_name SmokeRules`nextends RefCounted`n`nfunc double_it(value: int) -> int:`n`treturn value * 2`n")
		[IO.File]::WriteAllText("$game\main.gd", "extends Node`n`nfunc _ready() -> void:`n`tprint(SmokeRules.new().double_it(4))`n")
	}
	if (-not [IO.File]::Exists("$game\project.godot")) { Add-Item 'gdscript' 'wrong project' "no project.godot in $game"; return }
	$engine = Resolve-Godot $Godot (Get-RealPath $game)
	if (-not $engine.path) { Add-Item 'gdscript' $(if ($engine.from -eq 'found') { 'skipped' } else { 'missing' }) $engine.problem; return }
	$file = if (-not $given) { "$game\main.gd" } else {
		Get-ChildItem -LiteralPath $game -Recurse -Filter '*.gd' | Where-Object { $_.FullName.Substring($game.Length) -notmatch '\\(\.[^\\]+|addons|android)\\' -and $_.Length -lt 200KB } | Sort-Object Length -Descending | Select-Object -First 1 -ExpandProperty FullName
	}
	if (-not $file) { Add-Item 'gdscript' 'skipped' "$game has no .gd file yet"; return }
	$short = $file.Substring($game.Length + 1)
	$text = [IO.File]::ReadAllText($file)
	$arguments = @('-NoProfile', '-NonInteractive', '-File', "$kit\scripts\gdscript-lsp.ps1") + @(if ($Godot) { '-Godot'; $Godot })
	$client = Start-LspClient (Get-Process -Id $PID).Path $arguments $game @{ GODOTKIT_LSP_PROJECT = '' }
	try {
		$clock = [System.Diagnostics.Stopwatch]::StartNew()
		$before = Update-LspFile $client $file $text 'gdscript' 180
		$ran = "$((Get-Bridges | Where-Object bridge -eq $client.process.Id | Select-Object -First 1).engine)"
		$usual = if ($Godot -and $given) { Get-DirectGodot (Resolve-Godot '' $Project).path }
		Test-Step 'gdscript: start' ([bool]$before) "$short checked after $([math]::Round($clock.Elapsed.TotalSeconds, 1))s by $(if ($ran) { $ran } else { 'no Godot' })$(if ($usual -and $usual -ne $ran) { ", but sessions in this game use $usual (Setup with -Godot changes that)" }): $(Show-Problems $before)"
		if (-not $before) { return }
		$broken = Update-LspFile $client $file "$text`nvar godotkit_smoke: int = `"text`"`n" 'gdscript' 20
		Test-Step 'gdscript: an error is found' ((Get-ErrorCount $broken) -gt (Get-ErrorCount $before)) (Show-Problems $broken)
		$fixed = Update-LspFile $client $file $text 'gdscript' 20
		Test-Step 'gdscript: and gone when fixed' ($fixed -and (Get-ErrorCount $fixed) -eq (Get-ErrorCount $before)) (Show-Problems $fixed)
		$where = @{ textDocument = @{ uri = ConvertTo-FileUri $file } }
		$symbols = Invoke-Lsp $client 'textDocument/documentSymbol' $where 20
		Test-Step 'gdscript: symbols' ([bool]@($symbols.result).Count) "$(@($symbols.result | ForEach-Object { $_.children }).Count) in $short"
		if ($given) { Add-Item 'gdscript: definition in another file' 'skipped' 'tried without -Project, in a game made for it' }
		else {
			$where.position = @{ line = 3; character = 27 }
			$found = @((Invoke-Lsp $client 'textDocument/definition' $where 20).result)
			Test-Step 'gdscript: definition in another file' ($found -and (Get-RealPath (ConvertFrom-FileUri $found[0].uri)) -eq (Get-RealPath "$game\rules.gd") -and $found[0].range.start.line -eq 3) "$($found[0].uri) line $($found[0].range.start.line + 1)"
		}
	} finally { $ended = Stop-LspClient $client }
	Test-Step 'gdscript: end' $ended 'the editor it started has ended with it'
}

function Test-Python([string]$Temp) {
	$found = Find-Pyright
	if (-not $found) { Add-Item 'python' 'skipped' 'Pyright is not installed'; return }
	[void][IO.Directory]::CreateDirectory("$Temp\py")
	$client = Start-LspClient $found.path @('--stdio') "$Temp\py"
	try {
		$file = "$Temp\py\x.py"
		$broken = Update-LspFile $client $file "def f(n: int) -> int:`n    return n`n`nf(`"text`")`n" 'python' 40
		Test-Step 'python: an error is found' ((Get-ErrorCount $broken) -eq 1) (Show-Problems $broken)
		$fixed = Update-LspFile $client $file "def f(n: int) -> int:`n    return n`n`nf(3)`n" 'python' 20
		Test-Step 'python: and gone when fixed' ($fixed -and -not (Get-ErrorCount $fixed)) (Show-Problems $fixed)
	} finally { [void](Stop-LspClient $client) }
}

function Test-Blender([string]$Temp) {
	$was = $ledger.projects[$Project.ToLowerInvariant()].blender
	$found = Find-Pyright
	if (-not $was -or -not $found) { Add-Item 'blender' 'skipped' "types are not set up for $Project"; return }
	$now = Find-Blender $Blender
	if (-not $now.path -or (Get-EngineId @($now.path)).id -ne $was.id) { Add-Item 'blender' 'failed' 'the installed Blender is not the one that Setup saw. Run Setup again'; return }
	$from = if ($was.provider) { $was.provider } else { 'fake-bpy-module' }
	# With the project's own settings and link, but the text only in memory
	$client = Start-LspClient $found.path @('--stdio') $Project
	try {
		$file = "$Project\godotkit_smoke.py"
		$good = "import bpy`n`nmesh = bpy.data.meshes.new(`"x`")`nthing = bpy.data.objects.new(`"x`", mesh)`nthing.location.x = 1.0`n"
		$fine = Update-LspFile $client $file $good 'python' 60
		Test-Step 'blender: right use of bpy' ($fine -and -not $fine.items) "$(Show-Problems $fine), with $(if ($was.stubs) { $was.stubs } else { "no stubs from $from" })"
		if ($was.stubs -and $from -eq 'blender-python-stubs') {
			$mesh = Update-LspFile $client $file "import addon_utils`nimport bmesh`nfrom bmesh.types import BMVert`n${good}bm = bmesh.new()`nbm.from_mesh(mesh)`nfor v in bm.verts:`n    v.co.x += 1.0`nmade = bmesh.ops.create_cube(bm, size=1.0)[`"verts`"]`nprint(addon_utils, BMVert, made)`n" 'python' 20
			Test-Step 'blender: right use of bmesh' ($mesh -and -not $mesh.items) (Show-Problems $mesh)
		}
		if ($was.stubs) {
			$broken = Update-LspFile $client $file "${good}thing.locationn = 1.0`n" 'python' 20
			Test-Step 'blender: a wrong attribute is found' ((Get-ErrorCount $broken) -eq 1) (Show-Problems $broken)
			$fixed = Update-LspFile $client $file $good 'python' 20
			Test-Step 'blender: and gone when fixed' ($fixed -and -not $fixed.items) (Show-Problems $fixed)
		} else { Add-Item 'blender: a wrong attribute is found' 'skipped' "no stubs for Blender $($was.series)" }
	} finally { [void](Stop-LspClient $client) }
	try { $facts = Get-BlenderFacts $now.path; Test-Step 'blender: still uses its own bpy' ((Test-Inside $facts.bpy (Split-Path $now.path)) -and ($facts.version -join '.') -eq $was.version) $facts.bpy } catch { Test-Step 'blender: still uses its own bpy' $false $_.Exception.Message }
}

function Test-Powershell {
	$module = Find-Analyzer
	if (-not $module) { Add-Item 'powershell' 'skipped' 'PSScriptAnalyzer is not installed'; return }
	Import-Module $module.Path
	$bad = @(Invoke-ScriptAnalyzer -ScriptDefinition 'Invoke-Expression $args[0]').RuleName
	Test-Step 'powershell: a known violation is found' ($bad -contains 'PSAvoidUsingInvokeExpression') "$($bad -join ', ')"
	$good = @(Invoke-ScriptAnalyzer -ScriptDefinition "Get-ChildItem -Path 'x'").RuleName
	Test-Step 'powershell: and nothing in clean code' (-not $good) "$(if ($good) { $good -join ', ' } else { 'no findings' })"
}

# --- Lint ---------------------------------------------------------------------------------------------------------------

function Invoke-Lint {
	$module = Find-Analyzer
	if (-not $module) { Stop-Setup 'PSScriptAnalyzer is not installed, so nothing was checked: -Mode Setup -Feature powershell' }
	# Through a process of its own: Git writes UTF-8, and the console's code page would spoil names that aren't ASCII
	function Read-Git([string[]]$Arguments, [string]$In = $top, [switch]$Try) {
		$psi = [System.Diagnostics.ProcessStartInfo]::new((Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source)
		foreach ($argument in @('-C', $In) + $Arguments) { $psi.ArgumentList.Add($argument) }
		$psi.RedirectStandardOutput = $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false; $psi.StandardOutputEncoding = $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
		$git = [System.Diagnostics.Process]::Start($psi)
		$notes = $git.StandardError.ReadToEndAsync()  # about line ends, mostly
		$text = $git.StandardOutput.ReadToEnd(); $git.WaitForExit()
		if ($git.ExitCode) { if ($Try) { return }; Stop-Setup "git $($Arguments -join ' '): $($notes.Result)" }
		return $text.Split([char]0, [StringSplitOptions]::RemoveEmptyEntries)
	}
	$top = "$(Read-Git 'rev-parse', '--show-toplevel' $Project -Try)".Trim().Replace('/', '\')
	if (-not $top) { Stop-Setup "$Project is not in a Git repository" }
	$committed = Read-Git 'rev-parse', '--verify', '-q', 'HEAD' -Try
	$names = if ($Full -or -not $committed) { Read-Git 'ls-files', '-z', '--cached', '--others', '--exclude-standard' }
	else { @(Read-Git 'diff', '--name-only', '-z', '--diff-filter=d', 'HEAD') + @(Read-Git 'ls-files', '-z', '--others', '--exclude-standard') }
	$files = @($names | Where-Object { $_ -match '\.(ps1|psm1|psd1)$' } | Select-Object -Unique | Where-Object { [IO.File]::Exists("$top\$_") })
	$scope = if ($Full) { 'in the repository' } else { 'changed' }
	if (-not $files) { Add-Item 'lint' 'clean' "no PowerShell files $scope"; return }
	$settings = "$top\PSScriptAnalyzerSettings.psd1"
	$with = @{}
	if ([IO.File]::Exists($settings)) { $with.Settings = $settings } else { $with.Severity = 'ParseError', 'Error', 'Warning' }
	# One after the other: the analyzer isn't made for several threads, and fails at random with them
	Import-Module $module.Path
	$found = @(foreach ($name in $files) {
			try { Invoke-ScriptAnalyzer -Path ([WildcardPattern]::Escape("$top\$name")) @with -ErrorAction Stop | ForEach-Object { [pscustomobject]@{ file = $name; line = [int]$_.Line; severity = "$($_.Severity)"; rule = $_.RuleName; message = $_.Message } } }
			catch { [pscustomobject]@{ file = $name; line = 0; severity = 'Error'; rule = 'AnalyzerFailed'; message = $_.Exception.Message } }
		})
	# One line for each rule in a file: rules about style tend to repeat
	foreach ($group in $found | Group-Object file, rule | Sort-Object { $_.Group[0].severity -notmatch 'Error' }, Name) {
		$one = $group.Group[0]
		$lines = @($group.Group.line | Sort-Object -Unique)
		Add-Item "$($one.file):$(($lines | Select-Object -First 8) -join ',')$(if ($lines.Count -gt 8) { ',...' })" $(if ($one.severity -match 'Error') { 'error' } else { $one.severity.ToLowerInvariant() }) "$($one.rule): $($one.message.Split("`n")[0])" @{ file = $one.file; lines = $lines; rule = $one.rule }
	}
	$errors = @($found | Where-Object severity -match 'Error').Count
	Add-Item 'lint' $(if ($errors) { 'failed' } elseif ($found) { 'warnings' } else { 'clean' }) "$($files.Count) file(s) ${scope}: $errors error(s), $($found.Count - $errors) other(s)$(if ($with.Settings) { ', with PSScriptAnalyzerSettings.psd1' })"
}

# --- Remove -------------------------------------------------------------------------------------------------------------

function Remove-Plugin([string]$Name) {
	$entry = $ledger.projects[$Project.ToLowerInvariant()]
	if (-not $entry -or -not $entry[$Name]) { Add-Item $Name 'off' 'nothing here that Setup turned on'; return }
	$done = Invoke-Claude @('plugin', 'uninstall', $plugins[$Name], '--scope', 'local') $Project
	if (-not $done.ok -and @(Get-Providers $Project | Where-Object { $_.id -eq $plugins[$Name] -and $_.scope -eq 'local' })) { Add-Item $Name 'failed' "claude plugin uninstall: $($done.said)"; return }
	$entry.Remove($Name)
	$file = "$Project\.claude\settings.local.json"
	$settings = Read-JsonFile $file
	if ($settings) {
		$before = ConvertTo-Json $settings -Depth 32
		if ($settings.enabledPlugins) { $settings.enabledPlugins.Remove($plugins[$Name]); if (-not $settings.enabledPlugins.Count) { $settings.Remove('enabledPlugins') } }
		if ($entry.marketplace -and $Name -eq 'gdscript' -and $settings.extraKnownMarketplaces) {
			# Not if the user has made it another one since. 2.7.0 and older only wrote down that there is one.
			if ("$($settings.extraKnownMarketplaces.godotkit.source.path)" -eq $(if ($entry.marketplace -is [string]) { $entry.marketplace } else { $kit })) { $settings.extraKnownMarketplaces.Remove('godotkit') }
			if (-not $settings.extraKnownMarketplaces.Count) { $settings.Remove('extraKnownMarketplaces') }
			$entry.Remove('marketplace')
		}
		if (-not $settings.Count -and -not $entry.localSettings) { Remove-Item -LiteralPath $file }
		elseif ((ConvertTo-Json $settings -Depth 32) -ne $before) { [IO.File]::WriteAllText($file, (ConvertTo-Json $settings -Depth 32) + "`n") }
	}
	Save-Ledger
	Add-Item $Name 'removed' "$($plugins[$Name]) is off for this folder"
}

function Remove-Feature([string]$Name) {
	$entry = $ledger.projects[$Project.ToLowerInvariant()]
	switch ($Name) {
		'gdscript' {
			Remove-Plugin 'gdscript'
			# Not if that failed: a plugin that is still on would go on with another Godot
			if ($entry.godot -and $items[-1].state -ne 'failed') { $entry.Remove('godot'); Save-Ledger; Add-Item 'godot' 'removed' 'this game uses the usual one again' }
		}
		'python' {
			Remove-Plugin 'python'
			if ($entry.pyright) { $entry.Remove('pyright'); Save-Ledger }
			$users = @($ledger.projects.Values | Where-Object { $_.python -or $_.pyright -or $_.blender }).Count
			if ($ledger.tools.pyright -and -not $users) {
				$said = @(& uv tool uninstall pyright 2>&1 | ForEach-Object { "$_" }) -join ' '
				if ($LASTEXITCODE -and $said -notmatch 'not installed') { Add-Item 'pyright' 'failed' "uv tool uninstall: $said"; return }
				$ledger.tools.Remove('pyright')
				Save-Ledger
				Add-Item 'pyright' 'removed' 'uninstalled; no other folder used it'
			} elseif ($ledger.tools.pyright) { Add-Item 'pyright' 'kept' "$users folder(s) still use it" } else { Add-Item 'pyright' 'kept' 'not installed by Setup' }
		}
		'blender' {
			if (-not $entry.blender -and -not $entry.link) { Add-Item 'blender' 'off' 'nothing here that Setup did'; return }
			$link = Get-Link
			if ($link -and $link.ours) { Remove-Link } elseif ($link) { Add-Item 'typings link' 'kept' "$($link.path) is $($link.kind), and nothing shows that Setup made it. $($link.fix)." }
			$file = "$Project\pyproject.toml"
			if ($entry.settingsHash -and [IO.File]::Exists($file)) {
				if ((Get-FileHash -LiteralPath $file).Hash -eq $entry.settingsHash) { Remove-Item -LiteralPath $file } else { Add-Item 'pyproject.toml' 'kept' 'changed since Setup wrote it' }
			}
			$folder = $entry.blender.folder
			$entry.Remove('blender'); $entry.Remove('settingsHash'); $entry.Remove('link')
			$why = Remove-Stubs $folder
			if ($why) { Add-Item 'types' 'kept' "$folder stays: $why. Delete it yourself if you don't need it" }
			Save-Ledger
			Add-Item 'blender' 'removed' 'types, link and settings of this folder. Blender and Pyright stay'
		}
		'powershell' {
			if (-not $ledger.tools.analyzer) { Add-Item 'powershell' 'kept' 'PSScriptAnalyzer was not installed by Setup'; return }
			try { Uninstall-PSResource PSScriptAnalyzer -Version $ledger.tools.analyzer -Scope CurrentUser } catch { Add-Item 'powershell' 'failed' $_.Exception.Message; return }
			$ledger.tools.Remove('analyzer')
			Save-Ledger
			Add-Item 'powershell' 'removed' 'PSScriptAnalyzer uninstalled'
		}
	}
	if ($entry -and -not ($entry.Keys | Where-Object { $_ -notin 'folder', 'localSettings' })) { $ledger.projects.Remove($Project.ToLowerInvariant()); Save-Ledger }
}

# --- Start --------------------------------------------------------------------------------------------------------------

$chosen = @($Feature | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ } | Select-Object -Unique)
$unknown = @($chosen | Where-Object { $_ -notin $features })
if ($unknown) { Stop-Setup "no feature '$($unknown -join ', ')'. There are $($features -join ', ')." }
if ($Mode -in 'Setup', 'Remove' -and -not $chosen) { Stop-Setup "say which: -Feature $($features -join ', ')" }
$given = [bool]$Project
if (-not $given) { $Project = $kit }
if (-not (Test-Path -LiteralPath $Project -PathType Container)) { Stop-Setup "no folder $Project" }
$Project = Get-RealPath (Resolve-Path -LiteralPath $Project).ProviderPath
if ($Mode -eq 'Lint') { Invoke-Lint; Stop-Mode (Get-Verdict @()) }
if ($Mode -in 'Setup', 'Remove' -and 'gdscript' -in $chosen) {
	if (-not $given) { Stop-Setup 'gdscript is set up per game: pass -Project <game>.' }
	if (-not [IO.File]::Exists("$Project\project.godot")) { Stop-Setup "no project.godot in $Project" }
	if ($Mode -eq 'Setup' -and (Test-Inside $Project $kit)) { Stop-Setup "$Project is part of GodotKit, not a game." }
}

if ($Stubs -and ($Mode -ne 'Setup' -or 'blender' -notin $chosen)) { Stop-Setup '-Stubs is only for -Mode Setup -Feature blender.' }

$all = -not $chosen
try {
	if ($Mode -in 'Setup', 'Remove') { Open-Gate }
	$ledger = Read-Ledger
	switch ($Mode) {
		'Setup' {
			if ('gdscript' -in $chosen) {
				if ($Godot -eq 'default') {
					$Godot = ''
					if ((Get-Entry $Project).godot) { (Get-Entry $Project).Remove('godot'); Save-Ledger; Add-Item 'godot' 'configured' 'this game uses the usual one again, from the next session on' }
				}
				$engine = Resolve-Godot $Godot $Project
				if ($engine.path) { Add-Plugin 'gdscript' '.gd' } else { Add-Item 'gdscript' 'missing' $engine.problem }
				if ($Godot -and $engine.path -and $items[-1].state -eq 'configured') {
					(Get-Entry $Project).godot = $engine.path
					Save-Ledger
					Add-Item 'godot' 'configured' "this game uses $($engine.path) for code intelligence on this PC, from the next session on. -Godot default takes that back"
				}
			}
			if ('python' -in $chosen -or 'blender' -in $chosen) {
				$ready = $false
				Add-Pyright | ForEach-Object { if ($_ -is [bool]) { $ready = $_ } else { $_ } }
				if ($ready) {
					Add-Plugin 'python' '.py'
					# Also where the plugin was on already, so that a Remove elsewhere doesn't take Pyright away from here
					if ($ledger.tools.pyright -and $items[-1].state -eq 'configured' -and -not (Get-Entry $Project).python -and -not (Get-Entry $Project).pyright) { (Get-Entry $Project).pyright = $true; Save-Ledger }
				}
				if ('blender' -in $chosen) { Add-BlenderTypes }
			}
			if ('powershell' -in $chosen) {
				if (-not (Find-Analyzer)) {
					try {
						Install-PSResource PSScriptAnalyzer -Version $analyzerVersion -Repository PSGallery -Scope CurrentUser -TrustRepository -AuthenticodeCheck -Quiet
						$ledger.tools.analyzer = $analyzerVersion
						Save-Ledger
					} catch { Add-Item 'powershell' 'failed' "Install-PSResource: $($_.Exception.Message)" }
				}
				if ($items.name -notcontains 'powershell') { Show-Powershell }
			}
			Stop-Mode (Get-Verdict @('degraded'))
		}
		'Doctor' {
			$claude = Get-Command claude -CommandType Application -ErrorAction Ignore | Select-Object -First 1
			if (-not $Json) { Write-Output "$Project$(if ([IO.File]::Exists("$Project\.git")) { ' (worktree)' })" }
			Add-Item 'claude' $(if ($claude) { 'configured' } else { 'missing' }) $(if ($claude) { "$([System.Diagnostics.FileVersionInfo]::GetVersionInfo($claude.Source).ProductVersion) at $($claude.Source)".Trim() } else { 'not on PATH' })
			if ($all -or 'gdscript' -in $chosen) { Show-Gdscript }
			if ($all -or 'python' -in $chosen) { Show-Python }
			if ($all -or 'blender' -in $chosen) { Show-Blender }
			if ($all -or 'powershell' -in $chosen) { Show-Powershell }
			Stop-Mode (Get-Verdict @('degraded'))
		}
		'Smoke' {
			$temp = [IO.Directory]::CreateTempSubdirectory('godotkit-smoke-').FullName
			try {
				if ($all -or 'gdscript' -in $chosen) { if ($given -or $all -or 'gdscript' -in $chosen) { Test-Gdscript $temp } }
				if ($all -or 'python' -in $chosen) { Test-Python $temp }
				if ($all -or 'blender' -in $chosen) { Test-Blender $temp }
				if ($all -or 'powershell' -in $chosen) { Test-Powershell }
			} finally { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction Ignore }
			Stop-Mode (Get-Verdict @('skipped'))
		}
		'Remove' { foreach ($name in 'gdscript', 'blender', 'python', 'powershell') { if ($name -in $chosen) { Remove-Feature $name } }; Stop-Mode (Get-Verdict @()) }
	}
} finally { Close-Gate }
