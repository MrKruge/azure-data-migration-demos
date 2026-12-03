. "$PSScriptRoot/00_config.ps1"

# TALKING POINT: "Only move what has changed — ideal for zero-downtime cutover."

# Add a new file to source to simulate new data arriving after initial copy
Write-Host "Adding new file to source to simulate delta..." -ForegroundColor Cyan
"new content from delta sync demo" | Out-File ".\new_file.txt"
az storage blob upload `
  --file ".\new_file.txt" `
  --container-name $srcContainer `
  --account-name $srcAcct

# Sync — only the new file transfers
Write-Host "Running sync (only delta will transfer)..." -ForegroundColor Cyan
& $azcopy sync $srcURL $dstURL --recursive
