<#
.SYNOPSIS
  Connects Claude Code's language tools to Godot's own GDScript server. Claude Code starts it; it isn't meant to be run by hand.
.DESCRIPTION
  Claude Code talks to language servers over stdin and stdout, Godot's listens on a port. This stands between them, one per Claude session:
  - Nothing starts until a .gd file is opened. Its game is the nearest folder above it with a project.godot, inside the session's folder.
  - Then it starts an editor of its own: no window, a free port, recovery mode (no addon or @tool code runs) and its own editor settings. It
    never connects to an editor it didn't start, because a port can't show which project is behind it.
  - That editor ends with this process, also when this is killed: it is in a Windows job of this process. Nothing is stopped by name.
  - Godot 4.8 sends diagnostics without a version. This adds it, and drops results for text that has changed since. If a server does name a
    version, only a result for exactly the last text counts.
  - Godot learns new class names only from a scan, which an editor without a window doesn't repeat. When an error names a class that a newer
    file declares, the editor is started again, once per name, and the files are checked again.
  State and logs of the last runs: %LOCALAPPDATA%\GodotKit\lsp. intelligence.ps1 -Mode Doctor reads them, -Mode Smoke tries this out.
.EXAMPLE
  pwsh -File intelligence.ps1 -Mode Smoke -Project C:\Dev\MyGame
#>
#Requires -Version 7.5
param(
	[string]$Project = $env:GODOTKIT_LSP_PROJECT,  # only this game, wherever the session is
	[string]$Godot = '',     # for every game; without it, the one chosen for the game or the usual one (Resolve-Godot)
	[int]$StartSec = 180,    # for the first import of a large game
	[int]$AnswerSec = 50,    # Claude Code gives up after 60
	[ValidateScript({ [double]::IsFinite($_) -and $_ -gt 0 })][double]$IdleMin  # without any message; the next one starts Godot again. Without it, GODOTKIT_LSP_IDLE_MINUTES or 30
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-run.ps1"
. "$PSScriptRoot\lsp-frames.ps1"
if (-not ('GodotKit.OwnJob' -as [type])) {
	Add-Type -Namespace GodotKit -Name OwnJob -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr security, string name);
[DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int kind, byte[] info, int size);
[DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
[DllImport("kernel32.dll")] static extern bool IsProcessInJob(IntPtr process, IntPtr job, out bool inside);
static IntPtr job;
// A job that Windows ends together with its last handle, which only this process has. Each process has to be put in: the Store's PowerShell
// runs in a job whose children leave all jobs, so they don't inherit one from here.
public static bool Take(IntPtr process) {
    if (job == IntPtr.Zero) {
        job = CreateJobObject(IntPtr.Zero, null);
        byte[] limits = new byte[144];                      // JOBOBJECT_EXTENDED_LIMIT_INFORMATION, 64 bit
        BitConverter.GetBytes(0x2000).CopyTo(limits, 16);   // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if (!SetInformationJobObject(job, 9, limits, limits.Length)) return false;
    }
    return AssignProcessToJobObject(job, process);
}
public static bool Has(IntPtr process) { bool inside; return IsProcessInJob(process, job, out inside) && inside; }
'@
}

$idle = Get-IdleMinutes
if ($PSBoundParameters.ContainsKey('IdleMin')) { $idle = [pscustomobject]@{ minutes = $IdleMin; problem = '' } }
$kit = Get-RealPath "$PSScriptRoot\.."
$run = New-RunFolder (Join-Path $env:LOCALAPPDATA 'GodotKit\lsp') 8
$onlyGame = ''
$workspace = @()
$docs = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)  # by real path
$waiting = [Collections.Generic.List[object]]::new()  # requests that Godot hasn't got yet
$asked = @{}                                           # and those it has: our number -> request
$number = 0
$editor = $null
$failed = @{ game = ''; why = ''; until = [datetime]::MinValue; strikes = 0 }
$refreshed = [Collections.Generic.HashSet[string]]::new()  # "<game>|<class>": for these the editor was started again already
$clientOut = [Console]::OpenStandardOutput()
$leave = $false

