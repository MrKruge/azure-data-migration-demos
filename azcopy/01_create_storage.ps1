. "$PSScriptRoot/00_config.ps1"

az group create --name $rg --location $location --tags $Tags.Split(' ') | Out-Null

# Source storage (simulates "on-prem" or old environment)
az storage account create `
  --name $srcAcct `
  --resource-group $rg `
  --location $location `
  --sku Standard_LRS `
  --kind StorageV2 | Out-Null

# Destination storage (simulates Azure target)
az storage account create `
  --name $dstAcct `
  --resource-group $rg `
  --location $location `
  --sku Standard_LRS `
  --kind StorageV2 | Out-Null

# Create containers (management plane: works without storage keys or data roles)
az storage container-rm create --storage-account $srcAcct --resource-group $rg --name $srcContainer | Out-Null
az storage container-rm create --storage-account $dstAcct --resource-group $rg --name $dstContainer | Out-Null

Write-Host "Storage accounts and containers created. Next: ./02_stage_files.ps1 (each script builds its own SAS tokens)" -ForegroundColor Green
