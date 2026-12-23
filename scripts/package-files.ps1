# Lists what is in an exported game: .apk, .aab and .zip, a .pck, or an .exe with the pack inside or beside it. Returns files (paths under res://) and
# settings (the text of project.binary, "" when it can't be read).
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Read-PackageFiles([string]$Path) {
	if ([IO.Path]::GetExtension($Path) -in '.apk', '.aab', '.zip') {
		$zip = [IO.Compression.ZipFile]::OpenRead($Path)
		try {
			# An APK and an AAB keep the game's files in assets; a zip from a desktop export holds the program and its pack
			$pack = @($zip.Entries | Where-Object { $_.FullName -match '\.(pck|exe)$' })
			$assets = @($zip.Entries | Where-Object { $_.FullName -match '^((base|assetPackInstallTime)/)?assets/.' })
			$files = @($assets | ForEach-Object { $_.FullName -replace '^((base|assetPackInstallTime)/)?assets/' })
			$settings = ''
			$binary = $assets | Where-Object { $_.FullName -match 'assets/project\.binary$' } | Select-Object -First 1
			if ($binary) { $to = [IO.MemoryStream]::new(); $from = $binary.Open(); $from.CopyTo($to); $from.Dispose(); $settings = [Text.Encoding]::UTF8.GetString($to.ToArray()) }
			foreach ($entry in $pack) {
				$copy = [IO.Path]::GetTempFileName()
				try {
					[IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $copy, $true)
					$inner = Read-Pack $copy
					if ($inner) { $files += $inner.files; $settings += $inner.settings }
				} finally { Remove-Item -LiteralPath $copy }
			}
			return [pscustomobject]@{ files = $files; settings = $settings }
		} finally { $zip.Dispose() }
	}
	$found = Read-Pack $Path
	$beside = [IO.Path]::ChangeExtension($Path, '.pck')
	if (-not $found -and $Path -like '*.exe' -and (Test-Path -LiteralPath $beside)) { $found = Read-Pack $beside }
	if (-not $found) { throw 'there is no Godot pack in it' }
	return $found
}

# Pack formats 2 to 4, as in core/io/file_access_pack.cpp
function Read-Pack([string]$Path) {
	$stream = [IO.File]::OpenRead($Path)
	$reader = [IO.BinaryReader]::new($stream)
	try {
		$magic = 0x43504447
		$start = 0
		if ($stream.Length -lt 100) { return }
		if ($reader.ReadUInt32() -ne $magic) {
			$stream.Position = $stream.Length - 12
			$size = $reader.ReadUInt64()
			if ($reader.ReadUInt32() -ne $magic) { return }
			$start = $stream.Length - 12 - $size
			$stream.Position = $start
			if ($reader.ReadUInt32() -ne $magic) { return }
		}
		$format = $reader.ReadUInt32()
		if ($format -lt 2 -or $format -gt 4) { throw "pack format $format is unknown to this script" }
		[void]$reader.ReadBytes(12)
		$flags = $reader.ReadUInt32()
		if ($flags -band 1) { throw 'its list of files is encrypted' }
		$base = $reader.ReadUInt64()
		if ($flags -band 2) { $base += $start }
		if ($format -ge 3) { $stream.Position = $start + $reader.ReadUInt64() } else { [void]$reader.ReadBytes(64) }
		$count = $reader.ReadUInt32()
		$files = [System.Collections.Generic.List[string]]::new()
		$settings = ''
		for ($i = 0; $i -lt $count; $i++) {
			$name = [Text.Encoding]::UTF8.GetString($reader.ReadBytes($reader.ReadUInt32())).TrimEnd([char]0) -replace '^res://'
			$offset = $reader.ReadUInt64(); $size = $reader.ReadUInt64()
			[void]$reader.ReadBytes(16)
			$own = $reader.ReadUInt32()
			$files.Add($name)
			if ($name -eq 'project.binary' -and -not ($own -band 1)) {
				$next = $stream.Position
				$stream.Position = $base + $offset
				$settings = [Text.Encoding]::UTF8.GetString($reader.ReadBytes($size))
				$stream.Position = $next
			}
		}
		return [pscustomobject]@{ files = $files; settings = $settings }
	} finally { $reader.Dispose() }
}
