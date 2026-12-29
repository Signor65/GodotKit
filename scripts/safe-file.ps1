# Replaces a file that belongs to somebody, whole or not at all, and never over a change that came in between. Load it with a dot.

# Swapping would put a plain file in the place of a link, and leave the real one as it was. Says so, or nothing.
function Get-LinkTrouble([string]$File) { if ((Get-Item -LiteralPath $File -Force -ErrorAction Ignore).LinkType -eq 'SymbolicLink') { return "$File is a link. Change the file that it leads to by hand" } }

# $Old is what was read before (nothing if there was no file), $New what it becomes. Returns why it was not done, or nothing. In that case the file is as it was,
# or as somebody else has just written it. $BeforeSwap is for tests: it runs at the last moment before the new file takes the place of the old one.
function Set-FileSafely([string]$File, [byte[]]$Old, [byte[]]$New, [scriptblock]$BeforeSwap = $null) {
	$part = "$File.$([guid]::NewGuid().ToString('N')).part"; $kept = "$part.old"
	$changed = "$File was changed by something else at the same moment, and that change is kept. Run this again"
	if ($link = Get-LinkTrouble $File) { return $link }
	try {
		[void][IO.Directory]::CreateDirectory((Split-Path $File))
		$out = [IO.FileStream]::new($part, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
		try { $out.Write($New, 0, $New.Length); $out.Flush($true) } finally { $out.Dispose() }
		if ($BeforeSwap) { & $BeforeSwap }
		if ($null -eq $Old) { try { [IO.File]::Move($part, $File); return } catch [IO.IOException] { if (Test-Path -LiteralPath $File) { return $changed }; throw } }
		if (-not (Test-Path -LiteralPath $File)) { return $changed }
		# The swap keeps the old file under another name, so a change up to the very last moment shows, and can be put back
		[IO.File]::Replace($part, $File, $kept)
		if (-not [Linq.Enumerable]::SequenceEqual([IO.File]::ReadAllBytes($kept), $Old)) {
			try { [IO.File]::Replace($kept, $File, [NullString]::Value); return $changed }
			catch { return "$File was changed by something else at the same moment, and could not be put back. That version is in $kept" }
		}
		Remove-Item -LiteralPath $kept -Force -ErrorAction Ignore
	} catch {
		$why = $_.Exception.GetBaseException().Message
		# Replace can fail between its two steps, with the old file under its other name only
		if ((Test-Path -LiteralPath $kept) -and -not (Test-Path -LiteralPath $File)) { [IO.File]::Move($kept, $File) }
		return "$File could not be written, and is as it was: $why"
	} finally { Remove-Item -LiteralPath $part -Force -ErrorAction Ignore }
}
