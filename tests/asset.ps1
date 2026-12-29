<#
.SYNOPSIS
  Regression tests for scripts/asset.ps1, the optional Blender workflow. Needs Blender and Godot. Takes about a minute and a half.
.DESCRIPTION
  Builds throwaway art folders and a game in the temp folder. Every case runs the real Blender, and the import checks the
  real Godot. The cases about a missing Blender run with BLENDER_EXE pointing nowhere.
  Exit codes: 0 all passed, 1 a check failed, 2 no Blender or no Godot.
.EXAMPLE
  pwsh -File tests/asset.ps1
  pwsh -File tests/asset.ps1 -Only sprite -Keep
#>
#Requires -Version 7.5
param([string]$Blender = '', [string]$Only = '', [int]$Parallel = 6, [switch]$Keep)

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
import bmesh, bpy, os, sys, time
PARAMS = {"size": 1.0, "case": "", "name": "Box", "count": 2, "flag": False}
def build(p):
    if p["size"] <= 0:
        raise ValueError(f"size must be above 0, got {p['size']}")
    if p["case"] == "exit": sys.exit(0)
    if p["case"] == "hang":
        while True: time.sleep(0.2)
    if p["case"] == "none": return None
    if p["case"] == "wait":  # until the test has done something
        here = os.path.join(os.path.dirname(__file__), p["name"]); open(here + ".started", "w").close()
        while not os.path.exists(here + ".go"): time.sleep(0.05)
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
    if p["case"] in ("no uv", "gone", "painted"):
        node = tree.nodes.new("ShaderNodeTexImage"); tree.links.new(node.outputs["Color"], shader.inputs["Base Color"])
        node.image = bpy.data.images.new("Tex", 16, 16)
        if p["case"] == "gone":
            node.image.source = "FILE"; node.image.filepath = "//not there.png"; mesh.uv_layers.new()
        if p["case"] == "painted":
            node.image.pixels = [1, 0, 0, 1] * 256; mesh.uv_layers.new()
    ob = bpy.data.objects.new(p["name"], mesh); bpy.context.scene.collection.objects.link(ob)
    ob["closed"] = p["case"] != "open"
    if p["case"] == "smooth": s = ob.modifiers.new("Smooth", "SUBSURF"); s.levels, s.render_levels = 1, 3
    spare = bpy.data.objects.new("Helper", mesh.copy()); bpy.context.scene.collection.objects.link(spare)
    return [ob]
'@
	# A tree of cubes: "Parent/Name", "+Name" for an empty, "@Name" for a copy of a collection. paint: "Name=Material+Material"
	$tree = @'
import bpy
PARAMS = {"tree": "", "paint": ""}
def build(p):
    link = bpy.context.scene.collection.objects.link
    paint = dict(entry.split("=") for entry in p["paint"].split())
    def material(name):
        m = bpy.data.materials.get(name) or bpy.data.materials.new(name); m.use_backface_culling = True; return m
    def cube(name, x):
        mesh = bpy.data.meshes.new(name); mesh.from_pydata([(x, 0, 0), (x + 1, 0, 0), (x, 1, 0), (x, 0, 1)], [], [(0, 2, 1), (0, 1, 3), (0, 3, 2), (1, 2, 3)])
        for m in paint.get(name, "Plain").split("+"): mesh.materials.append(material(m))
        for i, face in enumerate(mesh.polygons): face.material_index = i % len(mesh.materials)
        return bpy.data.objects.new(name, mesh)
    wheel = bpy.data.collections.new("Wheel")
    if "@" in p["tree"]: wheel.objects.link(cube("Tyre", 0))
    made = {}
    for i, entry in enumerate(p["tree"].split()):
        above, _, name = entry.rpartition("/")
        ob = bpy.data.objects.new(name[1:], None) if name[0] in "+@" else cube(name, 2 * i)
        if name[0] == "@": ob.instance_type = "COLLECTION"; ob.instance_collection = wheel; ob.location.x = 2 * i
        link(ob); made[entry.lstrip("+@")] = ob
        if above: ob.parent = made[above]
    return list(made.values())
