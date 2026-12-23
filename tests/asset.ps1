<#
.SYNOPSIS
  Regression tests for scripts/asset.ps1, the optional Blender workflow. Needs Blender and Godot. Takes about a minute.
.DESCRIPTION
  Builds throwaway art folders and a game in the temp folder. Every case runs the real Blender, and the import checks the
  real Godot. The cases about a missing Blender run with BLENDER_EXE pointing nowhere.
  Exit codes: 0 all passed, 1 a check failed, 2 no Blender or no Godot.
.EXAMPLE
  pwsh -File tests/asset.ps1
  pwsh -File tests/asset.ps1 -Only sprite -Keep
#>
#Requires -Version 7
param([string]$Blender = '', [string]$Only = '', [int]$Parallel = 4, [switch]$Keep)

$ErrorActionPreference = 'Stop'
$kit = (Resolve-Path "$PSScriptRoot\..").Path
. "$kit\scripts\godot-path.ps1"
. "$kit\scripts\blender-path.ps1"
$exe = Find-Blender $Blender
if (-not $exe.path) { Write-Output "CANNOT RUN: $($exe.problem)"; exit 2 }
if (-not (Find-Godot '')) { Write-Output 'CANNOT RUN: Godot not found.'; exit 2 }
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit asset tests $PID"
[void](New-Item -ItemType Directory $root)

$common = {
	$ErrorActionPreference = 'Stop'
	$shell = (Get-Process -Id $PID).Path
	$script:name = ''
	function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { [pscustomobject]@{ group = $script:name; what = $What; ok = $Ok; shown = $Shown } }
	# Environment variables belong to the whole process, which the groups share, so they are only set for the child
	function Asset([string[]]$With, [string]$BlenderExe = $blender) {
		$log = "$root\$([IO.Path]::GetRandomFileName()).log"
		$ended = Invoke-BoundedProcess $shell (@('-NoProfile', '-File', "$kit\scripts\asset.ps1") + $With) 120 $log -Environment @{ BLENDER_EXE = $BlenderExe }
		$script:out = [IO.File]::ReadAllText($log).Replace("`r", '')
		return $ended.exit
	}
	function Get-Run([string]$Of) { return (Get-ChildItem -LiteralPath $Of -Directory | Sort-Object Name | Select-Object -Last 1).FullName }
	function New-Game([string]$Name) {
		& $shell -NoProfile -File "$kit\scripts\new-game.ps1" -Project "$dir\$Name" -PackageId com.godotkit.asset -Template 3d-mobile | Out-Null
		return "$dir\$Name"
	}
	$cube = @'
import bmesh, bpy, sys, time
PARAMS = {"size": 1.0, "case": "", "name": "Box", "count": 2, "flag": False}
def build(p):
    if p["size"] <= 0:
        raise ValueError(f"size must be above 0, got {p['size']}")
    if p["case"] == "exit": sys.exit(0)
    if p["case"] == "hang":
        while True: time.sleep(0.2)
    if p["case"] == "none": return None
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=p["size"], calc_uvs=False)
    bm.faces.ensure_lookup_table()
    if p["case"] == "flip": bm.faces[0].normal_flip()
    if p["case"] == "inside": bmesh.ops.reverse_faces(bm, faces=bm.faces)
    if p["case"] in ("hole", "open"): bm.faces.remove(bm.faces[0])
    if p["case"] == "twice": bmesh.ops.duplicate(bm, geom=[bm.faces[0]])
    if p["case"] == "sliver":
        v = bm.verts.new((0, 0, 0)), bm.verts.new((1, 0, 0)), bm.verts.new((0.5, 0, 0)); bm.faces.new(v)
    mesh = bpy.data.meshes.new(p["name"]); bm.to_mesh(mesh)
    m = bpy.data.materials.new("Paint"); m.use_backface_culling = True; mesh.materials.append(m)
    tree = m.node_tree; shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    if p["case"] == "noise": tree.links.new(tree.nodes.new("ShaderNodeTexNoise").outputs["Color"], shader.inputs["Base Color"])
    if p["case"] in ("no uv", "gone"):
        node = tree.nodes.new("ShaderNodeTexImage"); tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
        node.image = bpy.data.images.new("Tex", 16, 16)
        if p["case"] == "gone":
            node.image.source = "FILE"; node.image.filepath = "//not there.png"; mesh.uv_layers.new()
    ob = bpy.data.objects.new(p["name"], mesh); bpy.context.scene.collection.objects.link(ob)
    ob["closed"] = p["case"] != "open"
    if p["case"] == "smooth": s = ob.modifiers.new("Smooth", "SUBSURF"); s.levels, s.render_levels = 1, 3
    spare = bpy.data.objects.new("Helper", mesh.copy()); bpy.context.scene.collection.objects.link(spare)
    return [ob]
