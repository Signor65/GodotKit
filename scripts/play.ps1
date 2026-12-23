<#
.SYNOPSIS
  Starts a scenario of a game that has the development tools, to play it in a window or to run and judge it without one.
.DESCRIPTION
  -ListScenarios   what the game offers in devtools/adapter.gd
  -ListPresets     the presets saved for this game. Read from user://, without starting it.
  -ComparePresets  two names, 'a,b'. 'default' stands for the game's defaults.
  -Scenario        start this one, with -Seed and -Preset if wanted. The window stays open, and this script ends.
  -Preset          alone: the main scene with these settings
  -Headless        no window: runs the scenario as fast as it can and reports. It stops after -Ticks ticks (default: the scenario's own number), when the
                   condition -Until holds, when a check fails, or after -TimeoutSec. A failure is captured.
  -Json            the answer as JSON
  Exit codes: 0 fine, 1 a check failed or the game reported errors, 2 could not run or didn't finish.
.EXAMPLE
  pwsh -File play.ps1 -Project . -Scenario almost_full -Seed 7 -Preset slow
  pwsh -File play.ps1 -Project . -Scenario almost_full -Ticks 3000 -Headless
#>
#Requires -Version 7.5
param(
	[string]$Project = '.',
	[switch]$ListScenarios,
	[switch]$ListPresets,
	[string]$ComparePresets = '',
	[string]$Scenario = '',
	[string]$Seed = '',
	[string]$Preset = '',
	[string]$Ticks = '',
	[string]$Until = '',
	[switch]$Headless,
	[switch]$Json,
	[int]$TimeoutSec = 60,
	[string]$Godot = ''
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\devtools-data.ps1"
. "$PSScriptRoot\godot-run.ps1"
function Stop-Setup([string]$Reason) { if ($Json) { @{ error = $Reason; exit = 2 } | ConvertTo-Json -Compress } else { Write-Output "CANNOT RUN: $Reason" }; exit 2 }
if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot'))) { Stop-Setup "no project.godot in $Project" }
$Project = (Resolve-Path -LiteralPath $Project).ProviderPath.TrimEnd('\')
$user = Get-GodotUserData $Project
$id = Get-ProjectId $Project

function Read-Preset([string]$Name) {
	if ($Name -eq 'default') { return @{ values = @{}; defaults = @{} } }
	if (-not (Test-DataName $Name)) { Stop-Setup "'$Name' isn't a preset name" }
	$data = Read-JsonFile "$user\devtools\presets\$Name.json"
	if (-not $data) { Stop-Setup "there is no preset '$Name' that can be read in $user\devtools\presets" }
	if ($data.project_id -ne $id) { Stop-Setup "the preset '$Name' belongs to another game ($($data.game))" }
	return $data
}
function Show-Value($Value) { return ($Value | ConvertTo-Json -Compress -Depth 5) }

if ($ListPresets) {
	$found = @(foreach ($file in Get-ChildItem -LiteralPath "$user\devtools\presets" -Filter *.json -ErrorAction Ignore | Where-Object { Test-DataName $_.BaseName }) {
			$data = Read-JsonFile $file.FullName
			[ordered]@{ name = $file.BaseName; saved = $(if ($data) { $data.saved }); note = $(if ($data) { $data.note }); values = $(if ($data) { $data.values }); error = $(if (-not $data) { 'damaged' } elseif ($data.project_id -ne $id) { "belongs to another game ($($data.game))" } else { '' }) }
		})
	if ($Json) { ConvertTo-Json @{ folder = "$user\devtools\presets"; presets = $found } -Depth 8; exit 0 }
	if (-not $found) { Write-Output "No presets in $user\devtools\presets" }
	foreach ($one in $found) { Write-Output "$($one.name)$(if ($one.error) { "  $($one.error)" } else { "  $($one.saved)$(if ($one.note) { "  $($one.note)" })  $((@($one.values.Keys | Sort-Object) | ForEach-Object { "$_=$(Show-Value $one.values[$_])" }) -join ', ')" })" }
	exit 0
}
if ($ComparePresets) {
	$names = @($ComparePresets -split ',' | ForEach-Object Trim)
	if ($names.Count -ne 2) { Stop-Setup "-ComparePresets takes two names: 'a,b'" }
	$a, $b = $names | ForEach-Object { Read-Preset $_ }
	$rows = @(foreach ($key in @($a.values.Keys) + @($b.values.Keys) | Sort-Object -Unique) {
			$sides = foreach ($side in $a, $b) { $value = if ($side.values.Contains($key)) { $side.values[$key] } else { ($a.defaults.Contains($key) ? $a : $b).defaults[$key] }; Show-Value $value }
			if ($sides[0] -ne $sides[1]) { [ordered]@{ id = $key; $names[0] = $sides[0]; $names[1] = $sides[1] } }
		})
	if ($Json) { ConvertTo-Json @{ differences = $rows } -Depth 5 } elseif (-not $rows) { 'No difference' } else { $rows | ForEach-Object { "$($_.id): $($_[1]) in $($names[0]), $($_[2]) in $($names[1])" } }
	exit 0
}

if (-not (Test-DevtoolsInstalled $Project)) { Stop-Setup "this game doesn't have the development tools. Add them with devtools.ps1 -Project <dir> -Install." }
if (-not ($ListScenarios -or $Scenario -or $Preset)) { Stop-Setup 'pass -Scenario <name>, -Preset <name>, -ListScenarios or -ListPresets.' }
foreach ($number in 'Seed', 'Ticks') { $value = Get-Variable $number -ValueOnly; if ($value -and $value -notmatch '^-?\d{1,18}$') { Stop-Setup "-$number takes a whole number, not '$value'" } }
if ($Preset) { [void](Read-Preset $Preset) }
Initialize-GodotRun $Project $Godot
$import = Invoke-ImportStage 300
if ($import.status -eq 'FAIL') { if ($Json) { Stop-Setup "the import failed: $($import.errors | Select-Object -First 1)" }; Write-Stage $import; exit 2 }

function Get-Scenarios {
	$answer = Invoke-Devtools 'scenarios' @('--devtools-list=scenarios') 60
	if ($answer.error) { Stop-Setup "$($answer.error)$(if ($answer.engine_errors) { ". $($answer.engine_errors[0])" }) Log: $($answer.log)" }
	return $answer
}
if ($ListScenarios) {
	$answer = Get-Scenarios
	if ($Json) { ConvertTo-Json $answer -Depth 8; exit 0 }
	if (-not $answer.scenarios) { Write-Output 'The game offers no scenarios. devtools/adapter.gd registers them with tools.scenario().' }
	foreach ($one in $answer.scenarios) { Write-Output "$($one.id)$(if ($null -ne $one.seed) { "  seed $($one.seed)" })$(if ($one.ticks) { ", $($one.ticks) ticks" })$(if ($one.tags) { "  [$($one.tags -join ', ')]" })  $($one.about)" }
	$answer.engine_errors | ForEach-Object { "  $_" }
	exit 0
}

$with = @()
if ($Scenario) {
	if ($Scenario -notmatch '^[a-z0-9_.]{1,64}$') { Stop-Setup "'$Scenario' isn't a scenario name" }
	$with += "--devtools-scenario=$Scenario"
}
if ($Seed) { if (-not $Scenario) { Stop-Setup '-Seed needs a -Scenario.' }; $with += "--devtools-seed=$Seed" }
if ($Preset) { $with += "--devtools-preset=$Preset" }

if ($Headless) {
	if ($Ticks) { $with += "--devtools-ticks=$Ticks" }
	if ($Until) { if ($Until -notmatch '^[a-z0-9_.]{1,64}$') { Stop-Setup "'$Until' isn't the name of a condition" }; $with += "--devtools-until=$Until" }
	$answer = Invoke-Devtools 'play' ($with + "--devtools-timeout=$TimeoutSec" + '--devtools-run') ($TimeoutSec + 60)
	if ($Json) { ConvertTo-Json $answer -Depth 12; exit $answer.exit }
	if ($answer.error) { Write-Output "FAILED: $($answer.error)"; $answer.engine_errors | Select-Object -First 5 | ForEach-Object { "  $_" }; Write-Output "  log: $($answer.log)"; exit 2 }
	Write-Output "$(if ($answer.exit -eq 0) { 'OK' } elseif ($answer.exit -eq 1) { 'FAILED' } else { 'UNFINISHED' }) $(if ($Scenario) { "$Scenario, seed $($answer.seed)" } else { "preset $Preset" }): $($answer.ticks) ticks, to tick $($answer.tick). $($answer.why)"
	if ($answer.failure.check) { Write-Output "  $($answer.failure.check) failed at tick $($answer.failure.tick): $($answer.failure.text)" }
	if ($answer.missing_settings) { Write-Output "  settings of the preset that the game doesn't have any more: $($answer.missing_settings -join ', ')" }
	$shown = @($answer.metrics.Keys | Where-Object { $_ -notin 'fps', 'frame_ms', 'frame_worst_ms', 'draw_calls', 'nodes', 'tick', 'seed' } | Sort-Object | ForEach-Object { $v = $answer.metrics[$_].value; "$_ $(if ($v -is [double]) { [math]::Round($v, 3) } else { $v })$(if ($answer.metrics[$_].unit) { " $($answer.metrics[$_].unit)" })" })
	Write-Output "  state $($answer.fingerprint)$(if ($shown) { ", $($shown -join ', ')" })"
	$answer.errors | Select-Object -First 5 | ForEach-Object { "  $($_.kind) at tick $($_.tick): $($_.text)  $($_.script ?? $_.at)" }
	if (-not $answer.errors) { $answer.engine_errors | Select-Object -First 5 | ForEach-Object { "  $_" } }
	if ($answer.capture) { Write-Output "  capture: $($answer.capture.error ?? $answer.capture.id)" }
	exit $answer.exit
}

if ($Ticks -or $Until) { Stop-Setup '-Ticks and -Until need -Headless. In the window, use Run ahead on the Scenarios page of the panel (F3).' }
if ($Scenario) {
	$known = @((Get-Scenarios).scenarios.id)
	if ($Scenario -notin $known) { Stop-Setup "there is no scenario '$Scenario'. There are: $($known -join ', ')" }
}
$windowed = $exe -replace '_console(?=\.exe$)', ''
if (-not (Test-Path -LiteralPath $windowed)) { $windowed = $exe }
$process = Start-Process $windowed -PassThru -ArgumentList ((@('--path', $Project, '--log-file', "$logDir\game.log", '--') + $with | ForEach-Object { ConvertTo-Argument $_ }) -join ' ')
if ($Json) { @{ pid = $process.Id; log = "$logDir\game.log"; exit = 0 } | ConvertTo-Json -Compress } else { Write-Output "Started $(if ($Scenario) { $Scenario } else { 'the game' }), PID $($process.Id). F3 opens the panel, F2 captures.`n  log: $logDir\game.log" }
exit 0
