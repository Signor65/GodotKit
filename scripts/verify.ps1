<#
.SYNOPSIS
  One command to verify a Godot project headless: health check, tests, or both. Needs no editor and no MCP.
.DESCRIPTION
  -Mode Quick  import (if files changed), load every script and scene, run the main scene (or -Scene) for -Frames frames.
  -Mode Test   import if needed, then tests. -Target picks files by part of their name or by path, or file:test_name for
               one test (gdUnit4 always runs the whole file).
  -Mode Full   Quick, shader compilation (opens a tiny window, only when there are .gdshader files), then all tests.
  -RequireTests  for a game that should have tests: Full then also needs proof that at least one test ran.
  Tests are looked for in test/ and tests/: GUT or gdUnit4 when installed, plus scripts that extend SceneTree or
  harness.gd (templates/tests/harness.gd). A tests/run.ps1 or test/run.ps1 in the game replaces all of that; it gets
  -Target and its exit code decides. It can print 'TESTS <n> passed, <n> failed' to show what it ran.
  An engine error fails a test run, also when every test passed, unless the test expected it: GUT's assert_push_error or
  assert_engine_error, gdUnit4's assert_error, harness.gd's expect_error, or a printed 'EXPECT ERROR: <text>' line.
  Each accepts one error.
  A game with a .gamekit.json also gets a line about it; one that can't be right fails.
  -TimeoutSec is per stage. Prints a few lines, more on failure. Full logs: <project>/.godot/godotkit/<run>.
  -Json prints one JSON object instead.
  Exit codes: 0 passed, 1 something failed, 2 could not run: bad arguments, no project, no Godot, or tests were asked for
  (-Mode Test, -Target or -RequireTests) and there are none, or nothing shows that any ran. 1 wins over 2.
.EXAMPLE
  pwsh -File verify.ps1 -Project C:\Dev\MyGame
  pwsh -File verify.ps1 -Project . -Mode Test -Target test_scoring
  pwsh -File verify.ps1 -Project . -Mode Full -RequireTests -Json
#>
param(
	[string]$Project = '.',
	[string]$Mode = 'Quick',
	[string]$Target = '',
	[string]$Scene = '',
	[int]$Frames = 120,
	[string]$Godot = '',
	[int]$TimeoutSec = 120,
	[switch]$RequireTests,
	[switch]$Json
)

$ErrorActionPreference = 'Stop'
$stages = [System.Collections.Generic.List[object]]::new()

# Prints the verdict and exits. The JSON keys only grow; stage errors are a sample, errorCount is the real number.
function Exit-Verify([int]$Code, [string]$Reason = '') {
	$result = @('passed', 'FAILED', 'NOT RUN')[$Code]
	if ($Json) {
		$totals = $null
		foreach ($stage in $stages | Where-Object counts) {
			if (-not $totals) { $totals = [ordered]@{ passed = 0; failed = 0; errors = 0; skipped = 0; unchecked = 0 } }
			foreach ($key in @($totals.Keys)) { $totals[$key] += [int]$stage.counts[$key] }
		}
		$list = @($stages | ForEach-Object {
				[ordered]@{ name = $_.name; status = $_.status; detail = $_.detail; seconds = $_.seconds; errors = @($_.errors | Select-Object -First 20); errorCount = @($_.errors).Count; counts = $_.counts; log = $_.log }
			})
		[ordered]@{ result = $result; mode = $Mode; exit = $Code; reason = $Reason; tests = $totals; stages = $list } | ConvertTo-Json -Depth 6 -Compress
	} elseif (-not $stages.Count) {
		Write-Output "CANNOT RUN: $Reason"
	} else {
		$unchecked = @($stages | Where-Object { $_.status -in 'SKIP', 'NONE' -and $_.name -ne 'import' } | ForEach-Object name)
		Write-Output "$Mode verification $result$(if ($Reason) { ": $Reason" })$(if ($unchecked) { " (not checked: $($unchecked -join ', '))" })"
	}
	exit $Code
}

. "$PSScriptRoot\godot-run.ps1"
. "$PSScriptRoot\test-report.ps1"
. "$PSScriptRoot\profile.ps1"
function Stop-Setup([string]$Reason) { Exit-Verify 2 $Reason }

if ($Mode -notin 'Quick', 'Test', 'Full') { Stop-Setup "unknown -Mode '$Mode'. Use Quick, Test or Full." }
$Mode = (Get-Culture).TextInfo.ToTitleCase($Mode.ToLowerInvariant())
if ($Mode -eq 'Quick' -and ($Target -or $RequireTests)) { Stop-Setup "Quick runs no tests, so $(if ($Target) { '-Target' } else { '-RequireTests' }) means nothing. Use -Mode Test or -Mode Full." }
if ($TimeoutSec -lt 1 -or $Frames -lt 1) { Stop-Setup '-TimeoutSec and -Frames must be at least 1.' }