'@
}

$groups = [ordered]@{
	'without Blender' = {
		$gone = "$dir\nowhere\blender.exe"
		Assert 'doctor says so and exits 2' ((Asset '-Mode', 'doctor' $gone) -eq 2 -and $out -match 'BLENDER_EXE names .*nowhere') $out
		Set-Content "$dir\box.py" $cube
		Assert 'inspect too, and leaves nothing' ((Asset '-Mode', 'inspect', '-Source', "$dir\box.py" $gone) -eq 2 -and @(Get-ChildItem $dir).Count -eq 1) $out
		Assert 'a wrong -Blender is not replaced by another one' ((Asset '-Mode', 'doctor', '-Blender', "$dir\x.exe") -eq 2 -and $out -match '-Blender names') $out
		foreach ($v in '1', '2') { [void](New-Item -ItemType Directory "$dir\Blender $v"); Set-Content "$dir\Blender $v\blender.exe" '' }
		Set-Content "$dir\find.ps1" ". '$kit\scripts\blender-path.ps1'; foreach (`$what in 'Blender *', 'Blender 1', 'nothing*') { `$f = Find-Blender '' `"$dir\`$what`"; `"`$(`$f.path)|`$(`$f.problem)`" }"
		[void](Invoke-BoundedProcess $shell @('-NoProfile', '-File', "$dir\find.ps1") 30 "$dir\find.log" -Environment @{ BLENDER_EXE = ''; PATH = "$env:SystemRoot\System32" })
		$two, $one, $none = [IO.File]::ReadAllLines("$dir\find.log")
		Assert 'several installs: names both, takes none' ($two -match '^\|several.*Blender 1.*Blender 2') $two
		Assert 'one install is taken, none is explained' ($one -eq "$dir\Blender 1\blender.exe|" -and $none -match '^\|Blender not found') "$one $none"
		Assert 'no mode: exits 2 and lists them' ((Asset @()) -eq 2 -and $out -match 'doctor, inspect, export, sprite, verify') $out
		Assert 'help' (((Get-Help "$kit\scripts\asset.ps1" -Full | Out-String) -match 'BLENDER|Blender') -and $LASTEXITCODE -ne 1)
		$others = Get-ChildItem "$kit\scripts\*" -File -Include *.ps1, *.gd | Where-Object Name -notin 'asset.ps1', 'blender-path.ps1', 'asset_check.gd'
		Assert 'no other script knows Blender' (-not ($others | Select-String 'blender'))
		$always = Get-ChildItem "$kit\templates", "$kit\skills\game-[bdpvr]*" -Recurse -File -Force
		Assert 'nor the templates and the other skills' (-not ($always | Select-String 'blender'))
	}
	'refusals' = {
		Set-Content "$dir\box.py" $cube
		$game = New-Game 'My Game'
		$to = "$game\assets\box.glb"
		foreach ($case in @(
				@{ with = '-Mode', 'inspect'; say = 'needs -Source' }, @{ with = '-Mode', 'inspect', '-Source', "$dir\no.py"; say = 'no file' }
				@{ with = '-Mode', 'inspect', '-Source', "$game\project.godot"; say = 'must be a' }, @{ with = '-Mode', 'export', '-Source', "$dir\box.py"; say = 'needs -To' }
				@{ with = '-Mode', 'export', '-Source', "$dir\box.py", '-To', "$dir\box.glb"; say = 'not in a Godot project' }
				@{ with = '-Mode', 'export', '-Source', "$dir\box.py", '-To', "$game\.godot\box.glb"; say = 'ignores' }
				@{ with = '-Mode', 'export', '-Source', "$dir\box.py", '-To', "$game\box.obj"; say = 'must end in' }
				@{ with = '-Mode', 'inspect', '-Source', "$dir\box.py", '-Set', 'size'; say = 'not name=value' })) {
			Assert "refused: $($case.say)" ((Asset $case.with) -eq 2 -and $out -match $case.say) $out
		}
		Copy-Item $game "$dir\.hidden parent" -Recurse
		Assert 'a dot folder above the game is no reason to refuse' ((Asset '-Mode', 'export', '-Source', "$dir\box.py", '-To', "$dir\.hidden parent\box.glb") -eq 0) $out
		$held = [IO.File]::Open("$dir\.hidden parent\box.glb", 'Open', 'Read', 'None')
		try { $code = Asset '-Mode', 'export', '-Source', "$dir\box.py", '-To', "$dir\.hidden parent\box.glb" } finally { $held.Dispose() }
		Assert 'a locked file fails cleanly' ($code -eq 1 -and $out -match 'Not published' -and -not (Test-Path "$dir\.hidden parent\box.glb.tmp")) $out
		Assert 'nothing was written' (-not (Test-Path "$game\assets") -and -not (Test-Path "$dir\box.glb"))
	}
	'generator' = {
		Set-Content "$dir\box.py" $cube
		$game = New-Game 'My Game'; $to = "$game\assets\box.glb"
		$export = '-Mode', 'export', '-Source', "$dir\box.py", '-To', $to
		Assert 'exports into a new folder' ((Asset $export) -eq 0 -and (Test-Path $to) -and $out -match '12 triangles' -and $out -match '\(new\)') $out
		Assert 'what build() did not return stays out' ($out -match 'not exported: Helper' -and $out -match '1 materials') $out
		$first = (Get-FileHash $to).Hash
		Assert 'a second run gives the same file' ((Asset $export) -eq 0 -and (Get-FileHash $to).Hash -eq $first -and $out -match '\(replaced\)') $out
		Assert 'run folders keep out of Git, no __pycache__' ((Get-Content "$dir\.asset\.gitignore") -eq '*' -and -not (Get-ChildItem $dir -Recurse -Filter __pycache__))
		foreach ($case in @(
				@{ set = 'size=-1'; say = 'ValueError: size must be above 0, got -1' }, @{ set = 'sise=2'; say = 'no parameter called sise.*size, case' }
				@{ set = 'count=2.5'; say = 'not a int' }, @{ set = 'size=nan'; say = 'not a float' }, @{ set = 'case=exit'; say = 'called sys.exit' }, @{ set = 'case=none'; say = 'no objects' })) {
			Assert "fails: $($case.set)" ((Asset ($export + '-Set', $case.set)) -eq 1 -and $out -match $case.say -and $out -match 'Not published' -and (Get-FileHash $to).Hash -eq $first) $out
		}
		Assert 'fails: over the limit' ((Asset ($export + '-Limit', 'triangles=10')) -eq 1 -and $out -match '12 triangles, over this' -and (Get-FileHash $to).Hash -eq $first) $out
		Assert 'fails: takes too long, and nothing keeps running' ((Asset ($export + '-Set', 'case=hang', '-TimeoutSec', '7')) -eq 1 -and $out -match 'timed out' -and
			-not (Get-CimInstance Win32_Process -Filter "Name = 'blender.exe'" | Where-Object CommandLine -like "*$dir*")) $out
		Set-Content "$dir\bad.py" "PARAMS = {}`ndef build(p:`n    pass"
		Assert 'fails: syntax error, with its line' ((Asset '-Mode', 'inspect', '-Source', "$dir\bad.py") -eq 1 -and $out -match 'SyntaxError' -and $out -match 'line 2') $out
		Assert 'a lost node is refused' ((Asset ($export + '-Set', 'name=Crate')) -eq 1 -and $out -match 'would disappear: Box' -and (Get-FileHash $to).Hash -eq $first) $out
		Assert '  unless -Replace, which keeps the old file' ((Asset ($export + '-Set', 'name=Crate', '-Replace')) -eq 0 -and (Get-FileHash $to).Hash -ne $first -and
			(Get-FileHash "$(Get-Run "$dir\.asset\box")\previous.glb").Hash -eq $first) $out
		[IO.File]::WriteAllBytes($to, [byte[]](1..64))
		Assert 'a file from elsewhere is refused' ((Asset $export) -eq 1 -and $out -match "can't be read" -and (Get-Item $to).Length -eq 64) $out
		Assert 'at most five runs are kept' (@(Get-ChildItem "$dir\.asset\box" -Directory).Count -le 6)
		Copy-Item "$dir\box.py" "$game\art.py"
		Assert 'art inside the game without .gdignore is pointed out' ((Asset '-Mode', 'inspect', '-Source', "$game\art.py") -eq 0 -and $out -match 'WARN art.py is inside the game' -and -not (Test-Path "$game\.asset")) $out
	}
	'geometry' = {
		Set-Content "$dir\box.py" $cube
		foreach ($case in @(
				@{ set = 'flip'; exit = 1; say = 'opposite ways' }, @{ set = 'inside'; exit = 1; say = '1 inside-out' }, @{ set = 'hole'; exit = 1; say = '4 open edges' }
				@{ set = 'twice'; exit = 1; say = '1 duplicate' }, @{ set = 'sliver'; exit = 1; say = '1 degenerate' }, @{ set = 'gone'; exit = 1; say = 'texture Tex is missing' }
				@{ set = 'no uv'; exit = 1; say = 'no UV map' }, @{ set = 'noise'; exit = 0; say = 'WARN .*Noise.* feeds Base Color' }
				@{ set = 'smooth'; exit = 0; say = '48 triangles[\s\S]*WARN different modifier settings .*Box \(Smooth\)' })) {
			Assert "case $($case.set)" ((Asset '-Mode', 'inspect', '-Source', "$dir\box.py", '-Set', "case=$($case.set)") -eq $case.exit -and $out -match $case.say) $out
		}
		Assert 'an open shell that is not marked closed is fine' ((Asset '-Mode', 'inspect', '-Source', "$dir\box.py", '-Set', 'case=open') -eq 0 -and $out -notmatch 'WARN|edges') $out
	}
	'artist file' = {
		$art = "$dir\my art"; [void](New-Item -ItemType Directory "$art\textures")
		Set-Content "$dir\make.py" @'
import bpy, sys
out = sys.argv[-1]
img = bpy.data.images.new("wood", 128, 64); img.filepath_raw = out + "/textures/wood.png"; img.file_format = "PNG"; img.save()
bpy.data.images.remove(img)
cube = bpy.data.objects["Cube"]; cube.name = "Crate"  # with Camera and Light around it, as in the startup file
m = cube.data.materials[0]; m.name = "Wood"; m.use_backface_culling = True
tree = m.node_tree; node = tree.nodes.new("ShaderNodeTexImage"); node.image = bpy.data.images.load(out + "/textures/wood.png")
tree.links.new(node.outputs["Color"], next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"])
cut = bpy.data.objects.new("Cutter", cube.data.copy()); cut.location = (1, 1, 1); cut.hide_render = True
asset = bpy.data.collections.new("Asset"); other = bpy.data.collections.new("Notes")
for c in (asset, other): bpy.context.scene.collection.children.link(c)
for ob in (cube, bpy.data.objects["Light"], bpy.data.objects["Camera"]):
    for c in list(ob.users_collection): c.objects.unlink(ob)
    asset.objects.link(ob)
asset.objects.link(cut)
ref = bpy.data.objects.new("Reference", cube.data.copy()); ref.location.x = 5; other.objects.link(ref)
mod = cube.modifiers.new("Cut", "BOOLEAN"); mod.object = cut; mod.operation = "DIFFERENCE"; mod.solver = "EXACT"
bpy.ops.wm.save_as_mainfile(filepath=out + "/crate.blend")
bpy.ops.file.make_paths_relative(); bpy.ops.wm.save_mainfile()
asset.name = "Stuff"
bpy.ops.wm.save_as_mainfile(filepath=out + "/loose.blend")
'@
		& $blender --background --factory-startup --python-exit-code 1 --python "$dir\make.py" -- $art.Replace('\', '/') | Out-Null
		Remove-Item "$art\*.blend1"
		$game = New-Game 'My Game'; $to = "$game\assets\crate.glb"
		$before = Get-ChildItem $art -Recurse -File | ForEach-Object { "$($_.FullName) $($_.LastWriteTimeUtc.Ticks) $((Get-FileHash $_).Hash)" }
		Assert 'exports the Asset collection with its modifier and texture' ((Asset '-Mode', 'export', '-Source', "$art\crate.blend", '-To', $to) -eq 0 -and $out -match '\(artist\)' -and $out -match 'wood 128x64' -and $out -notmatch '12 triangles') $out
		Assert '  without camera, light and cutter' ($out -match 'left out.*Camera' -and $out -match 'left out.*Cutter' -and $out -notmatch 'Reference') $out
		Assert 'the artist''s files are untouched' (-not (Compare-Object $before @(Get-ChildItem $art -Recurse -File | Where-Object FullName -notlike '*\.asset\*' | ForEach-Object { "$($_.FullName) $($_.LastWriteTimeUtc.Ticks) $((Get-FileHash $_).Hash)" }))) $out
		Assert 'Godot finds the texture' ((Asset '-Mode', 'verify', '-Project', $game, '-Asset', 'res://assets/crate.glb') -eq 0 -and $out -match 'baseColorTexture: 128x64') $out
		Assert 'without a collection to export, it asks' ((Asset '-Mode', 'export', '-Source', "$art\loose.blend", '-To', "$game\assets\loose.glb") -eq 1 -and $out -match 'collection called Asset.*Stuff, Notes') $out
		Assert '  -Collection answers' ((Asset '-Mode', 'inspect', '-Source', "$art\loose.blend", '-Collection', 'Notes') -eq 0 -and $out -match 'Reference: 12 triangles') $out
		Assert 'a finished GLB can be inspected' ((Asset '-Mode', 'inspect', '-Source', $to) -eq 0 -and $out -match '\(runtime\)' -and $out -match 'wood 128x64' -and -not (Test-Path "$game\assets\.asset")) $out
	}
	'reimport' = {
		$game = New-Game 'My Game'; $to = "$game\assets\dispenser.glb"
		Copy-Item "$kit\skills\game-asset\examples\sand_dispenser.py" "$dir\dispenser.py"
		$export = '-Mode', 'export', '-Source', "$dir\dispenser.py", '-To', $to
		$verify = '-Mode', 'verify', '-Project', $game, '-Asset', 'res://assets/dispenser.glb', '-Scene', 'res://dispenser.tscn'
		Assert 'the example passes its own limits' ((Asset $export) -eq 0 -and $out -notmatch 'WARN' -and $out -match '2 materials') $out
		Set-Content "$game\dispenser.gd" "extends Node3D`n@export var open_angle := 10.0`nfunc _ready() -> void:`n`t(`$Model/Gate as MeshInstance3D).rotation_degrees.x = -open_angle"
		Set-Content "$game\dispenser.tscn" @'
