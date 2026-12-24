# Starts scripts/gdscript-lsp.ps1 of the kit this plugin belongs to. An installed copy of the plugin holds only this folder, so the kit
# is then the marketplace's own clone, which Claude Code keeps in one place across updates.
#Requires -Version 7.5
$claude = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { "$HOME\.claude" }
$bridge = "$PSScriptRoot\..\..\scripts\gdscript-lsp.ps1", "$claude\plugins\marketplaces\godotkit\scripts\gdscript-lsp.ps1" | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $bridge) { [Console]::Error.WriteLine("GodotKit's scripts were not found beside this plugin or in $claude\plugins\marketplaces\godotkit."); exit 1 }
& $bridge
exit $LASTEXITCODE
