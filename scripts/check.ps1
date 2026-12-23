<#
.SYNOPSIS
  Import a Godot project, load every script and scene, run it headless, and fail on any engine error.
.DESCRIPTION
  Godot exits 0 even when scripts fail to parse or throw, so this reads the output instead.
  The import is skipped when no file changed since the last clean one. Use verify.ps1 to run tests too.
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
. "$PSScriptRoot\godot-run.ps1"
Initialize-GodotRun $Project $Godot
$failed = $false
Invoke-HealthStages $Scene $Frames $TimeoutSec -NoRun:$NoRun | ForEach-Object {
	Write-Stage $_
	if ($_.status -eq 'FAIL') { $failed = $true }
}
if ($failed) { exit 1 }
exit 0
