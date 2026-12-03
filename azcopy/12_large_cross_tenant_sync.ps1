# 12: LARGE cross-tenant sync. The ~84 GB from 11 goes from tenant A into tenant B.
# TALKING POINT: "Now move the whole data lake to another tenant. SAS on both sides, still server-to-server.
#                 Then change one file and sync again: AzCopy only moves the delta."
# Usage:  ./12_large_cross_tenant_sync.ps1              # full sync (rehearsal)
#         ./12_large_cross_tenant_sync.ps1 -DeltaOnly   # stage: touch one file, sync, show 1 transfer
param([switch]$DeltaOnly)
. "$PSScriptRoot/../config.ps1"

$expiry = (Get-Date).ToUniversalTime().AddHours(8).ToString("yyyy-MM-ddTHH:mmZ")

# Source SAS (tenant A, read + list)
Use-Sub $SubA
$srcSas = Invoke-WithRetry -What "source SAS" -Action {
    az storage container generate-sas --account-name $StSrc --name "opendata" --permissions rl `
      --expiry $expiry --auth-mode login --as-user -o tsv
}

# Destination account + SAS (tenant B)
Use-Sub $SubC
az group create --name $RgC --location $Location --tags $Tags.Split(' ') | Out-Null
if (-not (az storage account list --query "[?name=='$StDst'].name" -o tsv)) {
    az storage account create --name $StDst --resource-group $RgC --location $Location `
      --sku Standard_LRS --kind StorageV2 --allow-shared-key-access false --min-tls-version TLS1_2 | Out-Null
}
az storage container-rm create --storage-account $StDst --resource-group $RgC --name "opendata" | Out-Null
$me = az ad signed-in-user show --query id -o tsv
$id = az storage account show --name $StDst --resource-group $RgC --query id -o tsv
if (-not (az role assignment list --assignee $me --scope $id --role "Storage Blob Data Contributor" --query "[0].id" -o tsv)) {
    az role assignment create --assignee $me --role "Storage Blob Data Contributor" --scope $id | Out-Null
}
$dstSas = Invoke-WithRetry -What "destination SAS" -Action {
    az storage container generate-sas --account-name $StDst --name "opendata" --permissions racwdl `
      --expiry $expiry --auth-mode login --as-user -o tsv
}
if (-not $srcSas -or -not $dstSas) { throw "Missing SAS token" }

$src = "https://$StSrc.blob.core.windows.net/opendata`?$srcSas"
$dst = "https://$StDst.blob.core.windows.net/opendata`?$dstSas"

if ($DeltaOnly) {
    Use-Sub $SubA
    $f = Join-Path ([System.IO.Path]::GetTempPath()) "changed_on_stage.txt"
    "changed live at $(Get-Date -Format o)" | Out-File $f
    az storage blob upload --file $f --container-name "opendata" --name "stage/changed_on_stage.txt" `
      --account-name $StSrc --auth-mode login --overwrite | Out-Null
    Write-Host "One file changed in tenant A. Syncing ~84 GB worth of listing; expect 1 transfer..." -ForegroundColor Cyan
}

$sw = [System.Diagnostics.Stopwatch]::StartNew()
azcopy sync $src $dst --recursive
$sw.Stop()
Write-Host ("`nSync finished in {0:N1} min." -f $sw.Elapsed.TotalMinutes) -ForegroundColor Green
