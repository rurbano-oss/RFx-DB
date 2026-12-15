# IBC RFx Opportunity Hub — Azure SQL Database

**Scope:** Initial deployment of the RFx Opportunity Hub schema for a *new, empty development database*. These are the first-install scripts, not migrations. The database is not confirmed as empty or deployed, and the SQL scripts have **not** been executed against Azure SQL.

## Deployment order

Run these files in the indicated order while connected to the **target database** (`ibc-sql-dev-db` only after access and target confirmation):

| Order | File | Creates |
|---:|---|---|
| 1 | `schema/001_create_tables.sql` | Seven tables, defaults, primary/foreign keys and check constraints |
| 2 | `indexes/002_create_indexes.sql` | Ten nonclustered indexes |
| 3 | `views/003_create_views.sql` | `vwOpportunityGroups`, `vwOpportunityCatalog`, `vwDashboardSummary` |
| 4 | `procedures/004_pagination.sql` | Two paginated read procedures for Source Register and Opportunity Review |
| 5 | `procedures/005_review_workflow.sql` | Transactional screening save procedure and review-history insertion |
| 6 | `validation/006_validate_relationships.sql` | Source consistency checks |
| 7 | `validation/007_validate_timezones.sql` | Eastern Time conversion/boundary checks |
| 8 | `validation/008_validate_database.sql` | Object, KPI, duplication and empty-page checks |
| 9 | `validation/009_validate_ui.sql` | Screen A/B/C query checks |

### Operational precautions

1. Inspect the database before execution: `SELECT name,type_desc FROM sys.objects WHERE type IN ('U','V','P') ORDER BY type,name;`.
2. Do **not** execute `001_create_tables.sql` against a database that already has these objects or data. If objects already exist, produce a migration based on the actual database state instead.
3. Configure the Azure SQL firewall, authentication, and appropriate DDL permissions before deployment. Restrict runtime identities to the least privilege required.
4. Run the files one at a time and verify each result. The `GO` batch separators are supported by common SQL editing tools such as the Azure query editor and VS Code SQL extension, but are not raw T-SQL sent through arbitrary drivers.
5. Start with test/sample records. The extraction team still needs to implement the upstream 64-to-16 field mapping, duplicate matching, and run result logging.

## Entity model

- **Sources** — procurement source directory, referenced by opportunities and extraction runs.
- **ExtractionRuns** — one extractor execution per source, with success/partial/failure metrics and error summary.
- **OpportunityGroups** — source group and Eastern extraction date, linked to an extraction run.
- **Opportunities** — master/current RFx details and current screening/pursuit classification.
- **OpportunityGroupItems** — many-to-many membership between groups and master opportunities.
- **OpportunityReviews** — chronological review decision/comment history; latest note is obtained from most recent review, not duplicated on Opportunities.
- **FieldMappings** — optional mapping configuration; does not execute source-field transformation.

**Logical relationships:** `Sources (1)→(N) ExtractionRuns`, `Sources (1)→(N) Opportunities`, `ExtractionRuns (1)→(N) OpportunityGroups`, `OpportunityGroups (1)→(N) OpportunityGroupItems`, `Opportunities (1)→(N) OpportunityGroupItems`, `Opportunities (1)→(N) OpportunityReviews`. `Sources (1)→(N) FieldMappings` is optional because the mapping SourceID can be null.

## Standardized output (16 fields)

The catalog view returns 16 logical fields from multiple physical locations:

| User-facing field | Source/SQL output | Data type (physical or calculated) |
|---|---|---|
| Row ID | `Opportunities.SourceRowID` | `NVARCHAR(100)` |
| Agency | `Opportunities.Agency` | `NVARCHAR(300)` |
| Solicitation ID | `Opportunities.SolicitationID` | `NVARCHAR(255)` |
| Title | `Opportunities.Title` | `NVARCHAR(1000)` |
| Description | `Opportunities.Description` | `NVARCHAR(MAX)` |
| Category | `Opportunities.Category` | `NVARCHAR(255)` |
| Division | `Opportunities.Division` | `NVARCHAR(255)` |
| Procurement Type | `Opportunities.ProcurementType` | `NVARCHAR(150)` |
| RFx Type | `Opportunities.RFxType` | `NVARCHAR(100)` |
| Due in | `vwOpportunityCatalog.DueInDays` | calculated `INT` |
| Published Date | `Opportunities.PublishedDate` | `DATETIME2(3)` |
| Deadline | `Opportunities.Deadline` | `DATETIME2(3)` |
| Opportunity URL | `Opportunities.OpportunityURL` | `NVARCHAR(2048)` |
| Updated Date | `Opportunities.UpdatedDate` | `DATETIME2(3)` |
| Source Name | `Sources.SourceName` via `SourceID` | `NVARCHAR(150)` |
| Source URL | `Sources.SourceURL` via `SourceID` | `NVARCHAR(2048)` |

