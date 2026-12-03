. "$PSScriptRoot/00_config.ps1"

# TALKING POINT: "This is the migration itself."
Write-Host "Starting full copy..." -ForegroundColor Cyan

& $azcopy copy $srcURL $dstURL --recursive