'@
	function Start-Asset([string[]]$With, [string]$Log) {
		return Start-Process $shell ((@('-NoProfile', '-File', "$kit\scripts\asset.ps1", '-Blender', $blender) + $With | ForEach-Object { ConvertTo-Argument $_ }) -join ' ') -NoNewWindow -PassThru -RedirectStandardOutput $Log
	}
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
		Assert 'no mode: exits 2 and lists them' ((Asset @()) -eq 2 -and $out -match 'doctor, inspect, export, sprite, promote, verify') $out
		Assert 'help' (((Get-Help "$kit\scripts\asset.ps1" -Full | Out-String) -match 'BLENDER|Blender') -and $LASTEXITCODE -ne 1)
		$others = Get-ChildItem "$kit\scripts\*" -File -Include *.ps1, *.gd | Where-Object Name -notin 'asset.ps1', 'blender-path.ps1', 'asset_check.gd', 'blender-api.ps1', 'intelligence.ps1', 'doctor.ps1'  # the last two set up types for Blender scripts, when asked to, and say whether it is installed
		Assert 'no other script knows Blender, also not the Godot lookup and the cache it shares' (-not ($others | Select-String 'blender') -and 'api.ps1' -in $others.Name -and 'api-cache.ps1' -in $others.Name -and 'gdscript-lsp.ps1' -in $others.Name -and 'new-game.ps1' -in $others.Name)
		$takers = Get-ChildItem "$kit\scripts\*" -File -Include *.ps1 | Where-Object { $_ | Select-String 'blender-path\.ps1"|Invoke-Blender|Find-Blender' }
		Assert '  only the two Blender commands, the optional setup of its types and the doctor look for it, and the doctor never starts it' ((@($takers.Name | Sort-Object) -join ' ') -eq 'asset.ps1 blender-api.ps1 blender-path.ps1 doctor.ps1 intelligence.ps1' -and -not (Select-String -Path "$kit\scripts\doctor.ps1" -Pattern 'Invoke-Blender|& \$blender')) "$($takers.Name)"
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
		Assert 'a locked file fails cleanly' ($code -eq 1 -and $out -match 'Not published' -and -not (Get-ChildItem "$dir\.hidden parent" -Force | Where-Object Name -like '.box.glb*')) $out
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
		Assert 'a lost node is refused' ((Asset ($export + '-Set', 'name=Crate')) -eq 1 -and $out -match 'node Box disappears' -and (Get-FileHash $to).Hash -eq $first) $out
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
		Assert 'a renamed gate is refused' ((Asset $export) -eq 1 -and $out -match 'node Gate disappears') $out
		Assert '  and if forced, verify finds the broken wrapper' ((Asset ($export + '-Replace')) -eq 0 -and (Asset $verify) -eq 1 -and $out -match 'vanished') $out
		$previous = "$(Get-Run "$dir\.asset\dispenser")\previous.glb"; $old = (Get-Item $previous).LastWriteTimeUtc
		Copy-Item $previous $to
		Assert '  and the kept previous file, although older, puts it right' ($old -lt (Get-Item "$to.import").LastWriteTimeUtc -and (Asset $verify) -eq 0 -and $out -match 'Gate: ') $out
		Assert 'run directly, the check reports by its exit code' ((& $shell -NoProfile -Command ". '$kit\scripts\godot-path.ps1'; & (Find-Godot '') --headless --path '$game' --script '$kit\scripts\asset_check.gd' -- --asset=res://assets/dispenser.glb --scene=res://dispenser.tscn | Out-Null; `$LASTEXITCODE") -eq 0)
		$bytes = [IO.File]::ReadAllBytes($to); [IO.File]::WriteAllBytes($to, $bytes[0..($bytes.Length / 2)])
		Assert 'half a file fails' ((Asset $verify) -eq 1) $out
		Assert 'an unknown asset cannot be checked' ((Asset '-Mode', 'verify', '-Project', $game, '-Asset', 'res://no.glb') -eq 2) $out
	}
	'hierarchy' = {
		Set-Content "$dir\tree.py" $tree
		$game = New-Game 'My Game'
		function Export([string]$File, [string]$Tree, [string]$Paint = '', [switch]$Force) { Asset (@('-Mode', 'export', '-Source', "$dir\tree.py", '-To', "$game\$File.glb", '-Set', "tree=$Tree,paint=$Paint") + @(if ($Force) { '-Replace' })) }
		$first = Export 'a' 'Body Gate' 'Body=Paint Gate=Steel'
		$hash = (Get-FileHash "$game\a.glb").Hash
		foreach ($case in @(
				@{ what = 'moved under another node'; tree = 'Body Body/Gate'; paint = 'Body=Paint Gate=Steel'; say = 'node Gate disappears \(there is a new Body/Gate\)' }
				@{ what = 'renamed'; tree = 'Body Flap'; paint = 'Body=Paint Flap=Steel'; say = 'node Gate disappears' }
				@{ what = 'a mesh that becomes an empty'; tree = 'Body +Gate'; paint = 'Body=Paint+Steel'; say = 'node Gate changes from mesh to empty' }
				@{ what = 'a lost node, although a material now has its name'; tree = 'Body Rest'; paint = 'Body=Paint+Gate Rest=Steel'; say = 'node Gate disappears' }
				@{ what = 'a lost material, although a node now has its name'; tree = 'Body Gate Steel'; paint = 'Body=Paint Gate=Paint'; say = 'material Steel disappears' })) {
			Assert "refused: $($case.what)" ($first -eq 0 -and (Export 'a' $case.tree $case.paint) -eq 1 -and $out -match $case.say -and $out -notmatch 'node Body' -and (Get-FileHash "$game\a.glb").Hash -eq $hash) $out
		}
		Assert 'more nodes, children and materials are fine' ((Export 'a' 'Body Gate Gate/Pin +Mark' 'Body=Paint Gate=Steel+Glow') -eq 0 -and $out -match '\(replaced\)' -and $out -notmatch 'WARN replaced') $out
		Assert '-Replace overrides, and says what broke' ((Export 'a' 'Body' 'Body=Paint' -Force) -eq 0 -and $out -match 'WARN replaced, although node Gate disappears' -and $out -match 'WARN replaced, although material Steel') $out
		# Blender gives two copies of a collection the same names. Godot numbers them, so one more in front shifts the others.
		Assert 'equal names' ((Export 'b' '@Axle1 @Axle2 Pin.001 Pin_001') -eq 0) $out
		$nodes = (Get-Content "$(Get-Run "$dir\.asset\tree")\report.json" -Raw | ConvertFrom-Json).glb.nodes.PSObject.Properties
		Assert '  can be verified' ((Asset '-Mode', 'verify', '-Project', $game, '-Asset', 'res://b.glb') -eq 0) $out
		$seen = [regex]::Matches($out, '(?m)^  (\S+): \(.*pivot').ForEach{ $_.Groups[1].Value }
		Assert '  and Blender''s side expects the paths that Godot makes' ($seen.Count -eq 4 -and -not (Compare-Object $seen @($nodes | Where-Object Value -eq 'mesh').Name)) "$seen | $($nodes.Name)"
		Assert '  one more behind them is fine' ((Export 'b' '@Axle1 @Axle2 @Axle3 Pin.001 Pin_001') -eq 0) $out
		Assert '  one in front, which renames the others, is refused' ((Export 'b' '@Axle0 @Axle1 @Axle2 @Axle3 Pin.001 Pin_001') -eq 1 -and $out -match 'node Axle1/Tyre disappears') $out
	}
	'ownership' = {
		$here, $there = "$dir\one", "$dir\two"
		foreach ($folder in $here, $there) { [void](New-Item -ItemType Directory $folder); Set-Content "$folder\box.py" $cube }
		$game = New-Game 'My Game'
		$free = [char[]]'ZYXWVUTSRQP' | Where-Object { -not (Test-Path "${_}:\") } | Select-Object -First 2
		subst "$($free[0]):" $here; subst "$($free[1]):" $there
		try {
			Assert 'a source on another drive' ((Asset '-Mode', 'export', '-Source', "$($free[0]):\box.py", '-To', "$game\drive.glb") -eq 0) $out
			Assert '  is not the one of that name on a third' ((Asset '-Mode', 'export', '-Source', "$($free[1]):\box.py", '-To', "$game\drive.glb") -eq 1 -and $out -match 'another source, box.py in another folder') $out
			Assert '  and is still recognised' ((Asset '-Mode', 'export', '-Source', "$($free[0]):\BOX.py", '-To', "$game\drive.glb") -eq 0) $out
		} finally { $free | ForEach-Object { subst "${_}:" /D } }
		foreach ($kind in 'glb', 'png') {
			$to = "$game\box.$kind"
			$make = @('-Mode', $(if ($kind -eq 'glb') { 'export' } else { 'sprite' }), '-To', $to, '-Source')
			Assert "${kind}: publishes" ((Asset ($make + "$here\box.py", '-Set', 'case=')) -eq 0) $out
			$bytes = [IO.File]::ReadAllBytes($to); $text = [Text.Encoding]::Latin1.GetString($bytes)
			Assert "${kind}: says where it comes from without a path" ($text -match '"source":"box\.py","id":"[0-9a-f]{16}"' -and $text -notmatch [regex]::Escape($env:USERNAME) -and $text -notmatch 'ownership|My Game|[A-Z]:[\\/]')
			Assert "${kind}: same name, other folder" ((Asset ($make + "$there\box.py")) -eq 1 -and $out -match 'another source, box.py in another folder') $out
			$bytes[-30] = $bytes[-30] -bxor 1; [IO.File]::WriteAllBytes($to, $bytes)
			$edited = (Get-FileHash $to).Hash
			Assert "${kind}: an edit that left the note alone is noticed" ((Asset ($make + "$here\box.py")) -eq 1 -and $out -match 'was changed after' -and (Get-FileHash $to).Hash -eq $edited) $out
			# As 2.2.0 wrote it: a path, no id and no fingerprint. Spaces keep the length.
			$old = [regex]::Replace($text, '"id":"\w+",|,"content":"\w+"', { ' ' * $args[0].Length })
			[IO.File]::WriteAllBytes($to, [Text.Encoding]::Latin1.GetBytes($old))
			Assert "${kind}: a file from 2.2.0 is refused, with the way on" ((Asset ($make + "$here\box.py")) -eq 1 -and $out -match 'kept no fingerprint.*use -Replace this once') $out
			Assert "${kind}:   once" ((Asset ($make + "$here\box.py", '-Replace')) -eq 0 -and $out -match 'WARN replaced, although GodotKit 2.2.0' -and (Asset ($make + "$here\box.py")) -eq 0) $out
		}
	}
	'at the same time' = {
		Set-Content "$dir\box.py" $cube
		$game = New-Game 'My Game'; $to = "$game\box.glb"
		$export = '-Mode', 'export', '-Source', "$dir\box.py", '-To'
		function Start-Waiting([string]$Key, [string[]]$With) { Start-Asset ($With + '-Set', "case=wait,name=$Key") "$dir\$Key.log" }
		function Wait-Started([string[]]$Keys) { $end = [datetime]::Now.AddSeconds(40); while (@($Keys | Where-Object { Test-Path "$dir\$_.started" }).Count -lt $Keys.Count -and [datetime]::Now -lt $end) { Start-Sleep -Milliseconds 100 } }
		function Complete([string[]]$Keys, $Runs) { $Keys | ForEach-Object { Set-Content "$dir\$_.go" '' }; $Runs | ForEach-Object { [void]$_.WaitForExit(60000) } }

		$runs = 'A', 'B', 'C', 'D' | ForEach-Object { Start-Waiting $_ ($export + $to) }
		Wait-Started 'A', 'B', 'C', 'D'
		Complete 'A', 'B', 'C', 'D' $runs
		$won = @('A', 'B', 'C', 'D' | Where-Object { (Get-Content "$dir\$_.log" -Raw) -match 'PASS export' })
		$logs = ('A', 'B', 'C', 'D' | ForEach-Object { Get-Content "$dir\$_.log" -Raw }) -join "`n"
		Assert 'four exports to one new file: one wins' ($won.Count -eq 1 -and ([regex]::Matches($logs, 'it appeared while this ran').Count -eq 3)) $logs
		$winner = Get-ChildItem "$dir\.asset\box" -Directory | Where-Object { (Get-Content "$($_.FullName)\job.json" -Raw) -match """name"": ""$won""" }
		Assert '  whole, and nothing is left behind' ((Get-FileHash $to).Hash -eq (Get-FileHash "$($winner.FullName)\model.glb").Hash -and -not (Get-ChildItem $game -Force -Filter '.box*')) $logs

		# Next to it: files that look temporary but aren't this run's
		$others = "$to.tmp", "$game\.box.glb.0123456789abcdef0123456789abcdef.tmp"
		$others | ForEach-Object { Set-Content $_ 'mine' }
		$fakes = 1..7 | ForEach-Object { (New-Item -ItemType Directory "$dir\.asset\box\2099010$_-000000-1").FullName }
		foreach ($old in '20200101-000000-1', '20200102-000000-1') { [void](New-Item -ItemType Directory "$dir\.asset\box\$old"); Set-Content "$dir\.asset\box\$old\blender.log", "$dir\.asset\box\$old\model.blend" 'x' }
		(Get-Item "$dir\.asset\box\20200101-000000-1\model.blend").LastWriteTimeUtc = [datetime]::UtcNow.AddMinutes(1)
		$keys = 'changed', 'gone', 'held', 'other'
		$targets = @{ changed = $to; gone = "$game\gone.glb"; held = "$game\held.glb"; other = "$game\other.glb" }
		foreach ($key in 'gone', 'held') { Copy-Item $to $targets[$key] }
		$runs = foreach ($key in $keys) { Start-Waiting $key ($export + $targets[$key], '-Replace') }
		Wait-Started $keys
		$quick = Asset '-Mode', 'inspect', '-Source', "$dir\box.py"
		$kept = @(Get-ChildItem "$dir\.asset\box" -Directory).Name
		Assert 'cleaning up removes old runs' ($quick -eq 0 -and "$kept" -notmatch '20990101|20990102|20200102' -and "$kept" -match '20990103') "$kept"
		Assert '  but none that still runs' (@($runs | Where-Object { -not $_.HasExited }).Count -eq 4 -and @(Get-ChildItem "$dir\.asset\box" -Directory | Where-Object { (Get-Content "$($_.FullName)\job.json" -Raw -ErrorAction Ignore) -match '"case": "wait"' -and -not (Test-Path "$($_.FullName)\report.json") }).Count -eq 4) "$kept"
		Assert '  nor a .blend that was saved by hand' ("$kept" -match '20200101' -and $out -match 'WARN .*20200101-000000-1\\model.blend was saved by hand') $out
		Set-Content $to 'an artist saved this meanwhile'; Remove-Item $targets.gone; $before = (Get-FileHash $targets.held).Hash
		$hold = [IO.File]::Open($targets.held, 'Open', 'Read', 'Read')
		try { Complete $keys $runs } finally { $hold.Dispose() }
		$say = @{}; $keys | ForEach-Object { $say[$_] = Get-Content "$dir\$_.log" -Raw }
		Assert 'a file that changes meanwhile is left alone, also with -Replace' ($say.changed -match 'it changed while this ran' -and (Get-Content $to) -match 'artist') $say.changed
		Assert 'one that is removed does not come back' ($say.gone -match 'it was removed while this ran' -and -not (Test-Path $targets.gone)) $say.gone
		Assert 'one that cannot be replaced stays whole' ($say.held -match 'could not publish' -and (Get-FileHash $targets.held).Hash -eq $before) $say.held
		Assert 'an export to another file is not disturbed' ($say.other -match 'PASS export' -and (Test-Path $targets.other)) $say.other
		Assert 'other temporary files survive, ours do not' (@(Get-ChildItem $game -Force | Where-Object Name -match '\.tmp$|lock$').Count -eq 2 -and -not ($others | Where-Object { (Get-Content $_) -ne 'mine' }))
	}
	'promote' = {
		$art = "$dir\art"; [void](New-Item -ItemType Directory "$art\textures"); $game = New-Game 'My Game'; $to = "$game\box.glb"
		Set-Content "$art\box.py" $cube
		Assert 'a generated model' ((Asset '-Mode', 'export', '-Source', "$art\box.py", '-To', $to, '-Set', 'case=painted') -eq 0 -and $out -match 'Tex 16x16') $out
		$model = "$(Get-Run "$art\.asset\box")\model.blend"
		Assert '  can''t be exported from its run folder' ((Asset '-Mode', 'export', '-Source', $model, '-To', $to) -eq 2 -and $out -match 'will be deleted.*-Mode promote') $out
		# Someone finishes it by hand there, with a picture next to it
		Set-Content "$dir\finish.py" @'
import bpy, os, sys
here = os.path.dirname(bpy.data.filepath)
img = bpy.data.images.new("baked", 32, 32); img.filepath_raw = here + "/baked.png"; img.file_format = "PNG"; img.save(); bpy.data.images.remove(img)
tree = bpy.data.materials["Paint"].node_tree; node = tree.nodes.new("ShaderNodeTexImage"); node.image = bpy.data.images.load("//baked.png")
tree.links.new(node.outputs["Color"], next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Emission Color"])
bpy.data.objects["Box"].location.z = 2; bpy.ops.wm.save_mainfile()
'@
		& $blender --background --factory-startup $model --python-exit-code 1 --python "$dir\finish.py" | Out-Null
		$mine = "$art\hand\box.blend"
		$promote = '-Mode', 'promote', '-Source', $model, '-To', $mine
		Assert '  is saved as a file of yours' ((Asset $promote) -eq 0 -and $out -match 'baked.* inside the \.blend' -and (Test-Path $mine) -and @(Get-ChildItem "$art\hand" -Force).Count -eq 1) $out
		$hash = (Get-FileHash $mine).Hash
		Assert '  which is never overwritten, also not with -Replace' ((Asset ($promote + '-Replace')) -eq 1 -and $out -match 'never overwrites' -and (Get-FileHash $mine).Hash -eq $hash) $out
		Remove-Item (Split-Path $model) -Recurse
		Assert '  and is then a new source for the same file' ((Asset '-Mode', 'export', '-Source', $mine, '-To', $to) -eq 1 -and $out -match 'another source, box.py' -and $out -notmatch 'node|material') $out
		Assert '  with the edits and pictures, after the run folder is gone' ((Asset '-Mode', 'export', '-Source', $mine, '-To', $to, '-Replace') -eq 0 -and $out -match '\(artist\)' -and $out -match 'Tex 16x16' -and $out -match 'baked 32x32' -and $out -match 'pivot \(0, 2, 0\)') $out
		Assert '  while the generator no longer may' ((Asset '-Mode', 'export', '-Source', "$art\box.py", '-To', $to) -eq 1 -and $out -match 'another source, box.blend') $out
		Assert 'straight from a generator, with a value' ((Asset '-Mode', 'promote', '-Source', "$art\box.py", '-To', "$dir\new\big.blend", '-Set', 'size=2,case=painted') -eq 0 -and $out -match 'Box; 0 linked') $out
		Assert '  gives a file that exports as it is' ((Asset '-Mode', 'export', '-Source', "$dir\new\big.blend", '-To', "$game\big.glb") -eq 0 -and $out -match 'size 2 x 2 x 2 m' -and $out -match 'Tex 16x16' -and $out -notmatch 'Helper: ') $out
		Set-Content "$dir\make.py" @'
import bpy, sys
out = sys.argv[-1]
bolt = bpy.data.objects["Cube"]; bolt.name = "Bolt"; bolt.data.materials[0].use_backface_culling = True; bpy.ops.wm.save_as_mainfile(filepath=out + "/parts.blend")
img = bpy.data.images.new("wood", 128, 64); img.filepath_raw = out + "/textures/wood.png"; img.file_format = "PNG"; img.save(); bpy.data.images.remove(img)
bpy.ops.wm.read_homefile(use_factory_startup=True); bpy.ops.wm.save_as_mainfile(filepath=out + "/crate.blend")
cube = bpy.data.objects["Cube"]; cube.name = "Crate"; m = cube.data.materials[0]; m.use_backface_culling = True
node = m.node_tree.nodes.new("ShaderNodeTexImage"); node.image = bpy.data.images.load("//textures/wood.png")
m.node_tree.links.new(node.outputs["Color"], next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"])
with bpy.data.libraries.load("//parts.blend", link=True, relative=True) as (there, here): here.objects = ["Bolt"]
asset = bpy.data.collections.new("Asset"); bpy.context.scene.collection.children.link(asset)
for ob in (cube, here.objects[0]): asset.objects.link(ob)
bpy.ops.wm.save_mainfile()
'@
		& $blender --background --factory-startup --python-exit-code 1 --python "$dir\make.py" -- $art.Replace('\', '/') | Out-Null
		Remove-Item "$art\*.blend1"
		Assert 'relative links to a texture and a library' ((Asset '-Mode', 'promote', '-Source', "$art\crate.blend", '-To', "$dir\far\away\crate.blend") -eq 0 -and $out -match '2 linked' -and $out -notmatch 'WARN|full path') $out
		Assert '  still work from another folder' ((Asset '-Mode', 'inspect', '-Source', "$dir\far\away\crate.blend") -eq 0 -and $out -match 'wood 128x64' -and $out -match 'Bolt: 12 triangles') $out
		$run = Start-Asset '-Mode', 'promote', '-Source', "$art\box.py", '-To', "$art\late.blend", '-Set', 'case=wait,name=late' "$dir\late.log"
		$end = [datetime]::Now.AddSeconds(30); while (-not (Test-Path "$art\late.started") -and [datetime]::Now -lt $end) { Start-Sleep -Milliseconds 100 }
		Set-Content "$art\late.blend" 'the artist was faster'; Set-Content "$art\late.go" ''; [void]$run.WaitForExit(60000)
		Assert 'a file that appears meanwhile is not overwritten' ((Get-Content "$dir\late.log" -Raw) -match 'FAIL promote' -and (Get-Content "$art\late.blend") -match 'faster' -and -not (Get-ChildItem $art -Force -Filter '.*.blend*')) (Get-Content "$dir\late.log" -Raw)
		foreach ($case in @(@{ to = "$art\.asset\x.blend"; say = 'temporary files' }, @{ to = "$art\x.glb"; say = 'must end in .blend' })) { Assert "refused: $($case.say)" ((Asset '-Mode', 'promote', '-Source', "$art\box.py", '-To', $case.to) -eq 2 -and $out -match $case.say) $out }
	}
	'Godot check' = {
		. "$kit\scripts\godot-path.ps1"; $godot = Find-Godot ''
		$game = "$dir\game"; [void](New-Item -ItemType Directory $game)
		Set-Content "$game\project.godot" "config_version=5`n[application]`nconfig/features=PackedStringArray(""4.8"", ""Mobile"")`n[rendering]`nrenderer/rendering_method=""mobile"""
		# A tetrahedron, as triangles or as a strip, under whatever nodes a case needs
		function New-Glb([string]$Name, [string]$Nodes, [string]$Roots, [string]$Import = '', [int]$Strip = 0) {
			$bin = [IO.MemoryStream]::new(); $w = [IO.BinaryWriter]::new($bin)
			foreach ($f in 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1) { $w.Write([single]$f) }
			$index = if ($Strip) { 0, 1, 2, 3 } else { 0, 1, 2, 0, 2, 3, 0, 3, 1, 1, 3, 2 }
			foreach ($i in $index) { $w.Write([uint16]$i) }
			$part = { param($m) "{""attributes"":{""POSITION"":0},""indices"":1,""material"":$m,""mode"":$(if ($Strip) { 5 } else { 4 })}" }
			$json = "{""asset"":{""version"":""2.0""},""scene"":0,""scenes"":[{""nodes"":[$Roots]}],""nodes"":[$Nodes],""meshes"":[{""primitives"":[$(& $part 0)]},{""primitives"":[$(& $part 1),$(& $part 0)]}],""materials"":[{""name"":""Paint""},{""name"":""Steel-alpha""}],""buffers"":[{""byteLength"":$($bin.Length)}]," +
				"""bufferViews"":[{""buffer"":0,""byteLength"":48},{""buffer"":0,""byteOffset"":48,""byteLength"":$($index.Count * 2)}],""accessors"":[{""bufferView"":0,""componentType"":5126,""count"":4,""type"":""VEC3"",""min"":[0,0,0],""max"":[1,1,1]},{""bufferView"":1,""componentType"":5123,""count"":$($index.Count),""type"":""SCALAR""}]}"
			$json += ' ' * ((4 - $json.Length % 4) % 4)
			$file = [IO.BinaryWriter]::new([IO.File]::Create("$game\$Name.glb"))
			$file.Write([uint32]0x46546C67); $file.Write([uint32]2); $file.Write([uint32](28 + $json.Length + $bin.Length))
			$file.Write([uint32]$json.Length); $file.Write([uint32]0x4E4F534A); $file.Write([Text.Encoding]::ASCII.GetBytes($json))
			$file.Write([uint32]$bin.Length); $file.Write([uint32]0x004E4942); $file.Write($bin.ToArray()); $file.Dispose()
			if ($Import) { Set-Content "$game\$Name.glb.import" "[remap]`n`nimporter=""scene""`nimporter_version=1`ntype=""PackedScene""`n`n[params]`n`n$Import" }
		}
		$pair = '{"name":"Body","mesh":0,"translation":[1,0,0]},{"name":"Gate","mesh":1,"translation":[2,0,0],"rotation":[0,0.7071068,0,0.7071068],"scale":[1,2,3],"children":[2]},{"name":"Pin","mesh":0}'
		New-Glb 'equal' '{"name":"A","children":[1]},{"name":"Gate","mesh":0,"translation":[1,0,0]},{"name":"B","children":[3]},{"name":"Gate","mesh":1,"translation":[2,0,0]},{"name":"Gate2","mesh":1},{"mesh":0},{"name":"a.b*?","mesh":0},{"name":"Not in the scene","mesh":0}' '0,2,4,5,6'
		New-Glb 'matrix' '{"name":"M","mesh":0,"matrix":[0,0,-2,0,0,2,0,0,2,0,0,0,5,6,7,1],"children":[1]},{"name":"Mirrored","mesh":0,"scale":[-1,1,1]}' '0'
		New-Glb 'strip' '{"name":"S","mesh":0}' '0' -Strip 1
		New-Glb 'named' '{"name":"Wall-col","mesh":0,"children":[1]},{"name":"Lamp","mesh":0},{"name":"Old-noimp","mesh":0}' '0,2'
		New-Glb 'bigger' $pair '0,1' 'nodes/root_scale=100.0'
		New-Glb 'bigger_root' $pair '0,1' "nodes/root_scale=100.0`nnodes/apply_root_scale=false"
		New-Glb 'skipped' $pair '0,1' '_subresources={"nodes": {"PATH:Body": {"import/skip_import": true}}}'
		New-Glb 'own_material' $pair '0,1' '_subresources={"materials": {"Paint": {"use_external/enabled": true, "use_external/path": "res://red.tres"}}}'
		Set-Content "$game\red.tres" "[gd_resource type=""StandardMaterial3D"" format=3]`n`n[resource]`nalbedo_color = Color(1, 0, 0, 1)"
		$wrong = [ordered]@{ turned = 'Gate is turned'; scaled = 'Gate is turned .*scaled'; shifted = 'Gate has its pivot'; moved = 'Gate is in the file but not in the imported scene, where Body/Gate is'; swapped = 'Gate, surface 0 has the material Paint, the file says Steel'; thinner = 'Gate, surface 0 has 1 triangles in Godot and 4' }
		foreach ($spoilt in $wrong.Keys) { New-Glb $spoilt $pair '0,1' 'import_script/path="res://spoil.gd"' }
		Set-Content "$game\spoil.gd" @'
@tool
extends EditorScenePostImport
func _post_import(scene: Node) -> Object:
	var gate := scene.get_node("Gate") as MeshInstance3D
	match get_source_file().get_file().get_basename():
		"turned": gate.rotation.y = 0.0
		"scaled": gate.scale.z = 1.0
		"shifted": gate.position.x = 2.1
		"moved":
			gate.reparent(scene.get_node("Body"), false)
		"swapped":
			var first := gate.mesh.surface_get_material(0)
			gate.mesh.surface_set_material(0, gate.mesh.surface_get_material(1))
			gate.mesh.surface_set_material(1, first)
		"thinner":
			var mesh := ArrayMesh.new()
			for i in 2:
				var arrays := gate.mesh.surface_get_arrays(i)
				if i == 0:
					arrays[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX].slice(0, 3)
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				mesh.surface_set_material(i, gate.mesh.surface_get_material(i))
			gate.mesh = mesh
	return scene
'@
		Set-Content "$game\wrapper.tscn" "[gd_scene format=3]`n`n[ext_resource type=""PackedScene"" path=""res://matrix.glb"" id=""1""]`n`n[node name=""Root"" type=""Node3D""]`n`n[node name=""Model"" parent=""."" instance=ExtResource(""1"")]`n`n[node name=""Gone"" parent=""Model"" index=""0""]`nvisible = false`n`n[editable path=""Model""]"
		function Direct([string[]]$With) {
			$ended = Invoke-BoundedProcess $godot (@('--headless', '--path', $game, '--script', "$kit\scripts\asset_check.gd", '--') + $With) 60 "$dir\direct.log"
			$script:out = [IO.File]::ReadAllText("$dir\direct.log").Replace("`r", ''); return $ended.exit
		}
		$verify = '-Mode', 'verify', '-Project', $game, '-Asset'
		Assert 'equal, missing and odd names are matched, without Blender' ((Asset ($verify + 'res://equal.glb') 'X:\none.exe') -eq 0 -and $out -match 'B/Gate2: .*pivot \(2\.0' -and $out -match 'Gate22: ' -and $out -match 'Mesh: ' -and $out -match '5 mesh') $out
		foreach ($case in @(
				@{ name = 'matrix'; say = 'M: .*turned \(0\.0, 90\.0, 0\.0\) and scaled \(2\.0' }, @{ name = 'strip'; say = 'S: .* 2 triangles' }, @{ name = 'named'; say = 'NOTE Wall-col[\s\S]*Wall/Lamp: ' }
				@{ name = 'bigger'; say = 'NOTE Root Scale is 100[\s\S]*Gate: \(100\.0' }, @{ name = 'bigger_root'; say = 'NOTE Root Scale is 100[\s\S]*whole: \(\d{3}' }
				@{ name = 'skipped'; say = 'NOTE Body is skipped by' }, @{ name = 'own_material'; say = 'NOTE Body uses the game''s own res://red.tres instead of Paint' })) {
			Assert "agrees: $($case.name)" ((Direct "--asset=res://$($case.name).glb") -eq 0 -and $out -match $case.say) $out
		}
		foreach ($spoilt in $wrong.Keys) { Assert "differs: $spoilt" ((Direct "--asset=res://$spoilt.glb") -eq 1 -and $out -match "CHECK FAIL: $($wrong[$spoilt])" -and [regex]::Matches($out, 'CHECK FAIL').Count -le 2) $out }
		Assert '  also through asset.ps1' ((Asset ($verify + 'res://swapped.glb')) -eq 1 -and $out -match 'FAIL asset' -and $out -match 'import script') $out
		Assert 'a wrapper that changes a lost node fails' ((Direct '--asset=res://matrix.glb', '--scene=res://wrapper.tscn') -eq 1 -and $out -match 'refers to .*Model/Gone, which is gone') $out
		Assert 'no file, or no argument, is no pass' ((Direct '--asset=res://none.glb') -eq 1 -and (Direct '--scene=res://wrapper.tscn') -eq 1) $out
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
		Assert '  no private paths or dates inside' (([regex]::Matches($text, 'IHDR|tEXt|iTXt|zTXt|eXIf|tIME|iCCP|sRGB').Value -join ' ') -cmatch '^IHDR tEXt( sRGB)?$' -and $text -match '"source":"dispenser\.py"')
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
