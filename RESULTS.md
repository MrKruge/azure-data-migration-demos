# Rehearsal results, 2026-12-01 (Sweden Central)

All numbers were measured, not estimated. Tenant A had two subscriptions; tenant B had one.

## AzCopy
| Run | Files | Bytes | Time | Throughput |
|---|---|---|---|---|
| 11: Azure Open Datasets (East US) → tenant A | 7,144 | 84.10 GiB | 1.60 min | 7.53 Gbit/s avg (yellow 9.35, weather 7.94, fhv 5.14, green 2.20) |
| 12: tenant A → tenant B, user delegation SAS | 7,144 / 7,144, 0 failed | 90,292,088,308 B (84.09 GiB) | 1.30 min | ~9.3 Gbit/s |
| 12 -DeltaOnly: 1 file changed | 7,145 scanned at source, 7,144 at destination | 1 transfer, 50 B | 0.1 min (23 s incl. SAS setup) | |
| Home laptop benchmark (for contrast) | 2,000 × 32 MB | 67 GB | 76.9 min | 116 Mbit/s (NetworkIsBottleneck) |

## Azure SQL (serverless GP Gen5, AdventureWorksLT)
| Step | Result | Time |
|---|---|---|
| 01 create primary (server + sample DB) | 847 customers | 2 min 03 s |
| 02 cross-sub replica (incl. creating server B) | A Primary / B Secondary | 9 min 26 s |
| 02 again after `00_reset` (server B kept) | A Primary / B Secondary | 3 min 10 s |
| 04 lag check | CATCH_UP, lag 0 s, OK | 13 s |
| 05 cutover -Target sub | B PRIMARY, rows 2/2 | 31 s |
| 06 break link -Target sub | both READ_WRITE, 0 links | 16 s |
| 03 cross-tenant (server C + geodrsetup + SID + ALTER … ADD SECONDARY) | link SEEDING → CATCH_UP | 1 min 27 s + ~1–2 min seeding |
| 05 cutover -Target tenant (ALTER DATABASE FAILOVER) | C PRIMARY in tenant B, rows 3/3 | 29.5 s |
| 06 break link -Target tenant (REMOVE SECONDARY) | both READ_WRITE, 0 links | 10 s |

Seeding time scales with database size. AdventureWorksLT is tiny, so for real databases seed well ahead of the cutover window.

## Found during rehearsal (all fixed in these scripts)
- West Europe refused new SQL servers (`RegionDoesNotAllowProvisioning`), so the default region is Sweden Central.
- The 03 progress poll broke on a non-English locale datetime. The timestamp is now kept as an ISO-8601 string, and the poll filters on `'%COPY%'`.
- 04 lag columns were cut off in table view, so the output is now a list.
- 11 printed a blank TOTAL line; results are now stored as objects.
- `az sql db replica list-links` shows a deleted link for a few seconds. The DMV is the source of truth.
- Geo-secondaries are created with the default 60 min auto-pause and keep it after the link breaks, so 06 resets every demo DB to 15 min.
- A replica can't be created onto an existing database, so `00_reset` removes the copies between runs.
