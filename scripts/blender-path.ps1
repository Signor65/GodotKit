# Finds blender.exe: explicit path, then $env:BLENDER_EXE, then PATH, then the usual install folders. A path that was given
# but doesn't exist is an error, not a reason to look further. Several installs in the usual folders are listed and none is
# chosen: they save files differently. Only asset.ps1 uses this.
function Find-Blender([string]$Explicit, [string[]]$Folders = @("$env:ProgramFiles\Blender Foundation\Blender *", 'C:\DevTools\Blender*', "${env:ProgramFiles(x86)}\Steam\steamapps\common\Blender")) {
	foreach ($given in @{ path = $Explicit; from = '-Blender' }, @{ path = $env:BLENDER_EXE; from = 'BLENDER_EXE' }) {
		if (-not $given.path) { continue }
		if (Test-Path -LiteralPath $given.path -PathType Leaf) { return [pscustomobject]@{ path = (Resolve-Path -LiteralPath $given.path).ProviderPath; from = $given.from; problem = '' } }
		return [pscustomobject]@{ path = ''; from = $given.from; problem = "$($given.from) names $($given.path), which isn't there." }
	}
	$onPath = Get-Command blender.exe -CommandType Application -ErrorAction Ignore | Select-Object -First 1
	if ($onPath) { return [pscustomobject]@{ path = $onPath.Source; from = 'PATH'; problem = '' } }
	$found = @(Get-ChildItem -Path ($Folders | ForEach-Object { "$_\blender.exe" }) -ErrorAction Ignore | Select-Object -ExpandProperty FullName -Unique)
	if ($found.Count -eq 1) { return [pscustomobject]@{ path = $found[0]; from = 'the usual install folder'; problem = '' } }
	$problem = if ($found) { "several are installed: $($found -join ', '). Pass -Blender <path> or set BLENDER_EXE." } else { 'Blender not found. Pass -Blender <path to blender.exe> or set BLENDER_EXE. Only the asset workflow needs it.' }
	return [pscustomobject]@{ path = ''; from = ''; problem = $problem }
}
