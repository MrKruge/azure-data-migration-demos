# 99: Teardown. Delete every resource group this demo created (A, B and C).
# Deletes ONLY the three demo resource groups named in config.ps1, after confirmation.
# Run 06 for any open links first; this script refuses to continue while links remain.
. "$PSScriptRoot/../config.ps1"

foreach ($s in @(@{Sub = $SubA; Rg = $RgA; Srv = $SqlA }, @{Sub = $SubB; Rg = $RgB; Srv = $SqlB }, @{Sub = $SubC; Rg = $RgC; Srv = $SqlC })) {
    if (az sql server list --subscription $s.Sub --query "[?name=='$($s.Srv)'].name" -o tsv) {
        $l = Get-Links $s.Sub $s.Rg $s.Srv
        if ($l) { throw "$($s.Srv) still has geo links to $(($l.partnerServer) -join ', '). Run ./06_break_link.ps1 first." }
    }
}

$targets = @(@{Sub = $SubA; Rg = $RgA }, @{Sub = $SubB; Rg = $RgB }, @{Sub = $SubC; Rg = $RgC }) |
    Where-Object { (az group exists --subscription $_.Sub --name $_.Rg) -eq 'true' }
if (-not $targets) { Write-Host "No demo resource groups left."; return }

Write-Host "About to DELETE:" -ForegroundColor Yellow
$targets | ForEach-Object { Write-Host "  $($_.Rg)  (sub $($_.Sub))" }
if ((Read-Host "Type DELETE to continue") -ne "DELETE") { Write-Host "Cancelled."; return }

foreach ($t in $targets) {
    Write-Host "Deleting $($t.Rg) ..." -ForegroundColor Cyan
    az group delete --subscription $t.Sub --name $t.Rg --yes
}
Write-Host "All demo resource groups deleted." -ForegroundColor Green
