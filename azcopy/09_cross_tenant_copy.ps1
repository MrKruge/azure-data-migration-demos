# 09: Cross-TENANT AzCopy, tenant A -> tenant B
# TALKING POINT: "Entra on both sides only works inside one tenant. Across tenants, SAS is the bridge,
#                 and the copy is still server-to-server: no bytes through my laptop."
# Uses short-lived USER DELEGATION SAS tokens (signed with your Entra identity, no account keys).
# Run the setup half well before the talk: data-plane roles can take a few minutes to propagate.
. "$PSScriptRoot/../config.ps1"

$expiry = (Get-Date).ToUniversalTime().AddHours(2).ToString("yyyy-MM-ddTHH:mmZ")

function New-DemoStorage([string]$Sub, [string]$Rg, [string]$Account, [string]$Container) {
    Use-Sub $Sub
    az group create --name $Rg --location $Location --tags $Tags.Split(' ') | Out-Null
    az storage account create --name $Account --resource-group $Rg --location $Location `
      --sku Standard_LRS --kind StorageV2 --allow-shared-key-access false --min-tls-version TLS1_2 | Out-Null
    # Management-plane container create: works immediately with Owner/Contributor, no data role needed.
    az storage container-rm create --storage-account $Account --resource-group $Rg --name $Container | Out-Null
    $me = az ad signed-in-user show --query id -o tsv
    $id = az storage account show --name $Account --resource-group $Rg --query id -o tsv
    $has = az role assignment list --assignee $me --scope $id --role "Storage Blob Data Contributor" --query "[0].id" -o tsv
    if (-not $has) { az role assignment create --assignee $me --role "Storage Blob Data Contributor" --scope $id | Out-Null }
}

function Get-UserSas([string]$Sub, [string]$Account, [string]$Container, [string]$Perms) {
    Use-Sub $Sub
    $sas = Invoke-WithRetry -What "user delegation SAS for $Account" -Action {
        az storage container generate-sas --account-name $Account --name $Container `
          --permissions $Perms --expiry $expiry --auth-mode login --as-user -o tsv
    }
    if (-not $sas) { throw "Empty SAS for $Account" }
    $sas
}

# --- Source side, tenant A ---
New-DemoStorage $SubA $RgA $StSrc $ContainerSrc
$stage = Join-Path ([System.IO.Path]::GetTempPath()) "azmig-stage"
New-Item -ItemType Directory -Force -Path $stage | Out-Null
1..20 | ForEach-Object { ("A" * ((Get-Random -Minimum 1 -Maximum 50) * 1024)) | Out-File (Join-Path $stage "demo_file_$_.txt") }
Invoke-WithRetry -What "upload to $StSrc" -Action {
    az storage blob upload-batch --source $stage --destination $ContainerSrc --account-name $StSrc --auth-mode login --overwrite | Out-Null
}
$srcSas = Get-UserSas $SubA $StSrc $ContainerSrc "rl"

# --- Destination side, tenant B (same CLI session) ---
New-DemoStorage $SubC $RgC $StDst $ContainerDst
$dstSas = Get-UserSas $SubC $StDst $ContainerDst "racwl"

$src = "https://$StSrc.blob.core.windows.net/$ContainerSrc`?$srcSas"
$dst = "https://$StDst.blob.core.windows.net/$ContainerDst`?$dstSas"

# --- The demo ---
Write-Host "`n1/3 dry run (nothing moves)" -ForegroundColor Cyan
azcopy copy $src $dst --recursive --dry-run
Write-Host "`n2/3 copy across tenants (server-to-server)" -ForegroundColor Cyan
azcopy copy $src $dst --recursive
Write-Host "`n3/3 add one file in tenant A, then sync only the delta" -ForegroundColor Cyan
Use-Sub $SubA
"new content from cross-tenant delta" | Out-File (Join-Path $stage "new_file.txt")
az storage blob upload --file (Join-Path $stage "new_file.txt") --container-name $ContainerSrc `
  --account-name $StSrc --auth-mode login --overwrite | Out-Null
azcopy sync $src $dst --recursive

Write-Host "`nDone. SAS tokens expire at $expiry UTC. Teardown: ./10_cross_tenant_cleanup.ps1" -ForegroundColor Green