[gd_scene format=3]

[ext_resource type="Script" path="res://dispenser.gd" id="1"]
[ext_resource type="PackedScene" path="res://assets/dispenser.glb" id="2"]

[node name="Dispenser" type="Node3D"]
script = ExtResource("1")
open_angle = 70.0

[node name="Model" parent="." instance=ExtResource("2")]

[node name="Gate" parent="Model" index="1"]
visible = false

[editable path="Model"]
'@
		Assert 'verify passes, and needs no Blender' ((Asset $verify 'X:\none.exe') -eq 0 -and $out -match 'still holds it, at Model' -and $out -match 'Gate: \(0\.37, 0\.234, 0\.068\) m, pivot \(0\.0, 0\.307, 0\.448\)') $out
		$import = Get-Content "$to.import" -Raw; $wrapper = (Get-FileHash "$game\dispenser.tscn").Hash
		$widths = $out
		Assert 'another width is published' ((Asset ($export + '-Set', 'width=0.9')) -eq 0) $out
		Assert '  and reaches the wrapper, whose own values stay' ((Asset $verify) -eq 0 -and $out -match 'Body: \(0\.935' -and $widths -match 'Body: \(0\.755' -and (Get-FileHash "$game\dispenser.tscn").Hash -eq $wrapper) $out
		Assert '  with the same UID and import settings' ((Get-Content "$to.import" -Raw) -eq $import)
		# Someone renames the gate and forces it
		(Get-Content "$dir\dispenser.py" -Raw).Replace('finish("Gate"', 'finish("Flap"') | Set-Content "$dir\dispenser.py"
		Assert 'a renamed gate is refused' ((Asset $export) -eq 1 -and $out -match 'would disappear: Gate') $out
		Assert '  and if forced, verify finds the broken wrapper' ((Asset ($export + '-Replace')) -eq 0 -and (Asset $verify) -eq 1 -and $out -match 'vanished') $out
		$bytes = [IO.File]::ReadAllBytes($to); [IO.File]::WriteAllBytes($to, $bytes[0..($bytes.Length / 2)])
		Assert 'half a file fails' ((Asset $verify) -eq 1) $out
		Assert 'an unknown asset cannot be checked' ((Asset '-Mode', 'verify', '-Project', $game, '-Asset', 'res://no.glb') -eq 2) $out
	}
	'sprite' = {
		Copy-Item "$kit\skills\game-asset\examples\sand_dispenser.py" "$dir\dispenser.py"
		$game = New-Game 'My Game'; $to = "$game\icons\dispenser.png"
		$sprite = '-Mode', 'sprite', '-Source', "$dir\dispenser.py", '-Size', '128', '-Display', '48'
		Assert 'draws and publishes it' ((Asset ($sprite + '-To', $to)) -eq 0 -and $out -match 'sprite 128 px') $out
		Add-Type -AssemblyName System.Drawing
		$picture = [System.Drawing.Bitmap]::new($to)
		try { $corner = $picture.GetPixel(0, 0).A; $middle = $picture.GetPixel(64, 64).A; $width = $picture.Width } finally { $picture.Dispose() }
		Assert '  transparent corner, solid middle, right size' ($corner -eq 0 -and $middle -eq 255 -and $width -eq 128) "$corner $middle $width"
		$text = ([Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes($to)) -split 'IDAT')[0]
		Assert '  no private paths or dates inside' (([regex]::Matches($text, 'IHDR|tEXt|iTXt|zTXt|eXIf|tIME|iCCP|sRGB').Value -join ' ') -cmatch '^IHDR tEXt( sRGB)?$' -and $text -match '"source":"\.\./dispenser\.py"')
		Assert 'may replace its own picture' ((Asset ($sprite + '-To', $to, '-View', 'yaw=0')) -eq 0 -and $out -match 'replaced') $out
		Copy-Item "$game\icon.svg" "$game\icons\hand.png"
		Assert 'but not one from elsewhere' ((Asset ($sprite + '-To', "$game\icons\hand.png")) -eq 1 -and $out -match 'wasn''t made by') $out
		Assert 'no room around it fails' ((Asset ($sprite + '-Margin', '0')) -eq 1 -and $out -match 'touches the edge') $out
	}
}

