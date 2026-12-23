# Runs a program with a time limit. Output streams to a file, so a flood can't fill memory. On timeout it stops that
# program and everything it started, found through a Windows job, also children whose parent is already gone. Nothing is
# stopped by name.
if (-not ('GodotKit.Job' -as [type])) {
	Add-Type -Namespace GodotKit -Name Job -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr CreateJobObject(IntPtr security, string name);
[DllImport("kernel32.dll")] public static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
[DllImport("kernel32.dll")] public static extern bool TerminateJobObject(IntPtr job, uint exitCode);
[DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr handle);
'@
}

# Quotes one argument the way Windows programs read it back. ArgumentList would do this, but PowerShell 5.1 lacks it.
function ConvertTo-Argument([string]$Text) { return '"' + ($Text -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }

# Returns exit, timedOut, leftover (the program ended, but something it started still held the output) and seconds.
function Invoke-BoundedProcess([string]$File, [string[]]$Arguments, [int]$TimeoutSec, [string]$Log, [string]$WorkDir = '', [hashtable]$Environment = @{}) {
	$psi = [System.Diagnostics.ProcessStartInfo]::new($File)
	$psi.Arguments = ($Arguments | ForEach-Object { ConvertTo-Argument $_ }) -join ' '
	$psi.RedirectStandardOutput = $psi.RedirectStandardError = $true
	$psi.UseShellExecute = $false
	if ($WorkDir) { $psi.WorkingDirectory = $WorkDir }
	foreach ($key in $Environment.Keys) { $psi.EnvironmentVariables[$key] = $Environment[$key] }
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	$out = [IO.File]::Create($Log)
	$err = [IO.File]::Create("$Log.err")
	$job = [GodotKit.Job]::CreateJobObject([IntPtr]::Zero, $null)
	try {
		$proc = [System.Diagnostics.Process]::Start($psi)
		[void][GodotKit.Job]::AssignProcessToJobObject($job, $proc.Handle)
		$copies = [System.Threading.Tasks.Task[]]@($proc.StandardOutput.BaseStream.CopyToAsync($out), $proc.StandardError.BaseStream.CopyToAsync($err))
		$timedOut = -not $proc.WaitForExit($TimeoutSec * 1000)
		if ($timedOut) {
			# taskkill first: the console build of Godot starts the real one at once, perhaps before it was in the job.
			& { $ErrorActionPreference = 'Continue'; & taskkill.exe /T /F /PID $proc.Id 2>&1 | Out-Null }
			[void][GodotKit.Job]::TerminateJobObject($job, 1)
			[void]$proc.WaitForExit(5000)
		}
		$leftover = $false
		if (-not [System.Threading.Tasks.Task]::WaitAll($copies, 3000)) {
			$leftover = -not $timedOut
			[void][GodotKit.Job]::TerminateJobObject($job, 1)
			[void][System.Threading.Tasks.Task]::WaitAll($copies, 3000)
		}
		$exit = if ($timedOut) { -1 } else { $proc.ExitCode }
	} finally {
		[void][GodotKit.Job]::CloseHandle($job)
		$out.Dispose()
		$err.Dispose()
	}
	if ((Get-Item -LiteralPath "$Log.err").Length) {
		$all = [IO.File]::Open($Log, 'Append')
		$part = [IO.File]::OpenRead("$Log.err")
		try { $all.WriteByte(10); $part.CopyTo($all) } finally { $all.Dispose(); $part.Dispose() }
	}
	Remove-Item -LiteralPath "$Log.err"
	return [pscustomobject]@{ exit = $exit; timedOut = $timedOut; leftover = $leftover; seconds = [math]::Round($clock.Elapsed.TotalSeconds, 1) }
}
