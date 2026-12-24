# The Language Server Protocol's framing (Content-Length counts bytes, and messages arrive in pieces), and real paths on disk. Shared by the
# GDScript bridge, which is the server, and by intelligence.ps1 -Mode Smoke and the tests, which are clients.
if (-not ('GodotKit.RealPath' -as [type])) {
	Add-Type -Namespace GodotKit -Name RealPath -UsingNamespace System.Text, Microsoft.Win32.SafeHandles -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern uint GetFinalPathNameByHandleW(SafeFileHandle file, StringBuilder path, uint size, uint flags);
public static string Of(string path) {
    using (var handle = CreateFileW(path, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
        if (handle.IsInvalid) return null;
        var text = new StringBuilder(32768);
        uint length = GetFinalPathNameByHandleW(handle, text, 32768, 0);
        return length == 0 || length >= 32768 ? null : text.ToString();
    }
}
'@
}

# The one name of a file or folder: through junctions, links and substituted drives, in the case it has on disk. What doesn't exist yet
# gets the real path of the nearest folder that does.
function Get-RealPath([string]$Path) {
	$at = [IO.Path]::GetFullPath($Path)
	$rest = ''
	while ($at) {
		$real = [GodotKit.RealPath]::Of($at)
		if ($real) {
			$real = $real -replace '^\\\\\?\\UNC\\', '\\' -replace '^\\\\\?\\', ''
			return "$($real.TrimEnd('\'))$rest" + $(if (-not $rest -and $real -match '^\w:\\?$') { '\' })
		}
		$rest = "\$([IO.Path]::GetFileName($at))$rest"
		$at = [IO.Path]::GetDirectoryName($at)
	}
	return [IO.Path]::GetFullPath($Path)
}

function Test-Inside([string]$Path, [string]$Folder) { return "$Path\".StartsWith("$($Folder.TrimEnd('\'))\", [StringComparison]::OrdinalIgnoreCase) }

# The nearest folder above that has a project.godot, or nothing
function Find-Game([string]$Path) {
	for ($up = $Path; $up; $up = [IO.Path]::GetDirectoryName($up)) { if ([IO.File]::Exists([IO.Path]::Combine($up, 'project.godot'))) { return $up.TrimEnd('\') } }
}

# After how many minutes without a question the bridge stops its Godot: GODOTKIT_LSP_IDLE_MINUTES, or 30. Returns minutes and, if what is set is no
# such number, problem. The bridge and Doctor both ask here.
function Get-IdleMinutes {
	$set = $env:GODOTKIT_LSP_IDLE_MINUTES
	$minutes = 0.0
	if (-not $set) { return [pscustomobject]@{ minutes = 30.0; problem = '' } }
	if ([double]::TryParse($set, [Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$minutes) -and [double]::IsFinite($minutes) -and $minutes -gt 0) { return [pscustomobject]@{ minutes = $minutes; problem = '' } }
	return [pscustomobject]@{ minutes = 30.0; problem = "GODOTKIT_LSP_IDLE_MINUTES is '$set', which is not a positive number, so it is 30 minutes" }
}

function ConvertFrom-FileUri([string]$Uri) {
	if ($Uri -notmatch '^file://([^/]*)/(.*)$') { return }
	$server, $path = $Matches[1], [Uri]::UnescapeDataString($Matches[2]).Replace('/', '\')
	if ($server -and $server -ne 'localhost') { return "\\$server\$path" }
	return $path
}

function ConvertTo-FileUri([string]$Path) {
	$parts = $Path.Replace('\', '/').Split('/') | ForEach-Object { if ($_ -match '^\w:$') { $_ } else { [Uri]::EscapeDataString($_) } }
	return "$(if ($Path.StartsWith('\\')) { 'file:' } else { 'file:///' })$($parts -join '/')"
}

# --- Frames -------------------------------------------------------------------------------------------------------------

$script:maxFrame = 64MB

# Something that is read in the background. The task ends when bytes are there.
function New-Pump([IO.Stream]$Stream) {
	$pump = @{ stream = $Stream; chunk = [byte[]]::new(65536); bytes = [byte[]]::new(65536); used = 0; body = -1; task = $null }
	$pump.task = $Stream.ReadAsync($pump.chunk, 0, $pump.chunk.Length)
	return $pump
}

# Takes what has arrived and starts the next read. Returns the number of bytes, 0 at the end or when the connection broke.
function Step-Pump($Pump) {
	try { $count = $Pump.task.GetAwaiter().GetResult() } catch { return 0 }
	if (-not $count) { return 0 }
	if ($Pump.used + $count -gt $Pump.bytes.Length) {
		$more = [byte[]]::new([math]::Max($Pump.bytes.Length * 2, $Pump.used + $count))
		[Buffer]::BlockCopy($Pump.bytes, 0, $more, 0, $Pump.used)
		$Pump.bytes = $more
	}
	[Buffer]::BlockCopy($Pump.chunk, 0, $Pump.bytes, $Pump.used, $count)
	$Pump.used += $count
	$Pump.task = $Pump.stream.ReadAsync($Pump.chunk, 0, $Pump.chunk.Length)
	return $count
}

# The next whole message as text, or nothing if it isn't all there yet. Throws if this isn't the protocol.
function Read-Frame($Pump) {
	if ($Pump.body -lt 0) {
		$head = [Text.Encoding]::Latin1.GetString($Pump.bytes, 0, [math]::Min($Pump.used, 4096))
		$end = $head.IndexOf("`r`n`r`n", [StringComparison]::Ordinal)
		if ($end -lt 0) { if ($Pump.used -ge 4096) { throw 'no message header in 4096 bytes' }; return }
		if ($head.Substring(0, $end) -notmatch '(?im)^Content-Length:\s*(\d{1,9})\s*$') { throw 'a message header without Content-Length' }
		$size = [int]$Matches[1]
		if ($size -gt $script:maxFrame) { throw "a message of $size bytes" }
		Skip-Bytes $Pump ($end + 4)
		$Pump.body = $size
	}
	if ($Pump.used -lt $Pump.body) { return }
	$text = [Text.Encoding]::UTF8.GetString($Pump.bytes, 0, $Pump.body)
	Skip-Bytes $Pump $Pump.body
	$Pump.body = -1
	return $text
}

function Skip-Bytes($Pump, [int]$Count) {
	$Pump.used -= $Count
	[Buffer]::BlockCopy($Pump.bytes, $Count, $Pump.bytes, 0, $Pump.used)
}

function Write-Frame([IO.Stream]$Stream, [string]$Json) {
	$body = [Text.Encoding]::UTF8.GetBytes($Json)
	$all = [byte[]]::new($body.Length + 32)
	$head = [Text.Encoding]::ASCII.GetBytes("Content-Length: $($body.Length)`r`n`r`n")
	[Buffer]::BlockCopy($head, 0, $all, 0, $head.Length)
	[Buffer]::BlockCopy($body, 0, $all, $head.Length, $body.Length)
	$Stream.Write($all, 0, $head.Length + $body.Length)
	$Stream.Flush()
}

function ConvertTo-Message([Collections.IDictionary]$Message) { $Message['jsonrpc'] = '2.0'; return ConvertTo-Json $Message -Depth 64 -Compress }
function ConvertFrom-Message([string]$Json) { return ConvertFrom-Json $Json -AsHashtable -DateKind String -Depth 256 }

# --- A small client, for probes -----------------------------------------------------------------------------------------

# Starts a language server on stdio and says hello. $Root is the workspace.
function Start-LspClient([string]$File, [string[]]$Arguments, [string]$Root, [hashtable]$Environment = @{}, [int]$TimeoutSec = 30) {
	$psi = [System.Diagnostics.ProcessStartInfo]::new($File)
	foreach ($argument in $Arguments) { $psi.ArgumentList.Add($argument) }
	$psi.RedirectStandardInput = $psi.RedirectStandardOutput = $psi.RedirectStandardError = $true
	$psi.UseShellExecute = $false
	$psi.WorkingDirectory = $Root
	foreach ($key in $Environment.Keys) { $psi.EnvironmentVariables[$key] = $Environment[$key] }
	$process = [System.Diagnostics.Process]::Start($psi)
	$client = @{ process = $process; in = $process.StandardInput.BaseStream; pump = New-Pump $process.StandardOutput.BaseStream
		noise = $process.StandardError.ReadToEndAsync(); next = 1; messages = [Collections.Generic.List[object]]::new(); versions = @{}; info = $null }
	$uri = ConvertTo-FileUri $Root
	$client.info = Invoke-Lsp $client 'initialize' @{ processId = $PID; rootUri = $uri; rootPath = $Root; workspaceFolders = @(@{ uri = $uri; name = 'probe' })
		capabilities = @{ textDocument = @{ publishDiagnostics = @{ versionSupport = $true } } } } $TimeoutSec
	Send-Lsp $client 'initialized' @{}
	return $client
}

function Send-Lsp($Client, [string]$Method, $Params) { Write-Frame $Client.in (ConvertTo-Message @{ method = $Method; params = $Params }) }

# Reads until $Until is true for one of the messages from number $From on, and returns that. Nothing after the timeout.
function Wait-Lsp($Client, [scriptblock]$Until, [double]$TimeoutSec, [int]$From = 0) {
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	$at = $From
	while ($true) {
		for (; $at -lt $Client.messages.Count; $at++) { if (& $Until $Client.messages[$at]) { return $Client.messages[$at] } }
		$left = [int]($TimeoutSec * 1000 - $clock.ElapsedMilliseconds)
		if ($left -le 0 -or -not $Client.pump.task.Wait($left)) { return }
		if (-not (Step-Pump $Client.pump)) { return }
		while ($text = Read-Frame $Client.pump) {
			$message = ConvertFrom-Message $text
			$Client.messages.Add($message)
			# A server may ask for settings and wait for the answer. An empty one means its defaults.
			if ($message.method -and $message.ContainsKey('id')) { Write-Frame $Client.in (ConvertTo-Message @{ id = $message.id; result = $(if ($message.method -eq 'workspace/configuration') { , @($message.params.items | ForEach-Object { @{} }) }) }) }
		}
	}
}

function Invoke-Lsp($Client, [string]$Method, $Params, [double]$TimeoutSec = 30) {
	$id = $Client.next++
	$from = $Client.messages.Count
	Write-Frame $Client.in (ConvertTo-Message @{ id = $id; method = $Method; params = $Params })
	return Wait-Lsp $Client { param($m) $m.id -eq $id -and -not $m.method }.GetNewClosure() $TimeoutSec $from
}

# Gives the server a file's text, saved or not. Returns the diagnostics that come back, as @{ version; items }, or nothing.
function Update-LspFile($Client, [string]$File, [string]$Text, [string]$Language, [double]$TimeoutSec = 30, [switch]$NoWait) {
	$uri = ConvertTo-FileUri $File
	$from = $Client.messages.Count
	$version = $Client.versions[$uri] = 1 + [int]$Client.versions[$uri]
	if ($version -eq 1) { Send-Lsp $Client 'textDocument/didOpen' @{ textDocument = @{ uri = $uri; languageId = $Language; version = 1; text = $Text } } }
	else { Send-Lsp $Client 'textDocument/didChange' @{ textDocument = @{ uri = $uri; version = $version }; contentChanges = @(@{ text = $Text }) } }
	if (-not $NoWait) { return Wait-LspDiagnostics $Client $File $version $TimeoutSec $from }
}

function Wait-LspDiagnostics($Client, [string]$File, [int]$Version, [double]$TimeoutSec, [int]$From) {
	$same = ConvertTo-FileUri $File
	$message = Wait-Lsp $Client { param($m) $m.method -eq 'textDocument/publishDiagnostics' -and [Uri]::UnescapeDataString($m.params.uri) -eq [Uri]::UnescapeDataString($same) -and ($null -eq $m.params.version -or $m.params.version -ge $Version) }.GetNewClosure() $TimeoutSec $From
	if ($message) { return @{ version = $message.params.version; items = @($message.params.diagnostics) } }
}

function Stop-LspClient($Client, [int]$TimeoutSec = 10) {
	try { [void](Invoke-Lsp $Client 'shutdown' $null 5); Send-Lsp $Client 'exit' $null; $Client.in.Close() } catch { }
	if (-not $Client.process.WaitForExit($TimeoutSec * 1000)) { $Client.process.Kill($true); return $false }
	return $true
}
