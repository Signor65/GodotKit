<#
.SYNOPSIS
  Regression tests for skills/game-puzzle: the example solvers, and the Godot test that compares a game's rules with a trace. Under a minute.
.DESCRIPTION
  Python part: tests/puzzle/test_examples.py, and the commands of the references from a folder outside the kit. Without Python 3.9 or newer it is listed as SKIP; nothing is installed.
  Godot part: makes a game with new-game.ps1 in the temp folder, copies the example into it as validate.md says, and runs verify.ps1 with the right trace, with a wrong expected state, with a wrong
  rule, and with both put right again. Without Godot it is listed as SKIP.
  Exit codes: 0 all passed (look for SKIP), 1 a check failed, 2 neither Python nor Godot.
.EXAMPLE
  pwsh -File tests/puzzle.ps1
#>
#Requires -Version 7.5
param([switch]$Keep)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\scripts\godot-path.ps1"
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$shell = (Get-Process -Id $PID).Path
$kit = (Resolve-Path "$PSScriptRoot\..").Path
$examples = "$kit\skills\game-puzzle\examples"
$root = Join-Path ([IO.Path]::GetTempPath()) "godotkit puzzle $PID"
$script:bad = 0
function Assert([string]$What, [bool]$Ok, [string]$Shown = '') { Write-Output "$(if ($Ok) { 'PASS' } else { 'FAIL' }) $What"; if (-not $Ok) { $script:bad++; if ($Shown) { Write-Output "    $Shown" } } }

# Windows' install manager may download a Python when `python` is started and there is none. Its list only looks.
function Find-Python {
	if (-not (Get-Command python -CommandType Application -ErrorAction Ignore)) { return $false }
	if (Get-Command pymanager -CommandType Application -ErrorAction Ignore) {
		$installed = @(pymanager list --format=exe 2>&1) -match '\.exe'
		if (-not $installed) { return $false }
	}
	$found = "$(python --version 2>&1)"
	return $LASTEXITCODE -eq 0 -and $found -match '^Python 3\.(\d+)' -and [int]$Matches[1] -ge 9
}
$python = Find-Python
$godot = Find-Godot ''
if (-not $python -and -not $godot) { Write-Output 'CANNOT RUN: neither Python 3.9 or newer nor Godot found.'; exit 2 }

try {
	New-Item -ItemType Directory $root | Out-Null
	if ($python) {
		$out = @(python -B "$PSScriptRoot\puzzle\test_examples.py" 2>&1 | ForEach-Object { "$_" }) -join "`n"
		Assert "example solvers: $([regex]::Match($out, 'Ran \d+ tests').Value)" ($LASTEXITCODE -eq 0 -and $out -match 'Ran [1-9]\d* tests') $out
		Push-Location $root
		try {
			$level = "$examples\fixtures\reference.json"
			$out = @(python "$examples\staged_sockets.py" solve $level --claim unique-optimum --out result.json 2>&1) -join "`n"; $code = $LASTEXITCODE
			Assert 'from another folder: solve writes a result' ($code -eq 0 -and (Get-Content result.json -Raw | ConvertFrom-Json).outcome -eq 'proved') $out
			$out = @(python "$examples\staged_sockets.py" replay $level result.json 2>&1) -join "`n"
			Assert '  replay accepts it' ($LASTEXITCODE -eq 0 -and $out -match 'accepted') $out
			(Get-Content result.json -Raw).Replace('[1, 1, 7, 3, 3]', '[1, 1, 7, 3, 4]') | Set-Content broken.json
			$out = @(python "$examples\staged_sockets.py" replay $level broken.json 2>&1) -join "`n"
			Assert '  and rejects a changed route' ($LASTEXITCODE -eq 1 -and $out -match 'rejected') $out
			$out = @(python "$examples\shape_layouts.py" 2>&1) -join "`n"
			Assert '  shape puzzle' ($LASTEXITCODE -eq 0 -and $out -match '"orders": 2, "layouts": 1') $out
		} finally { Pop-Location }
		Assert 'no __pycache__ left in the skill' (-not (Test-Path "$examples\__pycache__"))
	} else { Write-Output 'SKIP example solvers: no Python 3.9 or newer' }

	if ($godot) {
		$game = "$root\Puzzle Game"
		$out = @(& $shell -NoProfile -File "$kit\scripts\new-game.ps1" -Project $game -PackageId com.godotkit.puzzle 2>&1) -join "`n"
		Assert 'new game made' ($LASTEXITCODE -eq 0) $out
		New-Item -ItemType Directory "$game\rules", "$game\test\puzzle" | Out-Null
		Copy-Item "$examples\godot\socket_rules.gd" "$game\rules"
		Copy-Item "$examples\godot\test_socket_rules.gd" "$game\test"
		Copy-Item "$examples\fixtures\trace.json" "$game\test\puzzle"
		# name, file, right text, wrong text. The wrong ones have to fail for the reason given, and pass again once put right.
		$runs = @(
			@{ name = 'right trace, right rules' }
			@{ name = 'wrong expected state'; file = 'test\puzzle\trace.json'; right = '"socket": 7, "cost": 1'; wrong = '"socket": 7, "cost": 0'; says = 'case 0, action 2 \(7\): expected .*"cost": 0.* got .*"cost": 1' }
			@{ name = 'rule that charges the first placement'; file = 'rules\socket_rules.gd'; right = 'if placed > 0 and to != socket:'; wrong = 'if to != socket:'; says = 'case 0, action 0 \(1\): expected .*"cost": 0.* got .*"cost": 1' }
		)
		for ($i = 0; $i -lt $runs.Count; $i++) { $runs[$i].dir = "$root\Game $i"; Copy-Item $game $runs[$i].dir -Recurse }
		$runs | ForEach-Object -ThrottleLimit 3 -Parallel {
			$run = $_
			function Verify { $raw = @(& $using:shell -NoProfile -File "$using:kit\scripts\verify.ps1" -Project $run.dir -Mode Test -Target test_socket_rules -RequireTests 2>&1) -join "`n"; return @{ exit = $LASTEXITCODE; raw = $raw } }
			if (-not $run.file) { $one = Verify; return [pscustomobject]@{ what = "$($run.name): passes"; ok = $one.exit -eq 0 -and $one.raw -match '1 passed, 0 failed'; raw = $one.raw } }
			$file = "$($run.dir)\$($run.file)"; $text = [IO.File]::ReadAllText($file)
			if (-not $text.Contains($run.right)) { return [pscustomobject]@{ what = "$($run.name): the text to change is there"; ok = $false; raw = $run.right } }
			[IO.File]::WriteAllText($file, $text.Replace($run.right, $run.wrong)); $one = Verify
			[pscustomobject]@{ what = "$($run.name): fails, and names the action"; ok = $one.exit -eq 1 -and $one.raw -match $run.says; raw = $one.raw }
			[IO.File]::WriteAllText($file, $text); $one = Verify
			[pscustomobject]@{ what = "$($run.name), put right: passes"; ok = $one.exit -eq 0 -and $one.raw -match '1 passed, 0 failed'; raw = $one.raw }
		} | ForEach-Object { Assert $_.what $_.ok $_.raw }
	} else { Write-Output 'SKIP comparison in Godot: no Godot' }
} finally {
	if (-not $Keep) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Ignore }
}
Write-Output "$(if ($bad) { "$bad check(s) FAILED" } else { 'All passed' }), $([math]::Round($clock.Elapsed.TotalSeconds))s$(if ($Keep) { ", files in $root" })"
exit [int]($bad -gt 0)
