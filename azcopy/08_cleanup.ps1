. "$PSScriptRoot/00_config.ps1"

Write-Host "Cleaning up the basic AzCopy demo: resource group $rg (sub $sub)" -ForegroundColor Yellow
if ((Read-Host "Type DELETE to continue") -ne "DELETE") { Write-Host "Cancelled."; return }

az group delete --subscription $sub --name $rg --yes

# Remove local demo files
Remove-Item "$PSScriptRoot/demo_file_*.txt" -ErrorAction SilentlyContinue
Remove-Item "$PSScriptRoot/new_file.txt"    -ErrorAction SilentlyContinue

Write-Host "Cleanup complete." -ForegroundColor Green
