# 11: LARGE migration, ~84 GB of real data (Microsoft Azure Open Datasets) into our own storage account.
# TALKING POINT: "This isn't my laptop's bandwidth. AzCopy tells Azure Storage to copy server-to-server:
#                 ~7,100 files, ~84 GB, and the venue Wi-Fi never sees a byte."
# Source: public, anonymous-read open data in East US (azureopendatastorage). Destination: sub A (tenant A).
# Logs every run to results/large_copy_<timestamp>.json so the slide uses measured numbers, not guesses.
#
# Usage:  ./11_large_public_copy.ps1               # full ~84 GB (rehearsal / the day before)
#         ./11_large_public_copy.ps1 -Only fhv     # one dataset (~9 GB) for the live stage run
param([ValidateSet("all", "yellow", "fhv", "green", "weather")][string]$Only = "all",
      [switch]$DryRunOnly)
. "$PSScriptRoot/../config.ps1"

$open = "https://azureopendatastorage.blob.core.windows.net"
$sets = [ordered]@{
    yellow  = @{ Src = "$open/nyctlc/yellow";             Dst = "nyctlc/yellow";  Size = "47.2 GB"; Files = 3520 }
    weather = @{ Src = "$open/isdweatherdatacontainer/ISDWeather"; Dst = "isdweather"; Size = "25.4 GB"; Files = 2006 }
    fhv     = @{ Src = "$open/nyctlc/fhv";                Dst = "nyctlc/fhv";     Size = "9.2 GB";  Files = 1136 }
    green   = @{ Src = "$open/nyctlc/green";              Dst = "nyctlc/green";   Size = "2.4 GB";  Files = 482 }
}
if ($Only -ne "all") { $sets = [ordered]@{ $Only = $sets[$Only] } }

# Destination account + container (reuses 09's helpers via the same names)
Use-Sub $SubA
az group create --name $RgA --location $Location --tags $Tags.Split(' ') | Out-Null
if (-not (az storage account list --query "[?name=='$StSrc'].name" -o tsv)) {
    az storage account create --name $StSrc --resource-group $RgA --location $Location `
      --sku Standard_LRS --kind StorageV2 --allow-shared-key-access false --min-tls-version TLS1_2 | Out-Null
}
az storage container-rm create --storage-account $StSrc --resource-group $RgA --name "opendata" | Out-Null
$me = az ad signed-in-user show --query id -o tsv
$id = az storage account show --name $StSrc --resource-group $RgA --query id -o tsv
if (-not (az role assignment list --assignee $me --scope $id --role "Storage Blob Data Contributor" --query "[0].id" -o tsv)) {
    az role assignment create --assignee $me --role "Storage Blob Data Contributor" --scope $id | Out-Null
}
$expiry = (Get-Date).ToUniversalTime().AddHours(8).ToString("yyyy-MM-ddTHH:mmZ")
$dstSas = Invoke-WithRetry -What "user delegation SAS for $StSrc" -Action {
    az storage container generate-sas --account-name $StSrc --name "opendata" --permissions racwl `
      --expiry $expiry --auth-mode login --as-user -o tsv
}
if (-not $dstSas) { throw "Empty SAS for $StSrc" }

$resultsDir = Join-Path $PSScriptRoot "results"; New-Item -ItemType Directory -Force -Path $resultsDir | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$results = @()

foreach ($name in $sets.Keys) {
    $s = $sets[$name]
    $dst = "https://$StSrc.blob.core.windows.net/opendata/$($s.Dst)`?$dstSas"
    Write-Host "`n=== $name  ($($s.Files) files, $($s.Size))  $($s.Src)" -ForegroundColor Cyan

    if ($DryRunOnly) { azcopy copy "$($s.Src)/*" $dst --recursive --dry-run | Select-Object -Last 5; continue }

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    # --output-type json gives a machine-readable final summary; we still show progress lines.
    $out = azcopy copy "$($s.Src)/*" $dst --recursive --output-type json 2>&1
    $sw.Stop()
    $end = $out | ForEach-Object { try { $_ | ConvertFrom-Json } catch { $null } } |
        Where-Object { $_.MessageType -eq 'EndOfJob' } | Select-Object -Last 1
    $sum = if ($end) { $end.MessageContent | ConvertFrom-Json } else { $null }

    $bytes = [double]($sum.TotalBytesTransferred)
    $secs = $sw.Elapsed.TotalSeconds
    $r = [ordered]@{
        dataset = $name; files = $sum.TransfersCompleted; failed = $sum.TransfersFailed; status = $sum.JobStatus
        gib = [math]::Round($bytes / 1GB, 2); minutes = [math]::Round($secs / 60, 2)
        gbit_per_s = if ($secs) { [math]::Round(($bytes * 8 / 1e9) / $secs, 2) } else { 0 }
    }
    $results += [pscustomobject]$r
    Write-Host ("  {0}: {1} files, {2} GiB in {3} min = {4} Gbit/s  [{5}]" -f $name, $r.files, $r.gib, $r.minutes, $r.gbit_per_s, $r.status) -ForegroundColor Green
}

if ($results) {
    $file = Join-Path $resultsDir "large_copy_$stamp.json"
    $results | ConvertTo-Json | Set-Content $file
    $tot = ($results | Measure-Object gib -Sum).Sum; $min = ($results | Measure-Object minutes -Sum).Sum
    Write-Host ("`nTOTAL {0:N1} GiB in {1:N1} min. Saved to {2}" -f $tot, $min, $file) -ForegroundColor Green
}
