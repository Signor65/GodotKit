# Finds blender.exe: explicit path, then $env:BLENDER_EXE, then PATH, then the usual install folders. A path that was given
# but doesn't exist is an error, not a reason to look further. Several installs in the usual folders are listed and none is
# chosen: they save files differently. Only asset.ps1, blender-api.ps1, intelligence.ps1 and doctor.ps1 use this file.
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

# Runs one of this kit's scripts in a Blender of its own: no window, factory settings, scripts inside files off, no network. Both users start it
# here, so what the API lookup finds is what the asset workflow gets. Needs bounded-process.ps1.
# $WorkDir isn't a folder that is deleted soon: a helper that the graphics driver starts inherits it, outlives Blender and keeps it from being deleted.
function Invoke-Blender([string]$Exe, [string]$Script, [string]$Argument, [int]$TimeoutSec, [string]$Log, [string]$WorkDir = [IO.Path]::GetTempPath()) {
	return Invoke-BoundedProcess $Exe @('--background', '--factory-startup', '--disable-autoexec', '--offline-mode', '--python-exit-code', '1', '--python', $Script, '--', $Argument) $TimeoutSec $Log $WorkDir
}

# The last error in Blender's output: message, and place, the last line of $Source that led to it. Without the lines from inside Blender and this kit.
function Get-BlenderError([string[]]$Text, [string]$Source = '') {
	$at = [array]::LastIndexOf($Text, 'Traceback (most recent call last):')
	$trace = @(if ($at -ge 0) { $Text[($at + 1)..($Text.Count - 1)] | Where-Object { $_.Trim() -and $_ -notmatch '^Error: script failed|^Blender ' } })
	$place = "$($trace | Where-Object { $_ -match 'File "(.+?)", line' -and $Source -and $Matches[1] -eq $Source } | Select-Object -Last 1)".Trim()
	return [pscustomobject]@{ message = @($trace | Where-Object { $_ -cmatch '^[\w.]+(Error|Exception|Interrupt|Exit)\b' } | Select-Object -Last 1); place = $place }
}
