# 00: Reset to a clean starting point for another run, without rebuilding the servers.
# Keeps: server A + its MigrationDemo (the "old" database), servers B and C, firewall rules, logins.
# Deletes: ONLY the MigrationDemo copies on B and C (a geo-replica can't be created onto an existing DB),
#          and any open geo links. Asks before deleting (use -Force only for unattended runs).
param([switch]$Force)
. "$PSScriptRoot/../config.ps1"
Update-DemoFirewall

# 1. No open links anywhere (break them the same way 06 does). Only ask servers that actually hold the DB.
foreach ($t in @(@{Sub = $SubB; Rg = $RgB; Srv = $SqlB }, @{Sub = $SubC; Rg = $RgC; Srv = $SqlC })) {
    if (-not (az sql db list --subscription $t.Sub --resource-group $t.Rg --server $t.Srv --query "[?name=='$Db'].name" -o tsv 2>$null)) { continue }
    $l = Invoke-DemoSql $t.Srv $Db "SELECT COUNT(*) AS n FROM sys.dm_geo_replication_link_status"
    if ($l.n -gt 0) { throw "$($t.Srv) still has a geo link. Run ./06_break_link.ps1 first." }
}

# 2. Delete the secondary copies on B and C
$toDelete = @(@{Sub = $SubB; Rg = $RgB; Srv = $SqlB }, @{Sub = $SubC; Rg = $RgC; Srv = $SqlC }) |
    Where-Object { az sql db list --subscription $_.Sub --resource-group $_.Rg --server $_.Srv --query "[?name=='$Db'].name" -o tsv 2>$null }
if ($toDelete) {
    Write-Host "About to DELETE the database copies (servers are kept):" -ForegroundColor Yellow
    $toDelete | ForEach-Object { Write-Host "  $($_.Srv)/$Db" }
    if (-not $Force -and (Read-Host "Type DELETE to continue") -ne "DELETE") { Write-Host "Cancelled."; return }
    foreach ($t in $toDelete) {
        az sql db delete --subscription $t.Sub --resource-group $t.Rg --server $t.Srv --name $Db --yes
        Write-Host "  deleted $($t.Srv)/$Db"
    }
}

# 3. Fresh marker so 05 visibly proves "the newest write made it"
Invoke-DemoSql $SqlA $Db "INSERT dbo.DemoHeartbeat (note) VALUES ('reset at ' + CONVERT(varchar(19), SYSUTCDATETIME(), 120))" | Out-Null
$n = (Invoke-DemoSql $SqlA $Db "SELECT COUNT(*) AS n FROM dbo.DemoHeartbeat").n
Write-Host "Ready: $SqlA/$Db is the only copy ($n heartbeat rows). Next: ./02_cross_sub_replica.ps1" -ForegroundColor Green
