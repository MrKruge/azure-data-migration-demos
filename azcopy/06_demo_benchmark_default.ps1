. "$PSScriptRoot/00_config.ps1"

# TALKING POINT: "Let's measure throughput — watch what happens with the default 100 files."
Write-Host "Running benchmark with 100 files (default)..." -ForegroundColor Cyan
Write-Host "Expect: ConcurrencyNotEnoughTimeToTune" -ForegroundColor Yellow

& $azcopy benchmark "$dstURL" `
  --file-count 100 `
  --size-per-file 1M

# Expected output:
# Main Result:
#   Code:   ConcurrencyNotEnoughTimeToTune
#   Desc:   Network bandwidth not measured because the test finished too soon
#   Reason: The job completed before AzCopy could find the maximum possible throughput.
#           Try benchmarking with more files — use --file-count set to at least 2000.
