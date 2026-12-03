# Azure Data Migration Demos

Hands-on, fully scripted demos for moving data in Azure **across subscriptions and across tenants**:

- **Azure SQL Database**: active geo-replication with a planned, no-data-loss failover. Uses **serverless**, so it costs next to nothing when idle.
- **Azure Storage**: AzCopy dry run, copy, sync and benchmark, plus an **84 GB** server-to-server migration of real public data.

These scripts accompany the talk **"Mastering Azure Data Migrations"** by Danny Kruge (Cloud Brew). The slide deck is in [`deck/`](deck/).

> Everything is PowerShell + Azure CLI + AzCopy. There are no portal clicks, and nothing is hard-coded to my subscriptions.

## What you'll see

| Demo | Scripts | What moves | Where |
|---|---|---|---|
| SQL, cross-subscription | `sql/01–02, 04–06` | AdventureWorksLT (serverless GP) | tenant A, sub A → sub B |
| SQL, cross-tenant | `sql/03–06` | the same database | tenant A → tenant B |
| AzCopy basics | `azcopy/01–08` | 20 small files | one subscription |
| AzCopy cross-tenant | `azcopy/09–10` | 20 files + a delta | tenant A → tenant B |
| **AzCopy at scale** | `azcopy/11` | **84 GB, 7,144 files** of [Azure Open Datasets](https://learn.microsoft.com/azure/open-datasets/) | public → tenant A |
| **AzCopy at scale, cross-tenant** | `azcopy/12` | the same 84 GB, then a 1-file delta | tenant A → tenant B |

### Measured results (Sweden Central, Dec 2026)

| | Result |
|---|---|
| SQL failover, cross-sub | **31 s**, no data loss |
| SQL failover, cross-tenant | **29.5 s**, no data loss |
| 84 GB open data → tenant A | **1.6 min**, 7.53 Gbit/s |
| 84 GB tenant A → tenant B | **1.3 min**, ~9.3 Gbit/s |
| Delta sync after changing 1 file | 7,145 files compared, **1 file / 50 bytes moved** |

Full timings: [`RESULTS.md`](RESULTS.md).

## Architecture

```
          Tenant A                                         Tenant B
 ┌────────────────────────────────────────┐      ┌──────────────────────────┐
 │ Sub A                  Sub B           │      │ Sub C                    │
 │ ┌──────────────┐  geo  ┌────────────┐  │      │ ┌──────────────────────┐ │
 │ │ sql-azmig-a  │──────▶│ sql-azmig-b│  │      │ │ sql-azmig-c          │ │
 │ │ MigrationDemo│ (CLI, │            │  │      │ │                      │ │
 │ └──────┬───────┘ Entra)└────────────┘  │      │ └──────────────────────┘ │
 │        └───── geo (SQL auth + same SID, T-SQL) ──────▶  ▲               │
 │                                        │      │                          │
 │ ┌───────────────┐   azcopy sync (SAS) ─┼──────┼──▶ ┌──────────────────┐ │
 │ │ stazmigsrc    │                      │      │    │ stazmigdst       │ │
 │ │ 84 GB opendata│◀── azcopy copy ── Azure Open Datasets (East US)      │ │
 │ └───────────────┘                      │      │    └──────────────────┘ │
 └────────────────────────────────────────┘      └──────────────────────────┘
           your laptop only sends commands; data goes storage-to-storage
```

## Prerequisites

- **Two Microsoft Entra tenants**: tenant A with **two subscriptions**, tenant B with **one**. You need Owner or Contributor on all three. A Visual Studio / MSDN subscription works fine as tenant B.
- PowerShell **7.3+**, Azure CLI, [AzCopy v10](https://learn.microsoft.com/azure/storage/common/storage-use-azcopy-v10)
- `Install-Module SqlServer -Scope CurrentUser` (v22+)
- A region that accepts new SQL servers. The default is `swedencentral`; on 2026-12-01, West Europe refused them.

## Setup (5 minutes)

```powershell
git clone https://github.com/MrKruge/azure-data-migration-demos
cd azure-data-migration-demos

cp config.local.example.ps1 config.local.ps1      # gitignored
# edit config.local.ps1: your two tenant IDs, three subscription IDs and a short unique suffix

az login --tenant <tenant A id>
az login --tenant <tenant B id>                    # same CLI session; add the second account
az account list --all -o table                     # all three subscriptions should show

. ./start.ps1                                       # checks everything and loads passwords
```

Passwords are never written to disk. You're prompted once per session, or, on macOS, they're read from the Keychain (see `start.ps1`). Avoid `'` in them.

Then follow **[RUNBOOK.md](RUNBOOK.md)** step by step.

## How the mechanisms differ

**Azure SQL, same tenant, different subscription.** One CLI call works: `az sql db replica create --partner-sub-id`. Entra ID works too.

**Azure SQL, different tenant.** Microsoft Entra authentication isn't supported for geo-replication across tenants, so it has to be **SQL authentication and T-SQL** ([docs](https://learn.microsoft.com/azure/azure-sql/database/active-geo-replication-configure-portal#cross-subscription-geo-replication)):

1. Add your client IP to the firewall on **both** servers.
2. In the primary's `master`, create a `geodrsetup` login. `CREATE LOGIN` must be alone in its batch, so the script wraps it in `EXEC`. Create a user for it in `dbmanager`.
3. In the primary database, make that user `db_owner`.
4. In the secondary's `master`, create **the same login with the same SID**, also in `dbmanager`.
5. Connected as `geodrsetup` to the primary's `master`, run `ALTER DATABASE [db] ADD SECONDARY ON SERVER [target]`.
6. Fail over with `ALTER DATABASE [db] FAILOVER` (on the secondary's `master`).
7. Unlink with `ALTER DATABASE [db] REMOVE SECONDARY ON SERVER [...]` (on the primary's `master`).

**AzCopy across tenants.** Entra authorization on both sides only works within one tenant. Across tenants, put a SAS on the URL. These scripts use **user delegation SAS**, which is signed by your Entra identity, so storage account keys stay disabled. Copies are server-to-server ([docs](https://learn.microsoft.com/azure/storage/common/storage-use-azcopy-blobs-copy)).

## Lessons from rehearsing

- **Geo-replication blocks serverless auto-pause** on both sides while a link exists. `06_break_link` unlinks and resets auto-pause to 15 minutes, because secondaries are created with the 60-minute default.
- **Only one secondary at a time** in this flow. If you fail over while a second link exists, the platform silently re-parents that second link.
- `az sql db replica list-links` keeps showing a deleted link for a few seconds. `sys.dm_geo_replication_link_status` is the source of truth.
- A replica can't be created onto an existing database. Run `sql/00_reset.ps1` between runs. It keeps the servers, so a re-run of `02` takes about 3 minutes instead of about 9.
- Data-plane roles (Storage Blob Data Contributor) take minutes to propagate. The scripts retry, and they create containers through the management plane.
- **Small files hide the real bottleneck.** In the 84 GB run, the larger datasets ramped higher (2.2 → 9.35 Gbit/s).

## Cost

| Item | Estimate (retail, Nov 2026) |
|---|---|
| Serverless GP Gen5, 0.5–1 vCore | ~$0.57 per vCore-hour while online; storage only while paused |
| A 2-hour SQL rehearsal | ~$2–3 |
| 84 GB from East US open data | ~$2 one-off egress |
| 84 GB × 2 accounts, Standard LRS hot | ~€4/month, or pennies if you tear down the same day |

When you're done: `sql/99_teardown.ps1`, `azcopy/10_cross_tenant_cleanup.ps1`, `azcopy/08_cleanup.ps1`. Each asks you to type `DELETE`. Everything lives in `rg-azmig-demo-*` resource groups, tagged `purpose=azure-migration-demo`.

## Related

- [AzureSQLMigration](https://github.com/MrKruge/AzureSQLMigration): an automated geo-replication migration script with permission migration, Key Vault integration and elastic pool retry.

## Licence

MIT. See [LICENSE](LICENSE). The slide deck in `deck/` is shared for reference; images in it belong to their respective owners.
