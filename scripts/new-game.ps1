<#
.SYNOPSIS
  Creates a new Godot game from templates/game-project. Offline: it only writes the new folder.
.DESCRIPTION
  -Template    2d-portrait (default, 720x1280), 2d-landscape (1280x720) or 3d-mobile (1280x720 with a lit starter scene).
               All three share templates/game-project; the differences are the $templates table below and templates/overlays.
  -Project     a folder that doesn't exist yet, or an empty one. Anything else is refused and left alone.
  -Name        shown to players. Default: the folder's name.
  -PackageId   Android package name, such as com.yourname.mygame. One per game, and final once published.
  Optional extras, each run after the game is complete. If one fails, the game stays and the command to repeat is shown.
  -Git         git init
  -Plugin      add the GodotKit skills to this game (claude plugin, project scope)
  -DevTools    add the in-game development tools: tuning, scenarios, capture and replay (devtools.ps1). Release exports leave them out.
  -Intelligence  let Claude look up definitions, references and errors through Godot's own language server (intelligence.ps1). Works offline too.
  -Editor      connect Claude to the open Godot editor (mcp-setup.ps1). Close Godot first, and use a normal terminal.
  Exit codes: 0 done, 1 the game is there but an extra failed, 2 nothing was created.
.EXAMPLE
  pwsh -File new-game.ps1 -Project 'C:\Dev\My Game' -Name 'My Game' -PackageId com.yourname.mygame
  pwsh -File new-game.ps1 -Project C:\Dev\Racer -PackageId com.yourname.racer -Template 3d-mobile -Git -Plugin -Editor
#>
#Requires -Version 7.5
param(
	[string]$Project = '',
	[string]$Name = '',
	[string]$PackageId = '',
	[string]$Template = '2d-portrait',
	[switch]$Git,
	[switch]$Plugin,
	[switch]$DevTools,
	[switch]$Intelligence,
	[switch]$Editor
)

$ErrorActionPreference = 'Stop'
$landscape = [ordered]@{
	'window/size/viewport_width' = '1280'; 'window/size/viewport_height' = '720'
	'window/size/window_width_override' = '960'; 'window/size/window_height_override' = '540'
	'window/handheld/orientation' = '0'
}
# project.godot values that differ from templates/game-project. Files that differ are in templates/overlays/<name>.
$templates = [ordered]@{ '2d-portrait' = @{}; '2d-landscape' = $landscape; '3d-mobile' = $landscape }
# What an overlay must hold. Without it, the game would quietly be the 2D one.
$overlays = @{ '3d-mobile' = @('main.tscn') }

function Stop-Setup([string]$Reason) { Write-Output "NOT CREATED: $Reason"; exit 2 }

