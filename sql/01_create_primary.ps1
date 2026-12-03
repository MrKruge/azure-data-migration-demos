# 01: Primary. Serverless Azure SQL with the AdventureWorksLT sample (tenant A, sub A)
# TALKING POINT: "Our 'old' database. It's serverless, so it costs nothing while we're not talking."
. "$PSScriptRoot/../config.ps1"
Use-Sub $SubA

az group create --name $RgA --location $Location --tags $Tags.Split(' ') | Out-Null

# SQL auth stays enabled on purpose: cross-tenant geo-replication needs it.
az sql server create --name $SqlA --resource-group $RgA --location $Location `
  --admin-user $SqlAdmin --admin-password (Get-Plain $global:SqlAdminPassword) `
  --minimal-tls-version 1.2 | Out-Null
Update-DemoFirewall

az sql db create --resource-group $RgA --server $SqlA --name $Db `
  --sample-name AdventureWorksLT @Serverless | Out-Null

$rows = Invoke-DemoSql $SqlA $Db "SELECT COUNT(*) AS customers FROM SalesLT.Customer"
Write-Host "Primary ready: $SqlA.database.windows.net / $Db  ($($rows.customers) customers, serverless, auto-pause 15 min)" -ForegroundColor Green
