<#
.SYNOPSIS
  Builds, checks and publishes game assets with Blender, in the background. Optional: nothing else in GodotKit needs Blender.
.DESCRIPTION
  -Mode doctor    which Blender, its Python and glTF exporter, and a test export and picture.
  -Mode inspect   -Source: build or open it, check it, measure the exported file, draw a contact sheet. Changes nothing else.
  -Mode export    the same, then copy the GLB to -To if every check passed. Works for .py and .blend.
  -Mode sprite    a transparent PNG of -Source; with -To, also copied into the game.
  -Mode promote   save an editable .blend at -To, outside the run folders: from a .py, or from a run's model.blend. Never overwrites.
  -Mode verify    -Project, -Asset res://x.glb [-Scene res://wrapper.tscn]: import it in Godot and compare it with the file. No Blender.

  -Source is one of
    x.py      a generator you trust: PARAMS (defaults), build(p) that returns the objects to export, optional VIEW and LIMITS.
              See skills/game-asset/examples/sand_dispenser.py. It is an ordinary program and runs with your rights.
    x.blend   an artist's file. It is opened with its scripts off and at once saved as a copy in the run folder; the original is
              never saved. What to export: a collection named Asset, or -Collection.
    x.glb     a finished file: inspect and sprite only.
  -Set name=value        generator parameters
  -View yaw=,pitch=,fov=,pixels=    the game's camera, and the asset's size on screen. yaw 0 sees the front (Blender -Y, Godot +Z).
  -Limit triangles=,materials=,texture=    more than this fails
  -Size, -Display, -Margin          sprite: picture size, the size it is shown at, and empty border as a part of the size
  -Replace               publish over a file that asset.ps1 didn't make from this source, that was changed since, or that has nodes
                         or materials the new one lacks. Without it these are refused, and listed. It doesn't cover a file that
                         changes while this runs.

  Each run writes to its own folder: .asset/<name> next to the source, or the game's .godot/godotkit/asset. Git and Godot
  ignore both. They are temporary: the last five are kept, and any that still runs or holds a .blend you saved by hand. The file
  that was at -To is kept there as previous.*.
  Exit codes: 0 done, 1 a check failed and nothing was published, 2 could not run.
.EXAMPLE
  pwsh -File asset.ps1 -Mode doctor
  pwsh -File asset.ps1 -Mode inspect -Source C:\Dev\MyGame-art\dispenser.py -Set hopper_width=0.8
  pwsh -File asset.ps1 -Mode export -Source C:\Dev\MyGame-art\dispenser.py -To C:\Dev\MyGame\assets\dispenser.glb
  pwsh -File asset.ps1 -Mode sprite -Source C:\Dev\MyGame-art\dispenser.py -View yaw=30,pitch=30 -Size 256 -Display 64
  pwsh -File asset.ps1 -Mode promote -Source C:\Dev\MyGame-art\.asset\dispenser\<run>\model.blend -To C:\Dev\MyGame-art\dispenser.blend
  pwsh -File asset.ps1 -Mode verify -Project C:\Dev\MyGame -Asset res://assets/dispenser.glb -Scene res://props/dispenser.tscn
#>
#Requires -Version 7
param(
	[string]$Mode = '',
	[string]$Source = '',
	[string]$To = '',
	[string[]]$Set = @(),
	[string[]]$View = @(),
	[string[]]$Limit = @(),
	[string]$Collection = '',
	[int]$Size = 256,
	[int]$Display = 64,
	[double]$Margin = 0.06,
	[switch]$Replace,
	[string]$Project = '',
	[string]$Asset = '',
	[string]$Scene = '',
	[string]$Blender = '',
	[string]$Godot = '',
	[int]$TimeoutSec = 180
)

$ErrorActionPreference = 'Stop'
$modes = 'doctor', 'inspect', 'export', 'sprite', 'promote', 'verify'
. "$PSScriptRoot\godot-run.ps1"
. "$PSScriptRoot\blender-path.ps1"

