# IBC RFx Opportunity Hub — Complete historical CSV import (prepared, not executed)

These scripts target the **existing deployed seven-table Azure SQL schema** in `ibc-sql-dev-db`. They do **not** recreate tables or modify the schema and **do not** require the old `011_load_sources_and_opportunities.sql` script.

## Files

- `import/CSV_COLUMNS_TEMPLATE.csv` — required column names for Mohan's revised consolidated file (15 physical extraction fields plus four ingestion metadata fields). `Due In` is computed by SQL and is not imported.
- `import/013_preflight_full_import.sql` — read-only shape/quality checks.
- `import/014_import_full_historical.sql` — transaction-protected historical load of **five** tables.
- `import/015_validate_full_import.sql` — read-only post-load validation and screen view checks.

## Required incoming data contract

The existing normalized extraction fields are: `Row_ID`, `Agency`, `Category`, `Deadline`, `Description`, `Division`, `Opportunity_URL`, `Source_Name`, `Notification_Type`, `Published_Date`, `RFx_Type`, `Solicitation_ID`, `Source_URL`, `Title`, `Updated_Date`. `Notification_Type` maps to `Opportunities.ProcurementType`. `Due In` is calculated in the existing view. **Confirm actual column names when the new file arrives.**

The **additional metadata required** for this historical loader is:

| CSV column | Requirement |
|---|---|
| `Extraction_Date` | Actual original business extraction date `YYYY-MM-DD` (NOT CSV upload date) |
| `Extraction_Started_At_UTC` | Actual run start ISO 8601 timestamp with `Z` or numeric offset |
| `Extraction_Completed_At_UTC` | Actual run completion ISO 8601 timestamp with `Z` or numeric offset |
| `Run_Status` | `Success`, `NoNewRecords`, or `Partial`; supplied from actual extraction run |

A run with **zero records** cannot be reconstructed from a row-only CSV; record it separately with real run metadata. Likewise failed runs should be loaded separately, not invented as successful runs. **Do not fabricate historical metadata** if Mohan only gives `Extraction_Date`.

### Date/time policy

- `Deadline` and `Updated_Date` must be ISO 8601 timestamps with an explicit timezone (e.g. `2026-12-20T15:00:00-05:00` or `2026-12-20T20:00:00Z`), or empty/NULL. Import converts them to UTC `DATETIME2(3)`.
- `Published_Date` may be `YYYY-MM-DD`, or a timezone-qualified timestamp, or empty/NULL. A date-only value is stored at midnight as a **publication calendar date**, not as a known timestamp.
- Date-only **deadline** values are rejected pending the approved cutoff-time policy; do not silently treat midnight as a real deadline.
- If source data remains unparseable, the import **stops before touching production tables**. Preserve originals in the CSV/staging table.

## Existing database relationship limitation

The database stores `OpportunityGroups.RunID` and groups are displayed by **source + ExtractDate**. This historical importer creates **one completed extraction run and group per source/date** and reuses an existing group on rerun. It **does not represent multiple runs of the same source on the same date**. If Mohan's export contains repeated runs per day or if future extraction retries must be tracked as distinct runs, the group/run relationship should be revised first.

The full loader expects **at most one row per `(Source_Name, Row_ID)` in each staging batch**. If a historical export includes the same opportunity on several extraction days, prepare **separate batches by day in chronological order**, using this importer on each batch. It associates reappearing opportunities with additional groups while retaining one master opportunity. Don't run the entire repeated-row dataset at once. The current 1,414-row CSV was previously observed to have unique Row IDs, but validate the new file.

For re-runs of an already imported source/day, the script retains the prior run and group and does not increment the original run counters. It may add newly found group memberships if they were absent. Ingestion of full real-time runs and their exact event-by-event counters needs a separate API/procedure with a stable external run ID.

`Source_Name + Row_ID` is a **provisional** master matching key. Mohan must confirm Row ID stability across future extraction cycles before this becomes the production ingestion contract.

## Steps in SSMS 22

1. Keep previous `dbo.RFxImportStaging_01` / `_02` tables intact. Create a **new** staging table `dbo.RFxImportStaging_03` for the final corrected CSV, using SSMS **Tasks → Import Flat File**. Preserve raw fields as `NVARCHAR(MAX)` and allow NULLs; include the four metadata columns listed above.
2. Confirm the table columns match `CSV_COLUMNS_TEMPLATE.csv` (the wizard may change spaces to underscores or retype dates). Do not run the importer until all expected column names exist.
3. Run `013_preflight_full_import.sql` and review errors/duplicates. The preflight SQL is read-only.
4. Confirm the import set is a **historical batch**, with one genuine source/date run, not fabricated metadata. Back up/restore-point the DEV database.
5. Run `014_import_full_historical.sql` **in SSMS with the correct database selected**. It writes five operational tables within a transaction and rolls back on error.
6. Run `015_validate_full_import.sql`. Verify review statuses and group memberships, not just total master counts.

## What is populated

| Table | Behavior |
|---|---|
| Sources | Insert missing source names |
| Opportunities | Insert or update by SourceID+SourceRowID; preserve ReviewStatus, pursuit fields and history |
| ExtractionRuns | Insert a real source/date historical run if the group is new |
| OpportunityGroups | Create Open groups for each new source/date; preserve any existing status |
| OpportunityGroupItems | Connect each staging opportunity to its historical group, without duplicate links |
| OpportunityReviews | **Not** populated by extraction; only genuine reviewer actions belong here |
| FieldMappings | **Not** populated; optional mapping configuration is unrelated to already-consolidated CSV |

## Reporting caveats

- The Home dashboard's **today** KPIs count activity dated **today in Eastern Time**, not every row backfilled from an older extraction date.
- `Opportunities.UpdatedDate` and `LastSeenAt` are different: the former is source website update time, the latter is the latest accepted extraction observation time.
- `FirstSeenAt` is based on the earliest included historical run's completion, not a guaranteed first-ever encounter if older data was omitted.
- `ExtractionRuns.NewRecords/UpdatedRecords` counts reflect changes caused by this import. For a backfill, they may **not equal actual original extraction metrics**. For authoritative historical daily KPIs, ingest Mohan's original per-run counts.
- `OpportunityGroups.GroupStatus` is initially `Open`. Automatic transitions remain an unapproved workflow change.
- `Opportunities.ReviewStatus` defaults to `TBD` and is never overwritten by extraction. `Pending` at opportunity level remains in the deployed schema, but Mano's later proposal is to keep Pending at group level only—final approval and a separate schema migration are required.
- `DueIn7Days` uses confirmed `Pursued` opportunities; this importer does not generate pursuit decisions.

**Not tested against Azure SQL.** SQL parsing, schema permissions, sample data, and all acceptance tests must be executed in DEV before use with production records.