# 'res://test/a.gd:test_x', 'test\a', 'C:\Game\test\a.gd' or just part of a name. A colon counts only before a test name.
$testName = if ($Target -match '^(.*):(\w+)$') { $Matches[2] } else { '' }
$filePart = if ($testName) { $Matches[1] } else { $Target }

function ConvertTo-ResPath([string]$Path) { return 'res://' + $Path.Substring($project.Length + 1).Replace('\', '/') }

function Get-Claimed { $file = Join-Path $logDir 'expected.txt'; if (Test-Path -LiteralPath $file) { return [IO.File]::ReadAllLines($file) } }

function Invoke-GutStage([string[]]$Files) {
	# Always fail on engine errors, whatever .gutconfig.json says
	$gutArgs = @('-s', "$PSScriptRoot\runners\gut.gd", "-gtest=$($Files -join ',')", '-gexit', '-gdisable_colors', '-gfailure_error_types=engine,gut,push_error', "-gjunit_xml_file=res://.godot/godotkit/$runName/gut.xml")
	if ($testName) { $gutArgs += "-gunit_test_name=$testName" }
	$stage = Invoke-GodotStage 'tests (GUT)' $gutArgs $TimeoutSec -OutputOnly -Environment @{ GODOTKIT_EXPECTED = (Join-Path $logDir 'expected.txt') }
	# .gutconfig.json can add a time to the name
	$report = Get-ChildItem -LiteralPath $logDir -Filter 'gut*.xml' | Select-Object -First 1
	return Get-JUnitStage $stage $report.FullName $Files $testName (Get-Claimed)
}

function Invoke-GdUnitStage([string[]]$Files) {
	# No -d: with it, a script error opens Godot's debugger prompt, which waits for ever.
	$unitArgs = @('-s', "$PSScriptRoot\runners\GdUnitCmdTool.gd", '--ignoreHeadlessMode', '-rd', "res://.godot/godotkit/$runName/gdunit")
	foreach ($file in $Files) { $unitArgs += '-a', $file }
	$stage = Invoke-GodotStage 'tests (gdUnit4)' $unitArgs $TimeoutSec -OutputOnly -Environment @{ GODOTKIT_EXPECTED = (Join-Path $logDir 'expected.txt') }
	$report = Get-ChildItem -LiteralPath $logDir -Recurse -Filter results.xml | Select-Object -First 1
	$stage = Get-JUnitStage $stage $report.FullName $Files $testName (Get-Claimed)
	if ($testName) { $stage.detail += ' (gdUnit4 ran the whole file)' }
	return $stage
}

# Adds up the 'TESTS <n> passed, <n> failed' lines, on top of -Counts if given. Returns nothing without one.
function Get-TestsLine([string[]]$Lines, $Counts) {
	foreach ($line in $Lines) {
		if ($line -notmatch '^\s*TESTS (\d+) passed, (\d+) failed(?:, (\d+) skipped)?') { continue }
		if (-not $counts) { $counts = [ordered]@{ passed = 0; failed = 0; errors = 0; skipped = 0; unchecked = 0 } }
		$counts.passed += [int]$Matches[1]; $counts.failed += [int]$Matches[2]; $counts.skipped += [int]$Matches[3]
	}
	return $counts
}

# Reads a whole log in blocks, so its size doesn't matter. Returns the sum of its TESTS lines, and the first few lines
# that report a failure.
function Read-TestsSummary([string]$Log) {
	$counts = $null
	$failures = [System.Collections.Generic.List[string]]::new()
	$reader = [IO.StreamReader]::new($Log, [Console]::OutputEncoding)
	try {
		$buffer = [char[]]::new(64KB)
		$rest = ''
		do {
			$read = $reader.ReadBlock($buffer, 0, $buffer.Length)
			$text = $rest + [string]::new($buffer, 0, $read)
			$end = if ($read) { $text.LastIndexOf("`n") + 1 } else { $text.Length }
			# An unfinished line waits for the next block. Its start is enough to know what it is.
			$rest = $text.Substring($end, [math]::Min(4096, $text.Length - $end))
			$found = @([regex]::Matches(($text.Substring(0, $end) -replace '\x1b\[[0-9;]*m', ''), '(?m)^[^\S\n]*(TESTS \d+ passed, \d+ failed|FAILED ).*') | ForEach-Object { $_.Value.TrimEnd() })
			$counts = Get-TestsLine $found $counts
			foreach ($line in $found) { if ($failures.Count -lt 5 -and $line -notmatch '^\s*TESTS \d+ passed, 0+ failed') { $failures.Add($line) } }
		} while ($read)
	} finally { $reader.Dispose() }
	return [pscustomobject]@{ counts = $counts; failures = $failures }
}

# A plain script must end with "TESTS <n> passed, <n> failed". Without that line it stopped early.
function Invoke-PlainStage([string]$File) {
	$plainArgs = @('--script', $File, '--quit-after', '100000')
	if ($testName) { $plainArgs += '--', "--only=$testName" }
	$stage = Invoke-GodotStage "tests $($File -replace '^res://', '')" $plainArgs $TimeoutSec -OutputOnly
	if ($stage.timedOut) { return $stage }
	$engine = @(Select-UnexpectedError $stage.errors $stage.lines)
	$stage.errors = @($stage.lines | Where-Object { $_ -match '^FAILED ' }) + $engine
	$stage.status = 'FAIL'
	$counts = $stage.counts = Get-TestsLine ($stage.lines | Where-Object { $_ -match '^TESTS ' } | Select-Object -Last 1)
	if (-not $counts) { $stage.detail = "stopped before finishing (exit $($stage.exit)): no TESTS line"; return $stage }
	$stage.detail = "$($counts.passed) passed, $($counts.failed) failed$(if ($counts.skipped) { ", $($counts.skipped) skipped" })"
	if (-not ($counts.passed + $counts.failed)) {
		$stage.detail = "0 tests ran$(if ($testName) { ", there is no $testName" })$(if ($stage.exit) { ", exit $($stage.exit)" })"
		$stage.absent = $testName -and -not $stage.errors -and -not $stage.exit
	} elseif ($counts.failed) { } elseif ($engine) { $stage.detail += ", but $($engine.Count) engine error(s)" }
	elseif ($stage.exit) { $stage.detail += ", but exit $($stage.exit)" }
	else { $stage.status = 'PASS' }
	return $stage
}

# The game's own test/run.ps1. Its exit code decides; TESTS lines are optional, and proof for -RequireTests.
function Invoke-CustomStage([string]$Script) {
	$name = "tests ($(Split-Path $Script -Leaf))"
	$log = Join-Path $logDir 'tests_run.ps1.log'
	$run = Invoke-BoundedProcess (Get-Process -Id $PID).Path @('-NoProfile', '-File', $Script, '-Target', $Target) $TimeoutSec $log $project (Get-RunEnvironment)
	$summary = Read-TestsSummary $log
	# The end shows what went wrong, and a flood of output stays on disk
	$stream = [IO.File]::OpenRead($log)
	try {
		[void]$stream.Seek(-[math]::Min($stream.Length, 256KB), 'End')
		$lines = [IO.StreamReader]::new($stream, [Console]::OutputEncoding).ReadToEnd() -replace '\x1b\[[0-9;]*m', '' -split '\r?\n'
	} finally { $stream.Dispose() }
	$counts = $summary.counts
	$stage = New-StageResult $name 'FAIL' "exit $($run.exit)"
	$stage.seconds = $run.seconds; $stage.log = $log; $stage.counts = $counts
	if ($counts) { $stage.detail += ", $($counts.passed) passed, $($counts.failed) failed$(if ($counts.skipped) { ", $($counts.skipped) skipped" })" }
	if ($run.timedOut) { $stage.detail = "timed out after ${TimeoutSec}s; stopped it and everything it started. Pass a larger -TimeoutSec if it needs longer" }
	elseif ($run.exit) { }
	elseif ($counts -and -not $counts.failed -and -not $counts.passed) { $stage.detail = 'exit 0, but its TESTS line says 0 passed' }
	elseif ($counts -and $counts.failed) { }
	elseif ($counts) { $stage.status = 'PASS' }
	elseif ($RequireTests) { $stage.status = 'NONE'; $stage.detail = "exit 0, but no line 'TESTS <n> passed, <n> failed' shows that tests ran" }
	else { $stage.status = 'PASS'; $stage.detail = 'exit 0, number of tests unknown' }
	if ($run.leftover) { $stage.detail += '; it left a program running, which was stopped' }
	if ($stage.status -eq 'FAIL') {
		$last = @($lines | Where-Object { $_.Trim() } | Select-Object -Last 15)
		$stage.errors = @(@($summary.failures | Where-Object { $_ -notin $last }) + $last | ForEach-Object { $_.Substring(0, [math]::Min(500, $_.Length)) })
	}
	return $stage
}

# Does the file match -Target? With a slash it has to be that path, otherwise part of the file name is enough.
function Test-Wanted([string]$ResPath) {
	if (-not $filePart) { return $true }
	$key = Get-TestKey $ResPath
	$want = Get-TestKey $filePart.Replace('\', '/').Replace($project.Replace('\', '/') + '/', '')
	if ($want.Contains('/')) { return $key -eq $want -or $key.EndsWith("/$want") -or $key.StartsWith($want.TrimEnd('/') + '/') }
	return ($key -replace '^.*/', '').Contains($want)
}

function Invoke-TestStages {
	$folders = @('test', 'tests' | ForEach-Object { Join-Path $project $_ } | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
	$custom = $folders | ForEach-Object { Join-Path $_ 'run.ps1' } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
	if ($custom) { return Invoke-CustomStage $custom }
	$plain = @(); $suites = @()
	foreach ($file in $folders | ForEach-Object { Get-ChildItem -LiteralPath $_ -Recurse -Filter '*.gd' }) {
		if ($file.Name -notmatch '^(test|check)_|_test\.gd$|Test\.gd$') { continue }
		$path = ConvertTo-ResPath $file.FullName
		if (-not (Test-Wanted $path)) { continue }
		if ([IO.File]::ReadAllText($file.FullName) -match '(?m)^extends\s+(SceneTree|MainLoop|".*harness\.gd")') { $plain += $path } else { $suites += $path }
	}
	$gut = Test-Path -LiteralPath (Join-Path $project 'addons\gut\gut_cmdln.gd')
	$gdUnit = Test-Path -LiteralPath (Join-Path $project 'addons\gdUnit4\bin\GdUnitCmdTool.gd')
	if (-not $plain -and -not $suites) {
		$framework = if ($gut) { 'GUT is installed' } elseif ($gdUnit) { 'gdUnit4 is installed' } else { 'no test framework installed' }
		$what = if ($Target) { "no test file matches '$Target'" } else { 'no test files in test/ or tests/' }
		return New-StageResult 'tests' 'NONE' "$what; $framework"
	}
	$results = @(
		foreach ($file in $plain) { Invoke-PlainStage $file }
		if ($suites -and $gut) { Invoke-GutStage $suites }
		elseif ($suites -and $gdUnit) { Invoke-GdUnitStage $suites }
		elseif ($suites) {
			$stage = New-StageResult 'tests' 'FAIL' "$($suites.Count) test file(s) need a framework that isn't installed"
			$stage.errors = $suites
			$stage
		}
	)
	# file:test_name can match several files. Those that ran cleanly without that test don't matter when another one has it.
	if (@($results | Where-Object { -not $_.absent }).Count) { return $results | Where-Object { -not $_.absent } }
	return $results
}

# Which platform the game is for, so that the reader of the result knows. Nothing for a game without a profile.
function Invoke-ProfileStage {
	if (-not (Test-Path -LiteralPath (Join-Path $project $profileFile))) { return }
	$game = Get-GameProfile $project
	if (-not $game.problems) { return New-StageResult 'profile' 'PASS' (Format-GameProfile $game) }
	$stage = New-StageResult 'profile' 'FAIL' "$profileFile can't be used"
	$stage.errors = $game.problems
	return $stage
}

Initialize-GodotRun $Project $Godot
try {
	& {
		if ($Mode -ne 'Test') { Invoke-ProfileStage }
		if ($Mode -eq 'Test') { Invoke-ImportStage $TimeoutSec } else { Invoke-HealthStages $Scene $Frames $TimeoutSec }
		if ($Mode -ne 'Test') { Invoke-ShaderStage $TimeoutSec -Skip:($Mode -eq 'Quick') }
		if ($Mode -ne 'Quick') { Invoke-TestStages }
	} | ForEach-Object {
		$stages.Add($_)
		if (-not $Json) { Write-Stage $_ 10 }
	}
} catch {
	$stage = New-StageResult 'verify.ps1' 'FAIL' "stopped by its own error: $($_.Exception.Message)"
	$stage.errors = @(($_.ScriptStackTrace -split '\r?\n') | Select-Object -First 3)
	$stages.Add($stage)
	if (-not $Json) { Write-Stage $stage }
}
if ($stages.status -contains 'FAIL') { Exit-Verify 1 }
if (($Mode -eq 'Test' -or $Target -or $RequireTests) -and $stages.status -contains 'NONE') {
	Exit-Verify 2 $(if ($Target) { "nothing ran for -Target '$Target'" } elseif ($RequireTests) { 'tests are required, and nothing shows that any ran' } else { 'there are no tests' })
}
Exit-Verify 0
