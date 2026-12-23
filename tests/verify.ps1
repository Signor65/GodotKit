<#
.SYNOPSIS
  Regression tests for scripts/verify.ps1. Builds small throwaway Godot projects in the temp folder and checks each verdict.
.DESCRIPTION
  Every case runs the real Godot. Cases marked [report] use a stand-in for GUT that writes a prepared report, so they show
  how a report is judged and not that GUT writes it. Cases marked [GUT] and [gdUnit4] use the real frameworks: pass their
  addon folders, otherwise those cases are listed as SKIP. Takes about a minute. Run it twice to rule out stale results.
  Exit codes: 0 all passed, 1 a case failed, 2 no Godot.
.EXAMPLE
  pwsh -File tests/verify.ps1
  pwsh -File tests/verify.ps1 -Gut C:\some\game\addons\gut -GdUnit C:\other\game\addons\gdUnit4
  pwsh -File tests/verify.ps1 -Only custom -Keep
#>
#Requires -Version 7.5
param(
	[string]$Gut = '',
	[string]$GdUnit = '',
	[string]$Only = '',
	[string]$Verify = "$PSScriptRoot\..\scripts\verify.ps1",
	[int]$Parallel = 4,
	[switch]$Keep
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\scripts\godot-path.ps1"
if (-not (Find-Godot '')) { Write-Output 'CANNOT RUN: Godot not found.'; exit 2 }
$kit = (Resolve-Path "$PSScriptRoot\..").Path
$Verify = (Resolve-Path $Verify).Path
# Spaces in the path on purpose
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit tests $PID"

$harness = [IO.File]::ReadAllText("$kit\templates\tests\harness.gd")
$fakeGut = @'
extends SceneTree
func _initialize() -> void:
	for arg in OS.get_cmdline_args():
		if arg.begins_with("-gjunit_xml_file=") and FileAccess.file_exists("res://report.xml"):
			FileAccess.open(arg.get_slice("=", 1), FileAccess.WRITE).store_string(FileAccess.get_file_as_string("res://report.xml"))
	if FileAccess.file_exists("res://engine_error.txt"):
		push_error(FileAccess.get_file_as_string("res://engine_error.txt"))
	quit(int(FileAccess.get_file_as_string("res://exit.txt")) if FileAccess.file_exists("res://exit.txt") else 0)
'@
function New-Test([string]$Body) { return "extends `"res://test/harness.gd`"`n`n$Body`n" }
# A project with the GUT stand-in. $Xml is what it reports.
function New-Report([string]$Xml, [string[]]$Tests = @('test/test_a.gd'), [hashtable]$More = @{}) {
	$files = @{ 'addons/gut/gut_cmdln.gd' = $fakeGut } + $More
	if ($Xml) { $files['report.xml'] = $Xml }
	foreach ($test in $Tests) { $files[$test] = "extends Node`n" }
	return $files
}
$pass = '<testcase name="test_1" status="pass"></testcase>'
$skip = '<testcase name="test_2" status="pending"><skipped message="pending">later</skipped></testcase>'
$good = "<testsuites name=`"GutTests`" failures=`"0`" tests=`"1`"><testsuite name=`"test/test_a.gd`" tests=`"1`" failures=`"0`">$pass</testsuite></testsuites>"

# Each case: name, files, the runs to do in that project (args, exit code, check on the JSON answer in $r).
$cases = [System.Collections.Generic.List[object]]::new()
function Add-Case([string]$Name, [hashtable]$Files, [object[]]$Runs, [hashtable]$Copy = @{}) { $cases.Add(@{ name = $Name; files = $Files; runs = $Runs; copy = $Copy }) }
function Run([string[]]$With, [int]$Exit, [string]$Check = '$true') { return @{ args = $With; exit = $Exit; check = $Check } }
$test = '-Mode', 'Test'

Add-Case '[report] two passed, one skipped' (New-Report "<testsuites><testsuite name=`"test/test_a.gd`" tests=`"3`" failures=`"0`" skipped=`"1`">$pass<testcase name=`"test_3`" status=`"pass`"/>$skip</testsuite></testsuites>") `
	@(Run $test 0 '$r.tests.passed -eq 2 -and $r.tests.skipped -eq 1 -and $r.stages[-1].detail -match "2 passed.*1 skipped"')
Add-Case '[report] all skipped is no pass' (New-Report "<testsuites><testsuite name=`"test/test_a.gd`" tests=`"1`" failures=`"0`">$skip</testsuite></testsuites>") @(Run $test 1 '$r.tests.passed -eq 0')
Add-Case '[report] zero cases is no pass' (New-Report '<testsuites tests="0"/>') @(Run $test 1)
Add-Case '[report] a wholly skipped file is named' (New-Report "<testsuites><testsuite name=`"test/test_a.gd`">$pass</testsuite><testsuite name=`"test/test_b.gd`">$skip</testsuite></testsuites>" 'test/test_a.gd', 'test/test_b.gd') `
	@(Run $test 0 '$r.stages[-1].detail -match "skipped entirely: test/test_b.gd"')
Add-Case '[report] nested suites count once, suite-level error fails' (New-Report "<testsuites><testsuite name=`"all`" tests=`"1`" errors=`"1`"><testsuite name=`"test/test_a.gd`" tests=`"1`" errors=`"1`">$pass<error message=`"setup broke`"/></testsuite></testsuite></testsuites>") `
	@(Run $test 1 '$r.tests.passed -eq 1 -and @($r.stages[-1].errors -match "setup broke").Count -eq 1')
Add-Case '[report] failure hidden by pending' (New-Report "<testsuites failures=`"1`"><testsuite name=`"test/test_a.gd`" failures=`"1`">$pass$skip</testsuite></testsuites>") @(Run $test 1)
Add-Case '[report] clean report plus an engine error' (New-Report $good -More @{ 'engine_error.txt' = 'save file is gone' }) `
	@(Run $test 1 '$r.stages[-1].errors -match "save file is gone" -and $r.stages[-1].detail -match "unexpected engine error"')
Add-Case '[report] same file name in two folders, one missing' (New-Report $good.Replace('test_a', 'test_score') 'test/test_score.gd', 'tests/test_score.gd') `
	@(Run $test 1 '$r.stages[-1].errors -match "tests/test_score.gd"')
Add-Case '[report] cut off' (New-Report $good.Substring(0, 120)) @(Run $test 1 '$r.stages[-1].detail -match "valid XML"')
Add-Case '[report] not a test report' (New-Report '<html/>') @(Run $test 1 '$r.stages[-1].detail -match "JUnit"')
Add-Case '[report] announces more tests than it lists' (New-Report $good.Replace('tests="1"', 'tests="5"')) @(Run $test 1)
Add-Case '[report] none this time, after a good run' (New-Report $good) @((Run $test 0), @{ delete = 'report.xml' }, (Run $test 1 '$r.stages[-1].detail -match "without a report"'))

Add-Case 'harness: expected error once, then a duplicate' @{
	'test/harness.gd' = $harness
	'test/test_once.gd' = New-Test "func test_x() -> void:`n`texpect_error(`"boom`")`n`tpush_error(`"boom`")`n`tcheck(true, `"`")"
	'test/test_twice.gd' = New-Test "func test_x() -> void:`n`texpect_error(`"boom`")`n`tpush_error(`"boom`")`n`tpush_error(`"boom`")`n`tcheck(true, `"`")"
} @((Run ($test + '-Target', 'test_once') 0), (Run ($test + '-Target', 'test_twice') 1 '$r.stages[-1].errorCount -eq 1'))
Add-Case 'harness: good, then failing, then broken' @{ 'test/harness.gd' = $harness; 'test/test_a.gd' = New-Test "func test_x() -> void:`n`tequal(1, 1, `"one`")" } @(
	(Run $test 0 '$r.tests.passed -eq 1'), @{ file = 'test/test_a.gd'; text = New-Test "func test_x() -> void:`n`tequal(1, 2, `"one`")" }
	(Run $test 1 '$r.tests.failed -eq 1 -and $r.stages[-1].errors -match "expected 2, got 1"'), @{ file = 'test/test_a.gd'; text = New-Test "func test_x( -> void:`n`tpass" }
	(Run ($test + '-TimeoutSec', '20') 1 '$r.stages[-1].errors -match "Parse Error"'))
$two = @{ 'test/harness.gd' = $harness; 'test/test_score.gd' = New-Test "func test_x() -> void:`n`tcheck(true, `"`")"; 'tests/test_score.gd' = New-Test "func test_y() -> void:`n`tcheck(true, `"`")" }
Add-Case 'targets: unknown, by path, one test' $two @(
	(Run ($test + '-Target', 'nope') 2 '$r.reason -match "nope"'), (Run ('-Mode', 'Full', '-Target', 'nope') 2), (Run ($test + '-Target', 'res://tests/test_score.gd') 0 '$r.tests.passed -eq 1')
	(Run ($test + '-Target', 'test_score:test_y') 0 '$r.tests.passed -eq 1'), (Run ($test + '-Target', 'test_score:test_zz') 1))
# test_x is in the plain file, so the framework may lack it, but only when its own run was clean
$x = New-Test "func test_x() -> void:`n`tcheck(true, `"`")"
$mixed = $good.Replace('test/test_a', 'tests/test_a')
$ask = $test + '-Target', 'test_a:test_x'
Add-Case '[report] test is elsewhere: a clean run without it is ignored, a broken one is not' (New-Report $mixed 'tests/test_a.gd' @{ 'test/harness.gd' = $harness; 'test/test_a.gd' = $x }) @(
	(Run $ask 0 '$r.tests.passed -eq 1 -and @($r.stages).Count -eq 2')
	@{ file = 'engine_error.txt'; text = 'save file is gone' }, (Run $ask 1 '$r.stages[-1].errors -match "save file is gone" -and $r.stages[-1].detail -match "engine error"'), @{ delete = 'engine_error.txt' }
	@{ file = 'exit.txt'; text = '3' }, (Run $ask 1 '$r.stages[-1].detail -match "exited 3"'), @{ delete = 'exit.txt' }
	@{ file = 'report.xml'; text = $mixed.Replace($pass, "$pass<error message=`"setup broke`"/>") }, (Run $ask 1 '$r.stages[-1].errors -match "setup broke"')
	@{ file = 'report.xml'; text = $mixed.Replace($pass, '<testcase name="test_1" status="fail"><failure message="wrong sum"/></testcase>') }, (Run $ask 1 '$r.stages[-1].errors -match "wrong sum"')
	@{ file = 'report.xml'; text = $mixed.Substring(0, 120) }, (Run $ask 1 '$r.stages[-1].detail -match "valid XML"')
	@{ file = 'report.xml'; text = '<testsuites tests="0"/>' }, (Run $ask 0))
