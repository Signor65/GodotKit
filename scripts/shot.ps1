<#
.SYNOPSIS
  Pictures of a scene, rendered by the engine in the shape of the game's platform, to look at before saying anything about visuals.
.DESCRIPTION
  -Scene    default: the main scene
  -Size     one or more, separated by commas: 1280x720,2560x1080. Default for a Windows game 1280x720, for an Android game 540x1200, or 1200x540 in landscape
  -Frames   at which frames, default 30
  -Out      start of the file names, default the scene's name, in <project>/.godot/godotkit/shots
  Opens a small window for a moment, because headless Godot draws nothing. It shows the scene as it starts, without input. shot.gd does the work.
  Exit codes: 0 the pictures are there, 1 an engine error or no picture, 2 could not run.
.EXAMPLE
  pwsh -File shot.ps1 -Project . -Scene res://ui/pause.tscn -Size 1280x720,2560x1080
#>
#Requires -Version 7.5
param(
	[string]$Project = '.',
	[string]$Scene = '',
	[string[]]$Size = @(),
	[string[]]$Frames = @('30'),
	[string]$Out = '',
	[string]$Godot = '',
	[int]$TimeoutSec = 60
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-run.ps1"
. "$PSScriptRoot\profile.ps1"
$Size = @($Size -split ',' | ForEach-Object Trim | Where-Object { $_ })
if (@($Size) -notmatch '^[1-9]\d{1,4}x[1-9]\d{1,4}$') { Stop-Setup "-Size takes width x height, such as 1280x720, not '$($Size -join ',')'" }
if (@($Frames -split ',' | Where-Object { $_ }) -notmatch '^\d+$') { Stop-Setup '-Frames takes whole numbers, such as 30,120' }
Initialize-GodotRun $Project $Godot
$game = Get-GameProfile $project
if (-not $Size) { $Size = if ($game.primary -ne 'android') { '1280x720' } elseif ($game.orientation -like '*portrait') { '540x1200' } else { '1200x540' } }
if ($Scene -and $Scene -notlike 'res://*') { $Scene = "res://$($Scene.Replace('\', '/'))" }
if (-not $Out) { $Out = if ($Scene) { [IO.Path]::GetFileNameWithoutExtension($Scene) } else { 'main' } }
$stem = if ([IO.Path]::IsPathRooted($Out)) { $Out } else { "$runRoot\shots\$Out" }
[void][IO.Directory]::CreateDirectory((Split-Path $stem))
$import = Invoke-ImportStage 300
if ($import.status -eq 'FAIL') { Write-Stage $import; exit 1 }
$failed = $false
foreach ($one in $Size) {
	$file = if (@($Size).Count -gt 1) { "${stem}_$one" } else { $stem }
	$started = [datetime]::UtcNow
	$log = "$logDir\shot_$one.log"
	$with = @('--no-header', '--path', $project, '--windowed', '--resolution', $one, '--fixed-fps', '60', '--script', "$PSScriptRoot\shot.gd", '--', "--frames=$($Frames -join ',')", "--out=$file") + @(if ($Scene) { "--scene=$Scene" })
	$run = Invoke-BoundedProcess $exe $with $TimeoutSec $log -Environment (Get-RunEnvironment)
	$errors = @(Get-GodotErrors ([IO.File]::ReadAllLines($log)))
	$made = @($Frames -split ',' | Where-Object { $_ } | ForEach-Object { "${file}_$([int]$_).png" } | Where-Object { (Test-Path -LiteralPath $_) -and (Get-Item -LiteralPath $_).LastWriteTimeUtc -ge $started })
	$ok = $made -and -not $errors -and -not $run.exit -and -not $run.timedOut
	if (-not $ok) { $failed = $true }
	$stage = New-StageResult "picture $one" $(if ($ok) { 'PASS' } else { 'FAIL' }) $(if ($made) { $made -join ', ' } else { "no picture$(if ($run.timedOut) { ", stopped after ${TimeoutSec}s" })" })
	$stage.errors = $errors; $stage.log = $log
	Write-Stage $stage
}
exit [int]$failed
