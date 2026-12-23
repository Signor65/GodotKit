#Requires -Version 7.5
<#
.SYNOPSIS
  Add the Hi-Godot MCP server (github.com/hi-godot/godot-ai) to one Godot project, or report its state.
.DESCRIPTION
  Safe to run again: each step is skipped when it is already done.
    1. Addon: downloads the pinned release, checks its RSA signature and every file, copies it to addons/godot_ai.
    2. Enables it in project.godot. On its first start the editor adds the _mcp_game_helper autoload.
    3. Claude Code: registers "godot-ai" at local scope, so only this folder loads it. An existing entry is left alone.
       Run from inside a Claude Code session, it prints the command instead, so that you can see and approve it.
    4. Telemetry: off in the registered command and in Godot's editor settings (per user, all projects; only when Godot is closed).
  Holds no credentials: the server makes new ones at every start, under %LOCALAPPDATA%\godot-ai.
  Don't use the addon's own Configure button for Claude Code: it removes this entry from every scope and can write a new one elsewhere.
  Exit codes: 0 done or ready, 1 something is missing, 2 could not run.
.EXAMPLE
  pwsh -File mcp-setup.ps1 -Project C:\Dev\MyGame
  pwsh -File mcp-setup.ps1 -Project C:\Dev\MyGame -Status
#>
param(
	[string]$Project = '.',
	[string]$Version = '4.6.2',
	[switch]$Status
)

$ErrorActionPreference = 'Stop'
$server = 'godot-ai'
$minUv = [version]'0.9.25'
$pluginPath = 'res://addons/godot_ai/plugin.cfg'
# From the addon's own utils/update_manager.gd. SHA-256 fingerprint, also published in its docs/releasing.md:
# 84ebbd811f3a12c09ff4e236bbbbb9310fc23e03fcfc3717ba546747d0d21072
$publicKey = @"
-----BEGIN PUBLIC KEY-----
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAr4OmbONFTONGFcXSUQ2p
e54YaUhWDA75wxeDWhOc476vsdo53YnXEFT7EPr2hUKqeNxv++LqKOkFuAsxSNZy
wBe6P1tmQA4Og6Ezv4CGnZdEj1uhlDJFK9ShQ29oWfC6bf/84625SvvBxZos2Br9
yPKl7h5wzqDoeUSpv+f0ynTiC0i/HAUo/NQBlkgGwkomK2Fr3pP1VDxxq2xvgHSk
lU6Qcomr9WjJxI+HkDN5tRPPn0pDrg6YFx2J18OfD8KIa/kMGxuXOcHlPyRYpjyu
qTtg2oL0NyUIG+1TmJ3DcN4GlKC55eOrkfJ04vudS5pxdnUIFRmkGBXZLdaetoPc
ixtlD4w6gi8KIH1CTG+/TtHP1KVdOogCWDcjRCAmMJPFZe6eEKXmGQUZDb9wfnbx
h++XiVe5tq83BTLWmaFTy+fZbNo12uhNCNS1LJ42/yj+S1xvo0yMbkkNr1hIYk0P
584XnBQeBSVJDf3667NZXaxnWv94K9zbb+1OvOvPwhbOdgi2Ymcw5QEOQIavtg86
XLLcWzG+SJsycz1imikjv6sStWh8WHneKSTMq6A7V6PBj7oJyEJp10696BDw287k
YlH+9VGqowPEMXpWX57wOBKiWb4K1kw1LfxjT8W1e/pcX9pJqiv0DkjTXUxo9CDG
1X1+ZXBBR3MkGuFAOCjy0x8CAwEAAQ==
-----END PUBLIC KEY-----
"@

function Stop-Setup([string]$Message) { Write-Output "STOPPED: $Message"; exit 2 }

