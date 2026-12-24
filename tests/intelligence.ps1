<#
.SYNOPSIS
  Regression tests for code intelligence: scripts/gdscript-lsp.ps1, lsp-frames.ps1 and intelligence.ps1. Takes about a minute.
.DESCRIPTION
  The groups that start with "prepared" need no engine, no network and no Claude Code: stand-ins compiled here take the place of Godot, Blender,
  claude and uv, and a small web server that of the package index. The groups "Godot", "Claude", "Pyright" and "lint" use the real tools, and are
  listed as SKIP without them. Everything goes to the temp folder, also what would be in %LOCALAPPDATA% and ~/.claude.
  No group starts a Claude Code session: whether the plugin works in one shows only there.
  Exit codes: 0 all passed, 1 a check failed, 2 the stand-ins could not be made.
.EXAMPLE
  pwsh -File tests/intelligence.ps1
  pwsh -File tests/intelligence.ps1 -Only prepared -Keep
#>
#Requires -Version 7.5
param([string]$Blender = '', [string]$Only = '', [int]$Parallel = 6, [switch]$Keep)

$ErrorActionPreference = 'Stop'
$kit = (Resolve-Path "$PSScriptRoot\..").Path
. "$kit\scripts\godot-path.ps1"
. "$kit\scripts\blender-path.ps1"
$godot = Find-Godot ''
$found = Find-Blender $Blender
$pyright = (Get-Command pyright-langserver -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
$claude = (Get-Command claude -CommandType Application -ErrorAction Ignore | Select-Object -First 1).Source
$analyzer = Get-Module -ListAvailable PSScriptAnalyzer | Select-Object -First 1
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit language tests $PID"
[void](New-Item -ItemType Directory $root)

# In place of Godot: a language server that misbehaves on demand. In place of others: prints the text file beside it.
Set-Content "$root\standin.cs" @'
using System; using System.Collections.Generic; using System.Diagnostics; using System.IO; using System.Net; using System.Net.Sockets; using System.Text; using System.Text.RegularExpressions; using System.Threading; using System.Web.Script.Serialization;
class StandIn {
    static string self = Process.GetCurrentProcess().MainModule.FileName;
    static JavaScriptSerializer json = new JavaScriptSerializer();
    static NetworkStream net;
    static void Note(string line) { for (int i = 0; ; i++) try { File.AppendAllText(self + ".log", line + "\n"); return; } catch (IOException) { if (i > 100) throw; Thread.Sleep(10); } }
    static void Send(object message) {
        byte[] body = Encoding.UTF8.GetBytes(json.Serialize(message)), head = Encoding.ASCII.GetBytes("Content-Length: " + body.Length + "\r\n\r\n");
        foreach (byte[] part in new byte[][] { head, body }) for (int at = 0; at < part.Length; at += 7) { net.Write(part, at, Math.Min(7, part.Length - at)); net.Flush(); }  // in small pieces, also through characters
    }
    static object Map(params object[] pairs) { var map = new Dictionary<string, object>(); map["jsonrpc"] = "2.0"; for (int i = 0; i < pairs.Length; i += 2) map[(string)pairs[i]] = pairs[i + 1]; return map; }
    static int Main(string[] args) {
        if (File.Exists(self + ".txt")) { Console.WriteLine(File.ReadAllText(self + ".txt")); return 0; }
        string mode = Environment.GetEnvironmentVariable("STANDIN_MODE") ?? "serve";
        Note("start " + string.Join(" ", args) + " APPDATA=" + Environment.GetEnvironmentVariable("APPDATA") + " PID=" + Process.GetCurrentProcess().Id);
        int port = int.Parse(args[Array.IndexOf(args, "--lsp-port") + 1]); string path = args[Array.IndexOf(args, "--path") + 1];
        if (mode == "exit") return 3;
        if (mode == "deaf") { Thread.Sleep(600000); return 0; }
        if (mode == "foreign") { File.WriteAllText(self + ".port", port.ToString()); Thread.Sleep(600000); return 0; }
        if (mode == "late") Thread.Sleep(2500);
        var listener = new TcpListener(IPAddress.Loopback, port); listener.Start(); net = listener.AcceptTcpClient().GetStream();
        while (true) {
            var head = new StringBuilder();
            while (!head.ToString().EndsWith("\r\n\r\n")) { int b = net.ReadByte(); if (b < 0) return 0; head.Append((char)b); }
            byte[] body = new byte[int.Parse(head.ToString().Substring(16).Trim())]; for (int at = 0; at < body.Length; ) at += net.Read(body, at, body.Length - at);
            var message = (Dictionary<string, object>)json.DeserializeObject(Encoding.UTF8.GetString(body));
            string method = (string)message["method"]; var given = message.ContainsKey("params") ? message["params"] as Dictionary<string, object> : null;
            string text = null, uri = null; int version = 0;
            if (given != null && given.ContainsKey("textDocument")) { var doc = (Dictionary<string, object>)given["textDocument"]; uri = (string)doc["uri"]; if (doc.ContainsKey("text")) text = (string)doc["text"]; if (doc.ContainsKey("version")) version = Convert.ToInt32(doc["version"]); }
            if (method == "textDocument/didChange") text = (string)((Dictionary<string, object>)((object[])given["contentChanges"])[0])["text"];
            Note(method + " " + uri + " " + (text ?? "").Replace("\n", "|"));
            if (method == "initialize") {
                if (mode == "wrong") { Send(Map("method", "gdscript_client/changeWorkspace", "params", Map("path", "C:/Another"))); continue; }
                Send(Map("id", message["id"], "result", Map("capabilities", Map())));
            } else if (text != null) {
                if (mode == "drop" || mode == "drop once" && !File.Exists(self + ".dropped")) { File.WriteAllText(self + ".dropped", ""); return 1; }
                if (mode == "slow") Thread.Sleep(200);
                if (mode == "late") { Send(Map("method", "gdscript/capabilities", "params", Map())); Thread.Sleep(1800); }
                // "SEND:-1:OLD SEND:+0:clear" in the text: these answers in place of the usual one, with a version relative to the one it got, or "none"
                var asked = Regex.Matches(text, @"SEND:(none|[+-]\d+):(\w+)");
                foreach (Match one in asked) {
                    object[] list = one.Groups[2].Value == "clear" ? new object[0] : new object[] { Map("severity", 1, "message", one.Groups[2].Value) };
                    object about = one.Groups[1].Value == "none" ? Map("uri", uri, "diagnostics", list) : Map("uri", uri, "version", version + int.Parse(one.Groups[1].Value), "diagnostics", list);
                    if (one.Groups[2].Value != "nothing") Send(Map("method", "textDocument/publishDiagnostics", "params", about));
                }
                if (asked.Count > 0) continue;
                object[] problems = text.Contains("BAD") ? new object[] { Map("severity", 1, "message", "BAD in " + text, "range", Map("start", Map("line", 0, "character", 0), "end", Map("line", 0, "character", 1))) } : new object[0];
                Send(Map("method", "textDocument/publishDiagnostics", "params", Map("uri", uri.Replace("file:///C:", "file:///C%3A"), "diagnostics", problems)));
            } else if (message.ContainsKey("id")) {
                if (mode != "mute") Send(Map("id", message["id"], "result", new object[] { Map("uri", "file:///" + path.Replace("\\", "/") + "/other.gd", "range", Map()) }));
            }
        }
    }
}
'@
$csc = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (Test-Path $csc) { & $csc /nologo /r:System.Web.Extensions.dll /out:"$root\standin.exe" "$root\standin.cs" | Out-Null }
if (-not (Test-Path "$root\standin.exe")) { Write-Output "CANNOT RUN: $csc made no stand-in"; exit 2 }

$common = {
	$ErrorActionPreference = 'Stop'
	$shell = (Get-Process -Id $PID).Path
	function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { [pscustomobject]@{ group = $script:name; what = $What; ok = $Ok; shown = $Shown } }
	$local = "$dir\my local"; $config = "$dir\my claude"
	[void](New-Item -ItemType Directory $local, $config)
	function New-Game([string]$Path, [hashtable]$Files = @{}) {
		[void][IO.Directory]::CreateDirectory($Path)
		[IO.File]::WriteAllText("$Path\project.godot", "config_version=5`n`n[application]`n`nconfig/name=`"$(Split-Path $Path -Leaf)`"`nconfig/features=PackedStringArray(`"4.8`")`n")
		foreach ($name in $Files.Keys) { [void][IO.Directory]::CreateDirectory((Split-Path "$Path\$name")); [IO.File]::WriteAllText("$Path\$name", $Files[$name]) }
	}
	# A client of the bridge, as Claude Code is one
	function Open-Bridge([string]$Root, [string[]]$With = @(), [hashtable]$Also = @{}) {
		$all = @{ LOCALAPPDATA = $local; GODOTKIT_LSP_PROJECT = ''; GODOT = '' }
		foreach ($key in $Also.Keys) { $all[$key] = $Also[$key] }
		return Start-LspClient $shell (@('-NoProfile', '-NonInteractive', '-File', "$kit\scripts\gdscript-lsp.ps1") + $With) $Root $all
	}
	function Edit($Client, [string]$File, [string]$Text, [double]$Sec = 40) { return Update-LspFile $Client $File $Text 'gdscript' $Sec }
	function Save($Client, [string]$File, [string]$Text) { [IO.File]::WriteAllText($File, $Text); $answer = Edit $Client $File $Text; Send-Lsp $Client 'textDocument/didSave' @{ textDocument = @{ uri = ConvertTo-FileUri $File } }; return $answer }
	function Ask($Client, [string]$Method, [string]$File, [int]$Line = 0, [int]$Character = 0, [double]$Sec = 40) { return Invoke-Lsp $Client "textDocument/$Method" @{ textDocument = @{ uri = ConvertTo-FileUri $File }; position = @{ line = $Line; character = $Character }; context = @{ includeDeclaration = $true } } $Sec }
	function Say($Answer) { if (-not $Answer) { return 'nothing' }; return "v$($Answer.version): $(@($Answer.items | ForEach-Object { $_.message }) -join ' | ')" }
	function Test-Clean($Answer) { return $Answer -and -not $Answer.items }
	function Get-State($Client) { foreach ($file in Get-ChildItem "$local\GodotKit\lsp\*\state.json") { $state = ConvertFrom-Json ([IO.File]::ReadAllText($file)); if ($state.bridge -eq $Client.process.Id) { return $state } } }
	function Wait-Gone([int]$Id, [int]$Sec = 8) { for ($i = 0; $i -lt $Sec * 10; $i++) { if (-not (Get-Process -Id $Id -ErrorAction Ignore)) { return $true }; Start-Sleep -Milliseconds 100 }; return $false }
	function New-StandIn([string]$Name) { [void](New-Item -ItemType Directory -Force "$dir\my $Name"); Copy-Item "$root\standin.exe" "$dir\my $Name\$Name.exe"; return "$dir\my $Name\$Name.exe" }
	function Get-Notes([string]$Exe) { return @(if (Test-Path "$Exe.log") { [IO.File]::ReadAllLines("$Exe.log") }) }
	function Invoke-Script([string]$Script, [string[]]$With, [hashtable]$Also = @{}, [string]$In = '') {
		$log = "$root\$([IO.Path]::GetRandomFileName()).log"
		$all = @{ LOCALAPPDATA = $local; CLAUDE_CONFIG_DIR = $config; GODOT = ''; GODOTKIT_LSP_PROJECT = '' }
		foreach ($key in $Also.Keys) { $all[$key] = $Also[$key] }
		$ended = Invoke-BoundedProcess $shell (@('-NoProfile', '-File', "$kit\scripts\$Script.ps1") + $With) 120 $log $In -Environment $all
		$script:out = [IO.File]::ReadAllText($log).Replace("`r", '').Trim()
		return $ended.exit
	}
	# The same without waiting for it. End-Script does that, and leaves what it said in $out.
	function Start-Script([string]$Script, [string[]]$With, [hashtable]$Also = @{}) {
		$psi = [System.Diagnostics.ProcessStartInfo]::new($shell)
		foreach ($argument in @('-NoProfile', '-File', "$kit\scripts\$Script.ps1") + $With) { $psi.ArgumentList.Add($argument) }
		foreach ($pair in @{ LOCALAPPDATA = $local; CLAUDE_CONFIG_DIR = $config; GODOT = ''; GODOTKIT_LSP_PROJECT = '' }, $Also) { foreach ($key in $pair.Keys) { $psi.EnvironmentVariables[$key] = $pair[$key] } }
		$psi.RedirectStandardOutput = $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false
		$started = [System.Diagnostics.Process]::Start($psi)
		return @{ process = $started; out = $started.StandardOutput.ReadToEndAsync(); err = $started.StandardError.ReadToEndAsync() }
	}
	function End-Script($Run) { if (-not $Run.process.WaitForExit(60000)) { $Run.process.Kill($true) }; $script:out = "$($Run.out.Result)$($Run.err.Result)".Replace("`r", '').Trim(); return $Run.process.ExitCode }
	function Wait-File([string]$Path, [int]$Sec = 20) { for ($i = 0; $i -lt $Sec * 20 -and -not (Test-Path -LiteralPath $Path); $i++) { Start-Sleep -Milliseconds 50 }; return Test-Path -LiteralPath $Path }
	function State([string]$Of) { try { return "$(@((ConvertFrom-Json $script:out).items | Where-Object name -eq $Of)[-1].state)" } catch { return "not JSON: $script:out" } }

	# claude and uv, as far as Setup and Remove use them. They write down each call.
	function New-Tools {
		$bin = "$dir\bin"; [void](New-Item -ItemType Directory $bin)
		Set-Content "$bin\claude.cmd" "@`"$shell`" -NoProfile -File `"%~dp0claude.ps1`" %*"
		Set-Content "$bin\claude.ps1" @'
Add-Content "$PSScriptRoot\calls.txt" "claude $args"
if ($env:STANDIN_CLAUDE -eq 'fail') { 'it broke'; exit 1 }
# To put two scripts side by side: says that it is here, then waits until a second one is too, or until the gate is gone. Not for ever.
if ($env:STANDIN_MEET) { Set-Content "$env:STANDIN_MEET\$PID" ''; for ($i = 0; $i -lt 60 -and @(Get-ChildItem $env:STANDIN_MEET).Count -lt 2; $i++) { Start-Sleep -Milliseconds 50 } }
if ($env:STANDIN_GATE) { Set-Content "$env:STANDIN_GATE.here" ''; for ($i = 0; $i -lt 600 -and (Test-Path -LiteralPath $env:STANDIN_GATE); $i++) { Start-Sleep -Milliseconds 50 } }
function Load($path) { if (Test-Path -LiteralPath $path) { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable } else { @{} } }
function Store($path, $data) { [void](New-Item -ItemType Directory -Force (Split-Path $path)); ConvertTo-Json $data -Depth 9 | Set-Content -LiteralPath $path }
$settings = "$PWD\.claude\settings.local.json"; $s = Load $settings
$record = "$env:CLAUDE_CONFIG_DIR\plugins\installed_plugins.json"; $r = Load $record; if (-not $r.plugins) { $r = @{ version = 2; plugins = @{} } }
if ($args[1] -eq 'marketplace') {
	$known = "$env:CLAUDE_CONFIG_DIR\plugins\known_marketplaces.json"; $k = Load $known; $k.godotkit = @{ installLocation = $args[3] }; Store $known $k
	if (-not $s.extraKnownMarketplaces) { $s.extraKnownMarketplaces = @{} }; $s.extraKnownMarketplaces.godotkit = @{ source = @{ source = 'directory'; path = $args[3] } }
} else {
	if (-not $s.enabledPlugins) { $s.enabledPlugins = @{} }
	if ($args[1] -eq 'install') { $s.enabledPlugins[$args[2]] = $true; $r.plugins[$args[2]] = @($r.plugins[$args[2]] | Where-Object { $_ }) + @{ scope = 'local'; projectPath = "$PWD"; installPath = 'x' } }
	else { $s.enabledPlugins.Remove($args[2]); $r.plugins[$args[2]] = @($r.plugins[$args[2]] | Where-Object { $_ -and $_.projectPath -ne "$PWD" }) }
	Store $record $r
}
Store $settings $s
'@
		Set-Content "$bin\uv.cmd" "@echo off`r`necho uv %*>>`"%~dp0calls.txt`"`r`nif `"%2`"==`"install`" copy /y `"$root\standin.exe`" `"%~dp0pyright-langserver.exe`" >nul`r`nif `"%2`"==`"uninstall`" del `"%~dp0pyright-langserver.exe`"`r`nif `"%2`"==`"dir`" echo %~dp0"
		# The official marketplace, as far as Doctor reads it
		$market = "$dir\official"; [void](New-Item -ItemType Directory "$market\.claude-plugin", "$config\plugins")
		ConvertTo-Json @{ name = 'claude-plugins-official'; plugins = @(@{ name = 'pyright-lsp'; source = './p'; lspServers = @{ pyright = @{ command = 'pyright-langserver'; extensionToLanguage = @{ '.py' = 'python' } } } }, @{ name = 'other-gd'; source = './q'; lspServers = @{ gd = @{ command = 'x'; extensionToLanguage = @{ '.gd' = 'gdscript' } } } }) } -Depth 9 | Set-Content "$market\.claude-plugin\marketplace.json"
		ConvertTo-Json @{ 'claude-plugins-official' = @{ installLocation = $market } } -Depth 5 | Set-Content "$config\plugins\known_marketplaces.json"
		return $bin
	}
	function Get-Calls { return @(if (Test-Path "$dir\bin\calls.txt") { Get-Content "$dir\bin\calls.txt" }) }

	# A package index with the packages in $Folder: <name>.json, and files
	function Start-Index([string]$Folder) {
		[void](New-Item -ItemType Directory -Force $Folder)
		for ($try = 0; $try -lt 20; $try++) {
			$web = [Net.HttpListener]::new(); $address = "http://localhost:$(Get-Random -Minimum 20000 -Maximum 45000)"; $web.Prefixes.Add("$address/")
			try { $web.Start(); break } catch { $web = $null }
		}
		$job = Start-ThreadJob -ArgumentList $web, $Folder {
			param($web, $folder)
			while ($web.IsListening) {
				try { $call = $web.GetContext() } catch { return }
				$file = "$folder\" + ($call.Request.Url.AbsolutePath.Trim('/') -replace '/json$', '.json')
				if (Test-Path -LiteralPath $file) { $bytes = [IO.File]::ReadAllBytes($file); if ($file -like '*.json') { $call.Response.ContentType = 'application/json' }; $call.Response.OutputStream.Write($bytes, 0, $bytes.Length) } else { $call.Response.StatusCode = 404 }
				$call.Response.Close()
			}
		}
		return @{ web = $web; address = $address; job = $job; folder = $Folder }
	}
	function Add-Stubs($Index, [string]$Series, [string]$Text, [string]$Version = '20260101', [switch]$WrongSum) {
		$name = "fake-bpy-module-$Series"; $files = "$($Index.folder)\$Series"
		[void](New-Item -ItemType Directory -Force "$files\bpy-stubs"); [IO.File]::WriteAllText("$files\bpy-stubs\__init__.pyi", $Text)
		$wheel = "$($Index.folder)\$name-$Version.whl"; Remove-Item $wheel -ErrorAction Ignore
		[IO.Compression.ZipFile]::CreateFromDirectory($files, $wheel)
		ConvertTo-Json @{ info = @{ name = $name; version = $Version }; urls = @(@{ packagetype = 'bdist_wheel'; url = "$($Index.address)/$name-$Version.whl"; digests = @{ sha256 = $(if ($WrongSum) { '00' } else { (Get-FileHash $wheel).Hash.ToLowerInvariant() }) } }) } -Depth 6 | Set-Content "$($Index.folder)\$name.json"
	}
	# One more release of blender-python-stubs: its modules are plain folders, and all versions are in one answer. $Fault: what is wrong with the package
	function Add-Release($Index, [string]$Version, [string]$Needs = '>=3.13', [string]$Fault = '', [string]$Bmesh = $loose, [switch]$Yanked) {
		$name = 'blender-python-stubs'; $file = "blender_python_stubs-$Version-py3-none-any.whl"; $files = "$($Index.folder)\$name $Version"; $list = "$($Index.folder)\$name.json"
		foreach ($part in 'bpy', 'bmesh\types', "blender_python_stubs-$Version.dist-info") { [void](New-Item -ItemType Directory -Force "$files\$part") }
		[IO.File]::WriteAllText("$files\bpy\__init__.pyi", $typed); [IO.File]::WriteAllText("$files\bpy\py.typed", '')
		[IO.File]::WriteAllText("$files\bmesh\__init__.pyi", "from . import types as types`ndef new() -> types.BMesh: ...`n"); [IO.File]::WriteAllText("$files\bmesh\types\__init__.pyi", $Bmesh)
		[IO.File]::WriteAllText("$files\blender_python_stubs-$Version.dist-info\METADATA", "Metadata-Version: 2.5`nName: $name`nVersion: $(if ($Fault -eq 'other version') { '5.3.0.99' } else { $Version })`n")
		if ($Fault -eq 'layout') { Rename-Item "$files\bpy" 'bpy-stubs' }
		if ($Fault -eq 'no metadata') { Remove-Item "$files\blender_python_stubs-$Version.dist-info" -Recurse }
		if ($Fault -eq 'not a zip') { [IO.File]::WriteAllText("$($Index.folder)\$file", 'not a zip') } else { [IO.Compression.ZipFile]::CreateFromDirectory($files, "$($Index.folder)\$file") }
		if ($Fault -eq 'cut off') { $bytes = [IO.File]::ReadAllBytes("$($Index.folder)\$file"); [IO.File]::WriteAllBytes("$($Index.folder)\$file", $bytes[0..([int]($bytes.Length / 2))]) }
		$sum = switch ($Fault) { 'checksum' { '00' * 32 } 'no checksum' { $null } default { (Get-FileHash "$($Index.folder)\$file").Hash.ToLowerInvariant() } }
		$all = if (Test-Path $list) { Get-Content $list -Raw | ConvertFrom-Json -AsHashtable } else { @{ info = @{ name = $name; version = $Version }; releases = @{} } }
		$all.releases[$Version] = @(@{ packagetype = 'sdist'; url = 'x'; digests = @{ sha256 = '0' }; requires_python = $Needs; yanked = $false }) + @(if ($Fault -ne 'only source') { @{ packagetype = 'bdist_wheel'; url = "$($Index.address)/$file"; digests = @{ sha256 = $sum }; requires_python = $Needs; yanked = [bool]$Yanked } })
		ConvertTo-Json $all -Depth 8 | Set-Content $list
	}
	$loose = "class BMVert: ...`nclass BMVertSeq:`n    def __iter__(self) -> None: ...`nclass BMesh:`n    verts: BMVertSeq`n"  # as in 5.3.0.3: can't be looped over
	$typed = "class Thing:`n    size: float`ndef make() -> Thing: ...`nclass Context:`n    ...`ncontext: Context`nclass _Mesh: ...`nclass _Location:`n    x: float`nclass _Object:`n    location: _Location`nclass _Meshes:`n    def new(self, name: str) -> _Mesh: ...`nclass _Objects:`n    def new(self, name: str, data: _Mesh | None) -> _Object: ...`nclass _Data:`n    meshes: _Meshes`n    objects: _Objects`ndata: _Data`n"
}

$groups = [ordered]@{
	'prepared: frames and paths' = {
		$pipe = [IO.Pipes.AnonymousPipeServerStream]::new('Out'); $end = [IO.Pipes.AnonymousPipeClientStream]::new('In', $pipe.ClientSafePipeHandle)
		$pump = New-Pump $end
		function Take { $got = @(); while ($true) { while ($text = Read-Frame $pump) { $got += $text }; if (-not $pump.task.Wait(150)) { return , $got }; if (-not (Step-Pump $pump)) { return , $got } } }
		$body = "{`"a`":`"$([char]0xE4)$([char]0x20AC)$([char]::ConvertFromUtf32(0x1F600))`"}"
		$bytes = [Text.Encoding]::UTF8.GetBytes("Content-Length: $([Text.Encoding]::UTF8.GetByteCount($body))`r`n`r`n$body")
		foreach ($byte in $bytes) { $pipe.WriteByte($byte); $pipe.Flush() }
		Assert 'one byte at a time, length in bytes' ((Take)[0] -ceq $body)
		$pipe.Write([byte[]]($bytes + $bytes + $bytes[0..20])); $two = Take
		$pipe.Write([byte[]]$bytes[21..($bytes.Length - 1)]); $third = Take
		Assert 'two and a piece in one read, then the rest' ($two.Count -eq 2 -and $third.Count -eq 1 -and $third[0] -ceq $body) "$($two.Count) $($third.Count)"
		$big = 'x' * 300000
		$write = $pipe.WriteAsync([Text.Encoding]::ASCII.GetBytes("content-length: 300000`r`nContent-Type: x`r`n`r`n$big")); $large = Take
		Assert 'a large one, with other headers' ($large.Count -eq 1 -and $large[0].Length -eq 300000) "$($large.Count)"
		$pipe.Write([Text.Encoding]::ASCII.GetBytes("Hello: x`r`n`r`n")); $said = try { [void](Take); '' } catch { $_.Exception.Message }
		Assert 'something else is refused' ($said -match 'without Content-Length') $said
		$out = [IO.MemoryStream]::new(); Write-Frame $out $body
		Assert 'written the same way' ([Text.Encoding]::UTF8.GetString($out.ToArray()) -ceq [Text.Encoding]::UTF8.GetString($bytes))

		$deep = "$dir\My G$([char]0xE4)me #1 [x] 100%"; [void][IO.Directory]::CreateDirectory("$deep\Sub")
		$uri = ConvertTo-FileUri "$deep\a b.gd"
		Assert 'a path to a URI and back' ((ConvertFrom-FileUri $uri) -ceq "$deep\a b.gd" -and $uri -match '^file:///[A-Za-z]:/' -and $uri -notmatch '[ #\[\]]|%(?![0-9A-F]{2})') $uri
		Assert '  with the colon encoded, as Godot does it' ((ConvertFrom-FileUri ($uri -replace '^(file:///\w):', '$1%3A')) -ceq "$deep\a b.gd")
		Assert '  on another computer' ((ConvertFrom-FileUri (ConvertTo-FileUri '\\pc\share\a b')) -ceq '\\pc\share\a b' -and -not (ConvertFrom-FileUri 'untitled:1'))
		$real = Get-RealPath $dir
		[void](New-Item -ItemType Junction "$dir\link" -Value $deep)
		Assert 'one name: case, slashes, dots' ((Get-RealPath "$($dir.ToUpper())\MY G$([char]0xC4)ME #1 [X] 100%/sub\..\SUB\") -ceq "$real\My G$([char]0xE4)me #1 [x] 100%\Sub") (Get-RealPath "$($dir.ToUpper())")
		Assert '  through a junction, also for a file that is not there yet' ((Get-RealPath "$dir\link\Sub\new\x.gd") -ceq "$real\My G$([char]0xE4)me #1 [x] 100%\Sub\new\x.gd") (Get-RealPath "$dir\link\Sub\new\x.gd")
		Assert '  a folder that only starts the same is another one' (-not (Test-Inside 'C:\games\ab' 'C:\games\a') -and (Test-Inside 'c:\GAMES\a\x' 'C:\games\a'))
		[IO.File]::WriteAllText("$deep\project.godot", '')
		Assert '  the game is the nearest one above' ((Find-Game "$deep\Sub") -eq $deep -and -not (Find-Game $dir))
	}
	'prepared: a bad server' = {
		$exe = New-StandIn 'godot'; $game = "$dir\Game"; New-Game $game @{ 'a.gd' = 'one'; 'b.gd' = 'two' }; $file = "$game\a.gd"; $quick = '-Godot', $exe, '-StartSec', '3', '-AnswerSec', '3'
		$c = Open-Bridge $game $quick
		Assert 'nothing is started before a .gd file is opened' ($c.info.result.capabilities.definitionProvider -and -not (Get-Notes $exe) -and (Get-State $c).state -eq 'idle')
		$first = Edit $c $file 'one'
		$start = (Get-Notes $exe)[0]
		Assert 'then it is, on this game, without a window or addon code, and with settings of its own' ((Test-Clean $first) -and $start.Contains("--path $(Get-RealPath $game)") -and $start -match '--headless.*--recovery-mode.*--editor' -and $start.Contains("APPDATA=$local\GodotKit\lsp")) $start
		$ports = [regex]::Matches($start, '-port (\d+)') | ForEach-Object { $_.Groups[1].Value }
		Assert '  on two ports of its own, none of them Godot''s usual ones' ($ports.Count -eq 2 -and $ports[0] -ne $ports[1] -and -not ($ports | Where-Object { $_ -in 6005, 6006, 6007 })) "$ports"
		$answer = Ask $c 'definition' $file
		Assert 'answers get the client''s number and form of path' ($answer.result[0].uri -ceq (ConvertTo-FileUri "$game\other.gd")) (ConvertTo-Json $answer -Depth 9 -Compress)
		$none = Invoke-Lsp $c 'workspace/symbol' @{ query = 'x' }
		Assert 'what Godot lacks is said, not sent' ($none.error.message -match 'has no workspace/symbol' -and -not ((Get-Notes $exe) -match 'workspace/symbol'))
		$bad = Edit $c $file 'BAD'
		Assert 'diagnostics get the version of the text' ($bad.version -eq 2 -and $bad.items.Count -eq 1) (Say $bad)
		$mine = (Get-State $c).godot
		Assert 'the end: the client says so' ((Stop-LspClient $c) -and (Wait-Gone $mine) -and (Get-State $c).state -eq 'closed') (Get-State $c)

		$c = Open-Bridge $game $quick @{ STANDIN_MODE = 'slow' }; [void](Edit $c $file 'one'); $from = $c.messages.Count
		foreach ($text in 'BAD 1', 'BAD 2', 'BAD 3', 'BAD 4') { Update-LspFile $c $file $text 'gdscript' -NoWait }
		$last = Edit $c $file 'good'; [void](Wait-Lsp $c { $false } 0.5)
		$sent = @($c.messages | Select-Object -Skip $from | Where-Object method -eq 'textDocument/publishDiagnostics')
		Assert 'five quick edits, one result: that of the last' ((Test-Clean $last) -and $last.version -eq 6 -and $sent.Count -eq 1) "$($sent.Count): $(Say $last)"
		$last = Edit $c $file 'BAD again'
		Assert '  an error that is real is not held back' ($last.items.Count -eq 1 -and $last.version -eq 7) (Say $last)
		$mine = (Get-State $c).godot
		$c.process.Kill()
		Assert 'the bridge is killed: its server ends too' (Wait-Gone $mine)

		Remove-Item "$exe.log"
		$c = Open-Bridge $game $quick @{ STANDIN_MODE = 'drop once' }; $kept = Edit $c $file 'BAD kept'
		Assert 'a lost connection: started once more, with the open files' ($kept.items.Count -eq 1 -and @((Get-Notes $exe) -match '^start').Count -eq 2) (Say $kept)
		[void](Stop-LspClient $c)
	}
	'prepared: a server that fails' = {
		$exe = New-StandIn 'godot'; $game = "$dir\Game"; New-Game $game @{ 'a.gd' = 'one' }; $file = "$game\a.gd"; $quick = '-Godot', $exe, '-StartSec', '3', '-AnswerSec', '3'
		foreach ($case in @('drop', 2, 'closed|ended|stopped'), @('exit', 2, 'exit code 3'), @('deaf', 2, 'not ready after 3 seconds'), @('wrong', 2, 'C:/Another instead')) {
			Remove-Item "$exe.log" -ErrorAction Ignore
			$c = Open-Bridge $game $quick @{ STANDIN_MODE = $case[0] }; Update-LspFile $c $file 'one' 'gdscript' -NoWait
			$answer = Ask $c 'hover' $file; $again = Ask $c 'hover' $file; $state = Get-State $c
			$starts = @((Get-Notes $exe) -match '^start')
			Assert "server '$($case[0])': two starts, then an answer that says why, and no more" ($starts.Count -eq $case[1] -and "$($answer.error.message)$($state.note)" -match $case[2] -and $again.error -and $state.state -eq 'failed') "$($starts.Count) starts; $($answer.error.message); $($again.error.message); $(ConvertTo-Json $state -Compress)"
			[void](Stop-LspClient $c)
			Assert '  and nothing left running' (-not ($starts | Where-Object { $_ -match 'PID=(\d+)' -and -not (Wait-Gone $Matches[1] 3) }))
		}
		$c = Open-Bridge $game $quick @{ STANDIN_MODE = 'mute' }; [void](Edit $c $file 'one'); $answer = Ask $c 'hover' $file
		Assert 'a question without an answer ends too' ($answer.error.message -match "hasn't answered in 3 seconds") "$($answer.error.message)"
		[void](Stop-LspClient $c)

		# A port that someone else took between looking and listening
		$c = Open-Bridge $game $quick @{ STANDIN_MODE = 'foreign' }; Update-LspFile $c $file 'one' 'gdscript' -NoWait
		for ($i = 0; $i -lt 100 -and -not (Test-Path "$exe.port"); $i++) { Start-Sleep -Milliseconds 50 }
		$thief = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, [int](Get-Content "$exe.port")); $thief.Start()
		[void](Wait-Lsp $c { $false } 1.5)
		$used = @((Get-Notes $exe) -match '^start' | ForEach-Object { if ($_ -match '--lsp-port (\d+)') { $Matches[1] } } | Select-Object -Last 2 -Unique)
		Assert 'a port of another program: not connected to, another one tried' (-not $thief.Pending() -and $used.Count -eq 2) "$used"
		$thief.Stop(); [void](Stop-LspClient $c)
		$c = Open-Bridge $game @('-Godot', "$dir\none.exe"); $answer = Ask $c 'hover' $file
		Assert 'no Godot: says so' ($answer.error.message -match "none\.exe, which isn't there" -and (Get-State $c).state -eq 'missing') "$($answer.error.message)"
		[void](Stop-LspClient $c)
		$c = Open-Bridge $game ($quick + '-IdleMin', '0.02'); [void](Edit $c $file 'one'); $mine = (Get-State $c).godot; [void](Wait-Lsp $c { $false } 3.5)
		Assert 'nothing asked for a while: stopped, and back with the next question' ((Wait-Gone $mine 1) -and (Get-State $c).state -eq 'idle' -and (Ask $c 'definition' $file).result) (Get-State $c)
		[void](Stop-LspClient $c)
	}
	'prepared: stopping when idle' = {
		$exe = New-StandIn 'godot'; $game = "$dir\Game"; New-Game $game @{ 'a.gd' = 'one' }; $file = "$game\a.gd"
		foreach ($case in @('', 30, ''), @('10', 10, ''), @('0.5', 0.5, ''), @('0', 30, 'not a positive number'), @('-3', 30, 'not a positive number'), @('soon', 30, 'not a positive number'), @('1,5', 30, 'not a positive number'), @('1e999', 30, 'not a positive number'), @('NaN', 30, 'not a positive number')) {
			$c = Open-Bridge $game @('-Godot', $exe) @{ GODOTKIT_LSP_IDLE_MINUTES = $case[0] }; $state = Get-State $c; [void](Stop-LspClient $c)
			$log = [IO.File]::ReadAllText((Get-ChildItem "$local\GodotKit\lsp\*-$($state.bridge)\bridge.log" | Select-Object -First 1))
			Assert "GODOTKIT_LSP_IDLE_MINUTES '$($case[0])': $($case[1]) minutes$(if ($case[2]) { ', and the log says why' })" ($state.idle_minutes -eq $case[1] -and ($log -match 'not a positive number') -eq [bool]$case[2]) "$($state.idle_minutes) $log"
		}
		$c = Open-Bridge $game @('-Godot', $exe, '-IdleMin', '7') @{ GODOTKIT_LSP_IDLE_MINUTES = '10' }
		Assert '  an argument of the call comes first' ((Get-State $c).idle_minutes -eq 7) (Get-State $c); [void](Stop-LspClient $c)
		$bin = New-Tools; $with = @{ GODOT = $exe; PATH = "$bin;$env:SystemRoot\System32" }; [void](Invoke-Script 'intelligence' @('-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript') $with)
		foreach ($case in @('10', 'after 10 min'), @('soon', "'soon', which is not a positive number")) {
			[void](Invoke-Script 'intelligence' @('-Mode', 'Doctor', '-Project', $game, '-Json') ($with + @{ GODOTKIT_LSP_IDLE_MINUTES = $case[0] }))
			$item = (ConvertFrom-Json $out).items | Where-Object name -eq 'gdscript'
			Assert "  Doctor with '$($case[0])'" ($item.detail.Contains($case[1]) -and $item.idle_minutes -eq $(if ($case[0] -eq '10') { 10 } else { 30 })) $out
		}

		# Through the plugin's own start, the way Claude Code runs it. The other server stands for an editor of the user.
		$user = Start-Process $exe @('--lsp-port', '19407', '--path', $game) -PassThru -WindowStyle Hidden; Remove-Item "$exe.log" -ErrorAction Ignore
		$c = Start-LspClient $shell @('-NoProfile', '-NonInteractive', '-File', "$kit\plugins\gdscript\start.ps1") $game @{ LOCALAPPDATA = $local; CLAUDE_CONFIG_DIR = $config; GODOTKIT_LSP_PROJECT = ''; GODOT = $exe; GODOTKIT_LSP_IDLE_MINUTES = '0.03' }
		[void](Edit $c $file 'one'); $mine = (Get-State $c).godot; [void](Wait-Lsp $c { $false } 4)
		Assert 'through the plugin: Godot stops, an editor of the user doesn''t' ((Wait-Gone $mine 1) -and (Get-State $c).state -eq 'idle' -and -not $user.HasExited) (Get-State $c)
		Assert '  and is back with the next question' ((Ask $c 'definition' $file).result -and (Get-State $c).godot -ne $mine)
		[void](Stop-LspClient $c); $user.Kill()

		Remove-Item "$exe.log"; $c = Open-Bridge $game @('-Godot', $exe, '-IdleMin', '0.02') @{ STANDIN_MODE = 'late' }; $told = Edit $c $file 'BAD' 8; $starts = @((Get-Notes $exe) -match '^start').Count
		Assert 'a Godot that takes longer to start than the idle time: not stopped before its first result' ($told.items.Count -eq 1 -and $starts -eq 1) "$(Say $told) $starts"
		[void](Wait-Lsp $c { $false } 3); Assert '  but some time after it' ((Get-State $c).state -eq 'idle') (Get-State $c); [void](Stop-LspClient $c)
		$c = Open-Bridge $game @('-Godot', $exe, '-IdleMin', '0.02', '-AnswerSec', '4') @{ STANDIN_MODE = 'mute' }; Remove-Item "$exe.log"; [void](Edit $c $file 'one')
		$answer = Ask $c 'hover' $file; $starts = @((Get-Notes $exe) -match '^start').Count
		Assert 'not while a question is open' ($answer.error.message -match "hasn't answered in 4 seconds\.$" -and $starts -eq 1) "$($answer.error.message) $starts"
		[void](Wait-Lsp $c { $false } 3); Assert '  but after it' ((Get-State $c).state -eq 'idle') (Get-State $c)
		[void](Stop-LspClient $c)
	}
	'prepared: which text a result is about' = {
		$exe = New-StandIn 'godot'; $game = "$dir\Game"; New-Game $game @{ 'a.gd' = 'one'; 'b.gd' = 'two' }; $file = "$game\a.gd"; $other = "$game\b.gd"
		function Open([string]$Path, [int]$Version, [string]$Text) { Send-Lsp $c 'textDocument/didOpen' @{ textDocument = @{ uri = ConvertTo-FileUri $Path; languageId = 'gdscript'; version = $Version; text = $Text } } }
		function Change([string]$Path, [int]$Version, [string]$Text) { Send-Lsp $c 'textDocument/didChange' @{ textDocument = @{ uri = ConvertTo-FileUri $Path; version = $Version }; contentChanges = @(@{ text = $Text }) } }
		# What the client is told about a file from message $From on, within $Sec: "v4 NEW", or "v4" for no problems
		function Told([string]$Path, [int]$From, [double]$Sec = 0.7) { [void](Wait-Lsp $c { $false } $Sec); return @($c.messages | Select-Object -Skip $From | Where-Object { $_.method -eq 'textDocument/publishDiagnostics' -and (ConvertFrom-FileUri $_.params.uri) -eq $Path } | ForEach-Object { "v$($_.params.version) $(@($_.params.diagnostics.message) -join ',')".Trim() }) -join '; ' }
		$c = Open-Bridge $game @('-Godot', $exe); Open $file 4 'one'; [void](Wait-LspDiagnostics $c $file 4 20 0)
		foreach ($case in @('SEND:-1:OLD SEND:+0:NEW', 'v5 NEW', 'an old error is not told as a new one'), @('SEND:+0:NEW SEND:-1:clear', 'v6 NEW', 'an old "no problems" takes no error away'), @('SEND:+1:LATER SEND:+0:clear', 'v7', 'nor does one for a text that was never sent; a current "no problems" does'),
			@('SEND:-1:OLD SEND:-1:OLD SEND:+0:NEW SEND:+0:NEW', 'v8 NEW; v8 NEW', 'answers that come twice'), @('SEND:none:NEW', 'v9 NEW', 'one without a version, as Godot 4.8 sends it'), @('SEND:none:clear', 'v10', '  and its "no problems"')) {
			$from = $c.messages.Count; $version++; Change $file (4 + $version) $case[0]; $told = Told $file $from
			Assert $case[2] ($told -eq $case[1]) $told
		}
		$from = $c.messages.Count; Change $file 11 'SEND:-1:OLD'; Change $file 12 'SEND:none:clear'; $told = Told $file $from
		Assert 'an old one doesn''t use up the turn of the one that counts' ($told -eq 'v12') $told
		$from = $c.messages.Count; Change $file 13 'SEND:none:nothing'; Change $file 14 'BAD'; $told = Told $file $from 9
		Assert 'an answer that never came doesn''t swallow the next error' ($told -match '^v14 BAD in BAD$') $told
		$from = $c.messages.Count; Change $file 15 'good'; $told = Told $file $from
		Assert '  nor the next "no problems"' ($told -eq 'v15') $told
		$sent = @((Get-Notes $exe) -match 'didChange').Count; Change $file 16 'SEND:none:nothing'; [void](Told $file 0 14)
		Assert '  a text that is never answered is sent once more, not for ever' (@((Get-Notes $exe) -match 'didChange').Count - $sent -eq 2) "$(@((Get-Notes $exe) -match 'didChange').Count - $sent)"
		$from = $c.messages.Count; Open $other 1 'BAD b'; Change $file 17 'good'; $a = Told $file $from; $b = Told $other $from
		Assert 'two files: each its own' ($a -eq 'v17' -and $b -eq 'v1 BAD in BAD b') "$a / $b"
		[void](Stop-LspClient $c)

		$c = Open-Bridge $game @('-Godot', $exe) @{ STANDIN_MODE = 'slow' }; Open $file 1 'one'; [void](Wait-LspDiagnostics $c $file 1 20 0); $from = $c.messages.Count
		Change $file 2 'BAD before'; Send-Lsp $c 'textDocument/didClose' @{ textDocument = @{ uri = ConvertTo-FileUri $file } }; Open $file 1 'good'; $told = Told $file $from 1.2
		Assert 'closed and opened again: nothing about the text from before' ($told -eq 'v1') $told
		Send-Lsp $c 'textDocument/didClose' @{ textDocument = @{ uri = ConvertTo-FileUri $file } }; [void](Stop-LspClient $c)

		# 0 is a version like any other
		Remove-Item "$exe.dropped" -ErrorAction Ignore; $c = Open-Bridge $game @('-Godot', $exe, '-IdleMin', '0.03') @{ STANDIN_MODE = 'drop once' }; Open $file 0 'BAD zero'; $answer = Wait-LspDiagnostics $c $file 0 20 0
		Assert 'opened as version 0: checked, also after a lost connection' ("$($answer.version) $($answer.items.message)" -eq '0 BAD in BAD zero' -and @((Get-Notes $exe) -match 'didOpen.*BAD zero').Count -eq 2) (Say $answer)
		$from = $c.messages.Count; [IO.File]::WriteAllText($file, 'good now'); Send-Lsp $c 'textDocument/didSave' @{ textDocument = @{ uri = ConvertTo-FileUri $file } }; $told = Told $file $from
		Assert '  saved, with another text on disk' ($told -eq 'v0') $told
		[void](Wait-Lsp $c { $false } 3.5); $idle = (Get-State $c).state; Remove-Item "$exe.log"; $answer = Ask $c 'definition' $file
		Assert '  and after Godot was stopped for being idle' ($idle -eq 'idle' -and $answer.result -and (Get-Notes $exe) -match 'didOpen.*good now') "$idle $(Get-Notes $exe)"
		[void](Stop-LspClient $c)
	}
	'prepared: new classes' = {
		$exe = New-StandIn 'godot'; $game = "$dir\Game"; New-Game $game @{ 'a.gd' = 'one' }; $file = "$game\a.gd"; $away = "$dir\Elsewhere"; [void](New-Item -ItemType Directory $away)
		function Declare([string]$Path, [string]$Name) { [void][IO.Directory]::CreateDirectory((Split-Path $Path)); [IO.File]::WriteAllText($Path, "class_name $Name`nextends RefCounted`n") }
		function Starts { return @((Get-Notes $exe) -match '^start').Count }
		$c = Open-Bridge $game @('-Godot', $exe); [void](Edit $c $file 'one')
		# All of these are written after the start. None of them is a class of this game for Godot either.
		Declare "$away\foreign.gd" 'ForeignClass'; [void](New-Item -ItemType Junction "$game\shared" -Value $away)
		Declare "$game\skipped\deep\x.gd" 'IgnoredClass'; [IO.File]::WriteAllText("$game\skipped\.gdignore", '')
		Declare "$game\inner\x.gd" 'NestedClass'; [IO.File]::WriteAllText("$game\inner\project.godot", '')
		$names = 'ForeignClass', 'IgnoredClass', 'NestedClass'
		try { [void](New-Item -ItemType SymbolicLink "$game\linked.gd" -Value "$away\foreign2.gd" -ErrorAction Stop); Declare "$away\foreign2.gd" 'LinkedClass'; $names += 'LinkedClass' } catch { }  # needs a right that not everyone has
		foreach ($class in $names) { $told = Edit $c $file "BAD `"$class`""; Assert "$class isn't in this game: the error is told at once" ($told.items.Count -eq 1 -and (Starts) -eq 1) "$(Starts) starts, $(Say $told)" }
		[void](New-Item -ItemType Junction "$game\loop" -Value $game); Declare "$game\sub\fresh.gd" 'Fresh'
		$held = [IO.File]::Open("$game\sub\taken.gd", 'Create', 'ReadWrite', 'None'); [void](New-Item -ItemType Directory "$game\closed"); $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name; [void](icacls.exe "$game\closed" /deny "${me}:(RD)")
		$clock = [System.Diagnostics.Stopwatch]::StartNew(); $told = Edit $c $file 'BAD "Fresh"'
		Assert 'one that is new in the game: Godot is started again, also with a circle of links, a file in use and a folder that can''t be read' ((Starts) -eq 2 -and $told.items.Count -eq 1 -and $clock.Elapsed.TotalSeconds -lt 10) "$(Starts) starts, $($clock.Elapsed.TotalSeconds)s, $(Say $told)"
		[void](icacls.exe "$game\closed" /remove:d $me); $held.Dispose()
		$told = Edit $c $file 'BAD "Fresh" again'
		Assert '  once, not each time' ((Starts) -eq 2 -and $told.items.Count -eq 1) "$(Starts) starts"
		[void](Stop-LspClient $c)

		# The function alone, with no time left
		$code = [Management.Automation.Language.Parser]::ParseFile("$kit\scripts\gdscript-lsp.ps1", [ref]$null, [ref]$null).Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-NewClasses' }, $true).Extent.Text
		$notes = [Collections.Generic.List[string]]::new(); function Add-Log([string]$Text) { $notes.Add($Text) }; . ([scriptblock]::Create($code))
		$editor = @{ game = Get-RealPath $game; scanned = [datetime]::UtcNow.AddHours(-1); classes = @() }
		$all = @(Get-NewClasses); $notes.Clear(); $none = @(Get-NewClasses 0)
		Assert 'the search has a time limit, and says when it reached it' ($all -contains 'Fresh' -and -not ($all | Where-Object { $_ -in $names }) -and -not $none -and "$notes" -match 'stopped') "$all / $none / $notes"

		$one = "$dir\One"; $two = "$dir\Two"; New-Game $one @{ 'a.gd' = 'one' }; New-Game $two @{ 'a.gd' = 'one' }; Remove-Item "$exe.log"
		$c = Open-Bridge $dir @('-Godot', $exe); [void](Edit $c "$one\a.gd" 'one'); Declare "$one\same.gd" 'Same'; [void](Edit $c "$one\a.gd" 'BAD "Same"'); $first = Starts
		[void](Edit $c "$two\a.gd" 'one'); Declare "$two\same.gd" 'Same'; $told = Edit $c "$two\a.gd" 'BAD "Same"'; $second = Starts
		Assert 'two games with a new class of the same name: each learns its own' ($first -eq 2 -and $second -eq 4 -and $told.items.Count -eq 1) "$first $second"
		[void](Edit $c "$two\a.gd" 'BAD "Same" again'); $third = Starts; [void](Edit $c "$one\a.gd" 'BAD "Same" again'); [void](Edit $c "$one\a.gd" 'BAD "Same" and again')
		Assert '  once, also after coming back' ($third -eq 4 -and (Starts) -eq 5) "$third $(Starts)"
		[void](Stop-LspClient $c)
	}
	'prepared: which game' = {
		$exe = New-StandIn 'godot'; $with = '-Godot', $exe
		$one = "$dir\One"; $two = "$dir\Two"; New-Game $one @{ 'a.gd' = ''; 'inner\project.godot' = ''; 'inner\c.gd' = '' }; New-Game $two @{ 'a.gd' = '' }; [void](New-Item -ItemType Directory "$dir\plain"); Set-Content "$dir\plain\x.gd" ''
		$c = Open-Bridge $one $with; $answer = Ask $c 'hover' "$two\a.gd"
		Assert 'a game outside the session''s folder is refused, and said how' ($answer.error.message -match 'outside this session' -and -not (Get-Notes $exe)) "$($answer.error.message)"
		Update-LspFile $c "$two\a.gd" 'SECRET' 'gdscript' -NoWait; [void](Edit $c "$one\a.gd" 'x')
		Assert '  and its text goes nowhere' (-not ((Get-Notes $exe) -match 'SECRET'))
		[void](Edit $c "$one\inner\c.gd" 'y'); $starts = @((Get-Notes $exe) -match '^start')
		Assert 'a game within the game is one of its own: the first server ends' ($starts.Count -eq 2 -and $starts[1].Contains("--path $(Get-RealPath "$one\inner") ") -and ($starts[0] -match 'PID=(\d+)') -and (Wait-Gone $Matches[1])) "$starts"
		$notes = Get-Notes $exe; $second = $notes[([array]::IndexOf($notes, $starts[1]))..($notes.Count - 1)]
		Assert '  and the new one never sees files of the first' (-not ($second -match '/One/a\.gd')) "$second"
		[void](Stop-LspClient $c)
		$c = Open-Bridge $dir $with; $answer = Ask $c 'hover' "$dir\plain\x.gd"
		Assert 'no game: says so' ($answer.error.message -match 'No project\.godot') "$($answer.error.message)"; [void](Stop-LspClient $c)
		$c = Open-Bridge $dir ($with + '-Project', $two); $answer = Ask $c 'hover' "$one\a.gd"
		Assert 'one game named: others are refused' ($answer.error.message -match 'GODOTKIT_LSP_PROJECT' -and (Ask $c 'definition' "$two\a.gd").result) "$($answer.error.message)"; [void](Stop-LspClient $c)
		$c = Open-Bridge $one ($with + '-Project', "$dir\plain"); $answer = Ask $c 'hover' "$dir\plain\x.gd"
		Assert '  a folder without a game named: says so' ($answer.error.message -match 'has no project\.godot') "$($answer.error.message)"; [void](Stop-LspClient $c)
		$c = Open-Bridge $kit $with; $answer = Ask $c 'hover' "$kit\tests\fixtures\devtools-game\main.gd"
		Assert 'GodotKit''s own fixtures are not games' ($answer.error.message -match 'template or fixture') "$($answer.error.message)"; [void](Stop-LspClient $c)
		[void](New-Item -ItemType Junction "$dir\link" -Value $two); Remove-Item "$exe.log" -ErrorAction Ignore
		$c = Open-Bridge "$dir\link" $with; $answer = Ask $c 'definition' "$dir\link\a.gd"
		Assert 'through a junction: the real folder for Godot, the given one for the client' ((Get-Notes $exe)[0].Contains("--path $(Get-RealPath $two) ") -and $answer.result[0].uri -ceq (ConvertTo-FileUri "$dir\link\other.gd")) "$((Get-Notes $exe)[0]) $($answer.result[0].uri)"
		[void](Stop-LspClient $c)
		$c = Open-Bridge ($one.ToUpper()) $with; $answer = Ask $c 'definition' "$($one.ToLower())\a.gd"
		Assert 'any case of the path' ([bool]$answer.result) "$($answer.error.message)"; [void](Stop-LspClient $c)
	}
	'prepared: setup and removal' = {
		$bin = New-Tools; $exe = New-StandIn 'godot'; $modeller = New-StandIn 'blender'
		$env2 = @{ PATH = "$bin;$env:SystemRoot\System32;$(Split-Path (Get-Command git).Source)"; GODOT = $exe; BLENDER_EXE = $modeller; UV_TOOL_DIR = "$dir\uv" }
		$game = "$dir\My G$([char]0xE4)me [1]"; New-Game $game @{ '.claude\settings.json' = '{ "enabledPlugins": { "csharp-lsp@claude-plugins-official": false } }' }
		$shot = { (Get-ChildItem -LiteralPath $game -Recurse -File -Force | Sort-Object FullName | ForEach-Object { "$($_.FullName)=$((Get-FileHash -LiteralPath $_.FullName).Hash)" }) -join "`n" }
		$clean = & $shot
		function Tool([string[]]$With, [hashtable]$Also = @{}) { $all = $env2.Clone(); foreach ($key in $Also.Keys) { $all[$key] = $Also[$key] }; return Invoke-Script 'intelligence' ($With + '-Json') $all }
		Assert 'Doctor before anything: off, exit 0, nothing started or written' ((Tool '-Mode', 'Doctor', '-Project', $game) -eq 0 -and (State 'gdscript') -eq 'off' -and (State 'python') -eq 'off' -and -not (Get-Calls) -and -not (Test-Path "$local\GodotKit") -and (& $shot) -eq $clean) $out
		Assert '  asked for one that is missing: exit 1' ((Tool '-Mode', 'Doctor', '-Project', $game, '-Feature', 'gdscript') -eq 1 -and (State 'gdscript') -eq 'missing') $out
		Assert 'Setup wants to know what' ((Tool '-Mode', 'Setup', '-Project', $game) -eq 2 -and (ConvertFrom-Json $out).reason -match '-Feature gdscript') $out
		Assert '  only known features, and only games for gdscript' ((Tool '-Mode', 'Setup', '-Feature', 'nope') -eq 2 -and (Tool '-Mode', 'Setup', '-Project', $dir, '-Feature', 'gdscript') -eq 2 -and (Tool '-Mode', 'Setup', '-Feature', 'gdscript') -eq 2 -and (Tool '-Mode', 'Setup', '-Project', "$kit\tests\fixtures\devtools-game", '-Feature', 'gdscript') -eq 2 -and -not (Get-Calls)) $out
		Assert 'gdscript: plugin on, local scope only' ((Tool '-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript') -eq 0 -and (State 'gdscript') -eq 'configured' -and -not ((Get-Calls) -notmatch '--scope local')) "$out $(Get-Calls)"
		Assert '  Doctor sees it' ((Tool '-Mode', 'Doctor', '-Project', $game) -eq 0 -and (State 'gdscript') -eq 'configured') $out
		$once = & $shot; $calls = (Get-Calls).Count
		Assert '  again: nothing changes' ((Tool '-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript') -eq 0 -and (& $shot) -eq $once -and (Get-Calls).Count -eq $calls) $out
		Assert '  the C# plugin stays off' ((Get-Content -LiteralPath "$game\.claude\settings.json" -Raw) -match 'csharp-lsp@claude-plugins-official": false')
		Assert '  Doctor for another place of the same game says it is not set up' ($(Copy-Item -LiteralPath $game "$dir\Copy" -Recurse; Tool '-Mode', 'Doctor', '-Project', "$dir\Copy") -eq 3 -and (State 'gdscript') -eq 'degraded') $out
		Assert '  named another game: wrong project' ((Tool @('-Mode', 'Doctor', '-Project', $game) @{ GODOTKIT_LSP_PROJECT = $dir }) -eq 1 -and (State 'gdscript') -eq 'wrong project') $out
		Assert '  no Godot: missing' ((Tool @('-Mode', 'Doctor', '-Project', $game) @{ GODOT = "$dir\none.exe" }) -eq 1 -and (State 'gdscript') -eq 'missing') $out
		Set-Content -LiteralPath "$game\x.gdextension" ''
		Assert '  native extensions: degraded, exit 3' ((Tool '-Mode', 'Doctor', '-Project', $game) -eq 3 -and (State 'gdscript') -eq 'degraded') $out; Remove-Item -LiteralPath "$game\x.gdextension"
		Assert 'removed: the game is as before' ((Tool '-Mode', 'Remove', '-Project', $game, '-Feature', 'gdscript') -eq 0 -and (& $shot) -eq $clean) "$out`n$(& $shot)"
		Assert '  again: nothing to do' ((Tool '-Mode', 'Remove', '-Project', $game, '-Feature', 'gdscript,python,blender,powershell') -eq 0 -and (State 'gdscript') -eq 'off' -and (State 'powershell') -eq 'kept') $out

		# The released kit is the clone of a marketplace on GitHub. Setup must not declare that clone as a folder, which would end its updates.
		$known = "$config\plugins\known_marketplaces.json"; $was = Get-Content $known -Raw; $k = ConvertFrom-Json $was -AsHashtable
		$k.godotkit = @{ source = @{ source = 'github'; repo = 'x/y'; ref = 'release' }; installLocation = $kit }; ConvertTo-Json $k -Depth 5 | Set-Content $known
		$calls = (Get-Calls).Count
		Assert 'a marketplace from GitHub: only the plugin is installed' ((Tool '-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript') -eq 0 -and -not (@(Get-Calls | Select-Object -Skip $calls) -match 'marketplace add') -and (Get-Content -LiteralPath "$game\.claude\settings.local.json" -Raw) -notmatch 'extraKnownMarketplaces') "$out $(Get-Calls)"
		Assert '  removed: the game is as before' ((Tool '-Mode', 'Remove', '-Project', $game, '-Feature', 'gdscript') -eq 0 -and (& $shot) -eq $clean) $out
		Set-Content $known $was

		[void](Tool '-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript'); $file = "$game\.claude\settings.local.json"; $s = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
		$s.extraKnownMarketplaces.godotkit = @{ source = @{ source = 'github'; repo = 'x/y' } }; $s.permissions = @{ allow = @('Read') }; ConvertTo-Json $s -Depth 9 | Set-Content -LiteralPath $file
		$code = Tool '-Mode', 'Remove', '-Project', $game, '-Feature', 'gdscript'; $s = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
		Assert 'settings that the user changed after Setup stay as they are' ($code -eq 0 -and $s.extraKnownMarketplaces.godotkit.source.repo -eq 'x/y' -and $s.permissions.allow -eq 'Read' -and -not $s.enabledPlugins) (ConvertTo-Json $s -Depth 9)
		Set-Content -LiteralPath "$game\.claude\settings.local.json" '{"env":{"MINE":"1"},"enabledPlugins":{"other-gd@claude-plugins-official":true}}'
		Assert 'another provider for .gd: refused, nothing changed' ((Tool '-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript') -eq 1 -and $out -match 'already serves \.gd files' -and (Get-Content -LiteralPath "$game\.claude\settings.local.json" -Raw) -match 'other-gd') $out
		Set-Content -LiteralPath "$game\.claude\settings.local.json" '{"env":{"MINE":"1"}}'
		[void](Tool '-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript,python')
		Assert 'python: Pyright through uv, in the fixed version' ((State 'python') -eq 'configured' -and (Get-Calls) -match 'uv tool install pyright==\d+\.\d+\.\d+') "$out $(Get-Calls)"
		[void](Tool '-Mode', 'Setup', '-Project', "$dir\Copy", '-Feature', 'python')
		[void](Tool '-Mode', 'Remove', '-Project', $game, '-Feature', 'gdscript,python'); $mine = Get-Content -LiteralPath "$game\.claude\settings.local.json" -Raw | ConvertFrom-Json
		Assert 'removed: own settings stay, and Pyright too while another folder uses it' ($mine.env.MINE -eq '1' -and -not $mine.enabledPlugins -and (State 'pyright') -eq 'kept') "$out $(ConvertTo-Json $mine)"
		[void](Tool '-Mode', 'Remove', '-Project', "$dir\Copy", '-Feature', 'python')
		Assert '  then it goes' ((State 'pyright') -eq 'removed' -and (Get-Calls)[-1] -eq 'uv tool uninstall pyright') "$out $(Get-Calls)"
		Copy-Item "$root\standin.exe" "$bin\pyright-langserver.exe"; [void](Tool '-Mode', 'Setup', '-Project', $game, '-Feature', 'python'); [void](Tool '-Mode', 'Remove', '-Project', $game, '-Feature', 'python')
		Assert 'a Pyright that was there before stays' ((State 'pyright') -eq 'kept' -and (Test-Path "$bin\pyright-langserver.exe")) $out
		Assert 'claude fails: said, exit 1, and not written down as done' ((Tool @('-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript') @{ STANDIN_CLAUDE = 'fail' }) -eq 1 -and $out -match 'it broke' -and (Tool '-Mode', 'Remove', '-Project', $game, '-Feature', 'gdscript') -eq 0 -and (State 'gdscript') -eq 'off') $out
		Assert 'none of this started Blender or Godot' (-not (Get-Notes $modeller) -and -not (Get-Notes $exe))
		Assert 'no claude: missing' ((Tool @('-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript') @{ PATH = "$env:SystemRoot\System32" }) -eq 1 -and (State 'gdscript') -eq 'missing') $out
	}
	'prepared: which Godot' = {
		$bin = New-Tools; $usual = New-StandIn 'usual'; $picked = New-StandIn 'picked'; $console = $picked.Replace('.exe', '_console.exe'); Copy-Item $picked $console; $third = New-StandIn 'third'
		$env2 = @{ PATH = "$bin;$env:SystemRoot\System32"; GODOT = $usual }; $a = "$dir\Game A"; $b = "$dir\Game B"; New-Game $a @{ 'a.gd' = 'one' }; New-Game $b @{ 'a.gd' = 'one' }
		function Run([string]$Do, [string]$In, [string[]]$With = @()) { return Invoke-Script 'intelligence' (@('-Mode', $Do, '-Project', $In, '-Feature', 'gdscript', '-Json') + $With) $env2 }
		function Item([string]$Of) { return @((ConvertFrom-Json $script:out).items | Where-Object name -eq $Of)[-1] }
		# As Claude Code does it: through the plugin's own start, without any argument. Returns the program that runs, and what the bridge says about it.
		function Start-Session([string]$In) {
			$c = Start-LspClient $shell @('-NoProfile', '-NonInteractive', '-File', "$kit\plugins\gdscript\start.ps1") $In @{ LOCALAPPDATA = $local; CLAUDE_CONFIG_DIR = $config; GODOTKIT_LSP_PROJECT = ''; GODOT = $usual }
			$answer = Ask $c 'definition' "$In\a.gd"; $state = Get-State $c; $runs = if ($state.godot) { (Get-Process -Id $state.godot).Path }
			[void](Stop-LspClient $c); return [pscustomobject]@{ runs = $runs; state = $state; error = "$($answer.error.message)" }
		}
		[void](Run 'Setup' $b)
		Assert 'one chosen for a game, the console build in a folder with a space' ((Run 'Setup' $a @('-Godot', $console)) -eq 0 -and (State 'godot') -eq 'configured') $out
		$session = Start-Session $a; [void](Run 'Doctor' $a); $doctor = Item 'gdscript'; [void](Run 'Smoke' $a); $smoke = Item 'gdscript: start'
		Assert '  a session runs it, not the one in GODOT: the real program that belongs to it' ($session.runs -eq $picked -and $session.state.engine -eq $picked -and $session.state.selected -eq $console) "$($session.runs) $(ConvertTo-Json $session.state)"
		Assert '  Doctor names the same one, and why' ($doctor.engine -eq $console -and $doctor.engine_runs -eq $picked -and $doctor.engine_from -match 'chosen') (ConvertTo-Json $doctor)
		Assert '  and so does Smoke' ($smoke.detail -match [regex]::Escape($picked)) $out
		$session = Start-Session $b; [void](Run 'Doctor' $b)
		Assert 'another game keeps the usual one' ($session.runs -eq $usual -and (Item 'gdscript').engine -eq $usual -and (Item 'gdscript').engine_from -eq 'GODOT') "$($session.runs) $out"
		Assert 'only on this PC: nothing in the game names a program' (-not (Get-ChildItem $a -Recurse -File -Force | Where-Object { [IO.File]::ReadAllText($_.FullName) -match 'picked' }))
		Assert 'Setup again without -Godot keeps the choice' ((Run 'Setup' $a) -eq 0 -and (Run 'Doctor' $a) -eq 0 -and (Item 'gdscript').engine -eq $console) $out

		# One session above both games, and a choice that changes while it runs
		$c = Open-Bridge $dir @() @{ GODOT = $usual; CLAUDE_CONFIG_DIR = $config }; $ran = foreach ($in in $a, $b, $a) { [void](Ask $c 'definition' "$in\a.gd"); (Get-State $c).engine }
		Assert 'one session, two games: each its own' ("$ran" -eq "$picked $usual $picked") "$ran"
		[void](Run 'Setup' $a @('-Godot', $third)); [void](Run 'Doctor' $a)
		Assert 'another one chosen: Doctor says that this session still runs the old one' ((Item 'gdscript').engine -eq $third -and (Item 'gdscript').detail -match "still.*$([regex]::Escape($picked))") $out
		[void](Stop-LspClient $c); $session = Start-Session $a
		Assert '  a new session runs the new one' ($session.runs -eq $third) $session.runs
		$c = Open-Bridge $a @('-Godot', $picked) @{ GODOT = $usual }; [void](Ask $c 'definition' "$a\a.gd")
		Assert 'an argument of the call comes before all of them' ((Get-State $c).engine -eq $picked) (Get-State $c); [void](Stop-LspClient $c)
		[void](Run 'Smoke' $a @('-Godot', $picked))
		Assert '  Smoke with one says that sessions use another' ((Item 'gdscript: start').detail -match "$([regex]::Escape($picked)).*$([regex]::Escape($third))") $out

		Rename-Item $third 'gone.exe'; $session = Start-Session $a
		Assert 'the chosen one is gone: no other is taken in its place' (-not $session.runs -and $session.state.state -eq 'missing' -and $session.error -match [regex]::Escape($third) -and $session.error -match '-Godot default') "$($session.runs) $($session.error)"
		Assert '  Doctor, Smoke and Setup say so, and what to do' (-not ('Doctor', 'Smoke', 'Setup' | Where-Object { (Run $_ $a) -ne 1 -or (State 'gdscript') -ne 'missing' -or (Item 'gdscript').detail -notmatch '-Godot default' })) $out
		Assert '  a wrong one is not stored' ((Run 'Setup' $a @('-Godot', "$dir\none.exe")) -eq 1 -and (Run 'Doctor' $a) -eq 1 -and (Item 'gdscript').detail -match [regex]::Escape($third)) $out
		Assert 'the choice taken back: the usual one again' ((Run 'Setup' $a @('-Godot', 'default')) -eq 0 -and (Start-Session $a).runs -eq $usual -and (Run 'Doctor' $a) -eq 0 -and (Item 'gdscript').engine_from -eq 'GODOT') $out
		[void](Run 'Setup' $a @('-Godot', $picked)); $env2.STANDIN_CLAUDE = 'fail'; $code = Run 'Remove' $a; $env2.Remove('STANDIN_CLAUDE')
		Assert 'a Remove that fails leaves the choice, because the plugin is still on' ($code -eq 1 -and (Run 'Doctor' $a) -eq 0 -and (Item 'gdscript').engine -eq $picked) "$code $out"
		[void](Run 'Remove' $a); [void](Run 'Setup' $a)
		Assert 'Remove takes it back too' ((Run 'Doctor' $a) -eq 0 -and (Item 'gdscript').engine -eq $usual) $out
		[void](Run 'Setup' $a @('-Godot', $picked)); [IO.File]::WriteAllText("$local\GodotKit\intelligence.json", '{ "half'); $session = Start-Session $a
		Assert 'a record that can''t be read: no guess' (-not $session.runs -and $session.error -match 'intelligence\.json') "$($session.runs) $($session.error)"
	}
	'prepared: two setups at once' = {
		$bin = New-Tools; $exe = New-StandIn 'godot'; $modeller = New-StandIn 'blender'; $index = Start-Index "$dir\index"; Add-Stubs $index '5.3' $typed
		Set-Content "$modeller.txt" 'GODOTKIT {"version": [5, 3, 1], "python": [3, 13, 13], "bpy": "x"}'
		$env2 = @{ PATH = "$bin;$env:SystemRoot\System32"; GODOT = $exe; BLENDER_EXE = $modeller; GODOTKIT_STUB_INDEX = $index.address }
		$record = "$local\GodotKit\intelligence.json"
		function With([hashtable]$Also) { $all = $env2.Clone(); foreach ($key in $Also.Keys) { $all[$key] = $Also[$key] }; return $all }
		function Run([string]$Do, [string]$In, [string]$What, [hashtable]$Also = @{}, [string[]]$More = @()) { return Invoke-Script 'intelligence' (@('-Mode', $Do, '-Project', $In, '-Feature', $What, '-Json') + $More) (With $Also) }
		function Begin([string]$Do, [string]$In, [string]$What, [hashtable]$Also = @{}) { return Start-Script 'intelligence' @('-Mode', $Do, '-Project', $In, '-Feature', $What, '-Json') (With $Also) }
		function Recorded([string]$In) { $all = ConvertFrom-Json ([IO.File]::ReadAllText($record)) -AsHashtable; return $all.projects[(Get-RealPath $In).ToLowerInvariant()] }
		function Leftovers { return @(Get-ChildItem "$local\GodotKit" -Filter 'intelligence.json.*').Name | Where-Object { $_ -ne 'intelligence.json' } }
		$a, $b, $c = 'A', 'B', 'C' | ForEach-Object { New-Game "$dir\Game $_"; "$dir\Game $_" }

		[void](New-Item -ItemType Directory "$dir\meet"); $two = @(Begin 'Setup' $a 'gdscript' @{ STANDIN_MEET = "$dir\meet" }; Begin 'Setup' $b 'gdscript' @{ STANDIN_MEET = "$dir\meet" })
		$codes = foreach ($one in $two) { End-Script $one }
		Assert 'two games set up at the same time: both are recorded' ("$codes" -eq '0 0' -and (Recorded $a).gdscript -and (Recorded $b).gdscript -and -not (Leftovers)) "$codes $([IO.File]::ReadAllText($record)) $(Leftovers)"

		# A is the only user of Pyright and in the middle of its removal when B is set up
		[void](Run 'Setup' $a 'python'); Set-Content "$dir\gate" ''
		$leaving = Begin 'Remove' $a 'python' @{ STANDIN_GATE = "$dir\gate" }; $there = Wait-File "$dir\gate.here"
		$coming = Begin 'Setup' $b 'python'; [void]$coming.process.WaitForExit(2500); Remove-Item "$dir\gate"
		$codes = @(End-Script $leaving; End-Script $coming)
		Assert 'B is set up while A, the last user of Pyright, is removed: B has it' ($there -and "$codes" -eq '0 0' -and (Recorded $b).python -and -not (Recorded $a).python -and (Test-Path "$bin\pyright-langserver.exe") -and (Run 'Doctor' $b 'python') -eq 0) "$codes $([IO.File]::ReadAllText($record)) $out"

		# The other way round, with types too: A leaves while B is in the middle of its setup
		[void](Run 'Setup' $a 'blender'); $types = (Recorded $a).blender.folder; Remove-Item "$dir\gate.here"; Set-Content "$dir\gate" ''
		$coming = Begin 'Setup' $c 'blender' @{ STANDIN_GATE = "$dir\gate" }; $there = Wait-File "$dir\gate.here"
		$leaving = Begin 'Remove' $a 'blender,python'; $also = Begin 'Remove' $b 'python'; [void]$leaving.process.WaitForExit(2500); Remove-Item "$dir\gate"
		$codes = @(End-Script $coming; End-Script $also; End-Script $leaving)
		Assert '  and removed while another one is set up: types and Pyright stay' ($there -and "$codes" -eq '0 0 0' -and (Recorded $c).blender -and -not (Recorded $a).blender -and (Test-Path "$types\bpy-stubs\__init__.pyi") -and (Test-Path "$bin\pyright-langserver.exe") -and (Run 'Doctor' $c 'python,blender') -eq 0) "$codes $([IO.File]::ReadAllText($record)) $out"
		function Get-Record { return ([IO.File]::ReadAllLines($record) | ForEach-Object { $_.Trim(' ', ',') } | Sort-Object) -join "`n" }
		$once = Get-Record
		Assert '  again: nothing changes' ((Run 'Setup' $c 'blender') -eq 0 -and (Run 'Remove' $a 'blender,python') -eq 0 -and (Get-Record) -eq $once) "$once`n$(Get-Record)"
		Assert '  the last one gone: types and Pyright go' ((Run 'Remove' $c 'blender,python') -eq 0 -and -not (Test-Path $types) -and -not (Test-Path "$bin\pyright-langserver.exe")) $out

		# Turned on for the user, so Setup has nothing to turn on here. The game still needs the Pyright that Setup installed.
		[void](Run 'Setup' $a 'python'); $mine = "$config\settings.json"; Set-Content $mine '{"enabledPlugins":{"pyright-lsp@claude-plugins-official":true}}'
		$list = "$config\plugins\installed_plugins.json"; $was = Get-Content $list -Raw; $all = ConvertFrom-Json $was -AsHashtable; $all.plugins['pyright-lsp@claude-plugins-official'] += @{ scope = 'user'; installPath = 'x' }; ConvertTo-Json $all -Depth 9 | Set-Content $list
		[void](Run 'Setup' $b 'python'); [void](Run 'Remove' $a 'python')
		Assert 'a folder whose plugin was on already counts as a user of Pyright' ((State 'pyright') -eq 'kept' -and (Test-Path "$bin\pyright-langserver.exe")) $out
		Assert '  until it is removed too' ((Run 'Remove' $b 'python') -eq 0 -and (State 'pyright') -eq 'removed') $out
		[void](Run 'Setup' $a 'gdscript,python'); [void](Run 'Setup' $c 'python'); [void](Run 'Remove' $a 'python')
		Assert '  also if the folder has other things from Setup' ((Recorded $a).gdscript -and -not (Recorded $a).pyright -and (Run 'Remove' $c 'python') -eq 0 -and (State 'pyright') -eq 'removed') "$out $([IO.File]::ReadAllText($record))"
		Remove-Item $mine; Set-Content $list $was

		# Killed in the middle, which also leaves a half written file
		Remove-Item "$dir\gate.here"; Set-Content "$dir\gate" ''; $dead = Begin 'Setup' $a 'gdscript,python' @{ STANDIN_GATE = "$dir\gate" }; $there = Wait-File "$dir\gate.here"
		$late = Run 'Setup' $c 'gdscript' @{} @('-WaitSec', '1'); $said = $out
		Assert 'another one at work for too long: exit 2, says which, changes nothing' ($there -and $late -eq 2 -and (ConvertFrom-Json $said).reason -match "Setup.*Game A.*$($dead.process.Id)|$($dead.process.Id).*Setup.*Game A" -and -not (Recorded $c)) $said
		Assert '  Doctor doesn''t wait for it' ((Run 'Doctor' $b 'gdscript') -eq 0) $out
		$dead.process.Kill($true); Remove-Item "$dir\gate"; [IO.File]::WriteAllText("$record.1-half.new", '{ "schema": 1, "too')
		Assert 'one that was killed: the next one works, and clears up after it' ((Run 'Setup' $c 'gdscript') -eq 0 -and (Recorded $c).gdscript -and (Recorded $b).gdscript -and -not (Leftovers)) "$out $(Leftovers)"
		foreach ($text in '', '{ "schema": 1, "tools": {}, "projects": {', '[]', 'null', '{ "schema": 1 }', '{ "schema": 99, "tools": {}, "projects": {} }') {
			$kept = [IO.File]::ReadAllText($record); [IO.File]::WriteAllText($record, $text); $calls = (Get-Calls).Count
			$codes = foreach ($do in 'Setup', 'Remove', 'Doctor') { Run $do $b 'gdscript' }
			Assert "a record that can't be right ('$text'): exit 2, says so, and stays as it is" ("$codes" -eq '2 2 2' -and (ConvertFrom-Json $out).reason -match 'intelligence\.json' -and [IO.File]::ReadAllText($record) -ceq $text -and (Get-Calls).Count -eq $calls) "$codes $out"
			[IO.File]::WriteAllText($record, $kept)
		}
		$index.web.Stop()
	}
	'prepared: Blender versions' = {
		$bin = New-Tools; Copy-Item "$root\standin.exe" "$bin\pyright-langserver.exe"; $index = Start-Index "$dir\index"
		$old = New-StandIn 'blender52'; $new = New-StandIn 'blender53'
		foreach ($one in @($old, '5, 2, 0', '3, 13, 9'), @($new, '5, 3, 1', '3, 13, 13')) { Set-Content "$($one[0]).txt" "noise`nGODOTKIT {`"version`": [$($one[1])], `"python`": [$($one[2])], `"bpy`": `"x`"}" }
		$art = "$dir\Game-art"; [void](New-Item -ItemType Directory $art); Set-Content "$art\mine.py" 'import bpy'
		$env2 = @{ PATH = "$bin;$env:SystemRoot\System32"; GODOTKIT_STUB_INDEX = $index.address; BLENDER_EXE = $old }
		function Tool([string[]]$With, [hashtable]$Also = @{}) { $all = $env2.Clone(); foreach ($key in $Also.Keys) { $all[$key] = $Also[$key] }; return Invoke-Script 'intelligence' ($With + '-Json') $all }
		$setup = '-Mode', 'Setup', '-Project', $art, '-Feature', 'blender'; $doctor = '-Mode', 'Doctor', '-Project', $art, '-Feature', 'blender'
		Add-Stubs $index '5.2' $typed -WrongSum
		Assert 'a download with the wrong checksum is refused' ((Tool $setup) -eq 1 -and $out -match 'published checksum' -and -not (Test-Path "$art\.godot") -and -not (Get-ChildItem "$local\GodotKit\typings" -Recurse -Filter '*.pyi' -ErrorAction Ignore)) $out
		Add-Stubs $index '5.2' $typed
		Assert 'stubs of exactly this version' ((Tool $setup) -eq 0 -and (State 'blender') -eq 'configured' -and $out -match 'fake-bpy-module-5\.2 20260101') $out
		$link = Get-Item "$art\.godot\godotkit\typings"
		Assert '  outside the folder, reached by a link, in settings without a path of this PC' ($link.LinkType -eq 'Junction' -and $link.Target -like "$local\GodotKit\typings\blender-5.2\*" -and (Get-Content "$art\pyproject.toml" -Raw) -match 'extraPaths = \["\.godot/godotkit/typings"\]' -and (Get-Content "$art\pyproject.toml" -Raw) -notmatch '[A-Z]:\\|/Users/') $link.Target
		Assert '  Doctor agrees' ((Tool $doctor) -eq 0 -and (State 'blender') -eq 'configured') $out
		Assert 'another Blender: Doctor says that the types are of the old one' ((Tool $doctor @{ BLENDER_EXE = $new }) -eq 3 -and $out -match 'set up for Blender 5\.2') $out
		Assert '  Setup: none for 5.3, so untyped, and not those of 5.2' ((Tool $setup @{ BLENDER_EXE = $new }) -eq 3 -and (State 'blender') -eq 'degraded' -and (Get-Item "$art\.godot\godotkit\typings").Target -like '*blender-5.3\untyped') $out
		Assert '  Python stays usable' ((State 'python') -eq 'configured') $out
		Add-Stubs $index '5.3' $typed '20270101'
		Assert '  later they are published: Setup takes them' ((Tool $setup @{ BLENDER_EXE = $new }) -eq 0 -and $out -match 'fake-bpy-module-5\.3 20270101') $out
		$index.web.Stop()
		Assert 'no network: failed, and what was there still works' ((Tool $setup @{ BLENDER_EXE = $new }) -eq 1 -and $out -match 'could not be asked' -and (Tool $doctor @{ BLENDER_EXE = $new }) -eq 0) $out
		Assert 'a Blender that is not there' ((Tool $setup @{ BLENDER_EXE = "$dir\none.exe" }) -eq 1 -and (State 'blender') -eq 'missing' -and $out -match 'BLENDER_EXE names') $out
		Set-Content "$new.txt" 'rubbish'
		Assert 'a Blender without an answer' ((Tool $setup @{ BLENDER_EXE = $new }) -eq 1 -and (State 'blender') -eq 'failed') $out
		Remove-Item "$art\.godot" -Recurse -Force
		Assert '.godot cleared: Doctor says so' ((Tool $doctor @{ BLENDER_EXE = $new }) -eq 3 -and $out -match 'Setup again') $out
		Assert 'removed: only the script is left' ((Tool '-Mode', 'Remove', '-Project', $art, '-Feature', 'blender,python') -eq 0 -and -not (Test-Path "$art\pyproject.toml") -and (Test-Path "$art\mine.py") -and -not (Test-Path "$local\GodotKit\typings\blender-5.3\fake*")) $out
	}
	'prepared: who the types come from' = {
		$bin = New-Tools; Copy-Item "$root\standin.exe" "$bin\pyright-langserver.exe"; $index = Start-Index "$dir\index"
		$exe = New-StandIn 'blender'; $newer = New-StandIn 'blender54'; $says = 'GODOTKIT {{"version": [{0}], "python": [3, 13, 13], "bpy": "x"}}'; Set-Content "$exe.txt" ($says -f '5, 3, 1'); Set-Content "$newer.txt" ($says -f '5, 4, 0')
		$record = "$local\GodotKit\intelligence.json"; $types = "$local\GodotKit\typings\blender-5.3"
		function Run([string]$Do, [string]$In, [string]$From = '', [string]$Blender = $exe) { return Invoke-Script 'intelligence' (@('-Mode', $Do, '-Project', $In, '-Feature', 'blender', '-Json') + @(if ($From) { '-Stubs'; $From })) @{ PATH = "$bin;$env:SystemRoot\System32"; GODOTKIT_STUB_INDEX = $index.address; BLENDER_EXE = $Blender } }
		function New-Art([string]$Name) { [void](New-Item -ItemType Directory "$dir\$Name"); return "$dir\$Name" }
		function Facts { return (ConvertFrom-Json $script:out).items | Where-Object name -eq 'blender' | Select-Object -Last 1 }
		function Behind([string]$Of) { return Split-Path "$((Get-Item "$Of\.godot\godotkit\typings" -ErrorAction Ignore).Target)" -Leaf }
		$other = 'blender-python-stubs'; $usual = 'fake-bpy-module'; $art = New-Art 'art'

		# Read out of the script, which would start with its parameters otherwise
		$tree = [Management.Automation.Language.Parser]::ParseFile("$kit\scripts\intelligence.ps1", [ref]$null, [ref]$null)
		. ([scriptblock]::Create($tree.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-PythonFits' }, $true).Extent.Text))
		foreach ($case in @('', 1), @('>=3.13', 1), @('>=3.14', 0), @('>=3.11,<4', 1), @('>=3.11, <3.13', 0), @('==3.13.*', 1), @('==3.1.*', 0), @('!=3.13.*', 0), @('~=3.11', 1), @('~=3.13.1', 1), @('~=3.12.1', 0), @('>3.13.13', 0), @('<=3.13.13', 1), @('==3.13.13', 1), @('>=3.13; x', 0)) {
			Assert "Python 3.13.13 and '$($case[0])': $(if ($case[1]) { 'fits' } else { 'doesn''t' })" ((Test-PythonFits $case[0] @(3, 13, 13)) -eq [bool]$case[1])
		}

		Assert '-Stubs without Setup for blender' ((Invoke-Script 'intelligence' @('-Mode', 'Doctor', '-Project', $art, '-Stubs', $other, '-Json') @{}) -eq 2 -and (Invoke-Script 'intelligence' @('-Mode', 'Setup', '-Project', $art, '-Feature', 'python', '-Stubs', $other, '-Json') @{}) -eq 2 -and $out -match 'only for') $out
		Assert 'asked for, but the index has no such package: untyped' ((Run 'Setup' $art $other) -eq 3 -and (Behind $art) -eq 'untyped' -and (Facts).provider -eq $other -and (Facts).typing -eq 'untyped') $out
		foreach ($one in '5.2.1.9', '5.3.0.2', '5.3.0.10', '5.30.0.1', '5.3.1.0rc1') { Add-Release $index $one }
		Add-Release $index '5.3.0.11' '>=3.14'; Add-Release $index '5.3.0.12' -Yanked; Add-Release $index '5.3.0.13' -Fault 'only source'
		$second = New-Art 'second'
		Assert 'not asked for: not taken, but mentioned' ((Run 'Setup' $second) -eq 3 -and (Behind $second) -eq 'untyped' -and (Facts).provider -eq $usual -and (Facts).detail -match "-Stubs $other") $out
		$code = Run 'Setup' $art; $facts = Facts
		Assert 'the choice stays. The newest for this Blender and Python, no withdrawn or early one, none without a wheel' ($code -eq 0 -and $facts.stubs -eq "$other 5.3.0.10" -and $facts.made_for -eq '5.3.0' -and $facts.provider -eq $other) $out
		$in = "$types\$other-5.3.0.10"
		Assert '  its files as published, what is wrong or missing covered by files beside them' ($facts.typing -eq 'partial' -and "$($facts.untyped)" -eq 'addon_utils bmesh' -and [IO.File]::ReadAllText("$in\bmesh\types\__init__.pyi") -eq $loose -and [IO.File]::ReadAllText("$in\bpy\__init__.pyi") -eq $typed -and
			(Get-ChildItem "$in\bmesh-stubs" -Name | Sort-Object) -join ',' -eq '__init__.pyi,geometry.pyi,ops.pyi,types.pyi,utils.pyi' -and (Test-Path "$in\addon_utils-stubs\__init__.pyi")) "$out $(Get-ChildItem $in -Recurse -Name)"
		Assert '  untyped ones stay for the other folder' ((Test-Path "$types\untyped") -and (Run 'Doctor' $second) -eq 3 -and (Facts).detail -match 'has no stubs') $out
		function Get-Record { return ([IO.File]::ReadAllLines($record) | ForEach-Object { $_.Trim(' ', ',') } | Sort-Object) -join "`n" }
		$once = Get-Record; $code = Run 'Setup' $art
		Assert '  again: nothing changes' ($code -eq 0 -and (Get-Record) -eq $once) "$once`n$(Get-Record)"
		$third = New-Art 'third'; Assert 'two folders share them' ((Run 'Setup' $third $other) -eq 0 -and (Behind $third) -eq "$other-5.3.0.10") $out

		Add-Stubs $index '5.3' $typed '20270101'
		Assert 'the usual ones are published: only who didn''t choose gets them' ((Run 'Setup' $second) -eq 0 -and (Facts).stubs -eq "$usual-5.3 20270101" -and (Facts).typing -eq 'typed' -and (Run 'Setup' $third) -eq 0 -and (Facts).provider -eq $other) $out
		Assert '  untyped ones go with their last user' (-not (Test-Path "$types\untyped")) "$(Get-ChildItem $types -Name)"
		Assert 'back to the usual ones: the others stay while a folder uses them' ((Run 'Setup' $art $usual) -eq 0 -and (Behind $art) -eq "$usual-5.3-20270101" -and (Test-Path "$in\bpy\__init__.pyi") -and (Run 'Doctor' $third) -eq 0) $out
		Assert '  and go with the last one' ((Run 'Setup' $third $usual) -eq 0 -and -not (Test-Path $in) -and (Get-ChildItem $types -Name) -join ',' -eq "$usual-5.3-20270101") "$(Get-ChildItem $types -Name)"

		Add-Release $index '5.3.0.14' -Bmesh "class BMVert: ...`nclass BMesh: ...`n"
		Assert 'a release with a good bmesh keeps it' ((Run 'Setup' $art $other) -eq 0 -and "$((Facts).untyped)" -eq 'addon_utils' -and -not (Test-Path "$types\$other-5.3.0.14\bmesh-stubs")) $out
		$good = "$types\$other-5.3.0.14"; $before = (Get-ChildItem $good -Recurse -Name) -join ','; $held = [IO.File]::Open("$good\bpy\__init__.pyi", 'Open', 'Read', 'Read')
		try { $code = Run 'Setup' $art $usual } finally { $held.Dispose() }
		Assert 'a switch while a program has one of the old files open: all of them stay, and it is said' ($code -eq 0 -and (State 'old types') -eq 'kept' -and (Get-ChildItem $good -Recurse -Name) -join ',' -eq $before) "$out $(Get-ChildItem $good -Recurse -Name)"
		Assert '  back again: whole' ((Run 'Setup' $art $other) -eq 0 -and "$((Facts).untyped)" -eq 'addon_utils') $out
		$held = [IO.File]::Open("$good\bpy\__init__.pyi", 'Open', 'Read', 'Read'); try { $code = Run 'Remove' $art } finally { $held.Dispose() }
		Assert '  the same with Remove' ($code -eq 0 -and (State 'types') -eq 'kept' -and (Get-ChildItem $good -Recurse -Name) -join ',' -eq $before -and (Run 'Setup' $art $other) -eq 0) "$out $(Get-ChildItem $good -Recurse -Name)"
		[IO.File]::WriteAllText("$types\$other-5.3.0.14\mine.pyi", '')
		Assert 'types with a file of yours stay after a switch, and it is said' ((Run 'Setup' $art $usual) -eq 0 -and (State 'old types') -eq 'kept' -and (Test-Path "$types\$other-5.3.0.14\mine.pyi")) $out
		Assert 'none for a newer Blender: untyped, not those of 5.3' ((Run 'Setup' $third $other $newer) -eq 3 -and (Behind $third) -eq 'untyped' -and (Facts).detail -match 'no stubs for Blender 5\.4') $out

		# As 2.7.1 wrote it
		$old = Get-Content $record -Raw | ConvertFrom-Json -AsHashtable; foreach ($key in 'provider', 'made') { $old.projects[$art.ToLowerInvariant()].blender.Remove($key) }; ConvertTo-Json $old -Depth 8 | Set-Content $record
		Assert 'a record of 2.7.1: Doctor knows the provider' ((Run 'Doctor' $art) -eq 0 -and (Facts).provider -eq $usual -and (Facts).made_for -eq '5.3') $out
		$index.web.Stop()
		Assert 'no network: Doctor and Remove work' ((Run 'Doctor' $art) -eq 0 -and (Run 'Remove' $art) -eq 0 -and (Run 'Remove' $second) -eq 0 -and (Run 'Remove' $third) -eq 0 -and (Get-ChildItem "$local\GodotKit\typings" -Recurse -Name -File) -join ',' -like '*mine.pyi*' -and -not (Test-Path "$types\$usual*") -and -not (Get-ChildItem $art, $second, $third -Recurse -File -Filter '*.toml')) "$out $(Get-ChildItem "$local\GodotKit\typings" -Recurse -Name)"
	}
	'prepared: packages of types that are not right' = {
		$bin = New-Tools; Copy-Item "$root\standin.exe" "$bin\pyright-langserver.exe"; $index = Start-Index "$dir\index"; $art = "$dir\art"; [void](New-Item -ItemType Directory $art)
		$exe = New-StandIn 'blender'; Set-Content "$exe.txt" 'GODOTKIT {"version": [5, 3, 1], "python": [3, 13, 13], "bpy": "x"}'
		$record = "$local\GodotKit\intelligence.json"; $typings = "$local\GodotKit\typings"; $list = "$($index.folder)\blender-python-stubs.json"
		function Run([string]$Do, [string]$From = '') { return Invoke-Script 'intelligence' (@('-Mode', $Do, '-Project', $art, '-Feature', 'blender', '-Json') + @(if ($From) { '-Stubs'; $From })) @{ PATH = "$bin;$env:SystemRoot\System32"; GODOTKIT_STUB_INDEX = $index.address; BLENDER_EXE = $exe } }
		function Look { return "$(([IO.File]::ReadAllLines($record) | ForEach-Object { $_.Trim(' ', ',') } | Sort-Object) -join "`n") $((Get-Item "$art\.godot\godotkit\typings").Target) $((Get-ChildItem $typings -Recurse -Name | Sort-Object) -join ',')" }
		Add-Stubs $index '5.3' $typed; $code = Run 'Setup'; $was = Look
		Assert 'at first the usual types' ($code -eq 0) $out
		foreach ($case in @('checksum', 'published checksum'), @('no checksum', 'published checksum'), @('not a zip', 'can''t be unpacked'), @('cut off', 'can''t be unpacked'), @('layout', 'has no bpy'), @('no metadata', 'doesn''t say that it is'), @('other version', 'doesn''t say that it is')) {
			Remove-Item $list -ErrorAction Ignore; Add-Release $index "5.3.0.$([array]::IndexOf(@('checksum', 'no checksum', 'not a zip', 'cut off', 'layout', 'no metadata', 'other version'), $case[0]))" -Fault $case[0]
			$code = Run 'Setup' 'blender-python-stubs'; $said = $out
			Assert "$($case[0]): refused, and types, link and record stay as they were" ($code -eq 1 -and (State 'blender') -eq 'failed' -and $said -match $case[1] -and (Look) -eq $was -and (Run 'Doctor') -eq 0) "$said`n$was`n$(Look)"
		}
		ConvertTo-Json @{ info = @{ name = 'something-else' }; releases = @{} } | Set-Content $list
		Assert 'an answer about another package' ((Run 'Setup' 'blender-python-stubs') -eq 1 -and $out -match 'answered with something-else' -and (Look) -eq $was) $out
		Remove-Item $list; Add-Release $index '5.3.0.9'
		Assert 'a good one: the switch works' ((Run 'Setup' 'blender-python-stubs') -eq 0 -and $out -match '5\.3\.0\.9') $out
		$was = Look; ConvertTo-Json @{ info = @{ name = 'blender-python-stubs' } } | Set-Content $list
		Assert 'an answer without a list of versions: not taken for "there are none"' ((Run 'Setup') -eq 1 -and $out -match 'did not say which versions' -and (Look) -eq $was) $out
		Remove-Item $list; Add-Release $index '5.3.0.10' -Bmesh "class BMVert: ...`n"; [void](New-Item -ItemType Directory "$($index.folder)\blender-python-stubs 5.3.0.11\bmesh\ops"); [IO.File]::WriteAllText("$($index.folder)\blender-python-stubs 5.3.0.11\bmesh\ops\__init__.pyi", "def create_cube(*args: object, **kwargs: object) -> None: ...`n"); Add-Release $index '5.3.0.11' -Bmesh "class BMVert: ...`n"
		Assert 'only bmesh.ops is wrong: covered too' ((Run 'Setup') -eq 0 -and $out -match '5\.3\.0\.11' -and $out -match '"bmesh"') $out
		$was = Look; Remove-Item $list
		Assert 'withdrawn since: what works stays' ((Run 'Setup') -eq 0 -and (State 'types') -eq 'kept' -and (State 'blender') -eq 'configured' -and (Look) -eq $was) "$out`n$was`n$(Look)"
		Add-Release $index '5.3.0.12'
		Assert 'the name in other capitals is the same provider' ((Run 'Setup' 'Blender-Python-STUBS') -eq 0 -and [IO.File]::ReadAllText($record) -cnotmatch 'STUBS' -and (Run 'Setup' 'blender-python-stubs') -eq 0) $out
		Assert 'removed: nothing left' ((Run 'Remove') -eq 0 -and -not (Get-ChildItem $typings -Recurse -File) -and -not (Test-Path "$art\pyproject.toml")) "$out $(Get-ChildItem $typings -Recurse -Name)"
		$index.web.Stop()
	}
	'prepared: links that are not ours' = {
		$bin = New-Tools; Copy-Item "$root\standin.exe" "$bin\pyright-langserver.exe"; $index = Start-Index "$dir\index"; Add-Stubs $index '5.2' $typed; Add-Stubs $index '5.3' $typed
		$old = New-StandIn 'blender52'; $new = New-StandIn 'blender53'; $record = "$local\GodotKit\intelligence.json"
		foreach ($one in @($old, '5, 2, 0', '3, 13, 9'), @($new, '5, 3, 1', '3, 13, 13')) { Set-Content "$($one[0]).txt" "GODOTKIT {`"version`": [$($one[1])], `"python`": [$($one[2])], `"bpy`": `"x`"}" }
		function Run([string]$Do, [string]$In, [string]$Blender = $old) { return Invoke-Script 'intelligence' @('-Mode', $Do, '-Project', $In, '-Feature', 'blender', '-Json') @{ PATH = "$bin;$env:SystemRoot\System32"; GODOTKIT_STUB_INDEX = $index.address; BLENDER_EXE = $Blender } }
		function New-Art([string]$Name) { [void](New-Item -ItemType Directory -Force "$dir\$Name\.godot\godotkit"); return "$dir\$Name" }
		function Look([string]$In) { $item = Get-Item -LiteralPath "$In\.godot\godotkit\typings" -Force -ErrorAction Ignore; return "$($item.LinkType) $($item.Target)".Trim() }
		function Link([string]$In, [string]$To, [string]$Kind = 'Junction') { [void](New-Item -ItemType $Kind -Path "$In\.godot\godotkit\typings" -Value $To -ErrorAction Stop) }
		$mine = "$dir\my own types"; [void](New-Item -ItemType Directory $mine); Set-Content "$mine\sentinel.pyi" 'mine'

		$art = "$dir\no link"; [void](New-Item -ItemType Directory $art); Set-Content "$art\.godot" 'in the way'; $code = Run 'Setup' $art; Remove-Item "$art\.godot"; $again = Run 'Setup' $art; $types = (Get-Item "$art\.godot\godotkit\typings").Target
		Assert 'the link could not be made at first: the types still count as Setup''s, and go with their last user' ($code -eq 1 -and $again -eq 0 -and (Run 'Remove' $art) -eq 0 -and -not (Test-Path $types)) "$code $again $types $out"
		$first = New-Art 'first'; Assert 'a link that Setup made' ((Run 'Setup' $first) -eq 0 -and (Look $first) -like 'Junction *blender-5.2*') "$out $(Look $first)"
		$types = (Get-Item "$first\.godot\godotkit\typings").Target

		$kinds = @('Junction', 'to a folder of the user'), @('SymbolicLink', 'to a folder of the user, a symbolic link'), @('Broken', 'to a folder that is gone')
		foreach ($kind in $kinds) {
			$art = New-Art "link $($kind[0])"; $to = $mine
			if ($kind[0] -eq 'Broken') { $to = "$dir\gone"; [void](New-Item -ItemType Directory $to) }
			try { Link $art $to $(if ($kind[0] -eq 'Broken') { 'Junction' } else { $kind[0] }) } catch { continue }  # symbolic links need a right that not everyone has
			if ($kind[0] -eq 'Broken') { Remove-Item $to }
			$was = Look $art
			Assert "a link $($kind[1]): Setup changes nothing and says what to do" ((Run 'Setup' $art) -eq 1 -and (State 'blender') -eq 'failed' -and $out -match 'rmdir' -and (Look $art) -eq $was -and $was -and -not (Test-Path "$art\pyproject.toml")) "$was -> $(Look $art) $out"
			[void](Run 'Remove' $art)
			Assert '  nor does Remove' ((Look $art) -eq $was -and (Get-Content "$mine\sentinel.pyi") -eq 'mine') "$(Look $art) $out"
		}

		$art = New-Art 'right by chance'; Link $art $types
		Assert 'a link to the right types that Setup didn''t make: used, and said, but not taken over' ((Run 'Setup' $art) -eq 0 -and (State 'blender') -eq 'configured' -and (State 'typings link') -eq 'kept' -and (Run 'Doctor' $art) -eq 0) $out
		Assert '  for other types it is not changed' ((Run 'Setup' $art $new) -eq 1 -and $out -match 'rmdir' -and (Look $art) -eq "Junction $types") "$(Look $art) $out"
		Assert '  Remove leaves it, and the types it points to' ((Run 'Remove' $art) -eq 0 -and (Look $art) -eq "Junction $types" -and (Test-Path "$types\bpy-stubs\__init__.pyi")) "$(Look $art) $out"

		$art = New-Art 'retargeted'; [void](Run 'Setup' $art); (Get-Item "$art\.godot\godotkit\typings").Delete(); Link $art $mine
		Assert 'one that Setup made and the user pointed elsewhere: Doctor says so' ((Run 'Doctor' $art) -eq 3 -and $out -match 'my own types') $out
		Assert '  Setup and Remove leave it' ((Run 'Setup' $art $new) -eq 1 -and (Look $art) -eq "Junction $mine" -and (Run 'Remove' $art) -eq 0 -and (State 'typings link') -eq 'kept' -and (Look $art) -eq "Junction $mine" -and (Test-Path "$mine\sentinel.pyi")) "$(Look $art) $out"

		# As GodotKit 2.7.0 wrote it down: nothing about who made the link
		$art = New-Art 'older record'; [void](Run 'Setup' $art); $all = ConvertFrom-Json ([IO.File]::ReadAllText($record)) -AsHashtable
		$all.Remove('typings'); $all.projects[(Get-RealPath $art).ToLowerInvariant()].Remove('link'); ConvertTo-Json $all -Depth 9 | Set-Content $record
		Assert 'a record of 2.7.0: goes on working' ((Run 'Doctor' $art) -eq 0 -and (Run 'Setup' $art) -eq 0 -and (State 'typings link') -eq 'kept') $out
		$code = Run 'Setup' $art $new; $said = $out
		Assert '  for a new Blender Setup asks for the link to be removed' ($code -eq 1 -and $said -match 'cmd /c rmdir \\"(.+?)\\"') $said
		& cmd.exe /c "rmdir `"$($Matches[1].Replace('\\', '\'))`""
		Assert '  done as it says: works, and is its own from then on' ((Run 'Setup' $art $new) -eq 0 -and (Look $art) -like 'Junction *blender-5.3*' -and (Run 'Setup' $art) -eq 0 -and (Look $art) -eq "Junction $types") "$(Look $art) $out"
		Assert '  and removed as such' ((Run 'Remove' $art) -eq 0 -and -not (Look $art)) "$(Look $art) $out"

		[void](Run 'Setup' $first); $second = New-Art 'second'; [void](Run 'Setup' $second $new); $new53 = (Get-Item "$second\.godot\godotkit\typings").Target; $third = New-Art 'third'; [void](Run 'Setup' $third $new)
		Assert 'shared types stay until their last user is gone' ((Run 'Remove' $second) -eq 0 -and (Test-Path "$new53\bpy-stubs\__init__.pyi") -and (Run 'Doctor' $third $new) -eq 0 -and (Run 'Remove' $third) -eq 0 -and -not (Test-Path $new53)) $out
		$third = New-Art 'third'; [void](Run 'Setup' $third $new); Set-Content "$new53\sentinel.pyi" 'mine'
		Assert '  or for good if there is something in them that Setup didn''t put there' ((Run 'Remove' $third) -eq 0 -and (State 'types') -eq 'kept' -and (Get-Content "$new53\sentinel.pyi") -eq 'mine') $out
		$index.web.Stop()
	}
	'prepared: own Pyright settings' = {
		$bin = New-Tools; Copy-Item "$root\standin.exe" "$bin\pyright-langserver.exe"; $index = Start-Index "$dir\index"; Add-Stubs $index '5.3' $typed
		$exe = New-StandIn 'blender'; Set-Content "$exe.txt" 'GODOTKIT {"version": [5, 3, 1], "python": [3, 13, 13], "bpy": "x"}'
		$env2 = @{ PATH = "$bin;$env:SystemRoot\System32"; GODOTKIT_STUB_INDEX = $index.address; BLENDER_EXE = $exe }
		foreach ($case in @('pyrightconfig.json', '{ "strict": ["x"] }'), @('pyproject.toml', "[project]`nname = `"x`"`n")) {
			$art = "$dir\$($case[0]) art"; [void](New-Item -ItemType Directory $art); Set-Content "$art\$($case[0])" $case[1]
			$code = Invoke-Script 'intelligence' @('-Mode', 'Setup', '-Project', $art, '-Feature', 'blender', '-Json') $env2
			Assert "$($case[0]) of yours is not changed, and the line to add is shown" ($code -eq 3 -and (State 'blender') -eq 'degraded' -and $out -match 'add (\\")?extraPaths' -and (Get-Content "$art\$($case[0])" -Raw).Trim() -eq $case[1].Trim() -and @(Get-ChildItem $art -Filter 'py*').Count -eq 1) $out
			[void](Invoke-Script 'intelligence' @('-Mode', 'Remove', '-Project', $art, '-Feature', 'blender', '-Json') $env2)
			Assert '  and still there after Remove' ((Test-Path "$art\$($case[0])") -and -not (Test-Path "$art\.godot\godotkit\typings")) $out
		}
		# What Pyright makes of the settings decides, not whether the right words are in the file. Setup and Doctor have to say the same.
		$good = "extraPaths = [`".godot/godotkit/typings`"]`npythonVersion = `"3.13`"`n"; $goodJson = '{ /* mine */ "extraPaths": ["src", "./.godot/godotkit/typings/"], "pythonVersion": "3.13", }'
		$art = "$dir\cases art"; [void](New-Item -ItemType Directory $art); $setup = @('-Mode', 'Setup', '-Project', $art, '-Feature', 'blender', '-Json'); $doctor = @('-Mode', 'Doctor', '-Project', $art, '-Feature', 'blender', '-Json')
		foreach ($case in @(
				@('right, in another way of writing it', "[tool.pyright]`r`nextraPaths = [`r`n  'src',  # ] mine`r`n  `".godot/godotkit/typings`",`r`n]`r`npythonVersion = '3.13'`r`nreportMissingImports = false`r`nstrict = []`r`n", $null, 'configured', ''),
				@('dotted keys', "[tool]`npyright.extraPaths = [`".godot/godotkit/typings`"]`n`"pyright`".pythonVersion = `"3.13`"`n", $null, 'configured', ''),
				@('another Python', "[tool.pyright]`n$($good.Replace('3.13', '3.11'))", $null, 'degraded', 'change pythonVersion from \\"3\.11\\" to \\"3\.13\\"'),
				@('no Python', "[tool.pyright]`n$($good.Split("`n")[0])`n", $null, 'degraded', 'add pythonVersion = \\"3\.13\\"'),
				@('other paths only', "[tool.pyright]`nextraPaths = [`"src`"]`npythonVersion = `"3.13`"`n", $null, 'degraded', 'add \\"\.godot/godotkit/typings\\" to extraPaths'),
				@('a number for Python', "[tool.pyright]`n$($good.Replace('"3.13"', '3.13'))", $null, 'degraded', 'pythonVersion = \\"3\.13\\"'),
				@('a text in place of a list', "[tool.pyright]`n$($good -replace '[\[\]]')", $null, 'degraded', 'extraPaths = \['),
				@('the same in JSON', '', ($goodJson -replace '\["src", (.+?)\]', '$1'), 'degraded', '\\"extraPaths\\": \['),
				@('the path only in a comment', "[tool.pyright]`n# $good", $null, 'degraded', 'add extraPaths = '),
				@('in the section of another tool', "[tool.pyright]`n[tool.other]`n$good", $null, 'degraded', 'add extraPaths = '),
				@('another tool with another Python', "[tool.other]`npythonVersion = `"3.9`"`n[tool.pyright]`n$good", $null, 'configured', ''),
				@('only inside a text', "[project]`ndescription = `"`"`"`n[tool.pyright]`n$good`"`"`"`n", $null, 'degraded', 'add extraPaths = '),
				@('settings for single folders', "[tool.pyright]`n$good`n[[tool.pyright.executionEnvironments]]`nroot = `"src`"`n", $null, 'degraded', '-Mode Smoke'),
				@('not valid TOML', "[tool.pyright]`nextraPaths = [`".godot/godotkit/typings`"`npythonVersion = `"3.13`"`n", $null, 'degraded', '-Mode Smoke'),
				@('an empty file', '', $null, 'degraded', 'add extraPaths = '),
				@('both files: pyrightconfig.json counts, and is right', "[tool.pyright]`npythonVersion = `"3.9`"`n", $goodJson, 'configured', ''),
				@('both files: pyrightconfig.json counts, and is wrong', "[tool.pyright]`n$good", '{ "pythonVersion": "3.13" }', 'degraded', 'pyrightconfig\.json.*add \\"extraPaths\\": '))) {
			[IO.File]::WriteAllText("$art\pyproject.toml", $case[1]); Remove-Item "$art\pyrightconfig.json" -ErrorAction Ignore; if ($case[2]) { [IO.File]::WriteAllText("$art\pyrightconfig.json", $case[2]) }
			$codes = @(Invoke-Script 'intelligence' $setup $env2); $first = (ConvertFrom-Json $out).items | Where-Object name -eq 'blender'; $said = $out; $codes += Invoke-Script 'intelligence' $doctor $env2; $second = (ConvertFrom-Json $out).items | Where-Object name -eq 'blender'
			$expected = if ($case[3] -eq 'configured') { '0 0' } else { '3 3' }
			Assert "settings, $($case[0]): $($case[3]) for Setup and Doctor, and not changed" ("$codes" -eq $expected -and $first.state -eq $case[3] -and $second.state -eq $case[3] -and $first.detail -eq $second.detail -and $said -match $case[4] -and [IO.File]::ReadAllText("$art\pyproject.toml") -ceq $case[1]) "$codes`n$said`n$out"
		}
		Remove-Item "$art\py*"; [void](Invoke-Script 'intelligence' $setup $env2); $wrote = [IO.File]::ReadAllText("$art\pyproject.toml"); $mine = $wrote.Replace('3.13', '3.12'); [IO.File]::WriteAllText("$art\pyproject.toml", $mine)
		Assert 'settings that Setup wrote and the user changed are the user''s' ((Invoke-Script 'intelligence' $setup $env2) -eq 3 -and $out -match '3\.12' -and [IO.File]::ReadAllText("$art\pyproject.toml") -ceq $mine) $out
		$art = "$dir\own typings"; [void](New-Item -ItemType Directory "$art\.godot\godotkit\typings"); Set-Content "$art\.godot\godotkit\typings\mine.pyi" 'x'
		Assert 'a real folder in the link''s place is left alone' ((Invoke-Script 'intelligence' @('-Mode', 'Setup', '-Project', $art, '-Feature', 'blender', '-Json') $env2) -eq 1 -and $out -match 'folder of yours' -and (Test-Path "$art\.godot\godotkit\typings\mine.pyi")) $out
		$index.web.Stop()
	}
	'lint' = {
		$repo = "$dir\My r$([char]0xE4)po"; [void](New-Item -ItemType Directory $repo)
		function Git { git.exe -C $repo -c user.name=x -c user.email=x@x -c core.autocrlf=false @args 2>&1 | Out-Null }
		function Lint([string[]]$With) { return Invoke-Script 'intelligence' (@('-Mode', 'Lint', '-Project', $repo, '-Json') + $With) }
		function Hits { return @((ConvertFrom-Json $script:out).items | Where-Object { $_.file } | ForEach-Object { "$($_.file):$($_.lines -join ','):$($_.rule):$($_.state)" }) }
		$good = "Get-ChildItem -Path 'x'`n"; $warn = "Get-ChildItem -Path 'x'`nInvoke-Expression 'x'`n"; $wrong = "function Test { `n"
		Git init -q
		foreach ($name in 'old.ps1', 'gone.ps1', 'moved.ps1', 'staged.ps1', 'same.ps1', 'text.txt') { [IO.File]::WriteAllText("$repo\$name", $(if ($name -eq 'same.ps1') { $warn } else { $good })) }
		Assert 'before the first commit: all files' ((Lint) -eq 0 -and (Hits) -match 'same\.ps1') $out
		Git add -A; Git commit -qm x
		Assert 'no changes: clean, exit 0' ((Lint) -eq 0 -and (State 'lint') -eq 'clean' -and -not (Hits)) $out
		[IO.File]::WriteAllText("$repo\old.ps1", $warn); [IO.File]::WriteAllText("$repo\staged.ps1", $warn); Git add staged.ps1; [IO.File]::WriteAllText("$repo\new [1] $([char]0xFC).ps1", $warn); Remove-Item "$repo\gone.ps1"; Git mv moved.ps1 'renamed one.ps1'; [IO.File]::WriteAllText("$repo\text.txt", $warn)
		$code = Lint; $hits = Hits
		Assert 'edited, staged and new files, with file, line and rule; warnings exit 0' ($code -eq 0 -and $hits.Count -eq 3 -and $hits -contains 'old.ps1:2:PSAvoidUsingInvokeExpression:warning' -and $hits -match '^staged\.ps1:2' -and $hits -match "^new \[1\] $([char]0xFC)\.ps1:2") "$hits $out"
		Assert '  -Full: also what did not change' ((Lint '-Full') -eq 0 -and (Hits) -match '^same\.ps1') $out
		[IO.File]::WriteAllText("$repo\renamed one.ps1", $wrong)
		Assert 'an error, in a renamed file: exit 1' ((Lint) -eq 1 -and (Hits) -match '^renamed one\.ps1:\d+:MissingEndCurlyBrace:error') $out
		[IO.File]::WriteAllText("$repo\renamed one.ps1", $good); [IO.File]::WriteAllText("$repo\PSScriptAnalyzerSettings.psd1", "@{ ExcludeRules = @('PSAvoidUsingInvokeExpression') }")
		Assert 'the repository''s own settings are used' ((Lint) -eq 0 -and -not ((Hits) -match 'InvokeExpression') -and $out -match 'with PSScriptAnalyzerSettings') $out
		Assert 'no Git, no answer' ((Invoke-Script 'intelligence' @('-Mode', 'Lint', '-Project', $dir, '-Json') @{ GIT_CEILING_DIRECTORIES = $root }) -eq 2) $out
		Assert 'no analyzer: exit 2, and not called clean' ((Invoke-Script 'intelligence' @('-Mode', 'Lint', '-Project', $repo, '-Json') @{ PSModulePath = $dir; HOMEDRIVE = 'C:'; USERPROFILE = $dir }) -in 0, 2) $out
	}
	'Godot: two worktrees' = {
		$repo = "$dir\My G$([char]0xE4)me"; $rules = { param($n) "class_name Rules`nextends RefCounted`n`n$("# line`n" * $n)const SENTINEL := $n`n`nfunc value() -> int:`n`treturn SENTINEL`n" }
		$main = "extends Node`n`nfunc _ready() -> void:`n`tprint(Rules.new().value())`n"
		New-Game $repo @{ 'rules.gd' = (& $rules 1); 'main.gd' = $main; '.gitignore' = ".godot/`n" }
		function Git { git.exe -C $repo -c user.name=x -c user.email=x@x -c core.autocrlf=false @args 2>&1 | Out-Null }
		Git init -q -b main; Git add -A; Git commit -qm x; $a = "$dir\tree a"; $b = "$dir\tree b"; Git worktree add $a -b a; Git worktree add $b -b b
		[IO.File]::WriteAllText("$b\rules.gd", (& $rules 5)); $other = "$dir\Independent"; New-Game $other @{ 'rules.gd' = (& $rules 9); 'main.gd' = $main }
		$c = @{}; foreach ($one in @('a', $a), @('b', $b), @('other', $other), @('a2', $a)) { $c[$one[0]] = Open-Bridge $one[1]; Update-LspFile $c[$one[0]] "$($one[1])\main.gd" $main 'gdscript' -NoWait }  # all four at once
		$first = @{}; foreach ($one in @('a', $a), @('b', $b), @('other', $other), @('a2', $a)) { $first[$one[0]] = Wait-LspDiagnostics $c[$one[0]] "$($one[1])\main.gd" 1 90 0 }
		Assert 'two worktrees, a third game and a second client of the first, started at once: all clean' (-not ($first.Values | Where-Object { -not (Test-Clean $_) }) -and $first.Count -eq 4) "$(@($first.Values | ForEach-Object { Say $_ }) -join '; ')"
		foreach ($one in @('a', $a, 1), @('b', $b, 5), @('other', $other, 9), @('a2', $a, 1)) {
			$to = @((Ask $c[$one[0]] 'definition' "$($one[1])\main.gd" 3 21).result)[0]
			$path = if ($to) { ConvertFrom-FileUri $to.uri }
			Assert "definition in $($one[0]): its own file and content" ($path -eq "$($one[1])\rules.gd" -and $to.range.start.line -eq 5 + $one[2] -and [IO.File]::ReadAllLines($path)[$to.range.start.line] -eq 'func value() -> int:') "$path line $($to.range.start.line)"
		}
		$states = @('a', 'b', 'other', 'a2' | ForEach-Object { Get-State $c[$_] })
		Assert 'four editors, four ports, four processes' (($states.port | Select-Object -Unique).Count -eq 4 -and ($states.godot | Select-Object -Unique).Count -eq 4 -and $states[0].project -eq (Get-RealPath $a) -and $states[1].project -eq (Get-RealPath $b)) "$($states.port) $($states.godot)"
		$bad = Save $c.a "$a\main.gd" $main.Replace('Rules.new().value()', 'Rules.NOTHING'); $stillB = Edit $c.b "$b\main.gd" $main
		Assert 'an error in a: found there, b stays clean' (@($bad.items).Count -eq 1 -and $bad.items[0].message -match 'NOTHING' -and (Test-Clean $stillB)) "$(Say $bad); $(Say $stillB)"
		$fixed = Save $c.a "$a\main.gd" $main
		Assert '  and gone when corrected' (Test-Clean $fixed) (Say $fixed)
		$refs = @((Ask $c.a 'references' "$a\main.gd" 3 21).result)
		Assert 'references in a: only its own files' ($refs.Count -eq 2 -and -not ($refs | Where-Object { -not (Test-Inside (ConvertFrom-FileUri $_.uri) $a) })) "$($refs.uri)"
		$hover = Ask $c.b 'hover' "$b\main.gd" 3 21; $symbols = Ask $c.b 'documentSymbol' "$b\rules.gd"
		Assert 'hover and symbols' ("$($hover.result.contents.value)" -match 'func value\(\) -> int' -and @($symbols.result.children.name) -contains 'SENTINEL') "$(ConvertTo-Json $symbols.result -Depth 6 -Compress)"
		Assert 'one client of a ends: the other goes on' ((Stop-LspClient $c.a2) -and (Wait-Gone $states[3].godot) -and (Ask $c.a 'definition' "$a\main.gd" 3 21).result)
		foreach ($name in 'a', 'b', 'other') { [void](Stop-LspClient $c[$name]) }
		Assert 'all ended, and with them their editors' (-not ($states | Where-Object { -not (Wait-Gone $_.godot) }))
		Assert 'nothing in the worktrees but Godot''s own .uid files' (-not ((git -C $a status --porcelain -uall) -notmatch '\.gd\.uid$')) "$(git -C $a status --porcelain -uall)"
	}
	'Godot: stale and real errors' = {
		$game = "$dir\Game"; $main = "extends Node`n`nfunc _ready() -> void:`n`tprint(Rules.LIMIT)`n"; $rules = "class_name Rules`nextends RefCounted`n`nconst LIMIT := 1`n"
		New-Game $game @{ 'rules.gd' = $rules; 'main.gd' = $main; 'mark\plugin.cfg' = "[plugin]`nname=`"m`"`ndescription=`"`"`nauthor=`"`"`nversion=`"1`"`nscript=`"p.gd`"`n"; 'service.gd' = "extends Node`n`nfunc hello() -> int:`n`treturn 3`n"
			'mark\p.gd' = "@tool`nextends EditorPlugin`n`nfunc _enter_tree() -> void:`n`tFileAccess.open(`"res://ran.txt`", FileAccess.WRITE).store_string(`"x`")`n" }
		[void](New-Item -ItemType Directory "$game\addons"); Move-Item "$game\mark" "$game\addons\mark"
		Add-Content "$game\project.godot" "`n[autoload]`n`nService=`"*res://service.gd`"`n`n[editor_plugins]`n`nenabled=PackedStringArray(`"res://addons/mark/plugin.cfg`")`n"
		$before = (Get-FileHash "$game\project.godot").Hash
		$c = Open-Bridge $game; $first = Edit $c "$game\main.gd" $main 90
		$auto = Edit $c "$game\main.gd" $main.Replace('Rules.LIMIT', 'Service.hello()')
		Assert 'autoloads are known, and code of addons doesn''t run' ((Test-Clean $first) -and (Test-Clean $auto) -and -not (Test-Path "$game\ran.txt")) "$(Say $first) $(Say $auto)"
		foreach ($n in 1..8) { Update-LspFile $c "$game\main.gd" $main.Replace('Rules.LIMIT', "Rules.GONE_$n") 'gdscript' -NoWait }; $last = Save $c "$game\main.gd" $main
		Assert 'eight quick errors, then right: no error is left' ((Test-Clean $last) -and $last.version -eq 11) (Say $last)
		$kept = Save $c "$game\main.gd" $main.Replace('LIMIT', 'OTHER'); $again = Edit $c "$game\main.gd" ($main.Replace('LIMIT', 'OTHER') + "`n")
		Assert 'an error that is real stays' ($kept.items[0].message -match 'OTHER' -and $again.items[0].message -match 'OTHER') "$(Say $kept) $(Say $again)"
		[void](Edit $c "$game\rules.gd" $rules); $from = $c.messages.Count; [void](Save $c "$game\rules.gd" ($rules + "const OTHER := 2`n"))
		$cleared = Wait-LspDiagnostics $c "$game\main.gd" 0 20 $from
		Assert '  until another file fixes it: then it is cleared without a new edit' (Test-Clean $cleared) (Say $cleared)
		$new = $main.Replace('Rules.LIMIT', 'Fresh.new()'); [IO.File]::WriteAllText("$game\fresh.gd", "class_name Fresh`nextends RefCounted`n"); $old = (Get-State $c).godot; $from = $c.messages.Count
		$learned = Save $c "$game\main.gd" $new
		Assert 'a class that is new on disk is learned, and the false error never sent' ((Test-Clean $learned) -and (Get-State $c).godot -ne $old -and -not ($c.messages | Select-Object -Skip $from | Where-Object { $_.params.diagnostics })) (Say $learned)
		$old = (Get-State $c).godot; $unknown = Save $c "$game\main.gd" $main.Replace('Rules.LIMIT', 'Nowhere.new()')
		Assert '  one that nobody declares is an error, without a new start' ($unknown.items[0].message -match 'Nowhere' -and (Get-State $c).godot -eq $old) (Say $unknown)
		[IO.File]::WriteAllText("$game\main.gd", "# a line`n# another`n$main"); $to = @((Ask $c 'definition' "$game\main.gd" 5 14).result)[0]
		Assert 'changed on disk behind its back: questions use the file as it is' ($to -and $to.uri -like '*rules.gd' -and $to.range.start.line -eq 3) (ConvertTo-Json $to -Compress)
		$mine = (Get-State $c).godot; Stop-Process -Id $mine -Force; $back = Edit $c "$game\main.gd" $main 60
		Assert 'its editor is killed: a new one takes over' ((Test-Clean $back) -and (Get-State $c).godot -ne $mine) (Say $back)
		Assert 'project.godot is not changed' ((Get-FileHash "$game\project.godot").Hash -eq $before)
		[void](Stop-LspClient $c)
	}
	'Godot: beside other work' = {
		$game = "$dir\Game"; $code = Invoke-Script 'new-game' @('-Project', $game, '-PackageId', 'com.godotkit.lsp'); $main = "extends Node`n`nfunc _ready() -> void:`n`tpass`n"; [IO.File]::WriteAllText("$game\main.gd", $main)
		# An editor that isn't ours, as if the user had opened the game, on Godot's usual kind of port
		$psi = [System.Diagnostics.ProcessStartInfo]::new($godot); foreach ($argument in '--headless', '--editor', '--path', $game, '--lsp-port', '19405', '--dap-port', '19406') { $psi.ArgumentList.Add($argument) }
		$psi.EnvironmentVariables['APPDATA'] = "$dir\roaming"; $psi.RedirectStandardOutput = $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false; $user = [System.Diagnostics.Process]::Start($psi); [void]$user.StandardOutput.BaseStream.CopyToAsync([IO.Stream]::Null); [void]$user.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
		try {
			$c = Open-Bridge $game; $first = Edit $c "$game\main.gd" $main 90; $state = Get-State $c
			Assert 'an editor of the same game is open: not used' ($code -eq 0 -and (Test-Clean $first) -and $state.port -ne 19405 -and $state.godot -ne $user.Id) (ConvertTo-Json $state)
			Assert 'Doctor: running, with port and process of the bridge''s own editor' ((Invoke-Script 'intelligence' @('-Mode', 'Doctor', '-Project', $game, '-Json') @{ GODOT = $godot }) -in 0, 1, 3 -and $out -match '"project"') $out
			Assert 'verify.ps1 -Mode Full passes meanwhile' ((Invoke-Script 'verify' @('-Project', $game, '-Mode', 'Full')) -eq 0) $out
			$bad = Edit $c "$game\main.gd" $main.Replace('pass', 'nope()'); $good = Edit $c "$game\main.gd" $main
			Assert '  and the language server still answers' (@($bad.items).Count -eq 1 -and (Test-Clean $good)) "$(Say $bad) $(Say $good)"
			$c.process.Kill()
			Assert 'the bridge is killed: its editor ends, the other one lives' ((Wait-Gone $state.godot) -and -not $user.HasExited)
			$c = Open-Bridge $game; $after = Edit $c "$game\main.gd" $main 60
			Assert '  and the next session starts as usual' (Test-Clean $after) (Say $after); [void](Stop-LspClient $c)
		} finally { $user.Kill($true) }
	}
	'Claude: three starters' = {
		$also = @{ GODOT = $godot; PATH = "$(Split-Path $claude);$env:PATH" }
		$list = { $log = "$dir\list.log"; [void](Invoke-BoundedProcess $claude @('plugin', 'list', '--json') 60 $log $game -Environment @{ CLAUDE_CONFIG_DIR = $config }); [IO.File]::ReadAllText($log) }
		foreach ($template in '2d-portrait', '2d-landscape', '3d-mobile') {
			$game = "$dir\My $template g$([char]0xE4)me"
			if ($template -eq '3d-mobile') {
				Assert "$template without the switch: no plugin set up" ((Invoke-Script 'new-game' @('-Project', $game, '-PackageId', 'com.godotkit.lang', '-Template', $template) $also) -eq 0 -and -not (Test-Path "$game\.claude\settings.local.json")) $out
				[void](Invoke-Script 'intelligence' @('-Mode', 'Setup', '-Project', $game, '-Feature', 'gdscript') $also)
			} else { Assert "$template with -Intelligence" ((Invoke-Script 'new-game' @('-Project', $game, '-PackageId', 'com.godotkit.lang', '-Template', $template, '-Intelligence') $also) -eq 0 -and $out -match 'Done: code intelligence') $out }
			$settings = Get-Content "$game\.claude\settings.local.json" -Raw | ConvertFrom-Json
			$listed = @(ConvertFrom-Json $(& $list) | Where-Object { $_.id -eq 'godotkit-gdscript@godotkit' -and $_.projectPath -eq $game })
			Assert "  ${template}: on in Claude Code, local scope, read from this kit" ($settings.enabledPlugins.'godotkit-gdscript@godotkit' -and $listed.Count -eq 1 -and $listed.enabled -and $listed.scope -eq 'local' -and $listed.readFromFolder -eq "$kit\plugins\gdscript") (& $list)
			Assert '  Doctor: configured' ((Invoke-Script 'intelligence' @('-Mode', 'Doctor', '-Project', $game, '-Feature', 'gdscript', '-Json') $also) -eq 0 -and (State 'gdscript') -eq 'configured') $out
		}
		Assert 'Smoke in one of them' ((Invoke-Script 'intelligence' @('-Mode', 'Smoke', '-Project', $game, '-Feature', 'gdscript', '-Json') $also) -eq 3 -and (State 'gdscript: an error is found') -eq 'pass' -and (State 'gdscript: end') -eq 'pass') $out
		[void](Invoke-Script 'intelligence' @('-Mode', 'Remove', '-Project', $game, '-Feature', 'gdscript', '-Json') $also)
		Assert 'removed again' ((State 'gdscript') -eq 'removed' -and -not (Test-Path "$game\.claude\settings.local.json")) $out
	}
	'Pyright and Blender' = {
		$bin = New-Tools; $index = Start-Index "$dir\index"; $facts = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($blender).FileVersion -match '^(\d+\.\d+)'; Add-Stubs $index $Matches[1] $typed
		# Without the python of Windows' install manager: Pyright asks it for its folders, and in this empty LOCALAPPDATA it first installs a whole Python, up to a minute
		$path = ($env:PATH.Split(';') | Where-Object { $_ -notlike '*\Microsoft\WindowsApps*' }) -join ';'
		$also = @{ PATH = "$bin;$(Split-Path $pyright);$path"; GODOTKIT_STUB_INDEX = $index.address; BLENDER_EXE = $blender }; $art = "$dir\My art"; [void](New-Item -ItemType Directory $art)
		Assert 'the real Blender, small stubs for its version' ($facts -and (Invoke-Script 'intelligence' @('-Mode', 'Setup', '-Project', $art, '-Feature', 'blender', '-Json') $also) -eq 0) $out
		[void](Invoke-Script 'intelligence' @('-Mode', 'Smoke', '-Project', $art, '-Feature', 'python,blender', '-Json') $also)
		foreach ($step in 'python: an error is found', 'python: and gone when fixed', 'blender: right use of bpy', 'blender: a wrong attribute is found', 'blender: and gone when fixed', 'blender: still uses its own bpy') { Assert $step ((State $step) -eq 'pass') $out }
		# Whether Doctor reads the settings as Pyright does
		$line = "extraPaths = [`".godot/godotkit/typings`"]`n"; $cli = $pyright -replace 'pyright-langserver', 'pyright'; $own = [IO.File]::ReadAllText("$art\pyproject.toml"); $python = [regex]::Match($own, 'pythonVersion = "([\d.]+)"').Groups[1].Value; $rest = "pythonVersion = `"$python`"`n"
		foreach ($case in @(@("[tool]`npyright.$($line)pyright.$rest", ''), @("[tool.pyright]`n# $line$rest", ''), @("[tool.other]`n$line[tool.pyright]`n$rest", ''), @("[tool.pyright]`n$($line -replace '[\[\]]')$rest", ''), @("[tool.pyright]`n$line$rest", '{ "pythonVersion": "3.13" }'), @('', "{ `"extraPaths`": [`".godot/godotkit/typings`"], `"pythonVersion`": `"$python`" }"))) {
			[IO.File]::WriteAllText("$art\pyproject.toml", $case[0]); if ($case[1]) { [IO.File]::WriteAllText("$art\pyrightconfig.json", $case[1]) }; [IO.File]::WriteAllText("$art\x.py", "import bpy`nbpy.data.nothing`n")
			$log = "$dir\pyright.log"; [void](Invoke-BoundedProcess $cli @('--outputjson', '-p', $art) 60 $log $art); $seen = [IO.File]::ReadAllText($log) -match 'nothing\\?"'
			[void](Invoke-Script 'intelligence' @('-Mode', 'Doctor', '-Project', $art, '-Feature', 'blender', '-Json') $also)
			Assert "  Pyright $(if ($seen) { 'sees' } else { 'doesn''t see' }) the types, and Doctor says so: $($case[0].Replace("`n", ' | ')) $($case[1])" (((State 'blender') -eq 'configured') -eq $seen) "$out $([IO.File]::ReadAllText($log))"
		}
		# The other provider, whose bmesh is as wrong as the real one's: the files beside it must win with the real Pyright
		Add-Release $index "$([regex]::Match([System.Diagnostics.FileVersionInfo]::GetVersionInfo($blender).FileVersion, '^\d+\.\d+').Value).0.3" "==$python.*"; Remove-Item "$art\x.py", "$art\pyrightconfig.json"; [IO.File]::WriteAllText("$art\pyproject.toml", $own)
		Assert 'blender-python-stubs for the real Blender' ((Invoke-Script 'intelligence' @('-Mode', 'Setup', '-Project', $art, '-Feature', 'blender', '-Stubs', 'blender-python-stubs', '-Json') $also) -eq 0) $out
		[void](Invoke-Script 'intelligence' @('-Mode', 'Smoke', '-Project', $art, '-Feature', 'blender', '-Json') $also)
		foreach ($step in 'blender: right use of bpy', 'blender: right use of bmesh', 'blender: a wrong attribute is found', 'blender: and gone when fixed') { Assert "  $step" ((State $step) -eq 'pass') $out }
		[IO.File]::WriteAllText("$art\pyproject.toml", $own)
		Assert 'nothing written into the folder' ((Get-ChildItem $art -Force -Name) -join ',' -eq '.claude,.godot,pyproject.toml') "$(Get-ChildItem $art -Force -Name)"
		$index.web.Stop()
	}
}

$bad = 0
$prepare = "$common"
$skip = [ordered]@{}
if (-not $godot) { foreach ($name in 'Godot: two worktrees', 'Godot: stale and real errors', 'Godot: beside other work', 'Claude: three starters') { $skip[$name] = 'Godot not found' } }
if (-not $claude) { $skip['Claude: three starters'] = 'claude is not on PATH' }
if (-not $analyzer) { $skip['lint'] = 'PSScriptAnalyzer is not installed' }
if (-not $pyright) { $skip['Pyright and Blender'] = 'Pyright is not installed' } elseif (-not $found.path) { $skip['Pyright and Blender'] = $found.problem }
$results = $groups.Keys | Where-Object { $_ -match $Only -and $_ -notin $skip.Keys } | ForEach-Object { @{ name = $_; body = "$($groups[$_])" } } | ForEach-Object -ThrottleLimit $Parallel -Parallel {
	$kit = $using:kit; $root = $using:root; $blender = $using:found.path; $godot = $using:godot; $pyright = $using:pyright; $claude = $using:claude
	$dir = "$root\$($_.name -replace ':', '')"; [void](New-Item -ItemType Directory $dir)
	. "$kit\scripts\bounded-process.ps1"
	. "$kit\scripts\lsp-frames.ps1"
	$script:name = $_.name
	. ([scriptblock]::Create($using:prepare))
	try { . ([scriptblock]::Create($_.body)) } catch { [pscustomobject]@{ group = $name; what = "stopped: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"; ok = $false; shown = '' } } finally { if ($index) { $index.web.Stop() } }  # a listening one would keep this process
}
foreach ($result in $results | Where-Object { $_.PSObject.Properties['ok'] }) {
	Write-Output "$(if ($result.ok) { 'PASS' } else { 'FAIL' }) [$($result.group)] $($result.what)"
	if (-not $result.ok) { $bad++; if ($result.shown) { $result.shown -split "`n" | Select-Object -First 14 | ForEach-Object { "    $_" } } }
}
foreach ($name in $skip.Keys | Where-Object { $_ -match $Only }) { Write-Output "SKIP [$name] $($skip[$name])" }
$total = @($results | Where-Object { $_.PSObject.Properties['ok'] }).Count
# Junctions first, so that nothing behind them is touched
if (-not $Keep) { Get-ChildItem -LiteralPath $root -Recurse -Force -Attributes ReparsePoint -ErrorAction Ignore | ForEach-Object { $_.Delete() }; Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore }
Write-Output "$(if ($bad) { "$bad of $total checks FAILED" } else { "All $total checks passed" })$(if ($skip.Count) { ", $($skip.Count) group(s) skipped" }), $([math]::Round($clock.Elapsed.TotalSeconds))s$(if ($Keep) { ", files in $root" })"
exit [int]($bad -gt 0 -or -not $total)
