<#
.SYNOPSIS
  Regression tests for the API lookups, scripts/api.ps1 and scripts/blender-api.ps1. Takes about a minute.
.DESCRIPTION
  The groups that start with "prepared" need neither engine: a small stand-in, compiled here with the C# compiler of Windows, delivers prepared
  data, fails, hangs or writes rubbish, and notes each time it is started. The groups "Godot", "Blender" and "a game" use the real ones, through
  the stand-in where starts are counted, and compare the data with what the running engine says. Without the engine they are listed as SKIP.
  Everything goes to the temp folder, also what would be in %LOCALAPPDATA%.
  Exit codes: 0 all passed, 1 a check failed, 2 the stand-in could not be made.
.EXAMPLE
  pwsh -File tests/api.ps1
  pwsh -File tests/api.ps1 -Only prepared -Keep
#>
#Requires -Version 7
param([string]$Blender = '', [string]$Only = '', [int]$Parallel = 6, [switch]$Keep)

$ErrorActionPreference = 'Stop'
$kit = (Resolve-Path "$PSScriptRoot\..").Path
. "$kit\scripts\godot-path.ps1"
. "$kit\scripts\blender-path.ps1"
$godot = Find-Godot ''
$found = Find-Blender $Blender
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit api tests $PID"
[void](New-Item -ItemType Directory $root)

Set-Content "$root\standin.cs" @'
using System; using System.Diagnostics; using System.IO; using System.Threading;
class StandIn {
    static int Main(string[] args) {
        string self = Process.GetCurrentProcess().MainModule.FileName, to = null;
        for (int i = 0; ; i++) try { File.AppendAllText(self + ".started", string.Join(" ", args) + "\n"); break; } catch (IOException) { if (i > 100) throw; Thread.Sleep(20); }
        string mode = Environment.GetEnvironmentVariable("STANDIN_MODE"), from = Environment.GetEnvironmentVariable("STANDIN_FROM");
        if (mode == "proxy") {
            string line = Environment.CommandLine;
            int end = line[0] == '"' ? line.IndexOf('"', 1) + 1 : line.IndexOf(' ');
            ProcessStartInfo real = new ProcessStartInfo(from, end < 0 ? "" : line.Substring(end)); real.UseShellExecute = false;
            Process p = Process.Start(real); p.WaitForExit(); return p.ExitCode;
        }
        if (mode == "fail") { Console.WriteLine("ERROR: the stand-in failed"); return 3; }
        if (mode == "hang") Thread.Sleep(600000);
        if (mode != "copy" && mode != "garbage") return 0;
        foreach (string a in args) if (a.StartsWith("--out=")) to = a.Substring(6);
        if (to == null && Array.IndexOf(args, "--python") >= 0) to = args[args.Length - 1];
        if (to == null) { File.WriteAllText("extension_api.json", "{}"); return 0; }
        foreach (string f in Directory.GetFiles(from)) File.Copy(f, Path.Combine(to, Path.GetFileName(f)), true);
        if (mode == "garbage") File.WriteAllText(Path.Combine(to, "scopes.jsonl"), "{broken");
        Console.WriteLine("API DONE"); return 0;
    }
}
'@
$csc = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (Test-Path $csc) { & $csc /nologo /out:"$root\standin.exe" "$root\standin.cs" | Out-Null }
if (-not (Test-Path "$root\standin.exe")) { Write-Output "CANNOT RUN: $csc made no stand-in"; exit 2 }