function Add-Log([string]$Text) {
	$log = "$run\bridge.log"
	if ([IO.File]::Exists($log) -and [IO.FileInfo]::new($log).Length -gt 200KB) { return }
	[IO.File]::AppendAllText($log, "$([datetime]::Now.ToString('HH:mm:ss.fff')) $Text`n")
}
function Write-State([string]$State, [string]$Note = '') {
	Add-Log "$State $Note"
	$facts = [ordered]@{ schema = 1; state = $State; note = $Note; project = "$(if ($editor) { $editor.game } else { $failed.game })"; bridge = $PID
		godot = $(if ($editor -and $editor.owner) { $editor.owner.Id }); port = $(if ($editor) { $editor.port }); engine = "$(if ($editor) { $editor.exe })"
		selected = "$(if ($editor) { $editor.selected })"; engine_from = "$(if ($editor) { $editor.from })"
		idle_minutes = $idle.minutes; changed = [datetime]::Now.ToString('s') }
	[IO.File]::WriteAllText("$run\state.new", (ConvertTo-Json $facts))
	[IO.File]::Move("$run\state.new", "$run\state.json", $true)
}
function Send-Client([Collections.IDictionary]$Message) { Write-Frame $clientOut (ConvertTo-Message $Message) }
function Send-Refusal($Id, [string]$Why, [int]$Code = -32803) { Send-Client @{ id = $Id; error = @{ code = $Code; message = $Why } } }

# --- Which game a file belongs to ---------------------------------------------------------------------------------------

# Returns path, real, game and, if it can't be served, why.
function Resolve-File([string]$Uri) {
	$path = ConvertFrom-FileUri $Uri
	$file = @{ uri = $Uri; path = $path; real = ''; game = ''; view = ''; why = '' }
	if (-not $path) { $file.why = "$Uri is not a file"; return $file }
	$file.real = Get-RealPath $path
	$file.game = if ($onlyGame) { $onlyGame } else { "$(Find-Game ([IO.Path]::GetDirectoryName($file.real)))" }
	if (-not $file.game) { $file.why = "No project.godot in a folder above $path, so there is no game to ask Godot about."; return $file }
	if ($onlyGame -and -not [IO.File]::Exists("$onlyGame\project.godot")) { $file.why = "GODOTKIT_LSP_PROJECT names $onlyGame, which has no project.godot."; return $file }
	if (-not (Test-Inside $file.real $file.game)) { $file.why = "$path is not in $onlyGame, the game that GODOTKIT_LSP_PROJECT names."; return $file }
	if (-not $onlyGame -and -not ($workspace | Where-Object { (Test-Inside $file.game $_) -or (Test-Inside $_ $file.game) })) {
		$file.why = "$($file.game) is outside this session's folder. Start Claude Code in that game, or set GODOTKIT_LSP_PROJECT to it."
	} elseif (-not $onlyGame -and (Test-Inside $file.game $kit)) { $file.why = "$($file.game) is a template or fixture of GodotKit, not a game." }
	# The game's folder as the client writes it, which differs if there is a junction in its path
	$tail = $file.real.Substring($file.game.Length)
	$file.view = if ($path.EndsWith($tail, [StringComparison]::OrdinalIgnoreCase)) { $path.Substring(0, $path.Length - $tail.Length) } else { $file.game }
	return $file
}

# --- The editor ---------------------------------------------------------------------------------------------------------

function Get-FreePort {
	for ($try = 0; $try -lt 50; $try++) {
		$port = Get-Random -Minimum 20000 -Maximum 45000
		$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $port)
		$listener.ExclusiveAddressUse = $true
		try { $listener.Start(); return $port } catch [Net.Sockets.SocketException] { } finally { $listener.Stop() }
	}
	throw 'no free port'
}

