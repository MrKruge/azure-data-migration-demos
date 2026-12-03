. "$PSScriptRoot/00_config.ps1"

# TALKING POINT: "Let's validate before we touch anything — nothing moves here."
Write-Host "Running dry run..." -ForegroundColor Cyan

& $azcopy copy "$srcURL" "$dstURL" --recursive --dry-run
