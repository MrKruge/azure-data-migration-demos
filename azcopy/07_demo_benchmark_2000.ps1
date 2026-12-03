. "$PSScriptRoot/00_config.ps1"

# TALKING POINT: "Now with 2000 files, AzCopy has time to tune concurrency and measure real throughput."
Write-Host "Running upload benchmark with 2000 x 1 MB files..." -ForegroundColor Cyan
& $azcopy benchmark "$dstURL" `
  --file-count 2000 `
  --size-per-file 1M

# Larger files take file-size overhead out of the picture: AzCopy then reports the network itself.
Write-Host "Running upload benchmark with 200 x 32 MB files (network-bound)..." -ForegroundColor Cyan
& $azcopy benchmark "$dstURL" `
  --file-count 200 `
  --size-per-file 32M

# Rehearsal from a home laptop (2026): 2000 x 1 MB -> SmallFilesOrNetwork, 85 Mbit/s, 8 connections;
# 2000 x 32 MB -> NetworkIsBottleneck, 116 Mbit/s, 5 connections. Compare with 11/12 (server-to-server).