$common = {
	$ErrorActionPreference = 'Stop'
	$shell = (Get-Process -Id $PID).Path
	function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { [pscustomobject]@{ group = $script:name; what = $What; ok = $Ok; shown = $Shown } }
	# Its own copy of the stand-in, in a folder with spaces
	function New-Engine([string]$Name) { [void](New-Item -ItemType Directory -Force "$dir\my $Name"); Copy-Item "$root\standin.exe" "$dir\my $Name\$Name.exe"; return "$dir\my $Name\$Name.exe" }
	function Get-Starts([string]$Exe) { return @(if (Test-Path "$Exe.started") { [IO.File]::ReadAllLines("$Exe.started") }).Count }
	# The environment belongs to the whole process, which the groups share, so it is only set for the child
	$local = "$dir\my local"; $roaming = "$dir\my roaming"
	[void](New-Item -ItemType Directory $local, $roaming)
	function Join-Environment([hashtable]$Also) {
		$all = @{ LOCALAPPDATA = $local; APPDATA = $roaming; GODOT = $engine; BLENDER_EXE = $modeller; STANDIN_MODE = $mode; STANDIN_FROM = $from }
		foreach ($key in $Also.Keys) { $all[$key] = $Also[$key] }
		return $all
	}
	function Invoke-Kit([string]$Script, [string[]]$With, [hashtable]$Also = @{}, [string]$In = '') {
		$log = "$root\$([IO.Path]::GetRandomFileName()).log"
		$ended = Invoke-BoundedProcess $shell (@('-NoProfile', '-File', "$kit\scripts\$Script.ps1") + $With) 150 $log $In -Environment (Join-Environment $Also)
		$script:out = [IO.File]::ReadAllText($log).Replace("`r", '').Trim()
		$script:seconds = $ended.seconds
		return $ended.exit
	}
	function Api([Parameter(ValueFromRemainingArguments)][string[]]$With) { return Invoke-Kit 'api' $With }
	function Bapi([Parameter(ValueFromRemainingArguments)][string[]]$With) { return Invoke-Kit 'blender-api' $With }
	function Json { try { return ConvertFrom-Json $script:out } catch { return [pscustomobject]@{ status = "not JSON: $script:out"; exit = -1 } } }
	$engine = $modeller = "$dir\nowhere.exe"; $mode = 'trap'; $from = ''

	# Prepared data in the form that both engines write
	function Set-Data([string]$To, [object[]]$Records, [hashtable]$Info) {
		[void](New-Item -ItemType Directory -Force $To)
		$at = 0; $lines = ''; $index = ''; $symbols = ''
		foreach ($r in $Records) {
			$line = (ConvertTo-Json $r -Depth 12 -Compress) + "`n"; $size = [Text.Encoding]::UTF8.GetByteCount($line)
			$lines += $line; $index += "$($r.name)`t$at`t$size`n"; $at += $size
			$symbols += "$($r.name)`t$($r.name)`t$($r.kind)`t`t$($r.brief)`t`n"
			foreach ($m in $r.members) { $symbols += "$($m.name)`t$($r.name)`t$($m.kind)`t$($m.signature)`t$($m.description)`t$($m.keywords)`n" }
		}
		foreach ($file in @{ 'scopes.jsonl' = $lines; 'scopes.tsv' = $index; 'symbols.tsv' = $symbols; 'info.json' = (ConvertTo-Json $Info -Depth 6) }.GetEnumerator()) { [IO.File]::WriteAllText("$To\$($file.Key)", $file.Value) }
	}
	function New-Method([string]$Name, [string]$Text = '', [string]$Kind = 'method') { return @{ kind = $Kind; name = $Name; signature = "$Name() -> void"; returns = 'void'; arguments = @(); description = $Text } }
	$long = "The first sentence is short. $('It goes on with many words that nobody asked for. ' * 40)`nAnother paragraph.`nNote: mind the gap.`n``````" + "`nvar example = 1`n``````"
	$info = @{ version = '9.9.stable.test.abc'; docs = '9.9'; counts = @{ classes = 7; members = 9 }; source = 'a test'; missing = @() }
	$classes = @(
		@{ kind = 'class'; name = 'Object'; brief = 'Base.'; description = ''; members = @((New-Method 'free' 'Deletes it.'), (New-Method 'changed' '' 'signal')) }
		@{ kind = 'class'; name = 'Node'; inherits = 'Object'; brief = 'A node.'; description = 'About nodes.'; members = @(
				(New-Method 'add_child' $long), (New-Method 'ready' 'When ready.' 'signal'), @{ kind = 'property'; name = 'mode'; type = 'Node.Mode'; default = '0'; signature = 'mode: Node.Mode = 0'; setter = 'set_mode'; getter = 'get_mode'; description = 'The mode.' }
				@{ kind = 'enum'; name = 'Mode'; bitfield = $false; signature = 'Mode (40 values)'; description = ''; values = @(1..40 | ForEach-Object { , @("MODE_$_", "$_") }) }, @{ kind = 'method'; name = 'old'; signature = 'old() -> void'; arguments = @(); description = ''; deprecated = 'Use new.' }) }
		@{ kind = 'class'; name = 'Sprite'; inherits = 'Node'; brief = 'A picture.'; description = ''; members = @(@{ kind = 'property'; name = 'mode'; type = 'Node.Mode'; default = '7'; signature = 'mode: Node.Mode = 7'; overrides = 'Node'; description = '' }, (New-Method 'changed' '' 'signal')) }
		@{ kind = 'class'; name = 'Vector2'; brief = ''; description = ''; members = @(@{ kind = 'constructor'; name = 'Vector2'; signature = 'Vector2() -> Vector2'; arguments = @(); description = 'Zero.' }, @{ kind = 'constructor'; name = 'Vector2'; signature = 'Vector2(x: float, y: float) -> Vector2'; arguments = @(); description = 'Both.' }) }
		@{ kind = 'class'; name = '@GlobalScope'; brief = ''; description = ''; members = @((New-Method 'lerp' 'Between two values.')) }
		@{ kind = 'class'; name = 'Böse'; brief = "Not only ASCII: $([char]0xD7) $([char]0x201C)x$([char]0x201D)"; description = ''; members = @() }
		@{ kind = 'class'; name = 'Many'; brief = ''; description = ''; members = @(1..60 | ForEach-Object { New-Method "touch_$_" 'Something to find.' }) }
	)
	$argument = @{ kind = 'argument'; name = 'export_apply'; type = 'bool'; default = $false; description = 'Apply modifiers'; signature = 'export_apply: bool = False' }
	$socket = { param($i, $n, $on, $id = $n) @{ index = $i; id = $id; name = $n; type = 'NodeSocketFloat'; active = $on; default = 0.5 } }
	$types = @(
		@{ kind = 'type'; name = 'Object'; base = 'bpy_struct'; description = 'An object'; members = @(@{ kind = 'property'; name = 'location'; type = 'float'; array = @(3); signature = 'location: float[3]'; description = 'Where it is'; soft_range = @(-10, 10) }) }
		@{ kind = 'operator'; name = 'bpy.ops.export_scene.gltf'; idname = 'EXPORT_SCENE_OT_gltf'; description = 'Export'; defined_in = 'the add-on x'; members = @($argument, @{ kind = 'argument'; name = 'export_format'; type = 'enum'; dynamic = $true; description = ''; signature = 'export_format: enum' }) }
		@{ kind = 'function'; name = 'bmesh.ops.bevel'; signature = 'bevel(bm, offset=0)'; description = ''; partial = 'no descriptions'; members = @() }
		@{ kind = 'class'; name = 'mathutils.Vector'; signature = 'Vector(seq)'; description = 'A vector'; members = @((New-Method 'slerp' 'Turns' 'function')) }
		@{ kind = 'type'; name = 'ShaderNodeBsdfPrincipled'; description = ''; members = @(@{ kind = 'property'; name = 'method'; type = 'enum'; items = @(@('A', 'a'), @('B', 'b')); signature = 'method: enum A|B'; description = '' }); node = @{ label = 'P'; tree = 'ShaderNodeTree'; settings = @{ method = 'A' }
				inputs = @((& $socket 0 'Value' $true), (& $socket 1 'Value' $true 'Value_001'), (& $socket 2 'Extra' $false)); outputs = @(); changes = @{ method = @{ B = @{ inputs = @((& $socket 0 'Value' $true), (& $socket 1 'Value' $false 'Value_001'), (& $socket 2 'Extra' $true)); outputs = @() } } } } }
	)
}