function Start-Editor([string]$Game, [int]$Attempt = 1) {
	if ($failed.game -eq $Game -and [datetime]::Now -lt $failed.until) { Stop-Waiting $failed.why; return }
	$failed.game = $Game
	$found = Resolve-Godot $Godot $Game
	if (-not $found.path) { $failed.why = "$($found.problem)."; Write-State 'missing' $failed.why; Stop-Waiting $failed.why; return }
	$exe = Get-DirectGodot $found.path  # one process, in the job before it can start another
	$port = Get-FreePort
	do { $debugPort = Get-FreePort } while ($debugPort -eq $port)
	$psi = [System.Diagnostics.ProcessStartInfo]::new($exe)
	foreach ($argument in '--headless', '--no-header', '--recovery-mode', '--path', $Game, '--editor', '--lsp-port', "$port", '--dap-port', "$debugPort") { $psi.ArgumentList.Add($argument) }
	$psi.RedirectStandardInput = $psi.RedirectStandardOutput = $psi.RedirectStandardError = $true  # stdout here belongs to the client
	$psi.UseShellExecute = $false
	$psi.WorkingDirectory = $run
	# Godot keeps editor settings, the project list and user:// there. The user's own stay out of it, also a server address that isn't local.
	$psi.EnvironmentVariables['APPDATA'] = "$run\appdata"
	[void][IO.Directory]::CreateDirectory("$run\appdata")
	$process = [System.Diagnostics.Process]::Start($psi)
	if (-not [GodotKit.OwnJob]::Take($process.Handle)) { $process.Kill($true); $failed.why = 'Windows refused a job for Godot, so it could outlive this session. Not started.'; Write-State 'failed' $failed.why; Stop-Waiting $failed.why; return }
	$process.StandardInput.Close()
	$script:editor = @{ game = $Game; exe = $exe; selected = $found.path; from = $found.from; port = $port; process = $process; owner = $null; state = 'starting'; attempt = $Attempt; since = [datetime]::Now; scanned = [datetime]::UtcNow.AddSeconds(-2)
		socket = $null; pump = $null; noise = @((New-Pump $process.StandardOutput.BaseStream), (New-Pump $process.StandardError.BaseStream)); logged = 0; classes = @() }
	Write-State 'starting' "port $port"
}

function Stop-Editor([string]$State, [string]$Why) {
	$old = $script:editor
	if (-not $old) { return }
	if ($old.socket) { $old.socket.Dispose() }
	foreach ($process in $old.process, $old.owner) {
		if (-not $process) { continue }
		try { if (-not $process.HasExited) { $process.Kill($true); [void]$process.WaitForExit(5000) } } catch { Add-Log "stopping: $($_.Exception.Message)" }
	}
	# The next one knows nothing of these texts, and nothing of the old one can still arrive
	foreach ($doc in @($docs.Values)) { $doc.open = $false; $doc.owed = 0; $doc.sent = -1; if (-not $doc.known) { [void]$docs.Remove($doc.file.real) } }
	# Godot may have been working on these. They only read, so asking the next editor again is safe.
	foreach ($request in $asked.Values) { if (-not $request.check) { $waiting.Add($request) } }
	$asked.Clear()
	$script:editor = $null
	Write-State $State $Why
}

function Stop-Waiting([string]$Why) {
	foreach ($request in $waiting) { Send-Refusal $request.id $Why }
	$waiting.Clear()
	foreach ($doc in $docs.Values) { if ($doc.held) { Send-Client @{ method = 'textDocument/publishDiagnostics'; params = $doc.held }; $doc.held = $null } }
}

# The editor stopped or never got ready. One more try, then not again for five minutes.
function Resume-Editor([string]$Why) {
	$game = $editor.game
	if ($editor.state -eq 'ready' -and [datetime]::Now -gt $editor.since.AddMinutes(5)) { $failed.strikes = 0 }
	$failed.strikes++
	Stop-Editor 'failed' $Why
	if ($failed.strikes -lt 2) { Start-Editor $game; return }
	$failed.strikes = 0
	$failed.game = $game
	$failed.until = [datetime]::Now.AddMinutes(5)
	$failed.why = "Godot's language server for $game failed twice: $Why. No further try for five minutes. Use verify.ps1 to check scripts; log: $run\godot.log"
	Write-State 'failed' $Why
	Stop-Waiting $failed.why
}

