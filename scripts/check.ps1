<#
.SYNOPSIS
  Import a Godot project, load every script and scene, run it headless, and fail on any engine error.
.DESCRIPTION
  Godot exits 0 even when scripts fail to parse or throw, so this reads the output instead.
  Exit codes: 0 clean, 1 errors found, 2 could not run.
.EXAMPLE
  pwsh -File check.ps1 -Project C:\Dev\MyGame
  pwsh -File check.ps1 -Project . -Scene res://levels/one.tscn -Frames 600
#>
param(
	[string]$Project = '.',
	[string]$Scene = '',
	[int]$Frames = 120,
	[string]$Godot = '',
	[int]$TimeoutSec = 120,
	[switch]$NoRun
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-path.ps1"

if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) {
	Write-Output "No project.godot in $Project"
	exit 2
}
$Project = (Resolve-Path -LiteralPath $Project).Path.TrimEnd('\')
$exe = Find-Godot $Godot
if (-not $exe) {
	Write-Output 'Godot not found. Pass -Godot <path> or set the GODOT environment variable.'
	exit 2
}

$failed = $false

function Invoke-Stage([string]$Name, [string[]]$GodotArgs) {
	$psi = [System.Diagnostics.ProcessStartInfo]::new($exe)
	$psi.Arguments = (@('--headless', '--no-header', '--path', $Project) + $GodotArgs | ForEach-Object { '"{0}"' -f $_ }) -join ' '
	$psi.RedirectStandardOutput = $true
	$psi.RedirectStandardError = $true
	$psi.UseShellExecute = $false
	$clock = [System.Diagnostics.Stopwatch]::StartNew()
	$proc = [System.Diagnostics.Process]::Start($psi)
	$out = $proc.StandardOutput.ReadToEndAsync()
	$err = $proc.StandardError.ReadToEndAsync()
	$timedOut = -not $proc.WaitForExit($TimeoutSec * 1000)
	if ($timedOut) {
		# The console exe is a wrapper, so stop its child too.
		& taskkill.exe /T /F /PID $proc.Id 2>&1 | Out-Null
	}
	$proc.WaitForExit()
	$lines = ($out.Result + "`n" + $err.Result) -replace '\x1b\[[0-9;]*m', '' -split '\r?\n'

	$report = [System.Collections.Generic.List[string]]::new()
	$count = 0
	for ($i = 0; $i -lt $lines.Count; $i++) {
		if ($lines[$i] -notmatch '^\s*((SCRIPT|USER|SHADER) )?ERROR:|^CHECK FAIL') { continue }
		$count++
		if ($count -gt 20) { continue }
		$report.Add('  ' + $lines[$i].Trim())
		if ($i + 1 -lt $lines.Count -and $lines[$i + 1] -match '^\s+at: ') { $report.Add('    ' + $lines[$i + 1].Trim()) }
	}
	$ok = -not $timedOut -and $count -eq 0 -and $proc.ExitCode -eq 0
	$detail = if ($timedOut) { "timed out after ${TimeoutSec}s" } elseif ($count) { "$count error(s)" } else { "exit $($proc.ExitCode)" }
	Write-Output ('{0} {1}: {2}, {3:n1}s' -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $Name, $detail, $clock.Elapsed.TotalSeconds)
	$report | Write-Output
	if ($count -gt 20) { Write-Output "  ... $($count - 20) more" }
	if (-not $ok) { $script:failed = $true }
}

Invoke-Stage 'import' @('--import')
Invoke-Stage 'load' @('--script', "$PSScriptRoot\load_all.gd")
if (-not $NoRun) {
	$run = @('--quit-after', "$Frames")
	if ($Scene) { $run += $Scene }
	Invoke-Stage "run $Frames frames" $run
}
if ($failed) { exit 1 }
exit 0