. "$PSScriptRoot\godot-path.ps1"
$kit = (Resolve-Path -LiteralPath "$PSScriptRoot\..").ProviderPath.TrimEnd('\')
$base = "$kit\templates\game-project"
$harness = "$kit\templates\tests\harness.gd"
# The released kit is the marketplace's clone, which Claude Code updates in place. The template names that one; from any other copy, a game gets that copy's path.
$claudeDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { "$HOME\.claude" }
$claudeDir = [IO.Path]::GetFullPath($claudeDir)
$clone = "$claudeDir\plugins\marketplaces\godotkit"
# An installed plugin, which is what a skill runs, sits in a folder for one version that is deleted after updates. No game may name that one.
if ($kit.StartsWith("$claudeDir\plugins\cache\", [StringComparison]::OrdinalIgnoreCase)) {
	if (-not (Test-Path -LiteralPath "$clone\scripts\new-game.ps1")) { Stop-Setup "$clone is missing. Get it back with: claude plugin marketplace update godotkit" }
	& "$clone\scripts\new-game.ps1" @PSBoundParameters
	exit $LASTEXITCODE
}
$released = $kit -eq $clone
$asWritten = $released -and $clone -eq "$HOME\.claude\plugins\marketplaces\godotkit"
# Claude Code knows one marketplace of each name, for all games. If that is the released one, a game made from another copy must not replace it.
$known = "$claudeDir\plugins\known_marketplaces.json"
$source = if (Test-Path -LiteralPath $known) { try { (Get-Content -LiteralPath $known -Raw | ConvertFrom-Json).godotkit.source.source } catch { Stop-Setup "$known can't be read: $($_.Exception.Message)" } }
$ownMarket = -not $released -and (-not $source -or $source -eq 'directory')

# Check everything before touching the disk
if ($Template -notin $templates.Keys) { Stop-Setup "no template '$Template'. Use $($templates.Keys -join ', ')." }
if (-not $Project) { Stop-Setup 'pass -Project <new folder>.' }
try { $target = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Project)).TrimEnd('\') } catch { Stop-Setup "'$Project' is not a usable path." }
if (-not $Name) { $Name = Split-Path $target -Leaf }
$Name = $Name.Trim()
if (-not $Name -or $Name -match '[\p{Cc}]') { Stop-Setup '-Name must be one line of text.' }
$javaWords = 'abstract|assert|boolean|break|byte|case|catch|char|class|const|continue|default|do|double|else|enum|extends|false|final|finally|float|for|goto|if|implements|import|instanceof|int|interface|long|native|new|null|package|private|protected|public|return|short|static|strictfp|super|switch|synchronized|this|throw|throws|transient|true|try|void|volatile|while'
if ($PackageId -cnotmatch '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$') { Stop-Setup "-PackageId '$PackageId' is not an Android package name. It needs two or more parts with dots between them, each starting with a letter, then letters, digits or _: com.yourname.mygame" }
if ($PackageId.Split('.') -cmatch "^($javaWords)$") { Stop-Setup "-PackageId '$PackageId' has a part that is a Java keyword, which Android builds refuse." }
if (Test-Path -LiteralPath $target -PathType Leaf) { Stop-Setup "$target is a file." }
if ((Test-Path -LiteralPath $target) -and (Get-ChildItem -LiteralPath $target -Force | Select-Object -First 1)) { Stop-Setup "$target is not empty. For an existing game, see 'An existing game' in $kit\README.md." }
if ("$target\".StartsWith("$kit\", [StringComparison]::OrdinalIgnoreCase)) { Stop-Setup 'a game belongs outside the GodotKit folder.' }
for ($up = Split-Path $target; $up; $up = Split-Path $up) { if (Test-Path -LiteralPath (Join-Path $up 'project.godot')) { Stop-Setup "$up is already a Godot project, and a game inside it would be ignored." } }
$overlay = "$kit\templates\overlays\$Template"
foreach ($need in @("$base\project.godot", $harness) + @($overlays[$Template] | Where-Object { $_ } | ForEach-Object { "$overlay\$_" })) { if (-not (Test-Path -LiteralPath $need)) { Stop-Setup "this copy of GodotKit is incomplete: $need is missing." } }

# Copies a template folder without caches, builds, secrets, machine settings, or .uid and .import files whose source is gone
function Copy-Template([string]$From, [string]$To) {
	foreach ($file in Get-ChildItem -LiteralPath $From -Recurse -File -Force) {
		$path = $file.FullName.Substring($From.Length + 1)
		if ($path -match '^(\.godot|android|builds|\.git)\\|\.(keystore|jks|p12|tmp)$|(^|\\)(settings\.local\.json|export_credentials\.cfg|\.mcp\.json)$') { continue }
		if ($path -match '\.(uid|import)$' -and -not (Test-Path -LiteralPath ($file.FullName -replace '\.(uid|import)$', ''))) { continue }
		$new = Join-Path $To $path
		[void](New-Item -ItemType Directory -Force (Split-Path $new))
		Copy-Item -LiteralPath $file.FullName $new
	}
}
function Edit-File([string]$Path, [scriptblock]$Change) { $full = Join-Path $staging $Path; [IO.File]::WriteAllText($full, (& $Change ([IO.File]::ReadAllText($full)))) }

# Built next to the target and moved into place when it is right, so a failure leaves nothing half done. Only what this
# run made itself is ever removed: $staging is set once New-Item, which refuses an existing folder, has made it.
$staging = ''
$placed = @()
try {
	$fresh = "$target.new-$([IO.Path]::GetRandomFileName())"
	[void](New-Item -ItemType Directory $fresh)
	$staging = $fresh
	Copy-Template $base $staging
	if (Test-Path -LiteralPath $overlay) { Copy-Template $overlay $staging }
	Move-Item -LiteralPath "$staging\gitignore.txt" "$staging\.gitignore"
	[void](New-Item -ItemType Directory -Force "$staging\test")
	Copy-Item -LiteralPath $harness "$staging\test\harness.gd"

	Edit-File 'project.godot' {
		param($text)
		foreach ($key in $templates[$Template].Keys) {
			$line = "(?m)^$([regex]::Escape($key))=.*?(?=\r?$)"
			if ($text -notmatch $line) { throw "project.godot in the template has no $key" }
			$text = [regex]::Replace($text, $line, "$key=$($templates[$Template][$key])")
		}
		$text.Replace('<Game name>', $Name.Replace('\', '\\').Replace('"', '\"'))
	}
	Edit-File 'export_presets.cfg' { param($text) $text.Replace('com.example.game', $PackageId) }
	$godot = Find-Godot ''
	Edit-File 'CLAUDE.md' {
		param($text)
		if (-not $asWritten) {
			$text = [regex]::Replace($text, '(-File )?"?\$HOME/\.claude/plugins/marketplaces/godotkit((?:/[\w.-]+)+)"?', {
				param($found)
				$path = "$kit$($found.Groups[2].Value.Replace('/', '\'))"
				if ($found.Groups[1].Success) { "-File `"$path`"" } else { $path }
			})
		}
		if ($godot) { $text = $text.Replace('C:\DevTools\Godot\Godot_v4.8-stable_win64_console.exe', $godot) }
		$text.Replace('<Game name>', $Name)
	}
	if ($ownMarket) {
		Edit-File '.claude\settings.json' {
			param($text)
			$github = '"source": \{\s*"source": "github"[^}]*\},\s*"autoUpdate": true'
			if ($text -notmatch $github) { throw 'settings.json in the template has no marketplace to replace' }
			$text.Replace($Matches[0], "`"source`": { `"source`": `"directory`", `"path`": $(ConvertTo-Json $kit) }")
		}
	}

	# Is it whole?
	foreach ($need in '.claude\settings.json', '.gitignore', '.gitattributes', '.editorconfig', 'CLAUDE.md', 'project.godot', 'export_presets.cfg', 'main.tscn', 'test\harness.gd') {
		if (-not (Test-Path -LiteralPath "$staging\$need")) { throw "$need is missing" }
	}
	[void](Get-Content -LiteralPath "$staging\.claude\settings.json" -Raw | ConvertFrom-Json)
	foreach ($file in 'project.godot', 'export_presets.cfg') {
		$text = [IO.File]::ReadAllText("$staging\$file")
		if ($text.Contains('<Game name>') -and -not $Name.Contains('<Game name>') -or $text.Contains('"com.example.game"') -and $PackageId -ne 'com.example.game') { throw "$file still has a placeholder" }
	}
	foreach ($file in Get-ChildItem -LiteralPath $staging -Recurse -File -Force -Include *.tscn, *.tres, project.godot) {
		foreach ($match in [regex]::Matches([IO.File]::ReadAllText($file.FullName), '"\*?res://([^"]+)"')) {
			if (-not (Test-Path -LiteralPath (Join-Path $staging $match.Groups[1].Value))) { throw "$($file.Name) refers to res://$($match.Groups[1].Value), which isn't there" }
		}
	}
	if (Test-Path -LiteralPath $target) {
		if (Get-ChildItem -LiteralPath $target -Force | Select-Object -First 1) { throw "$target is no longer empty." }
		foreach ($item in Get-ChildItem -LiteralPath $staging -Force) {
			Move-Item -LiteralPath $item.FullName $target
			$placed += Join-Path $target $item.Name
		}
	} else { [IO.Directory]::Move($staging, $target) }
} catch {
	$reason = $_.Exception.Message
	$placed | ForEach-Object { Remove-Item -LiteralPath $_ -Recurse -Force -ErrorAction Ignore }
	$left = @($placed | Where-Object { Test-Path -LiteralPath $_ })
	Stop-Setup "$reason$(if ($left) { " Could not remove: $($left -join ', ')" })"
} finally {
	if ($staging -and (Test-Path -LiteralPath $staging)) { Remove-Item -LiteralPath $staging -Recurse -Force }
}
Write-Output "Created $target ($Template, $PackageId)"
if (-not $released) {
	$skills = if ($ownMarket) { 'Its skills too.' } else { "Its skills are the released ones; for those in that folder: claude --plugin-dir '$kit'." }
	Write-Output "Note: this game uses the scripts in $kit, with every edit made there. $skills For a game on the released kit, run $clone\scripts\new-game.ps1."
}
if ($PackageId -like 'com.example.*') { Write-Output 'Note: Google Play refuses com.example names. Change package/unique_name in export_presets.cfg before you publish.' }

$failed = $false
function Invoke-Extra([string]$What, [string]$Repeat, [scriptblock]$Do) {
	Push-Location -LiteralPath $target
	try { $global:LASTEXITCODE = 0; & $Do | Out-Host; $ok = $LASTEXITCODE -eq 0 } catch { Write-Output "  $($_.Exception.Message)"; $ok = $false } finally { Pop-Location }
	if ($ok) { Write-Output "Done: $What" } else { $script:failed = $true; Write-Output "FAILED: $What. The game itself is complete. To repeat only this, in ${target}: $Repeat" }
}
if ($Git) { Invoke-Extra 'git init' 'git init -b main' { git init -q -b main } }
if ($Plugin) {
	$add = if ($ownMarket) { "claude plugin marketplace add `"$kit`" --scope project; " }
	Invoke-Extra 'GodotKit skills' "${add}claude plugin install godotkit@godotkit --scope project" {
		if ($ownMarket) { claude plugin marketplace add $kit --scope project }
		if (-not $LASTEXITCODE) { claude plugin install godotkit@godotkit --scope project }
	}
}
if ($DevTools) { Invoke-Extra 'development tools' "pwsh -File `"$kit\scripts\devtools.ps1`" -Project . -Install" { & (Get-Process -Id $PID).Path -NoProfile -File "$kit\scripts\devtools.ps1" -Project . -Install } }
if ($Intelligence) { Invoke-Extra 'code intelligence' "pwsh -File `"$kit\scripts\intelligence.ps1`" -Mode Setup -Project . -Feature gdscript" { & (Get-Process -Id $PID).Path -NoProfile -File "$kit\scripts\intelligence.ps1" -Mode Setup -Project . -Feature gdscript } }
if ($Editor) { Invoke-Extra 'editor connection' "pwsh -File `"$kit\scripts\mcp-setup.ps1`" -Project ." { & (Get-Process -Id $PID).Path -NoProfile -File "$kit\scripts\mcp-setup.ps1" -Project . } }

Write-Output "Check it: pwsh -File `"$kit\scripts\verify.ps1`" -Project `"$target`" -Mode Full"
Write-Output 'Next: write the one-sentence pitch at the top of CLAUDE.md, then import the folder in Godot''s Project Manager.'
exit [int]$failed