## Status vocabularies

| Entity/workflow | Permitted values | Meaning |
|---|---|---|
| `Opportunities.ReviewStatus` | `TBD`, `Pending`, `Analyze`, `Skip` | Current opportunity screening |
| `Opportunities.AnalysisStatus` | `NotStarted`, `InProgress`, `Completed` | Follow-up analysis |
| `Opportunities.PursuitStatus` | `NotPursued`, `Pursued` | Separate post-screening business confirmation |
| `OpportunityGroups.GroupStatus` | `Open`, `In Progress`, `Pending`, `Closed` | Source-group work status; not automatically changed by the supplied procedures |
| `ExtractionRuns.RunStatus` | `Running`, `Success`, `NoNewRecords`, `Partial`, `Failed` | Extraction run result |

**Approval caveat:** Opportunity-level `Pending` and the confirmed-pursuit workflow are proposed based on the oversight material, not confirmed as final policies. Do not treat SQL support for a state as sign-off on the workflow.

## Views and procedures

- `vwOpportunityGroups`: one row per group, `OpportunityCount`, `TotalOpportunities`, `ReviewedCount`, `PendingCount`, `ReviewProgress`, stored `GroupStatus` and run metadata. Group progress is calculated using the **current** master opportunity state, not a historical frozen snapshot.
- `vwOpportunityCatalog`: the 16-field catalog output plus review/pursuit data and the latest comment from `OpportunityReviews`. `DueInDays` uses Eastern calendar days and assumes UTC deadline storage.
- `vwDashboardSummary`: global opportunity totals, screening buckets, pursued due in seven days, daily run/group metrics, and group status totals. The Home page must distinguish **today's** extraction metrics from **overall** screening metrics.
- `usp_GetOpportunityGroupsPaged`: filtered group pages and a metadata row when the result/page is empty.
- `usp_GetOpportunityCatalogPaged`: filtered group opportunity pages, using Eastern-calendar deadline dates converted to UTC query boundaries.
- `usp_SaveOpportunityReview`: updates the current `ReviewStatus` and appends status/comment history inside one transaction. `@GroupID` is optional context and is validated against `OpportunityGroupItems`; it does not change the group status.

## Today metrics — working definitions

- `SourcesReceivedToday`: distinct sources in groups with accepted outcomes (Success, NoNewRecords, Partial) for today's Eastern ExtractDate.
- `OpportunitiesReceivedToday`: opportunity group-membership rows in those groups, **not distinct lifetime master opportunities**.
- `NewOpportunitiesToday`, `UpdatedOpportunitiesToday`: sums of the corresponding per-run counters for accepted runs that started today in Eastern Time.
- `ExtractionFailuresToday`: `Failed` + `Partial` runs started today (the view also exposes the counts separately). Whether Partial should be included in the failure KPI needs approval.
- `DueIn7Days`: only `Pursued` master opportunities with a UTC deadline falling within today's and the next six Eastern calendar dates.
- `ReviewTBD`, `ReviewPending`, `ReviewAnalyze`, `ReviewSkip`: counts of all master opportunities, not just those in today's groups.

## Outstanding design decisions

1. **Matching key:** Confirm source-scoped Row ID and other fields used to deduplicate. `SourceRowID` is not declared UNIQUE until this decision is made.
2. **Groups by source and date:** One logical group per Source + ExtractDate has been discussed, but the current model has `RunID` as its group parent. Multiple runs for the same source/day can create distinct groups unless ingestion explicitly consolidates them. A later schema design may be needed if strict uniqueness is required.
3. **Group progress history:** Because review status is stored on the master opportunity, revisiting a record can change the progress shown for older groups. Per-group snapshots are not included.
4. **Group lifecycle:** Automatic Open → In Progress → Closed, and manual Pending, are not implemented. Status-transition rules require approval.
5. **Screening versus pursuit:** `Analyze` does not imply confirmed `Pursued`. A dedicated pursuit approval/write operation is not included.
6. **Source timestamps:** Datetimes are assumed UTC, except `ExtractDate` which is an Eastern business date. Date-only deadlines need source-specific normalization rules.
7. **Partial/failed runs:** `ErrorMessage` stores one run-level error summary. Detailed rejected-row and retry history need a separate approved schema or error log.
8. **Review note behavior:** Each save inserts a review row even if nothing changed; `@Comments = NULL` records a NULL comment. Confirm whether unchanged saves should be ignored and whether blank notes should preserve the previous note.
9. **Permissions and connector:** Do not grant general unrestricted writes to the Power Apps runtime. Confirm Azure SQL authentication and Power Platform connector licensing.

## Verification

Run the four read-only validation files after creating database objects and loading test records. Validate pagination beyond the last page, Eastern Time date boundaries, source consistency, reconciled review status totals, and a deliberate Save review operation inside test data only.
