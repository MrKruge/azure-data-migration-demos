. "$PSScriptRoot/00_config.ps1"

# Create dummy files of varying sizes to simulate a real dataset
Write-Host "Generating demo files..." -ForegroundColor Cyan
1..20 | ForEach-Object {
    $size = Get-Random -Minimum 1 -Maximum 50
    $content = "A" * ($size * 1024)
    $content | Out-File ".\demo_file_$_.txt"
}

# Upload to source container
Write-Host "Uploading to source container..." -ForegroundColor Cyan
az storage blob upload-batch `
  --source "." `
  --pattern "demo_file_*.txt" `
  --destination $srcContainer `
  --account-name $srcAcct

Write-Host "Done. 20 files staged in source container." -ForegroundColor Green
