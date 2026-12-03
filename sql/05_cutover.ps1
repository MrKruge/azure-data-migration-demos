# 05: Cutover. Fail over with no data loss, prove the role changed, prove the last write arrived.
# TALKING POINT: "Check lag, fail over, verify the last write made it. Then the secondary is the new home."
# Usage:  ./05_cutover.ps1 -Target sub      (sub B, same tenant)
#         ./05_cutover.ps1 -Target tenant   (sub C, other tenant)
param([ValidateSet("sub", "tenant")][string]$Target = "sub")
. "$PSScriptRoot/../config.ps1"
Update-DemoFirewall

if ($Target -eq "sub") { $tSub = $SubB; $tRg = $RgB; $tSrv = $SqlB } else { $tSub = $SubC; $tRg = $RgC; $tSrv = $SqlC }

# 1. Lag check on the primary: refuse to fail over on drift or unknown (NULL) lag
$lag = Invoke-DemoSql $SqlA $Db "SELECT partner_server, replication_lag_sec FROM sys.dm_geo_replication_link_status WHERE partner_server = '$tSrv'"
if (-not $lag -or $lag.replication_lag_sec -is [DBNull] -or [int]$lag.replication_lag_sec -gt 5) {
    throw "Lag to $tSrv is '$($lag.replication_lag_sec)' sec. Not failing over."
}
Write-Host "Lag to $tSrv = $($lag.replication_lag_sec)s. Failing over (planned, no data loss)..." -ForegroundColor Cyan

# 2. Planned failover, run against the SECONDARY. Same tenant: CLI. Cross tenant: T-SQL in the secondary's master.
if ($Target -eq "sub") {
    Use-Sub $tSub
    az sql db replica set-primary --resource-group $tRg --server $tSrv --name $Db | Out-Null
} else {
    Invoke-DemoSql $tSrv "master" "ALTER DATABASE [$Db] FAILOVER;" -User $GeoLogin -Password (Get-GeoPassword)
}

# 3. Prove the role changed (a readable secondary would also answer a SELECT)
for ($i = 1; $i -le 10; $i++) {
    $role = (Invoke-DemoSql $tSrv $Db "SELECT TOP 1 role_desc FROM sys.dm_geo_replication_link_status").role_desc
    if ($role -eq 'PRIMARY') { break }
    Write-Host "  role on $tSrv is '$role', waiting..."; Start-Sleep -Seconds 10
}
if ($role -ne 'PRIMARY') { throw "$tSrv/$Db did not become PRIMARY (role '$role')." }

# 4. Prove the last write is on the new primary
Invoke-DemoSql $tSrv $Db "SELECT TOP 3 id, at, note FROM dbo.DemoHeartbeat ORDER BY id DESC" | Format-Table -AutoSize
Write-Host "$tSrv/$Db is now PRIMARY. Run ./06_break_link.ps1 -Target $Target when the demo is done." -ForegroundColor Green
