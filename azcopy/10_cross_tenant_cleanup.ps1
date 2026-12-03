# 10: Cleanup for the AzCopy demos (09, 11, 12). Deletes only the two demo storage accounts.
. "$PSScriptRoot/../config.ps1"
Write-Host "About to DELETE storage accounts $StSrc (sub $SubA) and $StDst (sub $SubC)" -ForegroundColor Yellow
if ((Read-Host "Type DELETE to continue") -ne "DELETE") { Write-Host "Cancelled."; return }
foreach ($s in @(@{Sub = $SubA; Rg = $RgA; St = $StSrc }, @{Sub = $SubC; Rg = $RgC; St = $StDst })) {
    if (az storage account list --subscription $s.Sub --query "[?name=='$($s.St)'].name" -o tsv) {
        az storage account delete --subscription $s.Sub --resource-group $s.Rg --name $s.St --yes
        Write-Host "Deleted $($s.St)"
    }
}
Write-Host "Storage accounts deleted. (Resource groups are removed by sql/99_teardown.ps1.)" -ForegroundColor Green
