# 02: Cross-SUBSCRIPTION geo-replication (same tenant: sub A -> sub B)
# TALKING POINT: "Same tenant? Then it's one CLI call. Entra ID just works."
. "$PSScriptRoot/../config.ps1"

Use-Sub $SubB
az group create --name $RgB --location $Location --tags $Tags.Split(' ') | Out-Null
if (-not (az sql server list --query "[?name=='$SqlB'].name" -o tsv)) {
    az sql server create --name $SqlB --resource-group $RgB --location $Location `
      --admin-user $SqlAdmin --admin-password (Get-Plain $global:SqlAdminPassword) `
      --minimal-tls-version 1.2 | Out-Null
} else { Write-Host "$SqlB already exists (kept from a previous run)" -ForegroundColor DarkGray }
if (az sql db list --resource-group $RgB --server $SqlB --query "[?name=='$Db'].name" -o tsv) {
    throw "$SqlB/$Db already exists, so a replica can't be created onto it. Run ./00_reset.ps1 first."
}
Update-DemoFirewall

# The replica is created FROM the primary's subscription, pointing at the partner subscription.
Use-Sub $SubA
Write-Host "Creating geo-replica $SqlA/$Db -> $SqlB (sub $SubB)..." -ForegroundColor Cyan
az sql db replica create --resource-group $RgA --server $SqlA --name $Db `
  --partner-server $SqlB --partner-resource-group $RgB --partner-sub-id $SubB `
  --secondary-type Geo @ServerlessReplica | Out-Null

Get-Links $SubA $RgA $SqlA | Format-Table -AutoSize