$bad = 0
$prepare = "$common"
$results = $groups.Keys | Where-Object { $_ -match $Only } | ForEach-Object { @{ name = $_; body = "$($groups[$_])" } } | ForEach-Object -ThrottleLimit $Parallel -Parallel {
	$kit = $using:kit; $root = $using:root; $blender = $using:exe.path
	$dir = "$root\$($_.name)"; [void](New-Item -ItemType Directory $dir)
	. "$kit\scripts\bounded-process.ps1"
	. ([scriptblock]::Create($using:prepare))
	$script:name = $_.name
	try { . ([scriptblock]::Create($_.body)) } catch { [pscustomobject]@{ group = $name; what = "stopped: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"; ok = $false; shown = '' } }
}
foreach ($result in $results | Where-Object { $_.PSObject.Properties['ok'] }) {
	Write-Output "$(if ($result.ok) { 'PASS' } else { 'FAIL' }) [$($result.group)] $($result.what)"
	if (-not $result.ok) { $bad++; if ($result.shown) { $result.shown -split "`n" | Select-Object -First 14 | ForEach-Object { "    $_" } } }
}
$total = @($results | Where-Object { $_.PSObject.Properties['ok'] }).Count
if (-not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore }
Write-Output "$(if ($bad) { "$bad of $total checks FAILED" } else { "All $total checks passed" }), $([math]::Round($clock.Elapsed.TotalSeconds))s$(if ($Keep) { ", files in $root" })"
exit [int]($bad -gt 0 -or -not $total)
