# Shared config for every demo. Dot-source it:  . "$PSScriptRoot/../config.ps1"
#
# Three places, two tenants:
#   SubA (tenant A)  -> primary SQL server + AzCopy source
#   SubB (tenant A)  -> cross-SUBSCRIPTION target
#   SubC (tenant B)  -> cross-TENANT target
#
# Fill in YOUR values in config.local.ps1 (copy config.local.example.ps1; it is gitignored),
# or set the AZMIG_* environment variables. Log in to both tenants in the same az CLI session.

# Stop on the first failure, including a non-zero exit code from az / azcopy (PowerShell 7.3+).
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$TenantA = $env:AZMIG_TENANT_A    # tenant A id
$SubA    = $env:AZMIG_SUB_A       # tenant A: primary
$SubB    = $env:AZMIG_SUB_B       # tenant A: cross-subscription target
$TenantB = $env:AZMIG_TENANT_B    # tenant B id
$SubC    = $env:AZMIG_SUB_C       # tenant B: cross-tenant target
$Suffix  = $env:AZMIG_SUFFIX      # 3-8 lowercase letters/digits: keeps global names unique
# Any region that accepts new SQL servers and serverless (West Europe refused new servers on 2026-12-01).
$Location = if ($env:AZMIG_LOCATION) { $env:AZMIG_LOCATION } else { "swedencentral" }

# Local overrides (gitignored): set the values above in config.local.ps1
if (Test-Path "$PSScriptRoot/config.local.ps1") { . "$PSScriptRoot/config.local.ps1" }

$missing = @('TenantA', 'SubA', 'SubB', 'TenantB', 'SubC', 'Suffix') | Where-Object { -not (Get-Variable $_ -ValueOnly) }
if ($missing) { throw "Missing config: $($missing -join ', '). Copy config.local.example.ps1 to config.local.ps1 and fill it in." }
if ($Suffix -notmatch '^[a-z0-9]{3,8}$') { throw "Suffix must be 3-8 lowercase letters/digits (storage account name rules)." }

$Tags      = "purpose=azure-migration-demo"

# --- Azure SQL -------------------------------------------------------------
$RgA = "rg-azmig-demo-a"; $RgB = "rg-azmig-demo-b"; $RgC = "rg-azmig-demo-c"
$SqlA = "sql-azmig-a-$Suffix"          # primary             (SubA)
$SqlB = "sql-azmig-b-$Suffix"          # cross-sub target    (SubB)
$SqlC = "sql-azmig-c-$Suffix"          # cross-tenant target (SubC)
$Db   = "MigrationDemo"                 # AdventureWorksLT sample
$SqlAdmin = "azmigadmin"

# Serverless GP Gen5: billed per second, pauses after 15 min idle.
# Geo-replication blocks auto-pause while a link exists, so break links right after the demo.
$Serverless = @("--edition", "GeneralPurpose", "--family", "Gen5", "--compute-model", "Serverless",
                "--capacity", "1", "--min-capacity", "0.5", "--auto-pause-delay", "15",
                "--backup-storage-redundancy", "Local")
# `az sql db replica create` has no --edition: the tier is inherited from the primary.
$ServerlessReplica = $Serverless | Select-Object -Skip 2

# Login used only for the cross-tenant geo-replication setup (Microsoft docs: "geodrsetup").
$GeoLogin = "geodrsetup"

# Passwords are prompted once per PowerShell session (global scope) and never written to disk.
# Non-interactive runs can pass them via AZMIG_SQL_ADMIN_PASSWORD / AZMIG_GEO_PASSWORD instead.
# Avoid single quotes in them: they end up inside T-SQL string literals.
if (-not $global:SqlAdminPassword -and $env:AZMIG_SQL_ADMIN_PASSWORD) {
    $global:SqlAdminPassword = ConvertTo-SecureString $env:AZMIG_SQL_ADMIN_PASSWORD -AsPlainText -Force
}
if (-not $global:GeoPassword -and $env:AZMIG_GEO_PASSWORD) {
    $global:GeoPassword = ConvertTo-SecureString $env:AZMIG_GEO_PASSWORD -AsPlainText -Force
}
function Get-Plain([securestring]$s) { [System.Net.NetworkCredential]::new("", $s).Password }
# Prompted only when a SQL script needs it, so the AzCopy flows never ask.
# Whatever you type becomes the password: it is reset on every demo SQL server that already exists,
# so you never have to remember the one from a previous session.
function Get-SqlAdminPassword {
    if (-not $global:SqlAdminPassword) {
        $new = Read-Host "SQL admin password for $SqlAdmin (servers A/B/C; existing servers are reset to it)" -AsSecureString
        try { Set-DemoSqlAdminPassword (Get-Plain $new) }
        catch { throw "Could not set the SQL admin password (Azure needs 8+ chars from 3 of: upper, lower, digit, symbol): $_" }
        $global:SqlAdminPassword = $new
    }
    Get-Plain $global:SqlAdminPassword
}

