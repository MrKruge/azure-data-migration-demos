# Config for the basic AzCopy flow (01-08). Dot-source this file in the other scripts.
# Uses the shared ../config.ps1 (your subscription + suffix), so names don't collide with anyone else's.
. "$PSScriptRoot/../config.ps1"

$rg       = "rg-azmig-demo-basic"
$location = $Location
$sub      = $SubA
$srcAcct  = "azmigbasicsrc$Suffix"
$dstAcct  = "azmigbasicdst$Suffix"
$srcContainer = "source-data"
$dstContainer = "dest-data"

az account set --subscription $sub

# azcopy: the local azcopy.exe on the Windows demo laptop, otherwise whatever is on PATH (brew on macOS)
$azcopy = if (Test-Path "$PSScriptRoot/azcopy.exe") { "$PSScriptRoot/azcopy.exe" } else { "azcopy" }

# Generate SAS tokens (valid 4 hours) once the accounts exist (01_create_storage.ps1 creates them).
# This basic flow uses ACCOUNT-KEY SAS, the classic way. 09/11/12 use USER DELEGATION SAS (Entra-signed,
# shared keys disabled), which is what you want in production.
# Check the group first: listing a missing group exits non-zero, which throws under $PSNativeCommandUseErrorActionPreference.
$haveAccounts = (az group exists --name $rg) -eq 'true' -and
  (az storage account list --resource-group $rg --query "length([?name=='$srcAcct' || name=='$dstAcct'])" -o tsv) -eq '2'
if (-not $haveAccounts) { Write-Host "Basic-flow storage ($srcAcct, $dstAcct in $rg) not created yet: run 01_create_storage.ps1 (SAS skipped)." -ForegroundColor Yellow; return }
$srcSAS = az storage account generate-sas `
  --account-name $srcAcct `
  --permissions rl `
  --resource-types co `
  --services b `
  --expiry ((Get-Date).AddHours(4).ToString("yyyy-MM-ddTHH:mmZ")) `
  --output tsv

$dstSAS = az storage account generate-sas `
  --account-name $dstAcct `
  --permissions rwlcd `
  --resource-types co `
  --services b `
  --expiry ((Get-Date).AddHours(4).ToString("yyyy-MM-ddTHH:mmZ")) `
  --output tsv

$srcURL = "https://$srcAcct.blob.core.windows.net/$srcContainer`?$srcSAS"
$dstURL = "https://$dstAcct.blob.core.windows.net/$dstContainer`?$dstSAS"

Write-Host "Config loaded. SAS tokens valid for 4 hours." -ForegroundColor Green
