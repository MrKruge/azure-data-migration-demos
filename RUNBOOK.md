# RUNBOOK: step by step

Each step lists what to type, what you should see, and how long it took in rehearsal (Sweden Central, Dec 2026).
`<suffix>` is the value you set in `config.local.ps1`.

A paused serverless database takes about a minute to wake on its first connection. The scripts retry and print `not available yet ... retrying`; just wait.

## 0. Open a session (every time)

```powershell
pwsh
cd azure-data-migration-demos
. ./start.ps1                 # leading dot! loads config + passwords, checks az/azcopy/SqlServer and both logins
cd sql
```

## 1. First run only: create the primary (~2 min)

| Type | You should see | Rehearsal |
|---|---|---|
| `./01_create_primary.ps1` | `Primary ready: sql-azmig-a-<suffix>... (847 customers, serverless, auto-pause 15 min)` | 2 min 03 s |

## 2. SQL: cross-subscription (~5 min, or ~11 the first time)

| # | Type | You should see | Rehearsal |
|---|---|---|---|
| 1 | `./02_cross_sub_replica.ps1` | a table: `Secondary  sql-azmig-b-<suffix>  Primary` | 9 min 26 s first run (creates server B), 3 min 10 s after |
| 2 | `./04_monitor_lag.ps1` | `replication_lag_sec : 0`, `drift_status : OK` | 13 s |
| 3 | `./05_cutover.ps1 -Target sub` | `Lag ... = 0s. Failing over`, the heartbeat rows, `... is now PRIMARY` | 31 s |
| 4 | `./06_break_link.ps1 -Target sub` | `Link removed and verified.` | 16 s |

## 3. SQL: cross-tenant (~4 min)

| # | Type | You should see | Rehearsal |
|---|---|---|---|
| 5 | `./03_cross_tenant_replica.ps1` | `SID of geodrsetup ...: 0x0106...`, `ALTER DATABASE ... ADD SECONDARY`, progress lines ending in `COMPLETED`, link in `CATCH_UP` | 1 min 27 s + ~1–2 min seeding |
| 6 | `./04_monitor_lag.ps1` | `partner_server : sql-azmig-c-<suffix>`, lag `0`, `OK` | 13 s |
| 7 | `./05_cutover.ps1 -Target tenant` | `sql-azmig-c-<suffix>/MigrationDemo is now PRIMARY` + all rows | 29.5 s |
| 8 | `./06_break_link.ps1 -Target tenant` | `Link removed and verified.` | 10 s |

## 4. Back to the start (to run it again)

```powershell
./00_reset.ps1                # lists what it deletes (only the B and C database copies; servers kept), type DELETE
```

Then go back to step 2. You don't need `01` again.

## 5. Storage: AzCopy

```powershell
cd ../azcopy

# basics, one subscription (account-key SAS, the classic way)
./01_create_storage.ps1
./02_stage_files.ps1; ./03_demo_dry_run.ps1; ./04_demo_full_copy.ps1; ./05_demo_sync.ps1
./06_demo_benchmark_default.ps1; ./07_demo_benchmark_2000.ps1

# across tenants and at scale (user delegation SAS, shared keys off)
./09_cross_tenant_copy.ps1                    # dry run -> copy -> delta sync, 20 files
./11_large_public_copy.ps1 -DryRunOnly        # what WOULD move from Azure Open Datasets
./11_large_public_copy.ps1                    # 84 GB, ~1.6 min; results in azcopy/results/
./11_large_public_copy.ps1 -Only fhv          # just ~9 GB, good for a live demo
./12_large_cross_tenant_sync.ps1              # 84 GB into tenant B, ~1.3 min
./12_large_cross_tenant_sync.ps1 -DeltaOnly   # change 1 file, sync: "Total Number of Copy Transfers: 1"
```

AzCopy overwrites by default, so re-running 11 is safe.

## If something goes wrong

| Message | Meaning / fix |
|---|---|
| `Missing config: ...` | Copy `config.local.example.ps1` to `config.local.ps1` and fill it in |
| `RegionDoesNotAllowProvisioning` | That region isn't taking new SQL servers. Set `$Location` in `config.local.ps1` (e.g. `swedencentral`, `francecentral`) |
| `already exists, so a replica can't be created onto it` | Run `./00_reset.ps1` first |
| `still has other geo links` (from 03) | Run `./06_break_link.ps1 -Target sub` first |
| `Lag ... Not failing over` | Lag unknown or > 5 s. Run `04` again, then retry `05` |
| `not available yet (attempt n), retrying` | A paused database is waking up. Wait |
| `... not ready yet ... role propagation` | A new Storage Blob Data Contributor role is still propagating. The script retries for up to 5 min |
| `Subscription ... not in this az login` (from start.ps1) | `az login --tenant <tenant id>` for that tenant, in the same CLI session |

## When you're done

```powershell
cd sql;       ./06_break_link.ps1 -Target sub; ./06_break_link.ps1 -Target tenant
              ./99_teardown.ps1                 # deletes rg-azmig-demo-a/b/c (type DELETE)
cd ../azcopy; ./10_cross_tenant_cleanup.ps1; ./08_cleanup.ps1
```