Add-Case 'test is elsewhere: a plain script without it still has to end well' @{ 'test/harness.gd' = $harness; 'test/test_a.gd' = $x; 'tests/test_a.gd' = $x.Replace('test_x', 'test_y') } @(
	(Run $ask 0 '$r.tests.passed -eq 1 -and @($r.stages).Count -eq 2'), @{ file = 'tests/test_a.gd'; text = "extends SceneTree`nfunc _initialize() -> void:`n`tprint(`"TESTS 0 passed, 0 failed`")`n`tquit(3)`n" }
	(Run $ask 1 '$r.stages[-1].detail -match "exit 3"'))
$ticks = 'func test_x() -> void:', '	var seen := []', '	run_ticks("seed 7", COUNT, func(tick: int) -> void: seen.append(tick), func() -> String: return "")', '	equal(seen, SEEN, "ticks run")' -join "`n"
Add-Case 'harness: run_ticks needs at least one tick' @{
	'test/harness.gd' = $harness; 'test/test_zero.gd' = New-Test $ticks.Replace('COUNT', '0').Replace('SEEN', '[]')
	'test/test_minus.gd' = New-Test $ticks.Replace('COUNT', '-5').Replace('SEEN', '[]'); 'test/test_three.gd' = New-Test $ticks.Replace('COUNT', '3').Replace('SEEN', '[1, 2, 3]')
} @((Run ($test + '-Target', 'test_zero') 1 '$r.stages[-1].errorCount -eq 1 -and $r.stages[-1].errors -match "seed 7.*at least 1.*got 0"'), (Run ($test + '-Target', 'test_minus') 1 '$r.stages[-1].errorCount -eq 1 -and $r.stages[-1].errors -match "got -5"')
	(Run ($test + '-Target', 'test_three') 0 '$r.tests.passed -eq 1'))
Add-Case 'bad arguments answer in JSON' @{} @((Run ('-Mode', 'Quick', '-Target', 'x') 2 '$r.reason'), (Run ('-RequireTests') 2 '$r.reason'), (Run ('-Mode', 'Nope') 2 '$r.reason'),
	(Run ('-Godot', 'C:\nope.exe') 2 '$r.reason'), (Run ('-Project', 'C:\no such game') 2 '$r.reason'))
Add-Case 'fresh template without tests' @{} @((Run ('-Mode', 'Full') 0 '$r.stages.status -contains "NONE"'), (Run ('-Mode', 'Full', '-RequireTests') 2 '$r.result -eq "NOT RUN"')) @{ "$kit\templates\game-project\*" = '.' }

$runner = "param([string]`$Target)`nif (Test-Path say.txt) { Get-Content say.txt }`nWrite-Output `"target=[`$Target]`"`n[Console]::Error.WriteLine('from stderr')`nexit [int](Get-Content exit.txt)`n"
Add-Case 'custom runner: exit code decides, proof only when required' @{ 'tests/run.ps1' = $runner; 'exit.txt' = '0' } @(
	(Run $test 0 '$r.stages[-1].detail -match "unknown" -and -not $r.tests'), (Run ('-Mode', 'Full', '-RequireTests') 2 '$r.stages[-1].status -eq "NONE"')
	@{ file = 'say.txt'; text = 'TESTS 4 passed, 0 failed' }, (Run ('-Mode', 'Full', '-RequireTests') 0 '$r.tests.passed -eq 4'), @{ file = 'say.txt'; text = 'TESTS 0 passed, 0 failed' }, (Run $test 1)
	@{ file = 'say.txt'; text = 'TESTS 4 passed, 1 failed' }, (Run $test 1), @{ file = 'exit.txt'; text = '3' }
	(Run ($test + '-Target', 'a b "c" \') 1 '$r.stages[-1].detail -match "exit 3" -and $r.stages[-1].errors -contains "target=[a b `"c`" \]" -and $r.stages[-1].errors -match "from stderr"'))
$child = "`$p = Start-Process (Get-Process -Id `$PID).Path '-NoProfile -Command Start-Sleep 120' -NoNewWindow -PassThru`nSet-Content child.txt `$p.Id`n"
Add-Case 'custom runner: hangs with a child' @{ 'test/run.ps1' = "${child}Write-Output started`nStart-Sleep 120" } `
	@(Run ($test + '-TimeoutSec', '6') 1 '$r.stages[-1].detail -match "timed out" -and $r.stages[-1].seconds -lt 20 -and -not (Get-Process -Id (Get-Content child.txt) -ErrorAction Ignore) -and (Get-Content $r.stages[-1].log) -contains "started"')
Add-Case 'custom runner: ends but leaves a child' @{ 'test/run.ps1' = "${child}exit 0" } `
	@(Run $test 0 '$r.stages[-1].seconds -lt 30 -and -not (Get-Process -Id (Get-Content child.txt) -ErrorAction Ignore)')
Add-Case 'custom runner: flood of output' @{ 'test/run.ps1' = "`$line = 'x' * 1000`nforeach (`$i in 1..20000) { [Console]::Out.WriteLine(`$line) }`nexit 1" } `
	@(Run $test 1 '$raw.Length -lt 20000 -and (Get-Item $r.stages[-1].log).Length -gt 19MB')
$flood = "`$line = 'x' * 1000`nforeach (`$i in 1..400) { [Console]::Out.WriteLine(`$line) }`n"
Add-Case 'custom runner: a summary before a flood still counts' @{ 'test/run.ps1' = "'FAILED test_sum: expected 2'`n'TESTS 4 passed, 1 failed'`n${flood}exit 0" } @(
	(Run $test 1 '$r.tests.failed -eq 1 -and $r.stages[-1].errors -match "expected 2" -and $raw.Length -lt 20000'), @{ file = 'test/run.ps1'; text = "'TESTS 4 passed, 0 failed'`n${flood}exit 0" }
	(Run ('-Mode', 'Full', '-RequireTests') 0 '$r.tests.passed -eq 4'), @{ file = 'test/run.ps1'; text = "${flood}exit 0" }, (Run $test 0 '-not $r.tests -and $r.stages[-1].detail -match "unknown"'))
# Reading in blocks must not lose or double a summary that lies across two of them, nor find one in the middle of a line
Add-Case 'custom runner: summary anywhere in long output' @{ 'test/run.ps1' = "foreach (`$n in 65500..65540) { [Console]::Out.Write(('x' * (`$n - 1)) + `"``nTESTS 1 passed, 2 failed, 3 skipped``r``n`") }`n[Console]::Out.Write(('y' * 300000) + 'TESTS 5 passed, 5 failed')" } `
	@(Run $test 1 '$r.tests.passed -eq 41 -and $r.tests.failed -eq 82 -and $r.tests.skipped -eq 123')

if ($Gut) {
	Add-Case '[GUT] expected, duplicate, outside, skipped, single' @{
		'test/test_ok.gd' = "extends GutTest`n`nfunc test_once() -> void:`n`tpush_error(`"boom`")`n`tassert_push_error(`"boom`")`n`nfunc test_later() -> void:`n`tpending(`"later`")`n"
		'test/test_dup.gd' = "extends GutTest`n`nfunc test_dup() -> void:`n`tpush_error(`"boom`")`n`tpush_error(`"boom`")`n`tassert_push_error(`"boom`")`n"
		'test/test_outside.gd' = "extends GutTest`n`nfunc before_all() -> void:`n`tpush_error(`"setup broke`")`n`nfunc test_x() -> void:`n`tassert_true(true)`n"
		'test/test_off.gd' = "extends GutTest`n`nfunc should_skip_script():`n`treturn `"not now`"`n`nfunc test_x() -> void:`n`tassert_true(true)`n"
		'test/test_broken.gd' = "extends GutTest`n`nfunc test_x( -> void:`n`tpass`n"
		'tests/harness.gd' = $harness; 'tests/test_ok.gd' = $x.Replace('res://test/', 'res://tests/').Replace('test_x', 'test_plain')
	} @((Run ($test + '-Target', 'test_ok:test_plain') 0 '$r.tests.passed -eq 1 -and @($r.stages).Count -eq 2'), (Run ($test + '-Target', 'test/test_ok') 0 '$r.tests.passed -eq 1 -and $r.tests.skipped -eq 1'), (Run ($test + '-Target', 'test_dup') 1), (Run ($test + '-Target', 'test_outside') 1 '$r.tests.passed -eq 1 -and $r.stages[-1].errors -match "setup broke"')
		(Run ($test + '-Target', 'test_off') 1 '$r.stages[-1].detail -match "skipped"'), (Run ($test + '-Target', 'test_ok:test_once') 0 '$r.tests.passed -eq 1 -and $r.tests.skipped -eq 0'), (Run ($test + '-Target', 'test_ok:test_nope') 1)
		(Run $test 1 '$r.stages[-1].errors -match "ran no tests: res://test/test_broken.gd" -and $r.stages[-1].detail -match "skipped entirely: test/test_off.gd"')) @{ $Gut = 'addons\gut' }
}
if ($GdUnit) {
	$suite = "extends GdUnitTestSuite`n`n"
	Add-Case '[gdUnit4] expected, duplicate, plain, skipped, same names' @{
		'test/ok_test.gd' = "${suite}func test_loop() -> void:`n`tfor i in 2:`n`t`tawait assert_error(func() -> void: push_error(`"boom`")).is_push_error(`"boom`")`n`n@warning_ignore(`"unused_parameter`")`nfunc test_later(do_skip := true) -> void:`n`tassert_int(1).is_equal(1)`n"
		'test/dup_test.gd' = "${suite}func twice() -> void:`n`tpush_error(`"boom`")`n`tpush_error(`"boom`")`n`nfunc test_dup() -> void:`n`tawait assert_error(twice).is_push_error(`"boom`")`n"
		'test/script_test.gd' = "${suite}func test_x() -> void:`n`tvar nothing: Variant = null`n`tnothing.foo()`n`tassert_int(1).is_equal(1)`n"
		'test/unit/ok_test.gd' = "${suite}func test_other() -> void:`n`tassert_int(1).is_equal(1)`n"
		'test/harness.gd' = $harness; 'tests/unit_test.gd' = $x; 'test/unit/unit_test.gd' = "${suite}func test_other() -> void:`n`tassert_int(1).is_equal(1)`n"
		'tests/dup_test.gd' = $x
	} @((Run ($test + '-Target', 'unit_test:test_x') 0 '$r.tests.passed -eq 1 -and @($r.stages).Count -eq 2'), (Run ($test + '-Target', 'dup_test:test_x') 1 '$r.stages[-1].errorCount -ge 1')
		(Run ($test + '-Target', 'test/ok_test') 0 '$r.tests.passed -eq 1 -and $r.tests.skipped -eq 1'), (Run ($test + '-Target', 'test/dup_test') 1 '$r.tests.passed -eq 1 -and $r.stages[-1].errorCount -eq 1')
		(Run ($test + '-Target', 'script_test', '-TimeoutSec', '30') 1 '$r.stages[-1].detail -notmatch "timed out"'), (Run ($test + '-Target', 'ok_test:test_other') 0 '$r.tests.passed -eq 2 -and $r.stages[-1].detail -match "whole file"')
		(Run ($test + '-Target', 'ok_test:test_nope') 1)) @{ $GdUnit = 'addons\gdUnit4' }
}

# An unrelated program that must survive every timeout below
$bystander = Start-Process (Get-Process -Id $PID).Path '-NoProfile -Command Start-Sleep 600' -WindowStyle Hidden -PassThru
$clock = [System.Diagnostics.Stopwatch]::StartNew()
try {
	$results = $cases | Where-Object { $_.name -like "*$([WildcardPattern]::Escape($Only))*" } | ForEach-Object -ThrottleLimit $Parallel -Parallel {
		$case = $_
		$dir = Join-Path $using:root ($case.name -replace '[^\w ]', '')
		New-Item -ItemType Directory -Force $dir | Out-Null
		function Save([string]$Path, [string]$Text) { $full = Join-Path $dir $Path; New-Item -ItemType Directory -Force (Split-Path $full) | Out-Null; [IO.File]::WriteAllText($full, $Text) }
		Save 'project.godot' "config_version=5`n`n[application]`n`nconfig/name=`"Fixture`"`nrun/main_scene=`"res://main.tscn`"`nconfig/features=PackedStringArray(`"4.8`")`n"
		Save 'main.tscn' "[gd_scene format=3]`n`n[node name=`"Main`" type=`"Node`"]`n"
		foreach ($from in $case.copy.Keys) { $to = Join-Path $dir $case.copy[$from]; New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null; Copy-Item $from $to -Recurse -Force }
		foreach ($file in $case.files.Keys) { Save $file $case.files[$file] }
		$number = 0
		foreach ($run in $case.runs) {
			if ($run.delete) { Remove-Item (Join-Path $dir $run.delete); continue }
			if ($run.file) { Save $run.file $run.text; continue }
			$number++
			$project = if ('-Project' -in $run.args) { @() } else { @('-Project', $dir) }
			$raw = @(& (Get-Process -Id $PID).Path -NoProfile -File $using:Verify @project @($run.args) -Json 2>&1 | ForEach-Object { "$_" }) -join "`n"
			$exit = $LASTEXITCODE
			$why = ''
			$r = $null
			try { $r = $raw | ConvertFrom-Json } catch { $why = 'the answer is not one JSON object' }
			if (-not $why -and @($r).Count -ne 1) { $why = 'more than one JSON object' }
			if (-not $why -and $exit -ne $run.exit) { $why = "exit $exit, expected $($run.exit)" }
			if (-not $why -and $r.exit -ne $exit) { $why = 'the JSON names another exit code' }
			if (-not $why) { Push-Location -LiteralPath $dir; try { if (-not (& ([scriptblock]::Create($run.check)))) { $why = "check failed: $($run.check)" } } catch { $why = "check failed: $_" } finally { Pop-Location } }
			[pscustomobject]@{ case = $case.name; run = "$number. $($run.args -join ' ')"; why = $why; raw = $raw }
		}
	}
	$alive = -not $bystander.HasExited
} finally {
	if (-not $bystander.HasExited) { $bystander.Kill() }
	if (-not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore }
}

foreach ($group in $results | Group-Object case | Sort-Object Name) {
	$bad = @($group.Group | Where-Object why)
	Write-Output "$(if ($bad) { 'FAIL' } else { 'PASS' }) $($group.Name) ($($group.Count) run(s))"
	foreach ($item in $bad) { Write-Output "  $($item.run): $($item.why)"; Write-Output "    $($item.raw.Substring(0, [math]::Min(700, $item.raw.Length)))" }
}
if (-not $Gut) { Write-Output 'SKIP [GUT] real framework: pass -Gut <addons\gut folder>' }
if (-not $GdUnit) { Write-Output 'SKIP [gdUnit4] real framework: pass -GdUnit <addons\gdUnit4 folder>' }
if (-not $alive) { Write-Output 'FAIL an unrelated program was stopped' }
$failed = @($results | Where-Object why).Count + [int](-not $alive)
Write-Output "$(@($results).Count - @($results | Where-Object why).Count) runs passed, $failed failed, $([math]::Round($clock.Elapsed.TotalSeconds))s$(if ($Keep) { ", projects in $root" })"
exit [int]($failed -gt 0)