$groups = [ordered]@{
	'prepared: answers' = {
		$engine = New-Engine 'godot'; $mode = 'copy'; $from = "$dir\data"
		Set-Data $from $classes $info
		Assert 'nothing made yet: exits 3 and says what to run' ((Api -Class Node) -eq 3 -and $out -match '^NO CACHE: ' -and $out -match 'Add -Build to this command, or run: pwsh .*api\.ps1" -Build') $out
		Assert '  as JSON too' ((Api -Class Node -Json) -eq 3 -and (Json).status -eq 'no_cache' -and (Json).exit -eq 3 -and (Json).command -match '-Build$') $out
		Assert '  and the engine wasn''t started' ((Get-Starts $engine) -eq 0)
		Assert '-Build with a question answers it in the same run' ((Api -Build -Class Node -Member add_child) -eq 0 -and $out -match '(?s)^PASS build: Godot 9\.9.*\nNode\.add_child\(\) -> void  \(method\)  \[Godot 9\.9\.stable') $out
		$starts = Get-Starts $engine
		$first = $out
		Assert 'a long description is cut, the note kept, the example left out' ($first.Length -lt 800 -and $first -match 'The first sentence is short' -and $first -match 'Note: mind the gap' -and $first -notmatch 'example' -and $first -match '-Detail shows \d+ more') "$($first.Length): $first"
		Assert '  -Detail has all of it' ((Api -Class Node -Member add_child -Detail) -eq 0 -and $out -match 'var example' -and $out -match 'Another paragraph' -and $out.Length -gt 1500 -and $out.Length -lt 7000) "$($out.Length)"
		Assert '  a link to that version' ($first.Contains('https://docs.godotengine.org/en/9.9/classes/class_node.html#class-node-method-add-child')) $first
		Assert 'inherited: names the class it comes from' ((Api -Class Sprite -Member add_child) -eq 0 -and $out -match '^Node\.add_child.*inherited by Sprite') $out
		Assert 'signal' ((Api -Class Sprite -Signal ready) -eq 0 -and $out -match '^Node\.ready.*signal, inherited by Sprite') $out
		Assert '  -Signal finds no method' ((Api -Class Node -Signal add_child) -eq 1 -and $out -match '^UNKNOWN: .*no signal add_child') $out
		Assert 'an overridden default: the property, and whose default' ((Api -Class Sprite -Member mode) -eq 0 -and $out -match '^Node\.mode' -and $out -match 'Sprite changes the default to 7') $out
		Assert 'a setter leads to its property' ((Api -Class Node -Member 'set_mode()') -eq 0 -and $out -match 'Node\.mode' -and $out -match 'set_mode\(\) is the setter') $out
		Assert 'the values of a long enum are limited' ($out -match 'MODE_12 = 12 and 28 more' -and $out -notmatch 'MODE_13') $out
		Assert '  -Detail has all' ((Api -Class Node -Member Mode -Detail) -eq 0 -and $out -match 'MODE_40 = 40') $out
		Assert 'deprecated' ((Api -Class Node -Member old) -eq 0 -and $out -match 'DEPRECATED: Use new') $out
		Assert 'overloads: all of them' ((Api -Class Vector2 -Member Vector2 -Json) -eq 0 -and (Json).results.Count -eq 2 -and (Json).results[1].signature -match 'x: float') $out
		Assert 'another case: found, and said' ((Api -Class NODE -Member Add_Child) -eq 0 -and $out -match 'class is written Node' -and $out -match 'written add_child') $out
		Assert 'without -Class: a global function' ((Api -Member lerp) -eq 0 -and $out -match '^lerp\(\).*of @GlobalScope') $out
		Assert '  or the only class that has it' ((Api -Member free) -eq 0 -and $out -match '^Object\.free') $out
		Assert '  several have it: exits 4 and names them' ((Api -Member changed) -eq 4 -and $out -match '^AMBIGUOUS: 2 classes have changed.*Object, Sprite') $out
		Assert '    as JSON' ((Api -Member changed -Json) -eq 4 -and (Json).status -eq 'ambiguous' -and (Json).classes.Count -eq 2) $out
		Assert 'unknown member: exits 1 with a suggestion' ((Api -Class Sprite -Member ad_child) -eq 1 -and $out -match '^UNKNOWN: ' -and $out -match 'similar: add_child') $out
		Assert '  as JSON' ((Api -Class Sprite -Member ad_child -Json) -eq 1 -and (Json).status -eq 'unknown' -and (Json).suggestions -contains 'add_child') $out
		Assert 'unknown class' ((Api -Class Sprit) -eq 1 -and $out -match 'similar: Sprite') $out
		Assert 'search: ten at most, and how many there are' ((Api -Search touch) -eq 0 -and $out -match '^10 of 60 for' -and ($out -split "`n").Count -eq 11 -and $out.Length -lt 1500) $out
		Assert '  -Limit' ((Api -Class Many -Search touch -Limit 3 -Json) -eq 0 -and (Json).results.Count -eq 3 -and (Json).total -eq 60) $out
		Assert '  exact first, also in descriptions' ((Api -Search mode -Limit 2) -eq 0 -and ($out -split "`n")[1] -match ' mode' -and (Api -Search deletes) -eq 0 -and $out -match 'Object\.free') $out
		Assert '  in a class without a hit: its ancestors, and says so' ((Api -Class Sprite -Search child) -eq 0 -and $out -match 'Node\.add_child' -and $out -match 'nothing in Sprite itself') $out
		Assert '  nothing at all' ((Api -Search zzzz -Json) -eq 1 -and (Json).status -eq 'unknown') $out
		Assert 'a class: its line of ancestors, names limited' ((Api -Class Many) -eq 0 -and $out -match 'method \(60\)' -and $out -match 'and 40 more') $out
		Assert '  -Inherited: also theirs' ((Api -Class Sprite -Inherited) -eq 0 -and $out -match '^Sprite < Node < Object' -and $out -match 'add_child' -and $out -match 'free') $out
		Assert 'text is ASCII where it can be, JSON always' ((Api -Class Böse) -eq 0 -and $out -match 'ASCII: x "x"' -and (Api -Class Böse -Json) -eq 0 -and $out -cnotmatch '[^\x00-\x7F]' -and (Json).result.brief[-1] -eq [char]0x201D) $out
		foreach ($case in @(@(), @('-Class', 'Node', '-Member', 'a', '-Signal', 'b'), @('-Inherited', '-Search', 'x'), @('-Class', 'Node', '-Limit', '-1'), @('-Member', 'a', '-Search', 'b'))) {
			Assert "refused: $($case -join ' ')" ((Api @case -Json) -eq 2 -and (Json).status -eq 'cannot_run' -and (Json).message) $out
		}
		Assert 'none of these started the engine' ((Get-Starts $engine) -eq $starts) (Get-Starts $engine)
	}
	'prepared: the data' = {
		$engine = New-Engine 'godot'; $mode = 'copy'; $from = "$dir\data"
		Set-Data $from $classes $info
		Assert 'engine not there: exits 2, as JSON too' ((Api -Class Node -Godot "$dir\none.exe") -eq 2 -and $out -match '^CANNOT RUN: Godot not found at' -and (Api -Class Node -Godot "$dir\none.exe" -Json) -eq 2 -and (Json).status -eq 'cannot_run') $out
		Assert 'first build' ((Api -Build -Json) -eq 0 -and (Json).status -eq 'ok' -and (Json).info.counts.classes -eq 7) $out
		$starts = Get-Starts $engine
		Assert 'second one has nothing to do' ((Api -Build) -eq 0 -and $out -match 'fits, nothing to do' -and (Get-Starts $engine) -eq $starts) $out
		$base = "$local\GodotKit\api\godot"
		$folder = (Get-ChildItem $base -Directory).FullName
		$data = { "$folder\$((Get-Content "$folder\manifest.json" -Raw | ConvertFrom-Json).data)" }
		Assert '  in a folder named after version and build' ((Split-Path $folder -Leaf) -match '^9\.9\.stable\.test\.abc-[0-9a-f]{10}$' -and (Test-Path "$(& $data)\scopes.jsonl")) $folder
		[void](New-Item -ItemType Directory "$folder\someone's", "$base\else"); Set-Content "$folder\someone's\file.txt" 'x'
		$old = & $data
		Assert '-Refresh starts it again and replaces the data' ((Api -Refresh) -eq 0 -and (Get-Starts $engine) -eq 2 * $starts -and (& $data) -ne $old -and -not (Test-Path $old)) $out
		Assert '  folders it didn''t make stay, and -Status names them' ((Test-Path "$folder\someone's\file.txt") -and (Api -Status) -eq 0 -and $out -match "someone's" -and $out -match 'else' -and $out -match '^OK: Godot') $out
		foreach ($case in @{ mode = 'fail'; say = 'exit code 3' }, @{ mode = 'silent'; say = 'no API dump' }, @{ mode = 'garbage'; say = 'do not fit together' }) {
			$mode = $case.mode; $before = & $data
			Assert "a refresh that ends in '$($case.mode)' exits 5" ((Api -Refresh) -eq 5 -and $out -match "^FAIL build: .*$($case.say)" -and $out -match 'still there and in use') $out
			Assert '  and the old data still answers' ((& $data) -eq $before -and (Api -Class Node -Member add_child) -eq 0) $out
		}
		$mode = 'hang'
		Assert 'one that hangs is stopped' ((Api -Refresh -TimeoutSec 3 -Json) -eq 5 -and (Json).status -eq 'build_failed' -and (Json).kept -and (Json).message -match '3s' -and (Test-Path (Json).log) -and (Api -Class Node) -eq 0) $out
		Assert '  its process is gone' (-not (Get-Process | Where-Object Path -eq $engine))
		$mode = 'copy'
		Assert '  no half-made folders are left' (-not (Get-ChildItem $base -Directory -Filter '.build-*' -Force)) ((Get-ChildItem $base -Force).Name -join ', ')

		$manifest = Get-Content "$folder\manifest.json" -Raw
		foreach ($bad in '{"schema": 1, "da', '[]', '', '{"schema": 1, "data": "gone", "files": {}}') {
			Set-Content "$folder\manifest.json" $bad
			Assert "damaged manifest '$bad': exits 3" ((Api -Class Node -Json) -eq 3 -and (Json).status -eq 'damaged_cache') $out
		}
		Set-Content "$folder\manifest.json" $manifest.Replace('"schema": 1', '"schema": 0')
		Assert 'made by another version of the kit: not used' ((Api -Class Node -Json) -eq 3 -and (Json).status -eq 'stale_cache') $out
		Assert '  -Build replaces it' ((Api -Build -Class Node) -eq 0 -and $out -match 'PASS build') $out
		$file = "$(& $data)\scopes.jsonl"; $bytes = [IO.File]::ReadAllBytes($file)
		[IO.File]::WriteAllBytes($file, $bytes[0..99])
		Assert 'a data file cut short: exits 3' ((Api -Class Node -Json) -eq 3 -and (Json).status -eq 'damaged_cache') $out
		$bytes[50] = 0; [IO.File]::WriteAllBytes($file, $bytes)
		Assert 'one byte changed: -Status sees it' ((Api -Status -Json) -eq 3 -and (Json).status -eq 'damaged_cache') $out
		Assert '  -Refresh repairs it' ((Api -Refresh) -eq 0 -and (Api -Status) -eq 0 -and $out -match '^OK') $out

		(Get-Item $engine).LastWriteTimeUtc = (Get-Date).AddDays(-3)
		Assert 'the engine was replaced: old data isn''t used' ((Api -Class Node -Json) -eq 3 -and (Json).status -eq 'stale_cache' -and (Json).message -match 'has changed since.*9\.9') $out
		$info.version = '10.0.stable.test.def'; Set-Data $from $classes $info
		Assert '  -Build makes new data, next to the old' ((Api -Build -Class Node) -eq 0 -and $out -match 'Godot 10\.0' -and @(Get-ChildItem $base -Directory | Where-Object Name -match '^\d').Count -eq 2) $out
		$other = New-Engine 'godot beside it'
		Assert 'a second install has its own' ((Api -Class Node -Godot $other) -eq 3 -and (Api -Build -Godot $other) -eq 0 -and (Api -Class Node) -eq 0) $out
		$info.missing = @('property defaults'); Set-Data $from $classes $info
		Assert 'data that lacks something is called partial' ((Api -Refresh -Class Node -Json) -eq 0 -and (Json).status -eq 'partial' -and (Json).missing -contains 'property defaults' -and (Api -Class Node) -eq 0 -and $out -match 'partial: this data lacks property defaults') $out

		$modeller = New-Engine 'blender'; Set-Data $from $types (@{ version = '9.9-b'; docs = '9.9'; counts = @{ types = 5 }; source = 'a test'; missing = @(); python_exe = ''; modules = @(); profile = @('--x'); capabilities = @{ blender = '9.9'; addons = @{}; cycles = @{} } })
		Assert 'the other lookup: the same rules' ((Bapi -Type Object) -eq 3 -and (Bapi -Build -Type Object -Member location) -eq 0 -and $out -match 'Object\.location: float\[3\]' -and $out -match 'in the interface -10 to 10') $out
		$mode = 'fail'
		Assert '  a failed refresh' ((Bapi -Refresh -Json) -eq 5 -and (Json).kept -and (Bapi -Type Object) -eq 0) $out
		$starts = Get-Starts $modeller
		Assert '  argument, function without descriptions, node with a setting' ((Bapi -Operator export_scene.gltf -Member export_format) -eq 0 -and $out -match 'not listed here' -and (Bapi -Symbol bmesh.ops.bevel -Json) -eq 0 -and (Json).status -eq 'partial' -and
			(Bapi -Node ShaderNodeBsdfPrincipled) -eq 0 -and $out -match 'more than one is called Value' -and $out -match 'switched off: \[2\] Extra' -and (Bapi -Node ShaderNodeBsdfPrincipled -Set method=b) -eq 0 -and $out -match '\[2\] Extra: Float' -and $out -notmatch 'more than one') $out
		Assert '  unknown names, wrong arguments' ((Bapi -Operator export_scene.gltf -Member export_aply -Json) -eq 1 -and (Json).suggestions -contains 'export_apply' -and (Bapi -Type Object -Node x -Json) -eq 2 -and (Json).status -eq 'cannot_run') $out
		Assert '  none of these started it' ((Get-Starts $modeller) -eq $starts)
		Assert 'and neither started the other engine' (-not (Get-Content "$modeller.started" | Where-Object { $_ -match 'dump-extension-api|api_extract' }) -and -not (Get-Content "$engine.started" | Where-Object { $_ -match '--background|extract_api' }))
	}
	'prepared: at the same time' = {
		$engine = New-Engine 'godot'; $mode = 'copy'; $from = "$dir\data"
		Set-Data $from $classes $info
		$environment = @{ LOCALAPPDATA = $local; GODOT = $engine; STANDIN_MODE = 'copy'; STANDIN_FROM = $from }
		$start = { param($with, $log)
			$psi = [Diagnostics.ProcessStartInfo]::new($shell, "-NoProfile -File `"$kit\scripts\api.ps1`" $with"); $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true
			foreach ($key in $environment.Keys) { $psi.Environment[$key] = $environment[$key] }
			$p = [Diagnostics.Process]::Start($psi); [pscustomobject]@{ p = $p; text = $p.StandardOutput.ReadToEndAsync() } }
		$three = @(1..3 | ForEach-Object { & $start '-Build -Class Node -Json' })
		$three | ForEach-Object { $_.p.WaitForExit() }
		Assert 'three first builds: one is made, all answer' (-not ($three | Where-Object { $_.p.ExitCode -ne 0 -or ($_.text.Result | ConvertFrom-Json).result.name -ne 'Node' }) -and (Get-Starts $engine) -eq 2) "$($three.p.ExitCode) $(Get-Starts $engine) $($three.text.Result)"
		$readers = @(); $writers = @()
		foreach ($round in 1..4) { $writers += & $start '-Refresh'; $readers += 1..4 | ForEach-Object { & $start '-Class Node -Member add_child -Json' }; Start-Sleep -Milliseconds 300 }
		$writers + $readers | ForEach-Object { $_.p.WaitForExit() }
		Assert 'four refreshes and sixteen readers: every answer is whole' (-not ($writers.p.ExitCode -ne 0) -and -not ($readers | Where-Object { $_.p.ExitCode -ne 0 -or ($_.text.Result | ConvertFrom-Json).result.name -ne 'add_child' })) "$($writers.p.ExitCode) | $($readers.p.ExitCode) | $(($writers + $readers | Where-Object { $_.p.ExitCode } | ForEach-Object { $_.text.Result }) -join "`n")"
		$folder = (Get-ChildItem "$local\GodotKit\api\godot" -Directory).FullName
		Assert '  and one copy of the data is left' (@($folder).Count -eq 1 -and @(Get-ChildItem $folder -Directory).Count -eq 1) ((Get-ChildItem "$local\GodotKit\api\godot" -Recurse -Name) -join ', ')
	}
	'Godot' = {
		$engine = New-Engine 'godot'; $mode = 'proxy'; $from = $godot
		Assert 'the real one: builds and answers' ((Api -Build -Class CharacterBody2D -Member move_and_slide) -eq 0 -and $out -match 'CharacterBody2D\.move_and_slide\(\) -> bool') $out
		$made = $out; $starts = Get-Starts $engine
		Assert '  leaves the user''s Godot folders alone' (-not (Get-ChildItem $roaming) -and (Get-ChildItem $local -Name) -eq 'GodotKit') "$(Get-ChildItem $roaming, $local -Name)"
		Assert 'inherited signal' ((Api -Class CharacterBody2D -Signal tree_exiting) -eq 0 -and $out -match '^Node\.tree_exiting\(\)') $out
		Assert 'enum, with values' ((Api -Class Node -Member process_mode) -eq 0 -and $out -match 'PROCESS_MODE_INHERIT = 0' -and $out -match 'PROCESS_MODE_DISABLED = 4') $out
		Assert 'default arguments and types' ((Api -Class MultiMesh -Member set_instance_transform_2d -Json) -eq 0 -and (Json).result.arguments[1].type -eq 'Transform2D' -and (Api -Class Node -Member add_child) -eq 0 -and $out -match 'force_readable_name: bool = false, internal: Node\.InternalMode = 0') $out
		Assert 'built-in type, global function, annotation' ((Api -Class Vector2 -Member move_toward) -eq 0 -and $out -match 'delta: float\) -> Vector2' -and (Api -Member lerp) -eq 0 -and $out -match '@GlobalScope' -and (Api -Member '@export_range') -eq 0 -and $out -match '@export_range\(min: float') $out
		Assert 'static and virtual' ((Api -Class FileAccess -Member open) -eq 0 -and $out -match '^static FileAccess\.open\(' -and (Api -Class Node -Member _process) -eq 0 -and $out -match '^virtual Node\._process\(delta: float\)') $out
		Assert 'deprecated and native' ((Api -Class TileMap) -eq 0 -and $out -match 'DEPRECATED: .*TileMapLayer' -and (Api -Class Node -Member _process -Detail) -eq 0 -and $out -match 'for a GDExtension: hash \d+; delta: double') $out
		Assert 'limited search' ((Api -Class RenderingServer -Search texture -Limit 5) -eq 0 -and ($out -split "`n").Count -eq 6 -and $out.Length -lt 1000) $out
		Assert 'exact name first' ((Api -Search InputEventScreenTouch) -eq 0 -and ($out -split "`n")[1] -match '^  class InputEventScreenTouch') $out
		Assert 'a name from Godot 3' ((Api -Class KinematicBody2D) -eq 1 -and $out -match '^UNKNOWN') $out
		Assert 'warm answers started no engine' ((Get-Starts $engine) -eq $starts) (Get-Starts $engine)

		# Everything the running engine tells about itself, against the data. Then what ClassDB doesn't know, against --doctool.
		$folder = (Get-ChildItem "$local\GodotKit\api\godot" -Directory).FullName
		$data = "$folder\$((Get-Content "$folder\manifest.json" -Raw | ConvertFrom-Json).data)"
		[void](New-Item -ItemType Directory "$dir\check", "$dir\docs")
		Set-Content "$dir\check\check.gd" @'
extends SceneTree
func _initialize() -> void:
	var data := {}
	var accessors := {}
	for line: String in FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]).split("\n", false):
		var record: Dictionary = JSON.parse_string(line)
		data[record.name] = {}
		for member: Dictionary in record.members:
			data[record.name][member.kind + " " + member.name] = member
			for side: String in ["setter", "getter"]:
				if member.has(side): accessors[member[side]] = true
	var seen := {"classes": 0, "methods": 0, "signals": 0, "constants": 0, "defaults": 0}
	var wrong: PackedStringArray = []
	var hidden: PackedStringArray = []
	for name: String in ClassDB.get_class_list():
		if not data.has(name):
			hidden.append(name)
			continue
		seen.classes += 1
		for method: Dictionary in ClassDB.class_get_method_list(name, true):
			if method.name.begins_with("_") and not method.flags & METHOD_FLAG_VIRTUAL or accessors.has(method.name): continue
			var known: Dictionary = data[name].get("method " + method.name, {})
			if not known:
				wrong.append("no method %s.%s" % [name, method.name])
				continue
			seen.methods += 1
			var same: bool = known.arguments.size() == method.args.size() and known.arguments.filter(func(a: Dictionary) -> bool: return a.has("default")).size() == method.default_args.size()
			for i: int in method.args.size():
				same = same and known.arguments[i].name == method.args[i].name
			if not same: wrong.append("arguments of %s.%s" % [name, method.name])
		for one: Dictionary in ClassDB.class_get_signal_list(name, true):
			if one.name.begins_with("_"): continue  # private, also undocumented by Godot
			var known: Dictionary = data[name].get("signal " + one.name, {})
			if not known or known.arguments.size() != one.args.size(): wrong.append("signal %s.%s" % [name, one.name])
			seen.signals += 1
		for one: String in ClassDB.class_get_integer_constant_list(name, true):
			if int(data[name].get("constant " + one, {"value": "-99"}).value) != ClassDB.class_get_integer_constant(name, one): wrong.append("constant %s.%s" % [name, one])
			seen.constants += 1
		for one: Dictionary in ClassDB.class_get_property_list(name, true):
			var known: Dictionary = data[name].get("property " + one.name, {})
			if known.has("default") and one.type in [TYPE_BOOL, TYPE_INT]:
				var live: Variant = ClassDB.class_get_property_default_value(name, one.name)
				if typeof(live) not in [TYPE_BOOL, TYPE_INT]: continue  # null for an abstract class; and a Vector2 of OpenXR is listed as an int
				seen.defaults += 1
				if str(live) != known.default: wrong.append("default of %s.%s" % [name, one.name])
	print("SEEN ", JSON.stringify(seen))
	print("HIDDEN ", ",".join(hidden))
	print("WRONG %d %s" % [wrong.size(), ", ".join(wrong.slice(0, 12))])
	print("LIVE %s %s %s" % [lerp(0.0, 10.0, 0.5), ClassDB.class_has_signal("CharacterBody2D", "tree_exiting"), ClassDB.class_has_method("Node", "no_such_thing")])
	quit()
'@
		$private = @{ LOCALAPPDATA = "$dir\docs"; APPDATA = "$dir\docs" }
		$run = Invoke-BoundedProcess $godot @('--headless', '--no-header', '--path', "$dir\check", '--script', "$dir\check\check.gd", '--quit-after', '2000', '--', "$data\scopes.jsonl") 60 "$dir\check.log" -Environment $private
		$said = [IO.File]::ReadAllText("$dir\check.log")
		$seen = if ($said -match 'SEEN (\{.+\})') { ConvertFrom-Json $Matches[1] }
		Assert "all of ClassDB agrees: $($seen.classes) classes, $($seen.methods) methods, $($seen.signals) signals, $($seen.constants) constants, $($seen.defaults) defaults" ($run.exit -eq 0 -and $said -match 'WRONG 0 ' -and $seen.classes -gt 900 -and $seen.methods -gt 8000) $said
		Assert '  and the functions themselves work as described' ($said -match 'LIVE 5\.0 true false') $said
		$run = Invoke-BoundedProcess $godot @('--headless', '--doctool', "$dir\docs") 60 "$dir\docs.log" "$dir\check" $private
		$hidden = @(if ($said -match '(?m)^HIDDEN (.+?)\r?$') { $Matches[1] -split ',' })
		$xmls = @(Get-ChildItem "$dir\docs" -Recurse -Filter '*.xml').BaseName
		Assert "the $($hidden.Count) classes that the data lacks are internal: --doctool has none of them" ($xmls.Count -gt 1000 -and -not ($hidden | Where-Object { $_ -in $xmls })) "$($xmls.Count) files; $($hidden | Where-Object { $_ -in $xmls })"
		$records = [IO.File]::ReadAllLines("$data\scopes.jsonl")  # not ReadLines, which stays open when the pipeline stops early
		$bad = foreach ($name in '@GlobalScope', '@GDScript', 'Vector2', 'String', 'Array', 'Dictionary', 'Color', 'Label') {
			$xml = [xml](Get-Content -LiteralPath (Get-ChildItem "$dir\docs" -Recurse -Filter "$name.xml").FullName -Raw)
			$line = $records | Where-Object { $_.Contains("`"name`":`"$name`",") -and $_ -match "^\{`"kind`":`"class`",`"name`":`"$([regex]::Escape($name))`"" } | Select-Object -First 1
			$record = ConvertFrom-Json $line
			$theirs = foreach ($set in @{ at = $xml.class.methods.method; kind = 'method' }, @{ at = $xml.class.annotations.annotation; kind = 'annotation' }, @{ at = $xml.class.constructors.constructor; kind = 'constructor' }) { foreach ($m in $set.at | Where-Object { $_ }) { "$($set.kind) $($m.name)($(($m.param | Where-Object { $_ } | ForEach-Object { "$($_.name)=$($_.default)" }) -join ','))" } }
			$theirs = @($theirs) + @($xml.class.theme_items.theme_item | Where-Object { $_ } | ForEach-Object { "theme $($_.data_type) $($_.name)" })
			$ours = foreach ($m in $record.members | Where-Object { $_.kind -in 'method', 'annotation', 'constructor' -or $_.kind -like 'theme *' }) { if ($m.kind -like 'theme *') { "$($m.kind) $($m.name)" } else { "$($m.kind) $($m.name)($(($m.arguments | Where-Object { $_ } | ForEach-Object { "$($_.name)=$($_.default)" }) -join ','))" } }
			$difference = Compare-Object @($theirs) @($ours)
			if ($difference -or @($ours).Count -lt 10) { "${name}: $(@($ours).Count) $(($difference | Select-Object -First 4 | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" }) -join '; ')" }
		}
		Assert 'built-in types, global functions, annotations and theme items agree with --doctool' (-not $bad) ($bad -join "`n")
	}
	'Blender' = {
		$modeller = New-Engine 'blender'; $mode = 'proxy'; $from = $blender
		Assert 'the real one: builds, and says it measured just now' ((Bapi -Build -Capabilities) -eq 0 -and $out -match 'measured just now' -and $out -match 'export_scene\.gltf' -and $out -match 'io_scene_gltf2 \d' -and $out -match 'CYCLES' -and $out -match 'Nothing was rendered to test a device') $out
		$starts = Get-Starts $modeller
		Assert '  later it says when' ((Bapi -Capabilities -Json) -eq 0 -and (Json).measured -eq 'cached' -and -not (Json).device_tested) $out
		Assert '  started once, with the profile of the asset workflow' ($starts -eq 1 -and (Get-Content "$modeller.started") -match '^--background --factory-startup --disable-autoexec --offline-mode --python-exit-code 1 --python ') (Get-Content "$modeller.started")
		$ask = [ordered]@{}
		$ask.segments = $(if ((Bapi -Type BevelModifier -Member segments -Json) -eq 0) { (Json).result })
		$ask.apply = $(if ((Bapi -Operator export_scene.gltf -Member export_apply -Json) -eq 0) { (Json).result })
		$ask.shader = $(if ((Bapi -Node ShaderNodeBsdfPrincipled -Json) -eq 0) { (Json).result })
		$ask.mix = $(if ((Bapi -Node ShaderNodeMix -Set data_type=RGBA -Json) -eq 0) { (Json).result })
		$ask.geometry = $(if ((Bapi -Node GeometryNodeMeshCube -Json) -eq 0) { (Json).result })
		$ask.bevel = $(if ((Bapi -Symbol bmesh.ops.bevel -Json) -eq 0) { (Json).result })
		$ask.slerp = $(if ((Bapi -Symbol mathutils.Vector.slerp -Json) -eq 0) { (Json).result })
		[IO.File]::WriteAllText("$dir\ask.json", (ConvertTo-Json $ask -Depth 12))
		$folder = (Get-ChildItem "$local\GodotKit\api\blender" -Directory).FullName
		$data = "$folder\$((Get-Content "$folder\manifest.json" -Raw | ConvertFrom-Json).data)"
		Set-Content "$dir\live.py" @'
import bmesh, bpy, json, mathutils, sys
folder, data = sys.argv[-2:]
ask = json.load(open(folder + "/ask.json", encoding="utf-8")); wrong = []
def check(what, ok):
    if not ok: wrong.append(what)
p = bpy.types.BevelModifier.bl_rna.properties["segments"]
check("segments", (ask["segments"]["default"], ask["segments"]["range"], ask["segments"]["soft_range"]) == (p.default, [p.hard_min, p.hard_max], [p.soft_min, p.soft_max]))
ob = bpy.data.objects["Cube"]; made = ob.modifiers.new("B", "BEVEL"); made.segments = 5000
check("segments is clamped to the range", made.segments == ask["segments"]["range"][1])
p = bpy.ops.export_scene.gltf.get_rna_type().properties["export_apply"]
check("export_apply", ask["apply"]["default"] == p.default and ask["apply"]["description"] == p.description)
shader = bpy.data.materials.new("T").node_tree; geometry = bpy.data.node_groups.new("T", "GeometryNodeTree")
def compare(what, node, told):
    for side in ("inputs", "outputs"):
        live = [(s.identifier, s.name, s.bl_idname, s.enabled and not s.is_unavailable) for s in getattr(node, side)]
        check(f"{what} {side}", live and live == [(s["id"], s["name"], s["type"], s["active"]) for s in told[side]])
    for s in told["inputs"]:
        value = getattr(node.inputs[s["index"]], "default_value", None)
        if isinstance(value, float): check(f"{what} default of {s['name']}", abs(value - s["default"]) < 1e-4)
compare("Principled", shader.nodes.new("ShaderNodeBsdfPrincipled"), ask["shader"])
mix = shader.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"; compare("Mix", mix, ask["mix"])
check("a name finds the socket that is on", mix.inputs["A"].identifier == next(s["id"] for s in ask["mix"]["inputs"] if s["name"] == "A" and s["active"]))
compare("Mesh Cube", geometry.nodes.new("GeometryNodeMeshCube"), ask["geometry"])
check("bmesh.ops.bevel", ask["bevel"]["signature"].startswith("bevel(") and ask["bevel"]["signature"].split(") -> ")[0][6:] in bmesh.ops.bevel.__doc__)
turned = mathutils.Vector((1, 0, 0)).slerp((0, 1, 0), 0.5, None)
check("slerp", ask["slerp"]["signature"].startswith("slerp(other, factor, fallback=None") and abs(turned.x - turned.y) < 1e-6 and type(turned).__name__ == ask["slerp"]["returns"][0]["type"])
# Every operator and every type, by name and number of members
index = {}
for line in open(data + "/scopes.jsonl", encoding="utf-8"):
    r = json.loads(line); index[r["name"]] = r
count = 0
for module in dir(bpy.ops):
    for name in dir(getattr(bpy.ops, module)):
        live = {p.identifier for p in getattr(getattr(bpy.ops, module), name).get_rna_type().properties} - {"rna_type"}; count += 1
        check(f"bpy.ops.{module}.{name}", live == {m["name"] for m in index.get(f"bpy.ops.{module}.{name}", {"members": []})["members"]} and f"bpy.ops.{module}.{name}" in index)
types = 0
for name in ("Object", "Mesh", "Material", "Scene", "NodeTree", "Image", "Camera", "BevelModifier", "SubsurfModifier"):
    r, rna, live = index[name], getattr(bpy.types, name).bl_rna, set()
    while r:
        live |= {m["name"] for m in r["members"]}; r = index.get(r.get("base"))
    types += 1; check(f"members of {name}", {p.identifier for p in rna.properties} - {"rna_type"} | set(rna.functions.keys()) <= live)
print("OPERATORS", count, "TYPES", types); print("WRONG", len(wrong), wrong[:10])
'@
		$run = Invoke-BoundedProcess $blender @('--background', '--factory-startup', '--disable-autoexec', '--offline-mode', '--python-exit-code', '1', '--python', "$dir\live.py", '--', $dir, $data) 60 "$dir\live.log" $dir
		$said = [IO.File]::ReadAllText("$dir\live.log")
		Assert 'modifier, exporter argument, sockets, bmesh and mathutils agree with the running Blender' ($run.exit -eq 0 -and $said -match '(?m)^WRONG 0 ' -and $said -match 'OPERATORS (\d+)' -and [int]$Matches[1] -gt 2000) (($said -split "`n" | Select-Object -Last 14) -join "`n")

		Set-Content "$dir\good one.py" @'
import bmesh, bpy
from bpy import ops as O
class Mine(bpy.types.Operator):
    bl_idname = "my.own"; bl_label = "x"
    def execute(self, context): return {"FINISHED"}
open(__file__ + ".ran", "w").close()
bpy.ops.my.own()
bpy.ops.mesh.primitive_cube_add("EXEC_DEFAULT", False, size=2)
O.export_scene.gltf(filepath="x.glb", export_apply=True, export_image_format="WEBP")
bmesh.ops.bevel(bmesh.new(), geom=[], offset=0.1, affect="EDGES")
tree = bpy.data.materials.new("m").node_tree
mix = tree.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.inputs["A"].default_value = (1, 0, 0, 1)
math = tree.nodes.new("ShaderNodeMath"); math.operation = "SINE"; math.inputs["Value"].default_value = 1
def other(node): node.inputs["Anything"]; node.operation = "NOPE"
'@
		Set-Content "$dir\bad one.py" @'
import bmesh, bpy
open(__file__ + ".ran", "w").close()
bpy.ops.export_scene.gltf(filepath="x.glb", export_aply=True)
bpy.ops.mesh.primitive_cube_ad()
bpy.ops.export_scene.gltf(export_image_format="WEBPP", **{})
bmesh.ops.bevel(bmesh.new(), offsett=1)
tree = bpy.data.materials.new("m").node_tree
a = tree.nodes.new("ShaderNodeBsdfPrincipal")
b = tree.nodes.new("ShaderNodeBsdfPrincipled"); b.inputs["Base Colour"].default_value = (1, 0, 0, 1)
c = tree.nodes.new("ShaderNodeMath"); c.operation = "SINUS"
d = tree.nodes.new("ShaderNodeMix"); d.inputs["A_Color"]
bpy.ops.export_scene.gltf(export_format="GLB")
'@
		Set-Content "$dir\broken.py" "def build(p:`n    pass"
		Assert 'preflight: a good script has no findings' ((Bapi -CheckScript "$dir\good one.py") -eq 0 -and $out -match '^PASS check: .* 0 error\(s\), 0 warning\(s\), 0 not checked') $out
		Assert '  a bad one: each on its line, with a correction' ((Bapi -CheckScript "$dir\bad one.py") -eq 1 -and $out -match '7 error\(s\), 1 warning\(s\), 2 not checked' -and $out -match 'line 3: error: .*did you mean export_apply' -and $out -match 'line 4: error: .*primitive_cube_add' -and $out -match 'line 5: error: .*WEBP' -and
			$out -match 'line 6: error: .*did you mean offset' -and $out -match 'line 8: error: .*ShaderNodeBsdfPrincipled' -and $out -match 'line 9: error: .*Base Color' -and $out -match 'line 10: error: .*can''t be ''SINUS''' -and $out -match "line 11: warning: .*switched off") $out
		Assert '  a syntax error, as JSON' ((Bapi -CheckScript "$dir\broken.py" -Json) -eq 1 -and (Json).status -eq 'problems' -and (Json).findings[0].text -match '^syntax' -and (Json).findings[0].line -ge 1) $out
		Assert '  none of them was run' (-not (Get-ChildItem $dir -Filter '*.ran'))
		Assert '  the kit''s own example and runner pass' ((Bapi -CheckScript "$kit\skills\game-asset\examples\sand_dispenser.py") -eq 0 -and (Bapi -CheckScript "$kit\scripts\blender\run_asset.py") -eq 0 -and (Bapi -CheckScript "$kit\scripts\blender\extract_api.py") -eq 0) $out
		Assert '  no such file' ((Bapi -CheckScript "$dir\none.py" -Json) -eq 2 -and (Json).status -eq 'cannot_run') $out
		Assert 'warm answers and preflight started no Blender' ((Get-Starts $modeller) -eq $starts) (Get-Starts $modeller)
		# NVIDIA's driver keeps its own cache there when Cycles asks for devices
		Assert 'nothing went to the user''s folders' ("$(Get-ChildItem $roaming, $local -Name | Where-Object { $_ -ne 'NVIDIA' })" -eq 'GodotKit') "$(Get-ChildItem $roaming, $local -Name)"
	}
	'a game' = {
		# A stand-in Blender in every place where it is looked for: if anything starts it, that shows
		$modeller = New-Engine 'blender'
		$path = @{ PATH = "$(Split-Path $modeller);$env:PATH" }
		$engine = $godot
		$game = "$dir\My Game"
		Assert 'new-game' ((Invoke-Kit 'new-game' @('-Project', $game, '-PackageId', 'com.godotkit.api') $path) -eq 0) $out
		Assert 'check and verify' ((Invoke-Kit 'check' @('-Project', $game) $path) -eq 0 -and (Invoke-Kit 'verify' @('-Project', $game, '-Mode', 'Full') $path) -eq 0) $out
		Assert '  made no API data' (-not (Test-Path "$local\GodotKit"))
		# The command as an ordinary session reads it in the game's CLAUDE.md, run in the game's folder
		$hint = @(Get-Content "$game\CLAUDE.md" | Where-Object { $_ -match 'api\.ps1' })
		$command = if ("$hint" -match '`(pwsh [^`]*api\.ps1[^`]*)`') { $Matches[1] }
		Assert 'the game''s CLAUDE.md has the lookup in one line' ($hint.Count -eq 1 -and $hint[0].Length -lt 330 -and $command) "$hint"
		$ask = { param($shell2, $with) $log = "$dir\ask.log"; $e = Invoke-BoundedProcess $shell2 $with 60 $log $game -Environment (Join-Environment $path); $script:out = [IO.File]::ReadAllText($log).Trim(); $e.exit }
		Assert '  without data it says what to add' ((& $ask $shell @('-NoProfile', '-Command', "$command; exit `$LASTEXITCODE")) -eq 3 -and $out -match 'Add -Build') $out
		Assert '  with -Build it answers' ((& $ask $shell @('-NoProfile', '-Command', "$command -Build; exit `$LASTEXITCODE")) -eq 0 -and $out -match 'Node\.add_child\(node: Node') $out
		$bash = 'C:\Program Files\Git\bin\bash.exe'
		if (Test-Path $bash) { Assert '  from Bash too' ((& $ask $bash @('-c', $command)) -eq 0 -and $out -match 'Node\.add_child\(node: Node') $out }
		Assert 'with no Blender to be found' ((Invoke-Kit 'api' @('-Class', 'Node', '-Member', 'add_child') @{ BLENDER_EXE = 'X:\none.exe'; PATH = "$env:SystemRoot\System32" }) -eq 0) $out
		Assert 'none of this started Blender' ((Get-Starts $modeller) -eq 0) "$(Get-Content "$modeller.started" -ErrorAction Ignore)"
		$always = @(Get-ChildItem "$kit\skills\*\SKILL.md" | ForEach-Object { (Get-Content $_ -Raw) -split '(?m)^---$' | Select-Object -Skip 1 -First 1 })
		Assert 'no skill mentions the lookup in what is always loaded' (-not ($always -match 'api\.ps1'))
	}
}

