<#
.SYNOPSIS
  One command to verify a Godot project headless: health check, tests, or both. Needs no editor and no MCP.
.DESCRIPTION
  -Mode Quick  import (if files changed), load every script and scene, run the main scene (or -Scene) for -Frames frames.
  -Mode Test   import if needed, then tests. -Target picks a file by part of its name, or file:test_name for one test
               (gdUnit4 always runs the whole file).
  -Mode Full   Quick, shader compilation (opens a tiny window, only when there are .gdshader files), then all tests.
  Tests are looked for in test/ and tests/: GUT or gdUnit4 when installed, plus scripts that extend SceneTree or
  harness.gd (templates/tests/harness.gd). A tests/run.ps1 or test/run.ps1 in the game replaces all of that; it gets
  -Target and its exit code decides.
  Prints a few lines, more on failure. Full logs: <project>/.godot/godotkit/<run>. -Json prints one JSON object instead.
  Exit codes: 0 passed, 1 failed, 2 could not run (no project, no Godot, or -Mode Test without any test).
.EXAMPLE
  pwsh -File verify.ps1 -Project C:\Dev\MyGame
  pwsh -File verify.ps1 -Project . -Mode Test -Target test_scoring
  pwsh -File verify.ps1 -Project . -Mode Full -Json
#>
param(
	[string]$Project = '.',
	[ValidateSet('Quick', 'Test', 'Full')][string]$Mode = 'Quick',
	[string]$Target = '',
	[string]$Scene = '',
	[int]$Frames = 120,
	[string]$Godot = '',
	[int]$TimeoutSec = 120,
	[switch]$Json
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\godot-run.ps1"
Initialize-GodotRun $Project $Godot
$filePart, $testName = $Target -split ':', 2
$filePart = $filePart -replace '\.gd$', '' -replace '^.*[\\/]', ''

function ConvertTo-ResPath([string]$Path) { return 'res://' + $Path.Substring($project.Length + 1).Replace('\', '/') }

# Turns a finished framework run into a verdict from its JUnit file, which must be new and must cover every test file.
function Get-JUnitStage($Stage, $Report, [string[]]$Expected) {
	if ($Stage.timedOut) { return $Stage }
	$Stage.status = 'FAIL'
	$engineErrors = $Stage.errors
	if (-not $Report) { $Stage.detail = "the runner stopped without a report (exit $($Stage.exit))"; return $Stage }
	$xml = [xml](Get-Content -LiteralPath $Report -Raw)
	$cases = @($xml.SelectNodes('//testcase'))
	$bad = @($cases | Where-Object { $_.SelectSingleNode('failure|error') })
	$ran = @($xml.SelectNodes('//testsuite') | Where-Object { $_.SelectSingleNode('testcase') } | ForEach-Object { "$($_.name) $($_.package)" })
	# The runners skip a file that doesn't parse, so compare with the files on disk.
	$notRun = @($Expected | Where-Object { $name = [IO.Path]::GetFileNameWithoutExtension($_); -not ($ran -match "(^|[/\\. ])$([regex]::Escape($name))(\.gd|\b)") })
	$Stage.errors = @($bad | ForEach-Object {
			$node = $_.SelectSingleNode('failure|error')
			$text = (@($node.message, $node.InnerText) | Where-Object { $_ -and $_ -ne 'failed' }) -join ' ' -replace '\s+', ' '
			"$($_.classname) $($_.name): $($text.Substring(0, [math]::Min(300, $text.Length)))"
		}) + @($notRun | ForEach-Object { "ran no tests: $_ (does it parse, and does it have test_ functions?)" })
	$Stage.detail = "$($cases.Count - $bad.Count) passed, $($bad.Count) failed"
	if (-not $cases.Count) { $Stage.detail = 'test files exist but 0 tests ran' }
	elseif ($notRun) { $Stage.detail += ", $($notRun.Count) file(s) ran no tests" }
	elseif (-not $bad -and $Stage.exit -ne 0) { $Stage.detail += ", but the runner exited $($Stage.exit)" }
	elseif (-not $bad) { $Stage.status = 'PASS' }
	if ($Stage.status -eq 'FAIL') { $Stage.errors += @($engineErrors | Select-Object -First 5) }
	return $Stage
}

function Invoke-GutStage([string[]]$Files) {
	$report = Join-Path $logDir 'gut.xml'
	$gutArgs = @('-s', 'res://addons/gut/gut_cmdln.gd', "-gtest=$($Files -join ',')", '-gexit', '-gdisable_colors', "-gjunit_xml_file=res://.godot/godotkit/$runName/gut.xml")
	if ($testName) { $gutArgs += "-gunit_test_name=$testName" }
	$stage = Invoke-GodotStage 'tests (GUT)' $gutArgs $TimeoutSec -OutputOnly
	return Get-JUnitStage $stage $(if (Test-Path -LiteralPath $report) { $report }) $Files
}

function Invoke-GdUnitStage([string[]]$Files) {
	$reports = Join-Path $logDir 'gdunit'
	$unitArgs = @('-s', '-d', 'res://addons/gdUnit4/bin/GdUnitCmdTool.gd', '--ignoreHeadlessMode', '-rd', "res://.godot/godotkit/$runName/gdunit")
	foreach ($file in $Files) { $unitArgs += '-a', $file }
	$stage = Invoke-GodotStage 'tests (gdUnit4)' $unitArgs $TimeoutSec -OutputOnly
	$report = Get-ChildItem -LiteralPath $reports -Recurse -Filter results.xml -ErrorAction Ignore | Select-Object -Last 1
	return Get-JUnitStage $stage $(if ($report) { $report.FullName }) $Files
}

# A plain script must end with "TESTS <n> passed, <n> failed". Without that line it stopped early.
function Invoke-PlainStage([string]$File) {
	$plainArgs = @('--script', $File, '--quit-after', '100000')
	if ($testName) { $plainArgs += '--', "--only=$testName" }
	$stage = Invoke-GodotStage "tests $($File -replace '^res://', '')" $plainArgs $TimeoutSec -OutputOnly
	if ($stage.timedOut) { return $stage }
	$summary = @($stage.lines | Where-Object { $_ -match '^TESTS (\d+) passed, (\d+) failed' }) | Select-Object -Last 1
	$allowed = [System.Collections.Generic.List[string]]@($stage.lines | Where-Object { $_ -match '^EXPECT ERROR: .+' } | ForEach-Object { $_.Substring(14) })
	$unexpected = @($stage.errors | Where-Object {
			$line = $_
			$match = $allowed | Where-Object { $line.Contains($_) } | Select-Object -First 1
			if ($match) { [void]$allowed.Remove($match) }
			-not $match
		})
	$stage.errors = @($stage.lines | Where-Object { $_ -match '^FAILED ' }) + $unexpected + @($allowed | ForEach-Object { "expected error never happened: $_" })
	$stage.status = 'FAIL'
	if (-not $summary) { $stage.detail = "stopped before finishing (exit $($stage.exit)): no TESTS line"; return $stage }
	$null = $summary -match '^TESTS (\d+) passed, (\d+) failed'
	$stage.detail = $summary.Substring(6)
	if ([int]$Matches[1] + [int]$Matches[2] -eq 0) { $stage.detail = '0 tests ran' }
	elseif (-not [int]$Matches[2] -and -not $stage.errors.Count -and $stage.exit -eq 0) { $stage.status = 'PASS' }
	elseif ($stage.errors.Count -and -not [int]$Matches[2]) { $stage.detail += ", but $($stage.errors.Count) engine error(s)" }
	return $stage
}

function Invoke-TestStages {
	$folders = @('test', 'tests' | ForEach-Object { Join-Path $project $_ } | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
	$custom = $folders | ForEach-Object { Join-Path $_ 'run.ps1' } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
	if ($custom) {
		$clock = [System.Diagnostics.Stopwatch]::StartNew()
		$shell = (Get-Process -Id $PID).Path
		$log = Join-Path $logDir 'tests_run.ps1.log'
		Push-Location -LiteralPath $project
		try { $ErrorActionPreference = 'Continue'; $lines = @(& $shell -NoProfile -File $custom -Target $Target 2>&1 | ForEach-Object { "$_" }) } finally { Pop-Location }
		$code = $LASTEXITCODE
		[IO.File]::WriteAllLines($log, [string[]]$lines)
		$stage = New-StageResult "tests ($(Split-Path $custom -Leaf))" $(if ($code) { 'FAIL' } else { 'PASS' }) "exit $code"
		$stage.seconds = [math]::Round($clock.Elapsed.TotalSeconds, 1)
		$stage.log = $log
		if ($code) { $stage.errors = @($lines | Where-Object { $_.Trim() } | Select-Object -Last 15) }
		return $stage
	}
	$plain = @(); $suites = @()
	foreach ($file in $folders | ForEach-Object { Get-ChildItem -LiteralPath $_ -Recurse -Filter '*.gd' }) {
		if ($file.Name -notmatch '^(test|check)_|_test\.gd$|Test\.gd$') { continue }
		if ($filePart -and $file.BaseName -notlike "*$filePart*") { continue }
		if ([IO.File]::ReadAllText($file.FullName) -match '(?m)^extends\s+(SceneTree|MainLoop|".*harness\.gd")') { $plain += ConvertTo-ResPath $file.FullName }
		else { $suites += ConvertTo-ResPath $file.FullName }
	}
	$gut = Test-Path -LiteralPath (Join-Path $project 'addons\gut\gut_cmdln.gd')
	$gdUnit = Test-Path -LiteralPath (Join-Path $project 'addons\gdUnit4\bin\GdUnitCmdTool.gd')
	if (-not $plain -and -not $suites) {
		$framework = if ($gut) { 'GUT is installed' } elseif ($gdUnit) { 'gdUnit4 is installed' } else { 'no test framework installed' }
		$what = if ($Target) { "no test file matches '$Target'" } else { 'no test files in test/ or tests/' }
		return New-StageResult 'tests' 'NONE' "$what; $framework"
	}
	foreach ($file in $plain) { Invoke-PlainStage $file }
	if ($suites -and $gut) { Invoke-GutStage $suites }
	elseif ($suites -and $gdUnit) { Invoke-GdUnitStage $suites }
	elseif ($suites) {
		$stage = New-StageResult 'tests' 'FAIL' "$($suites.Count) test file(s) need a framework that isn't installed"
		$stage.errors = $suites
		$stage
	}
}

$stages = [System.Collections.Generic.List[object]]::new()
& {
	if ($Mode -eq 'Test') { Invoke-ImportStage $TimeoutSec } else { Invoke-HealthStages $Scene $Frames $TimeoutSec }
	if ($Mode -ne 'Test') { Invoke-ShaderStage $TimeoutSec -Skip:($Mode -eq 'Quick') }
	if ($Mode -ne 'Quick') { Invoke-TestStages }
} | ForEach-Object {
	$stages.Add($_)
	if (-not $Json) { Write-Stage $_ 10 }
}
$code = 0
if ($Mode -eq 'Test' -and $stages.status -contains 'NONE') { $code = 2 }
if ($stages.status -contains 'FAIL') { $code = 1 }
$result = @('passed', 'FAILED', 'NOT RUN')[$code]
if ($Json) {
	[ordered]@{ result = $result; mode = $Mode; exit = $code; stages = @($stages | Select-Object name, status, detail, seconds, errors, log) } | ConvertTo-Json -Depth 5 -Compress
} else {
	$unchecked = @($stages | Where-Object { $_.status -in 'SKIP', 'NONE' -and $_.name -ne 'import' } | ForEach-Object name)
	Write-Output "$Mode verification $result$(if ($unchecked) { " (not checked: $($unchecked -join ', '))" })"
}
exit $code
