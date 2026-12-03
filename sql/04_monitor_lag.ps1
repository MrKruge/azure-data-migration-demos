# 04: Monitor replication lag (the "Scripts Monitoring" slide, live)
# TALKING POINT: "Before you fail over: is the lag minimal? Don't guess, query."
. "$PSScriptRoot/../config.ps1"
Update-DemoFirewall

# Write a row first so there is something to replicate (05 checks it arrived)
Invoke-DemoSql $SqlA $Db @"
IF OBJECT_ID('dbo.DemoHeartbeat') IS NULL
    CREATE TABLE dbo.DemoHeartbeat (id int IDENTITY PRIMARY KEY, at datetime2 DEFAULT sysutcdatetime(), note nvarchar(100));
INSERT dbo.DemoHeartbeat (note) VALUES ('written on primary before cutover');
"@

Invoke-DemoSql $SqlA $Db @"
IF NOT EXISTS (SELECT 1 FROM sys.dm_geo_replication_link_status)
BEGIN
    SELECT 'NO REPLICATION LINKS FOUND' AS drift_status;
    THROW 50001, 'No geo-replication links found. Possible configuration or replication issue.', 1;
END
ELSE
BEGIN
    SELECT link_guid, partner_server, replication_state_desc, replication_lag_sec,
        CASE
            WHEN replication_lag_sec IS NULL THEN 'DRIFT OR ERROR (NULL LAG)'
            WHEN replication_lag_sec > 120   THEN 'DRIFT DETECTED'
            ELSE 'OK'
        END AS drift_status
    FROM sys.dm_geo_replication_link_status;
END
"@ | Format-List partner_server, replication_state_desc, replication_lag_sec, drift_status
