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
