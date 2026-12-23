# Judges test runs for verify.ps1: reads the JUnit report of GUT or gdUnit4, and sorts expected engine errors from the rest.

# 'res://test/unit/test_a.gd.InnerClass' and 'test\unit\test_a.gd' both become 'test/unit/test_a'
function Get-TestKey([string]$Path) {
	return ($Path.Replace('\', '/') -replace '^res://', '' -replace '^(\./|/)+', '' -replace '\.gd(\..*)?$', '').ToLowerInvariant()
}

# One entry per test case: suite (a list of keys it may be known by), name, state and message.
# problems holds what is wrong with the report itself. Throws a readable message when it can't be used at all.
function Read-JUnitReport([string]$Path) {
	$xml = [System.Xml.XmlDocument]::new()
	$xml.XmlResolver = $null
	try { $xml.Load($Path) } catch { throw "the report is cut off or isn't valid XML: $($_.Exception.GetBaseException().Message)" }
	if ($xml.DocumentElement.LocalName -notin 'testsuites', 'testsuite') { throw "the report isn't a JUnit file, it starts with <$($xml.DocumentElement.LocalName)>" }
	$problems = [System.Collections.Generic.List[string]]::new()
	$suites = @(foreach ($suite in $xml.SelectNodes('//testsuite')) {
			$name = $suite.GetAttribute('name'); $package = $suite.GetAttribute('package')
			# GUT puts the path in name, gdUnit4 the folder in package
			$keys = @(Get-TestKey $name; if ($package) { Get-TestKey "$package/$name"; Get-TestKey $package })
			# Direct children only, so a case in a nested suite counts once
			$cases = @(foreach ($case in $suite.SelectNodes('testcase')) {
					$status = $case.GetAttribute('status')
					$bad = $case.SelectSingleNode('failure|error')
					$state = if ($case.SelectSingleNode('error')) { 'errors' } elseif ($bad -or $status -eq 'fail') { 'failed' }
					elseif ($case.SelectSingleNode('skipped|disabled') -or $status -in 'pending', 'skipped', 'disabled', 'not run') { 'skipped' }
					elseif ($status -eq 'no asserts') { 'unchecked' } else { 'passed' }
					$text = if ($bad) { (@($bad.GetAttribute('message'), $bad.InnerText) | Where-Object { $_ -and $_ -ne 'failed' }) -join ' ' -replace '\s+', ' ' } else { '' }
					[pscustomobject]@{ name = $case.GetAttribute('name'); state = $state; text = "$name $($case.GetAttribute('name')): $($text.Substring(0, [math]::Min(300, $text.Length)))" }
				})
			$declared = 0
			if ([int]::TryParse($suite.GetAttribute('tests'), [ref]$declared) -and $declared -gt $suite.SelectNodes('.//testcase').Count) {
				$problems.Add("${name}: the report announces $declared test(s) but lists $($suite.SelectNodes('.//testcase').Count)")
			}
			foreach ($node in $suite.SelectNodes('failure|error')) { $problems.Add("${name}: $(($node.GetAttribute('message') + ' ' + $node.InnerText) -replace '\s+', ' ')".Trim()) }
			[pscustomobject]@{ name = $name; keys = $keys; cases = $cases }
		})
	# A failure that no case shows: in before_all or after_all, or in a GUT test that also called pending().
	# Only the innermost element that counts it is reported, so one failure isn't listed again for each parent.
	foreach ($node in $xml.SelectNodes('//testsuites|//testsuite')) {
		$count = { param($n) $sum = 0; foreach ($key in 'failures', 'errors') { $value = 0; if ([int]::TryParse($n.GetAttribute($key), [ref]$value)) { $sum += $value } }; $sum }
		if (-not (& $count $node) -or $node.SelectSingleNode('.//testcase[failure or error or @status="fail"]|.//testsuite/failure|.//testsuite/error|self::testsuite/failure|self::testsuite/error')) { continue }
		if ($node.SelectNodes('.//testsuite') | Where-Object { & $count $_ }) { continue }
		$problems.Add("$($node.GetAttribute('name')): $(& $count $node) failure(s) outside a listed test, such as in setup, teardown or a test marked pending; see the log")
	}
	return [pscustomobject]@{ suites = $suites; problems = $problems }
}

# Engine errors nobody expected. Two things can expect one: the framework's own assertion (-Claimed, exact text, written
# by scripts/runners/), or a printed line 'EXPECT ERROR: <part of the text>'. Each accepts a single error.
function Select-UnexpectedError([string[]]$Errors, [string[]]$Lines, [string[]]$Claimed) {
	$exact = [System.Collections.Generic.List[string]]@($Claimed | Where-Object { $_ })
	$partial = [System.Collections.Generic.List[string]]@($Lines | Where-Object { $_ -match '^\s*EXPECT ERROR: .+' } | ForEach-Object { $_.Trim().Substring(14) })
	foreach ($line in $Errors) {
		$text = ($line -split '  at: ', 2)[0] -replace '^((SCRIPT|USER|SHADER) )?ERROR: ', ''
		if ($exact.Remove($text.Trim())) { continue }
		$match = $partial | Where-Object { $line.Contains($_) } | Select-Object -First 1
		if ($match) { [void]$partial.Remove($match) } else { $line }
	}
	$partial | ForEach-Object { "expected error never happened: $_" }
}

# Turns a finished framework run into a verdict. -Files are the test files (res://) that had to run, -TestName the one test asked for.
function Get-JUnitStage($Stage, [string]$Report, [string[]]$Files, [string]$TestName, [string[]]$Claimed) {
	if ($Stage.timedOut) { return $Stage }
	$Stage.status = 'FAIL'
	$unexpected = @(Select-UnexpectedError $Stage.errors $Stage.lines $Claimed)
	$Stage.errors = $unexpected
	if (-not $Report) { $Stage.detail = "the runner stopped without a report (exit $($Stage.exit))"; return $Stage }
	try { $data = Read-JUnitReport $Report } catch { $Stage.detail = $_.Exception.Message; $Stage.errors = @("report: $Report") + $unexpected; return $Stage }

	$cases = @($data.suites | ForEach-Object { $_.cases })
	$counts = [ordered]@{ passed = 0; failed = 0; errors = 0; skipped = 0; unchecked = 0 }
	foreach ($case in $cases) { $counts[$case.state]++ }
	$Stage.counts = $counts

	# The runners silently leave out a file that doesn't parse, so look for each one. A file is known by its path; by its
	# name alone only when that is unique and the report shows no path.
	$skippedFiles = @(); $missing = @()
	$names = @($Files | ForEach-Object { (Get-TestKey $_) -replace '^.*/', '' })
	foreach ($file in $Files) {
		$key = Get-TestKey $file
		$name = $key -replace '^.*/', ''
		$own = @($data.suites | Where-Object { $key -in $_.keys })
		if (-not $own -and @($names -eq $name).Count -eq 1) { $own = @($data.suites | Where-Object { $_.keys[0] -eq $name -and -not ($_.keys -match '/') }) }
		$states = @($own | ForEach-Object { $_.cases } | ForEach-Object state)
		# GUT lists a file with should_skip_script() without any case, and says so only in the log
		$said = $own -and $Stage.lines.Count -and (($Stage.lines -join "`n") -match "(?m)^\s*$([regex]::Escape($file))\s*\n\s*-?\s*\[Script skipped\]")
		if ($said -or ($states -and -not ($states -ne 'skipped'))) { $skippedFiles += $file -replace '^res://', '' }
		elseif (-not $states) { $missing += $file }
	}
	$broken = @()
	if ($TestName) {
		# Only one file needs to have the test
		$asked = @($cases | Where-Object { $_.name -match "^$([regex]::Escape($TestName))(\W|$)" })
		# verify.ps1 leaves out an absent stage when another file has the test, so only a clean run may be one
		$Stage.absent = -not $asked -and -not ($unexpected -or $data.problems.Count -or $counts.failed -or $counts.errors -or $Stage.exit)
		if (-not $asked) { $broken = @("no test called $TestName ran") }
		elseif (-not ($asked.state -ne 'skipped')) { $broken = @("$TestName was skipped") }
	} else { $broken = @($missing | ForEach-Object { "ran no tests: $_ (does it parse, and does it have test_ functions?)" }) }

	$Stage.errors = @($cases | Where-Object { $_.state -in 'failed', 'errors' } | ForEach-Object text) + @($data.problems) + $broken + $unexpected
	$Stage.detail = "$($counts.passed) passed, $($counts.failed) failed"
	if ($counts.errors) { $Stage.detail += ", $($counts.errors) stopped by an error" }
	if ($counts.skipped) { $Stage.detail += ", $($counts.skipped) skipped" }
	if ($counts.unchecked) { $Stage.detail += ", $($counts.unchecked) made no checks" }
	if ($skippedFiles) { $Stage.detail += "; skipped entirely: $(($skippedFiles | Select-Object -First 3) -join ', ')$(if ($skippedFiles.Count -gt 3) { " and $($skippedFiles.Count - 3) more" })" }
	if ($counts.failed + $counts.errors) { return $Stage }
	if (-not $cases) { $Stage.detail = "test files exist but 0 tests ran$(if ($skippedFiles) { ", skipped: $($skippedFiles -join ', ')" })" }
	elseif ($broken -and $TestName -and ($asked -or $Stage.absent)) { $Stage.detail += ", but $($broken[0])" }
	elseif ($broken -and -not $TestName) { $Stage.detail += ", but $($broken.Count) file(s) ran no tests" }
	elseif ($data.problems.Count) { $Stage.detail += ", but the report shows a problem outside the listed tests" }
	elseif ($unexpected) { $Stage.detail += ", but $($unexpected.Count) unexpected engine error(s)" }
	elseif (-not $counts.passed) { $Stage.detail += ', so nothing was tested' }
	elseif ($Stage.exit -ne 0) { $Stage.detail += ", but the runner exited $($Stage.exit)" }
	else { $Stage.status = 'PASS' }
	return $Stage
}