if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) { Stop-Setup "no project.godot in $Project" }
$Project = (Resolve-Path -LiteralPath $Project).Path.TrimEnd('\')
$projectFile = Join-Path $Project 'project.godot'
$cfg = Join-Path $Project 'addons\godot_ai\plugin.cfg'

function Get-AddonValue([string]$Key) {
	if ((Test-Path -LiteralPath $cfg) -and (Get-Content -LiteralPath $cfg -Raw) -match "(?m)^$Key=`"(.*)`"") { return $Matches[1] }
	return ''
}
function Test-AddonEnabled { return (Get-Content -LiteralPath $projectFile -Raw) -match [regex]::Escape($pluginPath) }
function Get-Registration {
	Push-Location -LiteralPath $Project
	try { $text = (& claude mcp get $server 2>&1 | Out-String) } finally { Pop-Location }
	if ($LASTEXITCODE -ne 0) { return $null }
	return [pscustomobject]@{
		Scope = if ($text -match 'Scope:\s*(\w+)') { $Matches[1] } else { 'unknown' }
		Version = if ($text -match 'godot-ai==([\w.]+)') { $Matches[1] } else { 'unknown' }
	}
}
# The MCP server's own process is called godot-ai.
function Test-GodotRunning { return [bool](Get-Process | Where-Object Name -match '^godot(?!-ai)') }

$uv = Get-Command uvx -CommandType Application -ErrorAction Ignore | Select-Object -First 1
if (-not $uv) { Stop-Setup 'uv is not installed. Install it with: winget install astral-sh.uv' }
if ((& $uv.Source --version) -match '(\d+\.\d+\.\d+)' -and [version]$Matches[1] -lt $minUv) { Stop-Setup "uv $($Matches[1]) is older than $minUv. Update it with: winget upgrade astral-sh.uv" }
if (-not (Get-Command claude -ErrorAction Ignore)) { Stop-Setup 'the claude command is not on PATH' }

if (-not $Status) {
	# 1. Addon
	$installed = Get-AddonValue 'version'
	if ($installed) {
		Write-Output "Addon: $installed already there, not changed"
	} else {
		$temp = Join-Path ([IO.Path]::GetTempPath()) "godot-ai-$([guid]::NewGuid().ToString('N'))"
		New-Item -ItemType Directory -Path $temp | Out-Null
		try {
			$names = 'godot-ai-v4-plugin.zip', 'godot-ai-v4-plugin.manifest.json', 'godot-ai-v4-plugin.manifest.sig'
			$ProgressPreference = 'SilentlyContinue'
			foreach ($name in $names) { Invoke-WebRequest "https://github.com/hi-godot/godot-ai/releases/download/v$Version/$name" -OutFile (Join-Path $temp $name) }
			$zip, $manifestFile, $signature = $names | ForEach-Object { Join-Path $temp $_ }

			$rsa = [Security.Cryptography.RSA]::Create()
			$rsa.ImportFromPem($publicKey)
			$signed = $rsa.VerifyData([IO.File]::ReadAllBytes($manifestFile), [IO.File]::ReadAllBytes($signature),
				[Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
			if (-not $signed) { Stop-Setup 'the release signature is not valid. Nothing was installed.' }
			$manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
			if ($manifest.version -ne $Version -or (Get-FileHash -LiteralPath $zip).Hash -ne $manifest.asset.sha256) { Stop-Setup 'the archive does not match its signed manifest. Nothing was installed.' }

			$tree = Join-Path $temp 'tree'
			Expand-Archive -LiteralPath $zip -DestinationPath $tree
			$bad = @($manifest.inventory | Where-Object { (Get-FileHash -LiteralPath (Join-Path $tree $_.path)).Hash -ne $_.sha256 })
			$count = @(Get-ChildItem -LiteralPath $tree -Recurse -File -Force).Count
			if ($bad -or $count -ne $manifest.inventory.Count) { Stop-Setup 'the files do not match the signed list. Nothing was installed.' }

			New-Item -ItemType Directory -Force -Path (Join-Path $Project 'addons') | Out-Null
			Copy-Item -LiteralPath (Join-Path $tree 'addons\godot_ai') -Destination (Join-Path $Project 'addons') -Recurse
			Write-Output "Addon: installed $Version, signature and $count files verified"
		} finally { Remove-Item -LiteralPath $temp -Recurse -Force }
	}
	$installed = Get-AddonValue 'version'

	# 2. Enable
	if (Test-AddonEnabled) {
		Write-Output 'Enabled: already'
	} else {
		$text = [IO.File]::ReadAllText($projectFile)
		$eol = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
		if ($text -match '(?m)^enabled=PackedStringArray\((.*?)\)') {
			$list = if ($Matches[1].Trim()) { "$($Matches[1]), `"$pluginPath`"" } else { "`"$pluginPath`"" }
			$text = $text.Replace($Matches[0], "enabled=PackedStringArray($list)")
		} else {
			$text = $text.TrimEnd() + "$eol$eol[editor_plugins]$eol${eol}enabled=PackedStringArray(`"$pluginPath`")$eol"
		}
		[IO.File]::WriteAllText($projectFile, $text)
		Write-Output 'Enabled: added to project.godot'
	}

	# 3. Claude Code. Same launch arguments as the addon generates (utils/uv_resolution_policy.gd), default ports.
	$launch = @('--isolated', '--no-config', '--no-env-file', '--no-sources', '--no-build', '--index-strategy', 'first-index',
		'--keyring-provider', 'disabled', '--exclude-newer', (Get-AddonValue 'dependency_cutoff'), '--exclude-newer-package', 'godot-ai=false',
		'--python', (Get-AddonValue 'python_request'), '--index', 'https://pypi.org/simple', '--default-index', 'https://pypi.org/simple',
		'--find-links', 'https://pypi.org/simple/godot-ai/', '--link-mode', 'copy', '--from', "godot-ai==$installed", 'godot-ai')
	$entry = Get-Registration
	if ($entry) {
		Write-Output "Claude Code: already registered ($($entry.Scope) scope, server $($entry.Version)), not changed"
		if ($entry.Version -ne $installed) {
			Write-Output "  The addon is $installed. To match them: claude mcp remove --scope $($entry.Scope.ToLower()) $server, then run this again."
		}
	} else {
		Write-Output 'Claude Code: fetching the server (the first time downloads Python packages)...'
		& $uv.Source @launch --version
		if ($LASTEXITCODE -ne 0) { Stop-Setup 'the server could not be fetched with uvx' }
		$launch += 'attach', '--port', '8642', '--ws-port', '9500', '--disable-telemetry'
		if ($env:CLAUDECODE) {
			# Inside a session, Claude Code wants the server visible in its own permission prompt, so don't register from a script.
			$quoted = $launch | ForEach-Object { if ($_ -match '[^\w./:=-]') { "'$_'" } else { $_ } }
			Write-Output 'Claude Code: not registered yet. Run this as its own command in the project folder:'
			Write-Output "  claude mcp add --scope local $server -- '$($uv.Source)' $($quoted -join ' ')"
		} else {
			$json = @{ type = 'stdio'; command = $uv.Source; args = $launch } | ConvertTo-Json -Compress
			Push-Location -LiteralPath $Project
			try { $json | & claude mcp add-json --scope local $server - } finally { Pop-Location }
			if ($LASTEXITCODE -ne 0) { Stop-Setup 'claude mcp add-json failed' }
		}
	}

	# 4. Godot's editor settings, which an open editor would overwrite
	$settingsFile = Get-ChildItem (Join-Path $env:APPDATA 'Godot\editor_settings-4.*.tres') -ErrorAction Ignore | Sort-Object LastWriteTime | Select-Object -Last 1
	if ($settingsFile) {
		$text = [IO.File]::ReadAllText($settingsFile.FullName)
		$want = [ordered]@{ 'godot_ai/telemetry_enabled' = 'false'; 'godot_ai/mcp_client_scope' = '"local"' }
		$changed = $false
		foreach ($key in $want.Keys) {
			$line = "$key = $($want[$key])"
			if ($text -match "(?m)^$([regex]::Escape($line))\r?$") { continue }
			$changed = $true
			# The addon registers its defaults (telemetry on, scope user) at its first start, so replace a line that is already there.
			$pattern = "(?m)^$([regex]::Escape($key)) = .*$"
			$text = if ($text -match $pattern) { $text -replace $pattern, $line } else { $text -replace '(?m)^\[resource\]\r?$', "`$0`n$line" }
		}
		if (-not $changed) { Write-Output 'Editor settings: already set' }
		elseif (Test-GodotRunning) { Write-Output 'Editor settings: Godot is open and would overwrite them. Close it and run this again, or turn telemetry off in the Godot AI dock.' }
		else {
			[IO.File]::WriteAllText($settingsFile.FullName, $text)
			Write-Output "Editor settings: telemetry off, client scope local ($($settingsFile.Name))"
		}
	}
	Write-Output ''
}

# State
$missing = 0
function Write-State([bool]$Ok, [string]$Name, [string]$Detail, [bool]$Required = $true) {
	if (-not $Ok -and $Required) { $script:missing++ }
	Write-Output ('{0,-8} {1}: {2}' -f $(if ($Ok) { 'OK' } elseif ($Required) { 'MISSING' } else { 'NO' }), $Name, $Detail)
}
$addon = Get-AddonValue 'version'
Write-State ([bool]$addon) 'Addon' $(if ($addon) { $addon } else { 'not in addons/godot_ai' })
Write-State (Test-AddonEnabled) 'Enabled' 'in project.godot'
$entry = Get-Registration
Write-State ([bool]$entry) 'Registered' $(if ($entry) { "$($entry.Scope) scope, server $($entry.Version)" } else { "claude mcp get $server finds nothing in this folder" })
$editors = @(Get-CimInstance Win32_Process -Filter "Name LIKE 'Godot%'" | Where-Object { $_.CommandLine -match '--editor|\s-e\s' -and $_.CommandLine.Replace('\', '/').Contains($Project.Replace('\', '/')) })
Write-State ([bool]$editors) 'Editor open' $(if ($editors) { "PID $($editors.ProcessId -join ', ')" } else { 'not with this project' }) $false
$port = Get-NetTCPConnection -State Listen -LocalPort 8642 -ErrorAction Ignore | Select-Object -First 1
Write-State ([bool]$port) 'Server running' $(if ($port) { "port 8642, PID $($port.OwningProcess)" } else { 'starts with the editor or a Claude Code session' }) $false
Write-Output 'Whether Claude is connected to the right editor shows only in a session: session_manage(op="list").'
if ($missing) { exit 1 }
exit 0