$bad = 0
$prepare = "$common"
$skip = @(if (-not $godot) { 'Godot', 'a game' }) + @(if (-not $found.path) { 'Blender' })
$results = $groups.Keys | Where-Object { $_ -match $Only -and $_ -notin $skip } | ForEach-Object { @{ name = $_; body = "$($groups[$_])" } } | ForEach-Object -ThrottleLimit $Parallel -Parallel {
	$kit = $using:kit; $root = $using:root; $blender = $using:found.path; $godot = $using:godot
	$dir = "$root\$($_.name -replace ':', '')"; [void](New-Item -ItemType Directory $dir)
	. "$kit\scripts\bounded-process.ps1"
	. "$kit\scripts\blender-path.ps1"
	$script:name = $_.name
	. ([scriptblock]::Create($using:prepare))
	try { . ([scriptblock]::Create($_.body)) } catch { [pscustomobject]@{ group = $name; what = "stopped: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"; ok = $false; shown = '' } }
}
foreach ($result in $results | Where-Object { $_.PSObject.Properties['ok'] }) {
	Write-Output "$(if ($result.ok) { 'PASS' } else { 'FAIL' }) [$($result.group)] $($result.what)"
	if (-not $result.ok) { $bad++; if ($result.shown) { $result.shown -split "`n" | Select-Object -First 14 | ForEach-Object { "    $_" } } }
}
foreach ($name in $skip | Where-Object { $_ -match $Only }) { Write-Output "SKIP [$name] $(if ($name -eq 'Blender') { $found.problem } else { 'Godot not found' })" }
$total = @($results | Where-Object { $_.PSObject.Properties['ok'] }).Count
if (-not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore }
Write-Output "$(if ($bad) { "$bad of $total checks FAILED" } else { "All $total checks passed" })$(if ($skip) { ", without $($skip -join ' and ')" }), $([math]::Round($clock.Elapsed.TotalSeconds))s$(if ($Keep) { ", files in $root" })"
exit [int]($bad -gt 0 -or -not $total)