if ($Mode -notin $modes) { Stop-Setup "pass -Mode $($modes -join ', '). More: Get-Help `"$PSCommandPath`" -Full" }

# Compares the file with what Godot made of it. The game's own cameras and scripts are for verify.ps1 and shot.gd.
if ($Mode -eq 'verify') {
	if (-not $Project -or $Asset -notmatch '^res://.+\.glb$') { Stop-Setup 'verify needs -Project <game> and -Asset res://<file>.glb' }
	Initialize-GodotRun $Project $Godot
	foreach ($path in @($Asset, $Scene) | Where-Object { $_ }) { if (-not (Test-Path -LiteralPath (Join-Path $script:project ($path -replace '^res://', '')) -PathType Leaf)) { Stop-Setup "no $path in $($script:project)" } }
	$import = Invoke-ImportStage $TimeoutSec
	$check = Invoke-GodotStage 'asset' (@('--script', "$PSScriptRoot\asset_check.gd", '--', "--asset=$Asset") + @(if ($Scene) { "--scene=$Scene" })) $TimeoutSec
	# Godot only warns when a scene changes a node that is no longer in the imported file
	$lost = @($check.lines | Where-Object { $_ -match 'has vanished|node .*not found' } | Select-Object -Unique)
	if ($lost) { $check.status = 'FAIL'; $check.detail = 'a scene refers to nodes that are gone'; $check.errors = @($check.errors) + $lost }
	Write-Stage $import
	Write-Stage $check
	$check.lines | Where-Object { $_ -cmatch '^(ASSET|NOTE) ' } | ForEach-Object { "  $($_ -creplace '^ASSET ', '')" }
	exit [int]($import.status -eq 'FAIL' -or $check.status -eq 'FAIL')
}

$found = Find-Blender $Blender
if (-not $found.path) { Stop-Setup $found.problem }

$runFolder = '^(?<base>.+\\(\.asset|\.godot\\godotkit\\asset))\\[^\\]+\\\d{8}-\d{6}-[\d-]+\\'
function Find-Up([string]$Path, [string]$Name) { for ($up = Split-Path $Path; $up; $up = Split-Path $up) { if (Test-Path -LiteralPath (Join-Path $up $Name)) { return $up.TrimEnd('\') } } }
function Get-FullPath([string]$Path) { return [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)) }
# -File hands over "a=1,b=2" as one text, a PowerShell prompt as two
function ConvertTo-Table([string]$Name, [string[]]$Pairs) {
	$table = [ordered]@{}
	foreach ($pair in ($Pairs -join ',') -split ',' | Where-Object { $_.Trim() }) {
		if ($pair -notmatch '^\s*(\w+)\s*=\s*(.*?)\s*$') { Stop-Setup "$Name '$pair' is not name=value" }
		$table[$Matches[1]] = $Matches[2]
	}
	return $table
}

function Stop-Failed([string]$Reason, [string[]]$Lines = @()) {
	Write-Output "FAIL ${Mode}: $Reason$(if ($ended) { ", $($ended.seconds)s" })"
	$Lines | Where-Object { $_ } | ForEach-Object { "  $_" }
	if ($To) { Write-Output "  Not published. $(if (Test-Path -LiteralPath $To) { "This run didn't touch $To." })" }
	if ($ended) { Write-Output "  log: $log" }
	if ($draft) { Get-ChildItem -LiteralPath (Split-Path $draft) -Filter "$(Split-Path $draft -Leaf)*" -Force | Remove-Item -Force }
	exit 1
}

# Copies $Made to $Target, whole or not at all, also when Godot is open. The .import file next to it, with its settings and UID,
# stays. $Seen is the hash of the file that was compared, empty if there was none: anything else there now is not overwritten.
# Returns why not, or nothing.
function Publish-File([string]$Made, [string]$Target, [string]$Seen) {
	$folder, $leaf = (Split-Path $Target), (Split-Path $Target -Leaf)
	$temp = "$folder\.$leaf.$([guid]::NewGuid().ToString('N')).tmp"  # Godot ignores names with a dot in front
	$mine = $false
	$lock = $null
	try {
		[void](New-Item -ItemType Directory -Force $folder)
		$lock = Open-Lock "$folder\.$leaf.godotkit-lock" 30000
		if (-not $lock) { return 'another export to it is still running, or its folder is read-only' }
		$out = [IO.File]::Open($temp, 'CreateNew', 'Write', 'None')
		$mine = $true
		try { $in = [IO.File]::OpenRead($Made); try { $in.CopyTo($out) } finally { $in.Dispose() }; $out.Flush($true) } finally { $out.Dispose() }
		for ($try = 1; $mine; $try++) {
			$now = if (Test-Path -LiteralPath $Target) { (Get-FileHash -LiteralPath $Target).Hash } else { '' }
			if ($now -ne $Seen) { return "it $(if (-not $Seen) { 'appeared' } elseif ($now) { 'changed' } else { 'was removed' }) while this ran. Run it again to compare with what is there now" }
			# Godot may be reading the old one just now
			try { [IO.File]::Move($temp, $Target, [bool]$Seen); $mine = $false } catch { if ($try -eq 10) { throw }; Start-Sleep -Milliseconds 200 }
		}
	} catch {
		return $_.Exception.GetBaseException().Message
	} finally {
		if ($mine) { Remove-Item -LiteralPath $temp -ErrorAction Ignore }
		if ($lock) { $lock.Dispose() }
	}
}

$warnings = @()
$game = $ended = $draft = $null
if ($Mode -ne 'doctor') {
	if (-not $Source) { Stop-Setup "$Mode needs -Source <file>" }
	$Source = Get-FullPath $Source
	if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) { Stop-Setup "no file $Source" }
	$kind = [IO.Path]::GetExtension($Source).ToLowerInvariant()
	if ($kind -notin '.py', '.blend', '.glb') { Stop-Setup "-Source must be a .py, .blend or .glb file, not $kind" }
	if ($Mode -eq 'inspect' -and $To) { Stop-Setup 'inspect publishes nothing. Use -Mode export or leave out -To.' }
	if ($Mode -eq 'export' -and (-not $To -or $kind -eq '.glb')) { Stop-Setup 'export needs -To <game>\...\<name>.glb and a .py or .blend source' }
	if ($Mode -eq 'promote' -and (-not $To -or $kind -eq '.glb')) { Stop-Setup 'promote needs -To <art folder>\<name>.blend and a .py or .blend source' }
	if ($Mode -eq 'sprite' -and ($Size -lt 8 -or $Size -gt 4096 -or $Display -lt 4 -or $Display -gt $Size -or $Margin -lt 0 -or $Margin -gt 0.4)) { Stop-Setup '-Size is 8 to 4096, -Display 4 to -Size, -Margin 0 to 0.4' }
	if ($Set -and $kind -ne '.py') { Stop-Setup "-Set is for generators; $kind has no parameters" }
	if ($Collection -and $kind -ne '.blend') { Stop-Setup '-Collection is for .blend files' }

	$inRun = if ("$Source" -match $runFolder) { $Matches.base }
	if ($inRun -and $To -and $Mode -ne 'promote') { Stop-Setup "$Source is in a run folder and will be deleted, so nothing in the game can depend on it. Save it as a file of yours first: -Mode promote -To <art folder>\<name>.blend" }
	if ($To) { $To = Get-FullPath $To }
	$inGame = Find-Up $Source 'project.godot'
	$art = if ($Mode -eq 'promote') { $To } elseif ($kind -ne '.glb' -and -not $inRun) { $Source }
	$around = if ($art) { Find-Up $art 'project.godot' }
	if ($around) {
		$ignored = Find-Up $art '.gdignore'
		if (-not $ignored -or -not "$ignored\".StartsWith("$around\", [StringComparison]::OrdinalIgnoreCase)) {
			$warnings += "$(Split-Path $art -Leaf) is inside the game without a .gdignore: Godot imports .blend files and ships the result. Move the art next to the game, or put an empty .gdignore in its folder."
		}
	}
	if ($Mode -eq 'promote') {
		if ([IO.Path]::GetExtension($To) -cne '.blend') { Stop-Setup '-To must end in .blend' }
		if ($To -match '\\\.(asset|godot)\\') { Stop-Setup "$To is in a folder for temporary files" }
		if (Test-Path -LiteralPath $To) { Stop-Failed "$To exists, and promote never overwrites, also not with -Replace. Choose another name" }
	} elseif ($To) {
		$want = if ($Mode -eq 'sprite') { '.png' } else { '.glb' }
		if ([IO.Path]::GetExtension($To) -cne $want) { Stop-Setup "-To must end in $want" }
		$game = Find-Up $To 'project.godot'
		if (-not $game) { Stop-Setup "$To is not in a Godot project. Without -To, the file stays in the run folder." }
		$hidden = Find-Up $To '.gdignore'
		if ($To.Substring($game.Length) -match '\\\.' -or ($hidden -and "$hidden\".StartsWith("$game\", [StringComparison]::OrdinalIgnoreCase))) { Stop-Setup "Godot ignores $(Split-Path $To), so nothing could use the file there." }
	}
}

$name = if ($Source) { [IO.Path]::GetFileNameWithoutExtension($Source) } else { 'doctor' }
$base = if (-not $Source) { Join-Path ([IO.Path]::GetTempPath()) 'godotkit asset' } elseif ($inRun) { $inRun } elseif ($inGame) { "$inGame\.godot\godotkit\asset" } else { Join-Path (Split-Path $Source) '.asset' }
# A .blend in an old run folder that is newer than the run's log was saved by hand. The source itself may be in one too.
$run = New-RunFolder "$base\$name" 5 {
	param($old)
	$end = (Get-Item -LiteralPath "$old\blender.log" -ErrorAction Ignore).LastWriteTimeUtc
	$edited = Get-ChildItem -LiteralPath $old -Filter *.blend | Where-Object { -not $end -or $_.LastWriteTimeUtc -gt $end } | Select-Object -First 1
	if ($edited) { $script:warnings += "$($edited.FullName) was saved by hand, so its run folder is kept. Take it out with -Mode promote, then delete the folder." }
	return $edited -or "$Source".StartsWith("$old\", [StringComparison]::OrdinalIgnoreCase)
}
if ((Split-Path $base -Leaf) -eq '.asset' -and -not (Test-Path -LiteralPath "$base\.gitignore")) { try { [IO.File]::WriteAllText("$base\.gitignore", "*`n") } catch [IO.IOException] {} }  # another run is writing it

# What the published file says about its source: the name, and a hash of the path to it from the game, or of the whole path on
# another drive. So two sources with one name differ, a game and its art folder can move together, and no folder name gets out.
$id = if ($Source) {
	$way = [IO.Path]::GetRelativePath($(if ($game) { $game } else { Split-Path $Source }), $Source).Replace('\', '/').ToLowerInvariant()
	[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($way))).Substring(0, 16).ToLowerInvariant()
}
# What is there now. Blender compares this copy, and nothing is published if the file no longer matches it.
$previous = $seen = ''
if ($game -and (Test-Path -LiteralPath $To)) {
	$previous = "$run\previous$([IO.Path]::GetExtension($To))"
	try { Copy-Item -LiteralPath $To $previous; $seen = (Get-FileHash -LiteralPath $previous).Hash } catch { Stop-Failed "could not read ${To}: $($_.Exception.Message)" }
}
# Blender saves this one itself, in its final folder, so that relative links are right. Only this run knows its name.
$draft = if ($Mode -eq 'promote') { [void](New-Item -ItemType Directory -Force (Split-Path $To)); "$(Split-Path $To)\.$([guid]::NewGuid().ToString('N')).blend" }
$job = [ordered]@{
	mode = $Mode; source = $Source; id = $id; run = $run; target = "$(if ($draft) { $draft } else { $To })"; previous = $previous; temporary = "$inRun"; collection = $Collection
	set = ConvertTo-Table '-Set' $Set; view = ConvertTo-Table '-View' $View; limit = ConvertTo-Table '-Limit' $Limit
	size = $Size; display = $Display; margin = $Margin
}
[IO.File]::WriteAllText("$run\job.json", ($job | ConvertTo-Json -Depth 5))

$before = if ($Source) { (Get-FileHash -LiteralPath $Source).Hash }
$log = "$run\blender.log"
$ended = Invoke-BoundedProcess $found.path @('--background', '--factory-startup', '--disable-autoexec', '--offline-mode', '--python-exit-code', '1', '--python', "$PSScriptRoot\blender\run_asset.py", '--', "$run\job.json") $TimeoutSec $log $run
$report = if (Test-Path -LiteralPath "$run\report.json") { Get-Content -LiteralPath "$run\report.json" -Raw | ConvertFrom-Json }

if ($ended.timedOut) { Stop-Failed "timed out after ${TimeoutSec}s" }
if ($ended.exit -ne 0 -or -not $report) {
	$text = [IO.File]::ReadAllLines($log)
	$own = @($text -cmatch '^ASSET ERROR: ' | Select-Object -First 1)
	if ($own) { Stop-Failed ($own[0] -creplace '^ASSET ERROR: ', '') }
	# The last traceback, without the lines from inside Blender and this kit
	$at = [array]::LastIndexOf($text, 'Traceback (most recent call last):')
	$trace = @(if ($at -ge 0) { $text[($at + 1)..($text.Count - 1)] | Where-Object { $_.Trim() -and $_ -notmatch '^Error: script failed|^Blender ' } })
	$place = "$($trace | Where-Object { $_ -match 'File "(.+?)", line' -and $Source -and $Matches[1] -eq $Source } | Select-Object -Last 1)".Trim()
	$message = @($trace | Where-Object { $_ -cmatch '^[\w.]+(Error|Exception|Interrupt|Exit)\b' } | Select-Object -Last 1)
	Stop-Failed $(if ($message) { 'the script stopped' } else { "Blender ended with exit code $($ended.exit) and no result" }) $(if ($message) { $message + $place } else { $text | Where-Object { $_.Trim() } | Select-Object -Last 8 })
}
if ($Source -and (Get-FileHash -LiteralPath $Source).Hash -ne $before) { Stop-Failed "$Source changed while Blender was running. Run it again when nothing is writing to it" }

if ($Mode -eq 'doctor') {
	if ($report.problems) { Stop-Failed ($report.problems -join '; ') }
	Write-Output "PASS doctor: Blender $($report.blender), $($ended.seconds)s"
	Write-Output "  $($found.path) (from $($found.from))"
	Write-Output "  Python $($report.python), glTF exporter $($report.gltf): test export and test picture fine"
	$engine = Find-Godot $Godot
	Write-Output "  Godot, for -Mode verify: $(if ($engine) { $engine } else { 'not found' })"
	exit 0
}

if ($Mode -eq 'promote') {
	if (-not $report.problems) { try { [IO.File]::Move($draft, $To) } catch { $report.problems += "could not write ${To}: $($_.Exception.GetBaseException().Message)" } }
	$lines = @($warnings + $report.warnings | ForEach-Object { "WARN $_" }) + @($report.notes | ForEach-Object { "note: $_" })
	if ($report.problems) { Stop-Failed ($report.problems -join '; ') $lines }
	Write-Output "PASS promote: $(Split-Path $Source -Leaf) -> $To (new), $($ended.seconds)s"
	Write-Output "  $($report.objects.Count) object(s): $(($report.objects | Select-Object -First 12) -join ', '); $($report.links) linked file(s)"
	$lines | ForEach-Object { "  $_" }
	Write-Output '  This file is yours: nothing here saves over it. Edit it, and export it instead of the generator; the first export over the old GLB needs -Replace, because the source is another one.'
	exit 0
}

# Everything Blender said, shortly
$lines = @()
$list = { param($v) ($v | ForEach-Object { ([double]$_).ToString('0.###', [cultureinfo]::InvariantCulture) }) -join ', ' }
$metres = { param($v) ($v | ForEach-Object { $_.ToString('0.###', [cultureinfo]::InvariantCulture) }) -join ' x ' }
$lines += "size $(& $metres $report.size) m (Godot x, y, z), origin at ($(& $list $report.origin)) from the bottom centre"
if ($report.glb) {
	$glb = $report.glb
	$lines += "in the file: $($glb.triangles) triangles, $($glb.vertices) vertices, $($glb.surfaces) surfaces, $($glb.materials) materials, $([math]::Ceiling($glb.file_bytes / 1KB)) KB"
	if ($glb.textures) { $lines += "textures: $(($glb.textures | ForEach-Object { "$($_.name) $($_.width)x$($_.height)" }) -join ', '); estimated memory with mipmaps $($glb.texture_mb_etc2_astc) MB as ETC2 or ASTC 4x4 (1 byte per pixel), $($glb.texture_mb_uncompressed) MB uncompressed" }
}
if ($report.triangles) { $lines += "$([math]::Round(100 * $report.tiny / $report.triangles))% of the triangles cover less than half a pixel when the asset is $($report.view.pixels) px on screen (estimate)" }
$report.parts | Select-Object -First 12 | ForEach-Object { $lines += "$($_.name): $($_.triangles) triangles, pivot ($(& $list $_.pivot)), $($_.materials -join ' + ')$(if ($_.closed) { ', closed' })" }
if ($report.parts.Count -gt 12) { $lines += "... $($report.parts.Count - 12) more parts in the report" }
if ($report.sprite) { $s = $report.sprite; $lines += "sprite $($s.size) px, empty border left $($s.padding.left) right $($s.padding.right) top $($s.padding.top) bottom $($s.padding.bottom), origin at pixel ($($s.pivot_px -join ', ')): Sprite2D offset ($($s.offset -join ', ')) puts it on the node" }
if (-not $report.view_given) { $report.notes += 'no VIEW or -View: the fourth picture uses a guessed camera, not the game''s' }
$lines += @($warnings + $report.warnings | ForEach-Object { "WARN $_" }) + @($report.notes | ForEach-Object { "note: $_" })
$pictures = @('sheet.png', 'sprite.png', 'sprite_preview.png', 'model.glb', 'model.blend' | Where-Object { Test-Path -LiteralPath "$run\$_" })
$lines += "run folder: $run ($($pictures -join ', '), report.json, blender.log)"

if ($report.problems) { Stop-Failed "$($report.problems.Count) problem(s)" (@($report.problems) + $lines) }
$result = "$(Split-Path $Source -Leaf) ($($report.kind))"
if ($To) {
	$refusals = @($report.refusals | Where-Object { $_ })
	if ($refusals -and -not $Replace) { Stop-Failed "refused to replace $To" ($refusals + 'Pass -Replace if all of that is intended.' + $lines[-1]) }
	$why = Publish-File "$run\$(if ($Mode -eq 'sprite') { 'sprite.png' } else { 'model.glb' })" $To $seen
	if ($why) { Stop-Failed "could not publish ${To}: $why" $lines[-1] }
	$lines = @($refusals | ForEach-Object { "WARN replaced, although $_" }) + $lines
	$result += " -> $To ($(if ($seen) { 'replaced' } else { 'new' }))"
}
Write-Output "PASS ${Mode}: $result, $($ended.seconds)s"
$lines | ForEach-Object { "  $_" }
exit 0
