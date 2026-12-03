# 03: Cross-TENANT geo-replication (tenant A -> tenant B)
# TALKING POINT: "Different tenant? Entra can't follow you. SQL auth, same SID, and one ALTER statement."
# Follows the Microsoft docs procedure ("geodrsetup" login, dbmanager, same SID on both servers).
# Run AFTER the cross-sub demo is finished (06 -Target sub), so A is primary with no other secondary.
. "$PSScriptRoot/../config.ps1"

$geo = Get-GeoPassword
$open = Get-Links $SubA $RgA $SqlA
if ($open | Where-Object { $_.role -ne 'Primary' -or $_.partnerServer -ne $SqlC }) {
    throw "$SqlA still has other geo links ($(($open.partnerServer) -join ', ')). Run ./06_break_link.ps1 -Target sub first."
}

# 0. Target server in tenant B (same az CLI session)
Use-Sub $SubC
az group create --name $RgC --location $Location --tags $Tags.Split(' ') | Out-Null
if (-not (az sql server list --query "[?name=='$SqlC'].name" -o tsv)) {
    az sql server create --name $SqlC --resource-group $RgC --location $Location `
      --admin-user $SqlAdmin --admin-password (Get-Plain $global:SqlAdminPassword) --minimal-tls-version 1.2 | Out-Null
} else { Write-Host "$SqlC already exists (kept from a previous run)" -ForegroundColor DarkGray }
if (az sql db list --resource-group $RgC --server $SqlC --query "[?name=='$Db'].name" -o tsv) {
    throw "$SqlC/$Db already exists, so a replica can't be created onto it. Run ./00_reset.ps1 first."
}

# 1. "Whats my IP": the same client IP must be allowed on BOTH servers
Update-DemoFirewall
Write-Host "Target $SqlC ready in tenant B" -ForegroundColor Green

# 2. Create Login on Primary master, plus dbmanager. CREATE LOGIN must be alone in its batch, hence EXEC().
Invoke-DemoSql $SqlA "master" @"
IF NOT EXISTS (SELECT 1 FROM sys.sql_logins WHERE name = '$GeoLogin')
    EXEC('CREATE LOGIN [$GeoLogin] WITH PASSWORD = ''$geo''');
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = '$GeoLogin')
    CREATE USER [$GeoLogin] FOR LOGIN [$GeoLogin];
ALTER ROLE dbmanager ADD MEMBER [$GeoLogin];
"@

# 3. Grab the SID from Login
$sid = (Invoke-DemoSql $SqlA "master" "SELECT CONVERT(varchar(200), sid, 1) AS sid FROM sys.sql_logins WHERE name = '$GeoLogin'").sid
Write-Host "SID of $GeoLogin on primary: $sid" -ForegroundColor Yellow

# 4. Create User on the DB (db_owner on the primary database; it replicates with the data)
Invoke-DemoSql $SqlA $Db @"
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = '$GeoLogin')
    CREATE USER [$GeoLogin] FOR LOGIN [$GeoLogin];
ALTER ROLE db_owner ADD MEMBER [$GeoLogin];
"@

# 5. Create the Login on the Secondary with the SAME SID, plus dbmanager
Invoke-DemoSql $SqlC "master" @"
IF NOT EXISTS (SELECT 1 FROM sys.sql_logins WHERE name = '$GeoLogin')
    EXEC('CREATE LOGIN [$GeoLogin] WITH PASSWORD = ''$geo'', SID = $sid');
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = '$GeoLogin')
    CREATE USER [$GeoLogin] FOR LOGIN [$GeoLogin];
ALTER ROLE dbmanager ADD MEMBER [$GeoLogin];
"@

# 6. Run the ALTER statement for replication, as geodrsetup, in master on the PRIMARY.
# $t0 is kept as an ISO-8601 string (style 126) so it survives the trip through PowerShell in any locale.
$t0 = [string](Invoke-DemoSql $SqlA "master" "SELECT CONVERT(varchar(30), SYSUTCDATETIME(), 126) AS t").t
Write-Host "ALTER DATABASE [$Db] ADD SECONDARY ON SERVER [$SqlC] ..." -ForegroundColor Cyan
Invoke-DemoSql $SqlA "master" "ALTER DATABASE [$Db] ADD SECONDARY ON SERVER [$SqlC];" -User $GeoLogin -Password $geo

# 7. Watch the seeding (only operations started by step 6)
do {
    Start-Sleep -Seconds 15
    $op = Invoke-DemoSql $SqlA "master" @"
SELECT TOP 1 operation, state_desc, percent_complete, error_desc
FROM sys.dm_operation_status
WHERE major_resource_id = '$Db' AND start_time >= CONVERT(datetime2, '$t0', 126) AND operation LIKE '%COPY%'
ORDER BY start_time DESC
"@
    if (-not $op) { Write-Host "  waiting for the operation to register..."; continue }
    Write-Host ("  {0}  {1}  {2}%  {3}" -f $op.operation, $op.state_desc, $op.percent_complete, $op.error_desc)
} while (-not $op -or $op.state_desc -in @('PENDING', 'IN_PROGRESS'))
if ($op.state_desc -ne 'COMPLETED') { throw "Geo-secondary creation ended as $($op.state_desc): $($op.error_desc)" }

Invoke-DemoSql $SqlA $Db "SELECT partner_server, partner_database, replication_state_desc, role_desc, replication_lag_sec FROM sys.dm_geo_replication_link_status" |
    Format-Table -AutoSize