# Moves a starting editor on: port open, by our own process, connected, greeted.
function Step-Editor {
	if ($editor.process.HasExited -and -not $editor.owner) { Resume-Editor "Godot ended with exit code $($editor.process.ExitCode)"; return }
	if ($editor.owner -and $editor.owner.HasExited) { Resume-Editor 'Godot stopped'; return }
	if ($editor.state -eq 'ready') { return }
	if ([datetime]::Now -gt $editor.since.AddSeconds($StartSec)) { Resume-Editor "not ready after $StartSec seconds"; return }
	if ($editor.state -ne 'starting') { return }
	if (-not ([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | Where-Object { $_.Port -eq $editor.port })) { return }
	$owner = foreach ($line in & "$env:SystemRoot\System32\NETSTAT.EXE" -ano -p TCP) { $part = $line.Trim() -split '\s+'; if ($part.Count -ge 5 -and $part[1] -eq "127.0.0.1:$($editor.port)" -and $part[2] -match ':0$') { [int]$part[-1] } }
	try { $process = [System.Diagnostics.Process]::GetProcessById([int]($owner | Select-Object -First 1)); $ours = $owner -and [GodotKit.OwnJob]::Has($process.Handle) } catch { $ours = $false }
	if (-not $ours) {
		$game, $attempt = $editor.game, $editor.attempt
		if ($attempt -ge 3) { Resume-Editor 'another program took each port'; return }
		Stop-Editor 'starting' "another program took port $($editor.port)"
		Start-Editor $game ($attempt + 1)
		return
	}
	$editor.owner = $process
	try {
		$editor.socket = [Net.Sockets.TcpClient]::new()
		if (-not $editor.socket.ConnectAsync([Net.IPAddress]::Loopback, $editor.port).Wait(5000)) { throw 'no connection' }
		$editor.socket.NoDelay = $true
		$editor.socket.SendTimeout = 10000
		$editor.pump = New-Pump $editor.socket.GetStream()
		$uri = ConvertTo-FileUri $editor.game
		$editor.state = 'greeting'
		Send-Godot @{ id = 0; method = 'initialize'; params = @{ processId = $PID; rootUri = $uri; rootPath = $editor.game; workspaceFolders = @(@{ uri = $uri; name = 'game' }); capabilities = @{} } }
	} catch { Resume-Editor "no connection to Godot: $($_.Exception.Message)" }
}

function Send-Godot([Collections.IDictionary]$Message) {
	$json = ConvertTo-Message $Message
	if ([Text.Encoding]::UTF8.GetByteCount($json) -ge 4MB) { throw 'larger than the 4 MB that Godot reads' }
	$stream = try { $editor.socket.GetStream() } catch { throw [IO.IOException]::new("Godot has closed the connection") }
	Write-Frame $stream $json
}

# --- Documents ----------------------------------------------------------------------------------------------------------

# Gives Godot the current text. It answers each time with diagnostics, in the same order, so owed counts how many are still to come.
function Sync-Document($Doc) {
	if (-not $editor -or $editor.state -ne 'ready' -or $Doc.file.game -ne $editor.game) { return }
	$uri = ConvertTo-FileUri $Doc.file.real
	# The client's version if possible. A text that comes from the disk has none of its own, so it gets the next number.
	$version = [math]::Max($Doc.version, $Doc.sent + 1)
	$method = if ($Doc.open) { 'didChange' } else { 'didOpen' }
	$params = if ($Doc.open) { @{ textDocument = @{ uri = $uri; version = $version }; contentChanges = @(@{ text = $Doc.text }) } }
	else { @{ textDocument = @{ uri = $uri; languageId = 'gdscript'; version = $version; text = $Doc.text } } }
	try { Send-Godot @{ method = "textDocument/$method"; params = $params } } catch { Add-Log "$($Doc.file.path): $($_.Exception.Message)"; return }
	$Doc.open = $true
	$Doc.owed++
	$Doc.sent = $version
	$Doc.sentAt = $script:number
	$Doc.sentOn = [datetime]::Now
	$Doc.checked = $false
}

# A result that never comes would shift the count by one, and each later one would be taken for that of older text. So after a while any
# question is asked: Godot answers in order, and with that answer nothing can be owed any more (Close-Debt).
function Test-Debt {
	foreach ($doc in @($docs.Values)) {
		if (-not $doc.owed -or $doc.checked -or [datetime]::Now -lt $doc.sentOn.AddSeconds(5)) { continue }
		$doc.checked = $true
		$script:number++
		$asked[$number] = @{ check = $true; until = [datetime]::MaxValue }
		Send-Godot @{ id = $number; method = 'textDocument/documentSymbol'; params = @{ textDocument = @{ uri = ConvertTo-FileUri $doc.file.real } } }
	}
}

# Godot has answered question $Id. What it still owes for text from before that is lost: that text is sent again, once.
function Close-Debt([int]$Id) {
	foreach ($doc in @($docs.Values)) {
		if (-not $doc.owed -or $doc.sentAt -ge $Id) { continue }
		$doc.owed = 0
		Add-Log "a result for $($doc.file.path) never came"
		if ($doc.known -and -not $doc.again) { $doc.again = $true; Sync-Document $doc }
	}
}

# Claude Code saves everything it edits, so the file is right if the two differ: a shell command, Git or the user changed it.
function Update-FromDisk($Doc) {
	try { $text = [IO.File]::ReadAllText($Doc.file.real) } catch { return }
	if ($text -cne $Doc.text) { $Doc.text = $text; $Doc.again = $false; Add-Log "$($Doc.file.path) changed on disk"; Sync-Document $Doc }
}

function Get-Doc([string]$Uri) {
	$file = Resolve-File $Uri
	if ($file.why) { Add-Log "not served: $($file.why)"; return @{ file = $file } }
	$doc = $null
	if (-not $docs.TryGetValue($file.real, [ref]$doc)) {
		# known: the client has it open, whatever its version. open: Godot has it. sent, sentAt, sentOn: the version Godot got last, after which
		# question and when. owed: results still to come. checked, again: what was done about one that didn't.
		$doc = @{ file = $file; text = ''; version = 0; known = $false; open = $false; sent = -1; sentAt = 0; sentOn = [datetime]::MinValue; owed = 0; checked = $false; again = $false; errors = $false; last = ''; quiet = $false; held = $null }
		$docs[$file.real] = $doc
	}
	$doc.file = $file
	return $doc
}

# Makes sure that the editor of this game runs or is starting. One at a time: files of another game end the first one.
function Enter-Game([string]$Game) {
	if ($editor -and $editor.game -ne $Game) {
		Stop-Editor 'idle' "now $Game"
		foreach ($request in @($waiting | Where-Object { $_.doc.file.game -ne $Game })) { Send-Refusal $request.id "The session moved on to $Game."; [void]$waiting.Remove($request) }
	}
	if (-not $editor) { Start-Editor $Game }
}

# Class names that the editor can't know: declared in a file written since it started, and not in the list it made then. Only from folders that
# belong to this game: not through links, which can lead out of it or in circles, and not where Godot doesn't look either (.gdignore, a game within
# the game). The session waits for this, so it stops after a while; the error that asked for it is told anyway.
function Get-NewClasses([double]$MaxSec = 3) {
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	$seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	$pending = [Collections.Generic.Stack[string]]::new(); $pending.Push($editor.game)
	$unread = 0
	# A cloud drive marks its files as reparse points too. Those are no links, but have to prove where they are.
	$belongs = { param($Item) -not ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (-not $Item.LinkTarget -and (Test-Inside (Get-RealPath $Item.FullName) $editor.game)) }
	:search while ($pending.Count) {
		$path = $pending.Pop()
		if (-not $seen.Add($path) -or ($path -ne $editor.game -and ([IO.File]::Exists("$path\.gdignore") -or [IO.File]::Exists("$path\project.godot")))) { continue }
		try {
			foreach ($item in [IO.DirectoryInfo]::new($path).EnumerateFileSystemInfos()) {
				if ($clock.Elapsed.TotalSeconds -ge $MaxSec) { Add-Log "looking for new classes: stopped after $MaxSec seconds and $($seen.Count) folders"; break search }
				if ($item -is [IO.DirectoryInfo]) { if ($item.Name[0] -ne '.' -and (& $belongs $item)) { $pending.Push($item.FullName) }; continue }
				if ($item.Extension -ne '.gd' -or ($item.LastWriteTimeUtc -lt $editor.scanned -and $item.CreationTimeUtc -lt $editor.scanned) -or -not (& $belongs $item)) { continue }
				try { $text = [IO.File]::ReadAllText($item.FullName) } catch { $unread++; continue }  # gone again, or in use
				if ($text -match '(?m)^(?:@.*\s)?class_name\s+(\w+)' -and $Matches[1] -notin $editor.classes) { $Matches[1] }
			}
		} catch [IO.IOException], [UnauthorizedAccessException] { $unread++ }
	}
	if ($unread) { Add-Log "looking for new classes: $unread file(s) or folder(s) could not be read" }
}

function Receive-Diagnostics($Params) {
	$doc = $null
	if (-not $docs.TryGetValue((Get-RealPath (ConvertFrom-FileUri $Params.uri)), [ref]$doc)) { return }
	$about = $Params.version
	if ($null -ne $about -and $about -eq $doc.sent) { $doc.owed = 0 }
	else {
		if ($doc.owed -and ($null -eq $about -or $about -lt $doc.sent)) { $doc.owed-- }
		if ($doc.owed -or $null -ne $about) { Add-Log "dropped a result for another text of $($doc.file.path)$(if ($null -ne $about) { ": version $about, not $($doc.sent)" })"; return }
	}
	if (-not $doc.known) { return }  # closed since
	$problems = @($Params.diagnostics | Where-Object { $_.severity -eq 1 })
	$doc.errors = [bool]$problems
	$answer = @{ uri = $doc.file.uri; version = $doc.version; diagnostics = @($Params.diagnostics) }
	if ($problems) {
		$named = @([regex]::Matches(($problems.message -join ' '), '"(\w+)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { -not $refreshed.Contains("$($editor.game)|$_") })
		$new = @(if ($named) { try { Get-NewClasses } catch { Add-Log "looking for new classes: $($_.Exception.Message)" } })
		if ($named | Where-Object { $_ -in $new }) {
			foreach ($class in $new) { [void]$refreshed.Add("$($editor.game)|$class") }
			$game = $editor.game
			$doc.held = $answer  # sent after all if the new editor doesn't come up
			Stop-Editor 'starting' "to learn new class names: $($new -join ', ')"
			Start-Editor $game
			return
		}
	}
	$doc.held = $null
	$text = ConvertTo-Json $answer.diagnostics -Depth 20 -Compress
	if ($doc.quiet -and $text -eq $doc.last) { return }  # checked again on our own account, and nothing changed
	$doc.quiet = $false
	$doc.last = $text
	Send-Client @{ method = 'textDocument/publishDiagnostics'; params = $answer }
}

# --- Messages -----------------------------------------------------------------------------------------------------------

function Receive-Client([string]$Json) {
	$message = ConvertFrom-Message $Json
	$params = $message.params
	$isRequest = $message.ContainsKey('id')
	switch -CaseSensitive ($message.method) {
		'initialize' {
			$folders = @($params.workspaceFolders | ForEach-Object { $_.uri }) + $params.rootUri | Where-Object { $_ } | ForEach-Object { ConvertFrom-FileUri $_ }
			if (-not $folders -and $params.rootPath) { $folders = @($params.rootPath) }
			$script:workspace = @($folders | Where-Object { $_ } | ForEach-Object { Get-RealPath $_ } | Select-Object -Unique)
			Write-State 'idle' "workspace $($workspace -join ', ')"
			Send-Client @{ id = $message.id; result = @{ serverInfo = @{ name = 'godotkit-gdscript' }; capabilities = @{ textDocumentSync = @{ openClose = $true; change = 1; save = @{ includeText = $false } }
				hoverProvider = $true; definitionProvider = $true; declarationProvider = $true; referencesProvider = $true; documentSymbolProvider = $true } } }
			return
		}
		'shutdown' { Stop-Editor 'closed' 'the client ended'; Send-Client @{ id = $message.id; result = $null }; return }
		'exit' { $script:leave = $true; return }
		'textDocument/didOpen' {
			$doc = Get-Doc $params.textDocument.uri
			if ($doc.file.why) { return }
			$doc.text = "$($params.textDocument.text)"; $doc.version = [int]$params.textDocument.version; $doc.known = $true; $doc.again = $doc.quiet = $false
			Enter-Game $doc.file.game
			Sync-Document $doc
			return
		}
		'textDocument/didChange' {
			$doc = Get-Doc $params.textDocument.uri
			if ($doc.file.why) { return }
			$change = @($params.contentChanges)[-1]
			if ($change -and -not $change.range) { $doc.text = "$($change.text)" } else { try { $doc.text = [IO.File]::ReadAllText($doc.file.real) } catch { } }
			$doc.version = [int]$params.textDocument.version; $doc.known = $true; $doc.again = $doc.quiet = $false
			Enter-Game $doc.file.game
			Sync-Document $doc
			return
		}
		'textDocument/didSave' {
			# Godot's own handler would reload the script, which runs static code, and sends no diagnostics. Other files are read from disk.
			$doc = Get-Doc $params.textDocument.uri
			if ($doc.file.why -or -not $doc.known) { return }
			Update-FromDisk $doc
			# This may have fixed what other open files complained about
			foreach ($other in @($docs.Values)) { if ($other -ne $doc -and $other.errors -and $other.open -and -not $other.owed) { $other.quiet = $true; Sync-Document $other } }
			return
		}
		'textDocument/didClose' {
			$doc = Get-Doc $params.textDocument.uri
			if ($doc.file.why) { return }
			if ($doc.open -and $editor -and $editor.state -eq 'ready') { Send-Godot @{ method = 'textDocument/didClose'; params = @{ textDocument = @{ uri = ConvertTo-FileUri $doc.file.real } } } }
			# Godot may still owe results for it, which must not be taken for those of the next time it is opened
			$doc.known = $doc.open = $doc.errors = $false; $doc.text = $doc.last = ''; $doc.held = $null
			if ($doc.sent -lt 0) { [void]$docs.Remove($doc.file.real) }
			return
		}
	}
	if (-not $isRequest) { return }  # initialized, settings, cancellations: nothing for Godot
	if ($message.method -cnotmatch '^textDocument/(hover|definition|declaration|references|documentSymbol)$') {
		Send-Refusal $message.id "Godot's language server has no $($message.method). It has hover, definition, declaration, references and documentSymbol; for the rest, search the files." -32601
		return
	}
	$doc = Get-Doc $params.textDocument.uri
	if ($doc.file.why) { Send-Refusal $message.id $doc.file.why; return }
	$waiting.Add(@{ id = $message.id; method = $message.method; params = $params; doc = $doc; until = [datetime]::Now.AddSeconds($AnswerSec) })
	Enter-Game $doc.file.game
	Send-Waiting
}

function Send-Waiting {
	if (-not $editor -or $editor.state -ne 'ready') { return }
	foreach ($request in @($waiting)) {
		[void]$waiting.Remove($request)
		if ($request.doc.known) { Update-FromDisk $request.doc }
		$request.params.textDocument.uri = ConvertTo-FileUri $request.doc.file.real
		$script:number++
		$asked[$number] = $request
		Send-Godot @{ id = $number; method = $request.method; params = $request.params }
	}
}

function Receive-Godot([string]$Json) {
	if ($Json.Substring(0, [math]::Min(200, $Json.Length)) -match '"method":\s*"gdscript/') { return }  # a list of all classes, for Godot's own tools
	$message = ConvertFrom-Message $Json
	if ($message.method -eq 'textDocument/publishDiagnostics') { Receive-Diagnostics $message.params; return }
	if ($message.method -eq 'gdscript_client/changeWorkspace') { Resume-Editor "Godot opened $($message.params.path) instead"; return }
	if ($message.method) { Add-Log "from Godot: $($message.method)"; return }
	if ($editor.state -eq 'greeting' -and $message.id -eq 0) {
		if ($message.error) { Resume-Editor "Godot refused the connection: $($message.error.message)"; return }
		$list = "$($editor.game)\.godot\global_script_class_cache.cfg"
		$editor.classes = @(if ([IO.File]::Exists($list)) { [regex]::Matches([IO.File]::ReadAllText($list), '"class":\s*&?"(\w+)"') | ForEach-Object { $_.Groups[1].Value } })
		$editor.state = 'ready'
		Send-Godot @{ method = 'initialized'; params = @{} }
		Write-State 'running' "ready after $([math]::Round(([datetime]::Now - $editor.since).TotalSeconds, 1))s"
		foreach ($doc in @($docs.Values)) { if ($doc.known) { Sync-Document $doc } }
		Send-Waiting
		return
	}
	$request = $asked[[int]$message.id]
	if (-not $request) { return }
	$asked.Remove([int]$message.id)
	Close-Debt ([int]$message.id)
	if ($request.check) { return }
	$file = $request.doc.file
	$Json = [regex]::Replace($Json, '"uri":\s*"(file:[^"]+)"', {
		param($match)
		$real = Get-RealPath (ConvertFrom-FileUri $match.Groups[1].Value)
		if (Test-Inside $real $file.game) { $real = $file.view + $real.Substring($file.game.Length) }
		"`"uri`":`"$(ConvertTo-FileUri $real)`""
	})
	$message = ConvertFrom-Message $Json
	$message.id = $request.id
	Send-Client $message
}

# --- The loop -----------------------------------------------------------------------------------------------------------

if ($Project) { $onlyGame = Get-RealPath $Project }
$client = New-Pump ([Console]::OpenStandardInput())
$heard = [datetime]::Now
if ($idle.problem) { Add-Log $idle.problem }
Write-State 'idle'
try {
	while (-not $leave) {
		$pumps = @($client)
		if ($editor) { $pumps += @($editor.noise | Where-Object { $_.task }); if ($editor.pump) { $pumps += $editor.pump } }
		$slow = $editor -and $editor.state -eq 'ready'
		[void][System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]]$pumps.task, $(if ($slow -or -not $editor) { 1000 } else { 60 }))
		if ($client.task.IsCompleted) {
			if (-not (Step-Pump $client)) { break }  # Claude Code is gone
			$heard = [datetime]::Now
			while (-not $leave -and ($text = Read-Frame $client)) {
				try { Receive-Client $text } catch [IO.IOException] { if (-not $editor) { throw }; Resume-Editor "connection lost: $($_.Exception.Message)" }
			}
		}
		if ($editor) {
			foreach ($pump in $editor.noise) {
				if (-not $pump.task -or -not $pump.task.IsCompleted) { continue }
				if (-not (Step-Pump $pump)) { $pump.task = $null; continue }
				if ($editor.logged -lt 256KB) { $editor.logged += $pump.used; [IO.File]::AppendAllText("$run\godot.log", ([Text.Encoding]::UTF8.GetString($pump.bytes, 0, $pump.used) -replace '\x1b\[[0-9;]*m', '')) }
				$pump.used = 0
			}
			$pump = $editor.pump
			if ($pump -and $pump.task.IsCompleted) {
				try {
					if (-not (Step-Pump $pump)) { Resume-Editor 'Godot closed the connection' }
					else { while ($editor -and $editor.pump -eq $pump -and ($text = Read-Frame $pump)) { $heard = [datetime]::Now; Receive-Godot $text } }
				} catch [IO.IOException] { if (-not $editor) { throw }; Resume-Editor "connection lost: $($_.Exception.Message)" }
			}
			if ($editor) { Step-Editor }
			if ($editor -and $editor.state -eq 'ready') { try { Test-Debt } catch [IO.IOException] { Resume-Editor "connection lost: $($_.Exception.Message)" } }
		}
		$now = [datetime]::Now
		foreach ($request in @($waiting) + @($asked.Values)) {
			if ($now -lt $request.until) { continue }
			Send-Refusal $request.id "Godot hasn't answered in $AnswerSec seconds$(if (-not $slow) { '; it is still starting, perhaps importing the game for the first time. Try again in a minute' })."
			[void]$waiting.Remove($request)
			foreach ($key in @($asked.Keys)) { if ($asked[$key] -eq $request) { $asked.Remove($key) } }
		}
		# Counted from the last message of either side. Not while something is still to come; after a minute a result isn't expected any more.
		if ($slow -and ($now - $heard).TotalMinutes -gt $idle.minutes -and -not $waiting.Count -and -not ($asked.Values | Where-Object { -not $_.check }) -and
			-not ($docs.Values | Where-Object { $_.known -and $_.owed -and $now -lt $_.sentOn.AddMinutes(1) })) { Stop-Editor 'idle' "nothing asked for $($idle.minutes) minutes" }
	}
} catch {
	Add-Log "ENDED BY AN ERROR: $($_.Exception.Message) $($_.ScriptStackTrace)"
	[Console]::Error.WriteLine("GodotKit GDScript bridge: $($_.Exception.Message). Log: $run\bridge.log")
	Stop-Editor 'failed' $_.Exception.Message
	exit 1
}
Stop-Editor 'closed' 'the client ended'
Write-State 'closed'
exit 0
