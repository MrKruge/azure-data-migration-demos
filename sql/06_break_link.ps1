# 06: Break the replication link. Serverless can auto-pause again, which stops the compute cost.
# TALKING POINT: "Migration done: drop the link. Both databases are now independent."
# Works before or after 05 (whichever side is primary) and verifies the link is really gone.
param([ValidateSet("sub", "tenant")][string]$Target = "sub")
. "$PSScriptRoot/../config.ps1"
Update-DemoFirewall

if ($Target -eq "sub") {
    $before = Get-Links $SubB $RgB $SqlB
    if (-not ($before | Where-Object partnerServer -eq $SqlA)) { Write-Host "No $SqlA <-> $SqlB link. Nothing to do."; return }
    Use-Sub $SubB
    az sql db replica delete-link --resource-group $RgB --server $SqlB --name $Db `
      --partner-server $SqlA --partner-resource-group $RgA --yes
    $left = Get-Links $SubB $RgB $SqlB | Where-Object partnerServer -eq $SqlA
} else {
    # Cross tenant: T-SQL in the CURRENT primary's master, naming the other server as the secondary.
    if (-not (az sql db list --subscription $SubC --resource-group $RgC --server $SqlC --query "[?name=='$Db'].name" -o tsv 2>$null)) {
        Write-Host "No $Db on $SqlC. Nothing to do."; return
    }
    $roleC = (Invoke-DemoSql $SqlC $Db "SELECT TOP 1 role_desc FROM sys.dm_geo_replication_link_status").role_desc
    if (-not $roleC) { Write-Host "No geo link on $SqlC. Nothing to do."; return }
    if ($roleC -eq 'PRIMARY') { $primary = $SqlC; $secondary = $SqlA } else { $primary = $SqlA; $secondary = $SqlC }
    Invoke-DemoSql $primary "master" "ALTER DATABASE [$Db] REMOVE SECONDARY ON SERVER [$secondary];" `
      -User $GeoLogin -Password (Get-GeoPassword)
    $left = Invoke-DemoSql $primary $Db "SELECT partner_server FROM sys.dm_geo_replication_link_status WHERE partner_server = '$secondary'"
}

if ($left) { throw "Link still present. Check: az sql db replica list-links" }

# A geo-secondary is created with the default 60 min auto-pause and keeps it after the link breaks.
# Bring every demo DB back to the 15 min in config so nothing idles at full price.
foreach ($t in @(@{Sub = $SubA; Rg = $RgA; Srv = $SqlA }, @{Sub = $SubB; Rg = $RgB; Srv = $SqlB }, @{Sub = $SubC; Rg = $RgC; Srv = $SqlC })) {
    if (az sql db list --subscription $t.Sub --resource-group $t.Rg --server $t.Srv --query "[?name=='$Db'].name" -o tsv 2>$null) {
        az sql db update --subscription $t.Sub --resource-group $t.Rg --server $t.Srv --name $Db --auto-pause-delay 15 | Out-Null
    }
}
Write-Host "Link removed and verified. Serverless databases can auto-pause again after 15 min idle." -ForegroundColor Green
