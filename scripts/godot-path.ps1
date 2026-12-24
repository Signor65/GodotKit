# Finds the Godot console build: explicit path, then $env:GODOT, then C:\DevTools\Godot (newest), then PATH.
function Find-Godot([string]$Explicit) {
	foreach ($path in $Explicit, $env:GODOT) {
		if ($path) {
			if (Test-Path -LiteralPath $path -PathType Leaf) { return (Resolve-Path -LiteralPath $path).Path }
			return $null
		}
	}
	$local = Get-ChildItem 'C:\DevTools\Godot\Godot_v*_console.exe' -ErrorAction Ignore |
		Sort-Object { if ($_.Name -match '_v([\d.]+)') { [version]$Matches[1] } } -Descending |
		Select-Object -First 1
	if ($local) { return $local.FullName }
	$onPath = Get-Command godot -CommandType Application -ErrorAction Ignore | Select-Object -First 1
	if ($onPath) { return $onPath.Source }
	return $null
}

# The console build only starts the real one beside it. Where one process is better than two, that one is started directly.
function Get-DirectGodot([string]$Exe) {
	$direct = $Exe -replace '_console(?=\.exe$)', ''
	if ($Exe -and [IO.File]::Exists($direct)) { return $direct }
	return $Exe
}

# Which Godot code intelligence uses for a game: an explicit path, then the one that "intelligence.ps1 -Mode Setup -Godot" wrote down for this game on
# this PC, then as above. Setup, Doctor, Smoke and the bridge all ask here. A chosen one that is gone is a problem, not a reason to take another.
# $Game is its real path. Returns path, from and, without a path, problem.
function Resolve-Godot([string]$Explicit, [string]$Game) {
	if ($Explicit) {
		$path = Find-Godot $Explicit
		return [pscustomobject]@{ path = $path; from = '-Godot'; problem = $(if (-not $path) { "-Godot names $Explicit, which isn't there" }) }
	}
	$record = Join-Path $env:LOCALAPPDATA 'GodotKit\intelligence.json'
	$chosen = ''
	for ($try = 1; $Game -and [IO.File]::Exists($record); $try++) {
		try {
			$reader = New-Object IO.StreamReader (New-Object IO.FileStream $record, 'Open', 'Read', 'ReadWrite, Delete')
			try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
			if (-not $text) { throw 'it is empty' }
			$entry = (ConvertFrom-Json $text).projects.PSObject.Properties[$Game.ToLowerInvariant()]
			if ($entry) { $chosen = "$($entry.Value.godot)" }
			break
		} catch {
			if ($_.Exception.GetBaseException() -is [IO.IOException] -and $try -lt 20) { Start-Sleep -Milliseconds 50; continue }  # being replaced
			return [pscustomobject]@{ path = $null; from = 'chosen for this game'; problem = "$record can't be read, so whether a Godot was chosen for this game isn't known: $($_.Exception.Message)" }
		}
	}
	if ($chosen) {
		$path = Find-Godot $chosen
		$again = "intelligence.ps1 -Mode Setup -Project `"$Game`" -Feature gdscript -Godot"
		return [pscustomobject]@{ path = $path; from = 'chosen for this game'; problem = $(if (-not $path) { "The Godot chosen for this game, $chosen, isn't there any more. Choose another one: $again <path>. Or go back to the usual one: $again default" }) }
	}
	$path = Find-Godot ''
	$problem = if ($path) { } elseif ($env:GODOT) { "GODOT names $env:GODOT, which isn't there" } else { 'Godot not found. Set the GODOT environment variable to the console build' }
	return [pscustomobject]@{ path = $path; from = $(if ($env:GODOT) { 'GODOT' } else { 'found' }); problem = $problem }
}