function Set-DemoSqlAdminPassword([string]$Password) {
    foreach ($t in @(@{Sub = $SubA; Rg = $RgA; Srv = $SqlA }, @{Sub = $SubB; Rg = $RgB; Srv = $SqlB },
                     @{Sub = $SubC; Rg = $RgC; Srv = $SqlC })) {
        $exists = az sql server list --subscription $t.Sub --query "[?name=='$($t.Srv)'].name" -o tsv
        if ($exists) {
            Write-Host "  Setting $SqlAdmin password on $($t.Srv)..." -ForegroundColor DarkGray
            az sql server update --subscription $t.Sub --resource-group $t.Rg --name $t.Srv `
              --admin-password $Password | Out-Null
        }
    }
}
function Get-GeoPassword {
    if (-not $global:GeoPassword) {
        $global:GeoPassword = Read-Host "Password for the $GeoLogin login (cross-tenant only)" -AsSecureString
    }
    Get-Plain $global:GeoPassword
}

# --- AzCopy ----------------------------------------------------------------
$StSrc = "stazmigsrc$Suffix"            # source                    (SubA)
$StDst = "stazmigdst$Suffix"            # cross-tenant destination  (SubC)
$ContainerSrc = "source-data"
$ContainerDst = "dest-data"

# --- helpers ---------------------------------------------------------------
function Use-Sub([string]$sub) {
    az account set --subscription $sub | Out-Null
}

function Get-MyIp { (Invoke-RestMethod -Uri "https://api.ipify.org").Trim() }

# Your IP changes between home and the venue: refresh the firewall rule on every demo server that exists.
function Update-DemoFirewall {
    $ip = Get-MyIp
    foreach ($t in @(@{Sub = $SubA; Rg = $RgA; Srv = $SqlA }, @{Sub = $SubB; Rg = $RgB; Srv = $SqlB },
                     @{Sub = $SubC; Rg = $RgC; Srv = $SqlC })) {
        $exists = az sql server list --subscription $t.Sub --query "[?name=='$($t.Srv)'].name" -o tsv
        if ($exists) {
            az sql server firewall-rule create --subscription $t.Sub --resource-group $t.Rg --server $t.Srv `
              --name "demo-laptop" --start-ip-address $ip --end-ip-address $ip | Out-Null
        }
    }
    Write-Host "Firewall rule 'demo-laptop' = $ip on every demo SQL server" -ForegroundColor DarkGray
}

# Invoke-Sqlcmd with SQL auth, TLS, and retry on 40613 (a paused serverless DB resuming) and
# the short unavailability window during a geo-failover.
function Invoke-DemoSql {
    param([string]$Server, [string]$Database, [string]$Query,
          [string]$User = $SqlAdmin, [string]$Password = (Get-SqlAdminPassword), [int]$Retries = 6)
    Import-Module SqlServer -ErrorAction Stop
    for ($i = 1; ; $i++) {
        try {
            return Invoke-Sqlcmd -ServerInstance "$Server.database.windows.net" -Database $Database `
                -Username $User -Password $Password -Query $Query -Encrypt Mandatory -QueryTimeout 600
        } catch {
            if ($i -ge $Retries -or $_.Exception.Message -notmatch '40613|not currently available|transport-level|timeout') { throw }
            Write-Host "  $Server/$Database not available yet (attempt $i), retrying in 15s..." -ForegroundColor DarkYellow
            Start-Sleep -Seconds 15
        }
    }
}

# Retry a scriptblock: covers RBAC data-plane propagation (403 AuthorizationPermissionMismatch for a few minutes).
function Invoke-WithRetry([scriptblock]$Action, [string]$What, [int]$Tries = 20, [int]$Delay = 15) {
    for ($i = 1; ; $i++) {
        try { return & $Action } catch {
            if ($i -ge $Tries) { throw }
            Write-Host "  $What not ready yet (attempt $i/$Tries), waiting ${Delay}s for role propagation..." -ForegroundColor DarkYellow
            Start-Sleep -Seconds $Delay
        }
    }
}

# True if $Db exists on that server. Checks the server first: listing databases on a missing server or
# resource group exits non-zero, which throws here ($PSNativeCommandUseErrorActionPreference; 2>$null doesn't help).
function Test-DemoDb([string]$Sub, [string]$Rg, [string]$Srv) {
    if (-not (az sql server list --subscription $Sub --query "[?name=='$Srv'].name" -o tsv)) { return $false }
    [bool](az sql db list --subscription $Sub --resource-group $Rg --server $Srv --query "[?name=='$Db'].name" -o tsv)
}

# Geo-replication links of $Db on one server, as seen by ARM (none if the server or database doesn't exist).
function Get-Links([string]$Sub, [string]$Rg, [string]$Srv) {
    if (-not (Test-DemoDb $Sub $Rg $Srv)) { return }
    az sql db replica list-links --subscription $Sub --resource-group $Rg --server $Srv --name $Db `
      --query "[].{partnerServer:partnerServer, role:role, partnerRole:partnerRole}" -o json | ConvertFrom-Json
}

Write-Host "Config loaded: A=$SqlA  B=$SqlB  C=$SqlC  region=$Location" -ForegroundColor Green
