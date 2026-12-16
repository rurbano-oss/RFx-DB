# RFx Opportunity Hub — Initial historical CSV import

Applies to **ibc-sql-dev-db** with the seven-table initial schema already deployed and `dbo.RFxImportStaging_02` populated with the revised consolidated CSV.

## Execution order

1. `010_preflight_staging.sql` (read-only). Confirm source names, row identifiers, titles, lengths and absence of duplicate source-scoped IDs.
2. `011_load_sources_and_opportunities.sql` (writes in a transaction). This intentionally refuses to run if essential values are missing or too long. Correct or quarantine invalid staging rows first; do not silently discard them. It is safe to run again after a completed import: it skips existing master records. It does **not** update existing opportunity business fields.
3. `012_post_import_tests.sql` (read-only).

## What remains blocked

* `ExtractionRuns`, `OpportunityGroups`, and `OpportunityGroupItems` cannot be reconstructed faithfully without original extraction/run metadata and **Extract Date**. No fake runs or groups are created.
* The current dashboard's `NewToday` KPI uses `FirstSeenAt`, which will reflect **import time**, not the source historical extraction date. Do not interpret this as true historical daily extraction counts.
* The `PublishedDate` import accepts straightforward ISO/US dates; ambiguous descriptive strings remain NULL. The `Deadline` and `UpdatedDate` imports only accept timezone-explicit ISO values and convert to UTC. Timezone-less values remain NULL until a formal policy is approved. The final approved ingestion pipeline should own normalization, and source strings remain in the staging CSV.
* For historical ingests, do not populate fabricated `ExtractionRuns` records and mark them `Success` if there is no verified run history.
* Stable source-scoped Row ID across runs has not been confirmed. Matching on `SourceName + Row_ID` is a candidate convention for this initial load, not a signed-off permanent identifier.
* Source-level Pending / opportunity statuses and pursuit rules remain subject to business sign-off. This import only sets new `ReviewStatus='TBD'`.

