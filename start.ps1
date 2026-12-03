# start.ps1: run ONCE per PowerShell session, then run the numbered scripts one by one.
#   . ./start.ps1          <- note the leading dot: it keeps the passwords in this session
#
# Passwords: on macOS they are read from the login Keychain if you stored them there:
#   security add-generic-password -a "$USER" -s azmig-sql-admin  -w '<strong password>'
#   security add-generic-password -a "$USER" -s azmig-geodrsetup -w '<strong password>'
# Otherwise (Windows/Linux, or not stored) the scripts prompt once per session.
if ($IsMacOS) {
    foreach ($p in @(@{Var = 'SqlAdminPassword'; Item = 'azmig-sql-admin' }, @{Var = 'GeoPassword'; Item = 'azmig-geodrsetup' })) {
        $v = & security find-generic-password -a $env:USER -s $p.Item -w 2>$null
        if ($v) { Set-Variable -Scope Global -Name $p.Var -Value (ConvertTo-SecureString $v -AsPlainText -Force) }
    }
}

. "$PSScriptRoot/config.ps1"

# Both tenants must be reachable in this az CLI session
$subs = az account list --all --query "[].id" -o tsv
foreach ($s in @($SubA, $SubB, $SubC)) {
    if ($subs -notcontains $s) { Write-Warning "Subscription $s is not in this az login. Run: az login --tenant <tenant id>" }
}
foreach ($tool in 'az', 'azcopy') { if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { Write-Warning "$tool not on PATH" } }
if (-not (Get-Module -ListAvailable SqlServer)) { Write-Warning "Install-Module SqlServer -Scope CurrentUser" }

Write-Host "Session ready. Passwords loaded: $([bool]$global:SqlAdminPassword) / $([bool]$global:GeoPassword)" -ForegroundColor Green
Write-Host "Next: cd sql; ./01_create_primary.ps1   (see RUNBOOK.md)" -ForegroundColor Green
