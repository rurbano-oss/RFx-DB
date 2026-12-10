
# IBC RFx Opportunity Hub — Azure SQL Database

## 1. Project Overview

The **IBC RFx Opportunity Hub** is a Microsoft Power Apps application designed to centralize procurement opportunities extracted from multiple public procurement sources.

This repository contains the proposed Azure SQL database schema, indexes, views, and migration scripts.

### Project Objectives

- Replace SharePoint Lists with Azure SQL Database.
- Store consolidated RFx opportunity information.
- Support the 16 standardized extraction fields.
- Track procurement extraction runs.
- Organize opportunities into extraction groups.
- Support opportunity review decisions.
- Maintain historical review records.
- Support efficient filtering, searching, and pagination.
- Provide SQL views optimized for Power Apps.

### Technology Stack

| Component | Technology |
|---|---|
| Application | Microsoft Power Apps Canvas App |
| Database | Azure SQL Database |
| Extraction | Python / Playwright |
| Existing extraction storage | SQLite |
| Database scripts | T-SQL |
| Version control | GitHub |
| SQL editor | VS Code / SQL Server extension |

### Project Status

**Design Stage — Version 1.0**

The initial schema is proposed and requires final approval of ingestion rules, unique identifiers, and field mappings.

---

## 2. Repository Structure

```text
ibc-rfx-database/
├── schema/
│   └── 001_create_tables.sql
├── indexes/
│   └── 002_create_indexes.sql
├── views/
│   └── 003_create_views.sql
├── migrations/
└── README.md
```

### Folder Descriptions

| Folder | Description |
|---|---|
| `schema/` | SQL table definitions, primary keys, foreign keys, and constraints |
| `indexes/` | Indexes for search performance, filtering, sorting, and pagination |
| `views/` | Read-oriented SQL views for Power Apps |
| `migrations/` | Future data migration and schema upgrade scripts |

### Script Execution Order

1. `schema/001_create_tables.sql`
2. `indexes/002_create_indexes.sql`
3. `views/003_create_views.sql`

The scripts must be executed against the intended Azure SQL database in this order because indexes and views depend on existing tables.

---

## 3. System Architecture

The application separates procurement extraction, persistent data storage, and user interaction.

```mermaid
flowchart TD
    A["Procurement Sources
    PASSPort / CROL / SAM.gov"] --> B["Python Extraction Engine"]

    B --> C["Field Normalization
    64 aliases → 16 consolidated fields"]

    C --> D["Azure SQL Database"]

    D --> E["SQL Tables"]
    E --> F["SQL Views"]

    F --> G["Power Apps Canvas App"]

    G --> H["RFx Overview"]
    G --> I["RFx Opportunity Groups"]
    G --> J["RFx Catalog"]

    G --> K["Review Actions"]
    K --> L["Transactional Database Updates"]
    L --> D
```

### Diagram Description

1. **Procurement Sources** — External platforms provide procurement opportunities.
2. **Python Extraction Engine** — Mohan's extraction process retrieves source records.
3. **Field Normalization** — Source-specific column names are mapped to standardized fields.
4. **Azure SQL Database** — Stores normalized opportunities and operational information.
5. **SQL Tables** — Maintain structured, related records.
6. **SQL Views** — Expose simplified read models for Power Apps.
7. **Power Apps** — Displays dashboards, groups, and opportunities.
8. **Review Actions** — Authorized users update decisions through a transactional operation.

The exact ingestion implementation will be confirmed with the extraction team.

---

## 4. Database Tables

The proposed database contains seven tables.

| No. | Table | Purpose |
|---|---|---|
| 1 | `Sources` | Procurement source configuration |
| 2 | `ExtractionRuns` | Extraction execution history |
| 3 | `OpportunityGroups` | Group extracted opportunities by run |
| 4 | `Opportunities` | Master opportunity records |
| 5 | `OpportunityGroupItems` | Group-to-opportunity association |
| 6 | `OpportunityReviews` | Review decision history |
| 7 | `FieldMappings` | Optional extraction field aliases |

---

## 5. Entity Relationship Diagram

```mermaid
erDiagram
    Sources ||--o{ ExtractionRuns : executes
    Sources ||--o{ Opportunities : provides
    Sources |o--o{ FieldMappings : configures

    ExtractionRuns ||--o{ OpportunityGroups : creates

    OpportunityGroups ||--o{ OpportunityGroupItems : contains
    Opportunities ||--o{ OpportunityGroupItems : belongs_to

    Opportunities ||--o{ OpportunityReviews : has

    Sources {
        int SourceID PK
        string SourceName
        string SourceURL
        boolean IsActive
        datetime CreatedAt
    }

    ExtractionRuns {
        bigint RunID PK
        int SourceID FK
        datetime StartedAt
        datetime CompletedAt
        string RunStatus
        int RecordsExtracted
        int NewRecords
        int UpdatedRecords
        string ErrorMessage
    }

    OpportunityGroups {
        bigint GroupID PK
        bigint RunID FK
        date ExtractDate
        string GroupStatus
        string ModifiedBy
        datetime ModifiedAt
    }

    Opportunities {
        bigint OpportunityID PK
        int SourceID FK
        string SourceRowID
        string Agency
        string SolicitationID
        string Title
        string ReviewStatus
        string AnalysisStatus
        datetime Deadline
    }

    OpportunityGroupItems {
        bigint GroupID PK,FK
        bigint OpportunityID PK,FK
        string ReasonForInclusion
        datetime LinkedAt
    }

    OpportunityReviews {
        bigint ReviewID PK
        bigint OpportunityID FK
        string ReviewDecision
        string ReviewedBy
        datetime ReviewedAt
    }

    FieldMappings {
        int MappingID PK
        int SourceID FK
        string OriginalFieldName
        string ConsolidatedFieldName
        int Priority
        boolean IsActive
    }
```

### ERD Description

- One source can have multiple extraction runs.
- One source can publish multiple opportunities.
- One extraction run can produce multiple opportunity groups.
- One opportunity group can contain multiple opportunities.
- One opportunity can appear in multiple groups.
- One opportunity can have multiple historical review records.
- Field mappings can be global or source-specific.

The group membership structure preserves which opportunities were included in each extraction group. It does **not** preserve historical versions of all opportunity field values.

---

# 6. Detailed Table Specifications

## 6.1 Sources

### Purpose

Stores information about the procurement websites monitored by the extraction system.

Examples:

- PASSPort
- CROL
- SAM.gov

### Columns

| Column | Type | Nullable | Description |
|---|---|---|---|
| SourceID | INT IDENTITY | No | Primary key |
| SourceName | NVARCHAR(150) | No | Unique procurement source name |
| SourceURL | NVARCHAR(2048) | Yes | Main source website |
| IsActive | BIT | No | Indicates active source |
| CreatedAt | DATETIME2(3) | No | Record creation time in UTC |

### Constraints

- `PK_Sources`: Primary key on `SourceID`.
- `UQ_Sources_SourceName`: Prevents duplicate source names.
- `DF_Sources_IsActive`: Defaults to 1.
- `DF_Sources_CreatedAt`: Defaults to current UTC timestamp.

### Example

| SourceID | SourceName | IsActive |
|---|---|---|
| 1 | PASSPort | 1 |
| 2 | CROL | 1 |
| 3 | SAM.gov | 1 |

### Relationships

- `Sources → ExtractionRuns`: One-to-Many.
- `Sources → Opportunities`: One-to-Many.
- `Sources → FieldMappings`: Optional One-to-Many.

---

## 6.2 ExtractionRuns

### Purpose

Stores execution information for each extraction run.

It distinguishes:

- Successful execution with new or updated records.
- Successful execution with no new records.
- Failed execution.
- Currently running extraction.

### Columns

| Column | Type | Nullable | Description |
|---|---|---|---|
| RunID | BIGINT IDENTITY | No | Primary key |
| SourceID | INT | No | Procurement source |
| StartedAt | DATETIME2(3) | No | Extraction start timestamp |
| CompletedAt | DATETIME2(3) | Yes | Completion timestamp |
| RunStatus | NVARCHAR(30) | No | Execution status |
| RecordsExtracted | INT | No | Total extracted record count |
| NewRecords | INT | No | New records detected |
| UpdatedRecords | INT | No | Changed existing records |
| ErrorMessage | NVARCHAR(MAX) | Yes | Error details |

### Allowed RunStatus Values

| Status | Meaning |
|---|---|
| Running | Extraction is in progress |
| Success | Extraction completed with applicable records |
| NoNewRecords | Extraction completed without new or updated records |
| Failed | Extraction encountered a failure |

### Constraints

- Primary key on `RunID`.
- Foreign key to `Sources.SourceID`.
- Run status validation.
- Nonnegative record counts.
- Completion time must not precede start time.

### Example

| RunID | SourceID | RunStatus | NewRecords | UpdatedRecords |
|---|---|---|---|---|
| 100 | 1 | Success | 5 | 2 |
| 101 | 2 | NoNewRecords | 0 | 0 |
| 102 | 3 | Failed | 0 | 0 |

### Power Apps Usage

Used by the Home Overview Extraction Summary:

- Successful
- No New Records
- Failed
- Last Run
- Last Successful Extraction
- Success Rate

---

## 6.3 OpportunityGroups

### Purpose

Groups procurement opportunities associated with an extraction execution.

This supports the RFx Opportunity Groups page.

### Columns

| Column | Type | Nullable | Description |
|---|---|---|---|
| GroupID | BIGINT IDENTITY | No | Primary key |
| RunID | BIGINT | No | Associated extraction run |
| ExtractDate | DATE | No | Group extraction date |
| GroupStatus | NVARCHAR(30) | No | Open or Closed |
| ModifiedBy | NVARCHAR(255) | Yes | Last modifying user/process |
| ModifiedAt | DATETIME2(3) | No | Last modification timestamp |

### Allowed GroupStatus Values

- Open
- Closed

### Relationships

- Each group belongs to an extraction run.
- Each group contains opportunities through `OpportunityGroupItems`.

### Example

| GroupID | RunID | ExtractDate | GroupStatus |
|---|---|---|---|
| 1001 | 100 | 2026-12-10 | Open |
| 1002 | 101 | 2026-12-10 | Open |

### Power Apps Usage

The RFx Opportunity Groups page displays:

- OG ID
- Extract Date
- Source
- Opportunity Count
- Status
- View Opportunities
- Modified By
- Modified Date & Time

`Source` is obtained through `ExtractionRuns`.

`OpportunityCount` is calculated using associated records.

---

## 6.4 Opportunities

### Purpose

The main table holding normalized procurement opportunity information.

It represents the current master opportunity record.

### Identification Columns

| Column | Type | Nullable | Description |
|---|---|---|---|
| OpportunityID | BIGINT IDENTITY | No | Internal primary key |
| SourceID | INT | No | Related procurement source |
| SourceRowID | NVARCHAR(100) | Yes | Original source record identifier |

### Consolidated Business Columns

| Field | SQL Column | Type |
|---|---|---|
| Agency | Agency | NVARCHAR(300) |
| Solicitation ID | SolicitationID | NVARCHAR(255) |
| Title | Title | NVARCHAR(1000) |
| Description | Description | NVARCHAR(MAX) |
| Category | Category | NVARCHAR(255) |
| Division | Division | NVARCHAR(255) |
| Procurement Type | ProcurementType | NVARCHAR(150) |
| RFx Type | RFxType | NVARCHAR(100) |
| Published Date | PublishedDate | DATETIME2(3) |
| Deadline | Deadline | DATETIME2(3) |
| Opportunity URL | OpportunityURL | NVARCHAR(2048) |
| Updated Date | UpdatedDate | DATETIME2(3) |

All these business columns are nullable in the current proposed schema to accommodate incomplete source records.

### Workflow Columns

| Column | Type | Default | Description |
|---|---|---|---|
| ReviewStatus | NVARCHAR(30) | TBD | Current review decision |
| AnalysisStatus | NVARCHAR(30) | NotStarted | Analysis progress |

ReviewStatus values:

- TBD
- Analyze
- Skip

AnalysisStatus values:

- NotStarted
- InProgress
- Completed

### Tracking Columns

| Column | Type | Description |
|---|---|---|
| FirstSeenAt | DATETIME2(3) | First time discovered |
| LastSeenAt | DATETIME2(3) | Most recent encounter |
| CreatedAt | DATETIME2(3) | Database creation timestamp |
| ModifiedAt | DATETIME2(3) | Last database modification |

### 16-Field Mapping Notes

The original extraction specification contains 16 consolidated fields.

Three are handled differently:

- **Due in** — Calculated in the catalog view from Deadline.
- **Source Name** — Retrieved through Sources.
- **Source URL** — Retrieved through Sources.

The external Row ID is represented by `SourceRowID`. The internal Azure SQL primary key is `OpportunityID`.

### Duplicate Handling

The current design does not enforce a unique business identifier.

The extraction team must confirm whether uniqueness is determined by:

- SourceID + SourceRowID
- SourceID + SolicitationID
- Another source-specific composite identifier

Once confirmed, an appropriate unique constraint or index should be added.

### Power Apps Usage

Provides data for:

- New Today
- Pending Review
- Under Analysis
- Due in 7 Days
- RFx Catalog
- Opportunity Details

---

## 6.5 OpportunityGroupItems

### Purpose

Connects opportunity groups to the opportunities they contain.

This is a many-to-many association table.

### Columns

| Column | Type | Nullable | Description |
|---|---|---|---|
| GroupID | BIGINT | No | Foreign key to OpportunityGroups |
| OpportunityID | BIGINT | No | Foreign key to Opportunities |
| ReasonForInclusion | NVARCHAR(MAX) | Yes | Why record was included |
| LinkedAt | DATETIME2(3) | No | Association timestamp |

### Composite Primary Key

```sql
PRIMARY KEY (GroupID, OpportunityID)
```

This prevents the same opportunity from appearing twice within one group.

### Example

| GroupID | OpportunityID | ReasonForInclusion |
|---|---|---|
| 1001 | 501 | Newly discovered |
| 1001 | 502 | Newly discovered |
| 1002 | 501 | Deadline updated |

### Relationship Diagram

```mermaid
flowchart TD
    G["OpportunityGroups
    GroupID (PK)"]

    GI["OpportunityGroupItems
    GroupID (PK, FK)
    OpportunityID (PK, FK)"]

    O["Opportunities
    OpportunityID (PK)"]

    G --> GI
    O --> GI
```

### Important Limitation

This table records historical group membership, not complete historical snapshots.

If an opportunity's deadline is later updated, previous groups will show the latest deadline when joined to the current master record.

Full historical snapshots would require an additional version/history design.

---

## 6.6 OpportunityReviews

### Purpose

Stores historical review decisions for individual opportunities.

### Columns

| Column | Type | Nullable | Description |
|---|---|---|---|
| ReviewID | BIGINT IDENTITY | No | Primary key |
| OpportunityID | BIGINT | No | Reviewed opportunity |
| ReviewDecision | NVARCHAR(30) | No | TBD, Analyze, or Skip |
| ReviewedBy | NVARCHAR(255) | Yes | Reviewer identifier |
| Comments | NVARCHAR(MAX) | Yes | Review notes |
| ReviewedAt | DATETIME2(3) | No | Review timestamp |

### Relationship

```mermaid
flowchart TD
    A["Opportunities
    OpportunityID (PK)
    ReviewStatus"]

    B["OpportunityReviews
    ReviewID (PK)
    OpportunityID (FK)
    ReviewDecision
    ReviewedAt"]

    A -->|"1 to many"| B
```

### Review Behavior

The current decision is stored in `Opportunities.ReviewStatus`.

Each recorded review action is stored in `OpportunityReviews`.

When a review decision changes:

1. Update the current opportunity status.
2. Insert a new history record.
3. Commit both changes in one database transaction.
4. Refresh the user interface.

The application should avoid separate uncoordinated writes that could cause the status and history to become inconsistent.

### Power Apps Usage

In Opportunity Details:

- Current Review Decision
- Review Comments
- Reviewer
- Review Date
- Review History Timeline

---

## 6.7 FieldMappings (Optional)

### Purpose

Documents how original extraction column names map to standardized database fields.

Mohan's Python extraction script currently performs field-name normalization.

This table is optional and does not automatically transform incoming records.

### Columns

| Column | Type | Nullable | Description |
|---|---|---|---|
| MappingID | INT IDENTITY | No | Primary key |
| SourceID | INT | Yes | Optional source-specific mapping |
| OriginalFieldName | NVARCHAR(255) | No | Original field name |
| ConsolidatedFieldName | NVARCHAR(100) | No | Standard target name |
| Priority | INT | No | Reserved precedence value |
| IsActive | BIT | No | Mapping activation |
| CreatedAt | DATETIME2(3) | No | Creation timestamp |

### Examples

| OriginalFieldName | ConsolidatedFieldName |
|---|---|
| RFP Number | Solicitation ID |
| RFQ Number | Solicitation ID |
| Bid Number | Solicitation ID |
| Issue Date | Published Date |
| Release Date | Published Date |

### Mapping Flow

```mermaid
flowchart TD
    A["RFP Number"] --> D["Solicitation ID"]
    B["RFQ Number"] --> D
    C["Bid Number"] --> D

    E["Issue Date"] --> G["Published Date"]
    F["Release Date"] --> G
```

### Implementation Note

The source of truth for field mappings must be agreed with the extraction team.

Possible approaches:

- Maintain mapping rules exclusively in Python.
- Store mapping definitions in SQL and load them into Python.
- Use SQL mappings for documentation only.

The application should not maintain two independently editable mapping definitions without a synchronization strategy.

---

# 7. Database Indexes

Indexes are defined in:

`indexes/002_create_indexes.sql`

Indexes improve database searches and joins, but they consume storage and add overhead to INSERT and UPDATE operations.

## 7.1 Index Summary

| Index | Table | Columns | Purpose |
|---|---|---|---|
| IX_ExtractionRuns_Source_Started | ExtractionRuns | SourceID, StartedAt DESC | Source extraction history |
| IX_OpportunityGroups_ExtractDate | OpportunityGroups | ExtractDate DESC, GroupID DESC | Group sorting and pagination |
| IX_Opportunities_SourceRowID | Opportunities | SourceID, SourceRowID | Source record lookup |
| IX_Opportunities_ReviewStatus | Opportunities | ReviewStatus, AnalysisStatus | Review dashboard filters |
| IX_Opportunities_Deadline | Opportunities | Deadline | Deadline filtering |
| IX_Opportunities_FirstSeenAt | Opportunities | FirstSeenAt | New Today KPI |
| IX_OpportunityGroupItems_Opportunity | OpportunityGroupItems | OpportunityID | Reverse group membership lookup |
| IX_OpportunityReviews_Opportunity | OpportunityReviews | OpportunityID, ReviewedAt DESC, ReviewID DESC | Review history |
| IX_FieldMappings_Lookup | FieldMappings | OriginalFieldName, SourceID | Mapping lookup |

## 7.2 Index Details

### Index 1 — Extraction Runs by Source and Time

**Name:** `IX_ExtractionRuns_Source_Started`

Supports extraction history queries filtered by SourceID and sorted by StartedAt descending.

Useful for identifying recent extraction activity for a particular procurement source.

### Index 2 — Opportunity Groups by Extraction Date

**Name:** `IX_OpportunityGroups_ExtractDate`

Supports ordering groups by newest extraction date, with GroupID as a deterministic tie-breaker.

Useful for Screen B filtering and pagination.

### Index 3 — Opportunity Lookup by Source Row ID

**Name:** `IX_Opportunities_SourceRowID`

A filtered non-unique index supporting lookup by SourceID and SourceRowID.

It excludes NULL source row IDs.

It can later be replaced by a unique index after the authoritative matching key is confirmed.

### Index 4 — Review Status

**Name:** `IX_Opportunities_ReviewStatus`

Supports review-based filtering and analysis status queries.

Useful for Pending Review, Under Analysis, and review-summary reporting.

### Index 5 — Opportunity Deadline

**Name:** `IX_Opportunities_Deadline`

Supports deadline range filtering.

Useful for the Due in 7 Days KPI and deadline-based searches.

### Index 6 — First Seen Timestamp

**Name:** `IX_Opportunities_FirstSeenAt`

Supports date-range queries identifying newly discovered opportunities.

Useful for New Today.

### Index 7 — Group Membership Reverse Lookup

**Name:** `IX_OpportunityGroupItems_Opportunity`

Supports identifying groups associated with a particular opportunity.

The composite primary key already supports efficient lookup of opportunities by GroupID.

### Index 8 — Review History

**Name:** `IX_OpportunityReviews_Opportunity`

Supports retrieving review history for an opportunity, ordered newest first.

### Index 9 — Field Mapping Lookup

**Name:** `IX_FieldMappings_Lookup`

Supports mapping configuration lookups by original field name and source.

Deploy only if the optional FieldMappings table is included.

## 7.3 Index Performance Illustration

```mermaid
flowchart TD
    A["Power Apps Filter Request"] --> B["Azure SQL Query"]
    B --> C{"Useful index available?"}

    C -->|Yes| D["Possible Index Seek / Range Scan"]
    C -->|No| E["Possible Table or Index Scan"]

    D --> F["Query Results"]
    E --> F
```

### Diagram Description

The optimizer chooses the actual query plan based on query shape, available statistics, table size, and indexes.

An index does not guarantee an index seek or faster execution.

Indexes will be reviewed after testing real workloads.

---

# 8. SQL Views

Views are defined in:

`views/003_create_views.sql`

A SQL view provides a reusable query representation of data stored in related tables.

The current project includes three views.

| View | Application Screen | Purpose |
|---|---|---|
| vwOpportunityGroups | Screen B | Group listing and counts |
| vwOpportunityCatalog | Screen C | Group opportunities |
| vwDashboardSummary | Screen A | Dashboard KPIs |

---

## 8.1 vwOpportunityGroups

### Purpose

Combines group, extraction-run, source, and membership information.

### Source Tables

- OpportunityGroups
- ExtractionRuns
- Sources
- OpportunityGroupItems

### Returned Columns

| Column | Description |
|---|---|
| GroupID | Group identifier |
| RunID | Extraction run identifier |
| ExtractDate | Group extraction date |
| SourceID | Procurement source identifier |
| SourceName | Procurement source name |
| OpportunityCount | Number of associated opportunities |
| GroupStatus | Group workflow status |
| ModifiedBy | Last modifying user/process |
| ModifiedAt | Last modification timestamp |
| ExtractionStartedAt | Extraction start |
| ExtractionCompletedAt | Extraction completion |
| ExtractionStatus | Execution status |

### Data Flow

```mermaid
flowchart TD
    A["OpportunityGroups"] --> D["vwOpportunityGroups"]
    B["ExtractionRuns + Sources"] --> D
    C["OpportunityGroupItems"] --> D

    D --> E["Power Apps
    RFx Opportunity Groups"]
```

### Power Apps Mapping

| UI Field | View Column |
|---|---|
| OG ID | GroupID |
| Extract Date | ExtractDate |
| Source | SourceName |
| Count | OpportunityCount |
| Status | GroupStatus |
| Modified By | ModifiedBy |
| Modified Date & Time | ModifiedAt |

### Example Query

```sql
SELECT *
FROM dbo.vwOpportunityGroups
WHERE ExtractDate >= '2026-12-01'
ORDER BY ExtractDate DESC, GroupID DESC;
```

Sorting is applied by the consuming query, not guaranteed by the view itself.

---

## 8.2 vwOpportunityCatalog

### Purpose

Returns opportunities associated with extraction groups.

### Source Tables

- OpportunityGroupItems
- OpportunityGroups
- Opportunities
- Sources

### Returned Information

**Group fields**

- GroupID
- ExtractDate
- GroupStatus

**Opportunity fields**

- OpportunityID
- SourceRowID
- Agency
- SolicitationID
- Title
- Description
- Category
- Division
- ProcurementType
- RFxType
- PublishedDate
- Deadline
- DueInDays
- OpportunityURL
- UpdatedDate

**Source fields**

- SourceID
- SourceName
- SourceURL

**Workflow fields**

- ReviewStatus
- AnalysisStatus

**Tracking fields**

- ReasonForInclusion
- LinkedAt
- FirstSeenAt
- LastSeenAt
- ModifiedAt

### Data Flow

```mermaid
flowchart TD
    A["Selected GroupID"] --> B["vwOpportunityCatalog"]
    C["OpportunityGroupItems"] --> B
    D["Opportunities"] --> B
    E["OpportunityGroups + Sources"] --> B

    B --> F["Power Apps
    RFx Catalog"]
```

### Power Apps Mapping

| UI Field | View Column |
|---|---|
| OP ID | OpportunityID |
| Agency | Agency |
| Solicitation ID | SolicitationID |
| RFx Title | Title |
| Published Date | PublishedDate |
| Due Date | Deadline |
| Status | ReviewStatus |
| View Details | OpportunityID |
| Open Source | OpportunityURL |

### Example Query

```sql
SELECT *
FROM dbo.vwOpportunityCatalog
WHERE GroupID = 1001
ORDER BY OpportunityID DESC;
```

### DueInDays

Calculated as the difference between the current UTC calendar date and the opportunity deadline date.

A negative value indicates that the deadline date has passed.

The calculation assumes the stored deadline is compatible with the chosen UTC calendar-day convention.

---

## 8.3 vwDashboardSummary

### Purpose

Produces one row containing dashboard metrics for Screen A.

### Source Tables

- Opportunities
- ExtractionRuns

### Opportunity Metrics

| Metric | Description |
|---|---|
| TotalOpportunities | Total master opportunity records |
| NewToday | First discovered on the current UTC date |
| PendingReview | ReviewStatus = TBD |
| UnderAnalysis | AnalysisStatus = InProgress |
| DueIn7Days | Deadline occurs in the defined upcoming window |
| ReviewTBD | Opportunities with TBD status |
| ReviewAnalyze | Opportunities marked Analyze |
| ReviewSkip | Opportunities marked Skip |

### Extraction Metrics

| Metric | Description |
|---|---|
| SuccessfulRuns | Runs with Success status |
| NoNewRecordsRuns | Runs with NoNewRecords status |
| FailedRuns | Runs with Failed status |
| LastRunAt | Most recent extraction start |
| LastSuccessfulExtractionAt | Latest completion timestamp of a Success run |
| SuccessRate | Successful or no-new-record completed runs divided by all completed runs |

### Formula

```text
SuccessRate =
    (Success + NoNewRecords)
    ------------------------ × 100
    (Success + NoNewRecords + Failed)
```

Currently running executions are excluded.

### Dashboard Data Flow

```mermaid
flowchart TD
    A["Opportunities"] --> C["Opportunity Statistics"]
    B["ExtractionRuns"] --> D["Extraction Statistics"]

    C --> E["vwDashboardSummary"]
    D --> E

    E --> F["Power Apps
    RFx Overview Dashboard"]
```

### Example Query

```sql
SELECT *
FROM dbo.vwDashboardSummary;
```

### Important Notes

- The view returns one summary row.
- Metrics are global across sources and groups.
- Dashboard dates currently use UTC.
- SuccessRate excludes runs still marked Running.
- The business definition of the seven-day deadline window needs final approval.
- The current SuccessRate includes NoNewRecords as a successful execution.
- The LastSuccessfulExtractionAt column currently includes only runs marked Success.

---

# 9. Power Apps Screen Integration

## Screen A — RFx Opportunity Overview

Primary SQL view:

`dbo.vwDashboardSummary`

Additional view:

`dbo.vwOpportunityGroups`

Provides:

- New Today
- Pending Review
- Under Analysis
- Due in 7 Days
- Review Summary
- Recent Opportunity Groups
- Extraction Summary

## Screen B — RFx Opportunity Groups

Primary SQL view:

`dbo.vwOpportunityGroups`

Provides:

- Group list
- Search and filters
- Extraction dates
- Source names
- Opportunity counts
- Statuses
- Pagination
- Navigation to RFx Catalog

## Screen C — RFx Catalog

Primary SQL view:

`dbo.vwOpportunityCatalog`

Provides:

- Opportunities within the selected group
- Solicitation details
- Review status
- Due dates
- External opportunity links
- Detail navigation

## Opportunity Details

Primary data:

- `dbo.Opportunities`
- `dbo.OpportunityReviews`

The initial application design displays current review status and review history within an opportunity details interface.

Read views are not intended to be the write mechanism. Review updates should use an authorized transactional operation.

### Integration Considerations

- Azure SQL uses a Premium connector in Power Apps.
- The application must use authorized database connections.
- Large lists should use delegable filters or server-side pagination.
- SQL views may not expose every operation as delegable in Power Apps.
- Views should be treated as read-oriented sources.
- Database permissions should follow least privilege.
- Query performance must be validated using actual data.

---

# 10. Opportunity Ingestion and Deduplication

The ingestion strategy is proposed and requires confirmation from Mohan.

## Proposed Ingestion Process

```mermaid
flowchart TD
    A["Extract Opportunity"] --> B["Normalize Fields"]
    B --> C{"Matching Opportunity Exists?"}

    C -->|No| D["INSERT Opportunity"]
    C -->|Yes| E{"Business Fields Changed?"}

    E -->|Yes| F["UPDATE Opportunity"]
    E -->|No| G["No Business Update"]

    D --> H["Record Group Membership"]
    F --> H

    H --> I["Update Extraction Counts"]
```

### Step 1 — Normalize

Convert source-specific field names into the standardized opportunity fields.

### Step 2 — Identify

Check for an existing record using a stable, agreed business identifier.

### Step 3 — Compare

If the record exists, compare relevant business fields such as:

- Agency
- Title
- Description
- Category
- Division
- Procurement Type
- RFx Type
- Published Date
- Deadline
- Opportunity URL
- Updated Date

### Step 4 — Apply

- New record: INSERT.
- Existing changed record: UPDATE.
- Existing unchanged record: No business update.

### Step 5 — Record Membership

Link new or updated opportunities to their extraction group when required by the approved grouping rules.

### Step 6 — Track Execution

Record extraction status, counts, and errors in ExtractionRuns.

### Implementation Safeguards

- Confirm the authoritative unique matching key.
- Use database transactions for dependent writes.
- Prevent duplicate ingestion during simultaneous runs.
- Do not overwrite source data blindly with missing or NULL values.
- Preserve timestamps consistently.
- Validate record counts and key relationships after migration.

---

# 11. Initial SQLite to Azure SQL Migration

The existing Python extractor uses SQLite.

The Azure SQL migration should proceed in controlled stages.

```mermaid
flowchart TD
    A["Existing SQLite Database"] --> B["Inspect Tables and Keys"]
    B --> C["Map to Azure SQL Schema"]
    C --> D["Migrate Historical Records"]
    D --> E["Validate Counts and Field Values"]
    E --> F["Configure Ongoing Azure SQL Ingestion"]
    F --> G["Connect Power Apps"]
```

### Migration Checks

1. Compare source and destination record counts.
2. Verify source identifier preservation.
3. Validate solicitation IDs.
4. Verify dates and timestamps.
5. Validate related groups.
6. Validate opportunity review statuses if migrated.
7. Check for duplicate records.
8. Confirm ingestion behavior after migration.

Migration should not overwrite existing review decisions or corrupt historical extraction references.

---

# 12. Security and Data Integrity

### Access Control

Use separate permissions for:

- Schema administration
- Extraction ingestion
- Application read access
- Authorized application review updates

### Data Protection

- Do not commit passwords or connection strings containing credentials.
- Store secrets using an approved secure mechanism.
- Require encrypted database connections.
- Restrict public network access where feasible.
- Review user-level authorization requirements.

### Referential Integrity

Foreign key constraints ensure valid parent-child relationships.

### Auditability

OpportunityReviews stores review decision history.

ExtractionRuns stores extraction execution information.

The current schema is not a full immutable audit trail of all data changes.

---

# 13. Deployment Procedure

### Prerequisites

- Azure subscription access
- Azure SQL Database created
- Appropriate SQL permissions
- SQL client or Azure SQL Query Editor access

### Deployment

1. Open the target Azure SQL Database.
2. Run `001_create_tables.sql`.
3. Verify table creation.
4. Run `002_create_indexes.sql`.
5. Verify index creation.
6. Run `003_create_views.sql`.
7. Test SQL views.
8. Load approved sample data.
9. Validate relationships and constraints.
10. Configure Power Apps connectivity.

### Validation Queries

```sql
-- Tables
SELECT name
FROM sys.tables
ORDER BY name;

-- Views
SELECT name
FROM sys.views
WHERE schema_id = SCHEMA_ID('dbo')
ORDER BY name;

-- Indexes
SELECT
    OBJECT_NAME(object_id) AS TableName,
    name AS IndexName
FROM sys.indexes
WHERE name IS NOT NULL
ORDER BY TableName, IndexName;
```

### Test Views

```sql
SELECT TOP (10) *
FROM dbo.vwOpportunityGroups;

SELECT TOP (10) *
FROM dbo.vwOpportunityCatalog;

SELECT *
FROM dbo.vwDashboardSummary;
```

---

# 14. Open Design Decisions

The following items require confirmation before production deployment.

| Decision | Status |
|---|---|---|
| Final opportunity matching key | Pending |
| Group creation rules | Pending |
| One master opportunity vs historical snapshots | Pending |
| Final mapping storage strategy | Pending |
| Timestamp and timezone convention | Pending |
| Review action permissions | Pending |
| Seven-day KPI definition | Pending |
| SQL subscription and access | Pending |
| Final ERD and schema approval | Pending |

---

# 15. Design Principles

The initial database follows these principles:

1. **Normalized storage:** Shared source information is stored separately.
2. **Referential integrity:** Foreign keys link related tables.
3. **Clear ownership:** Extraction and application data have defined responsibilities.
4. **Minimal duplication:** Current opportunity information is stored in the master table.
5. **Historical traceability:** Review history and group membership are maintained.
6. **Performance awareness:** Indexes support common application queries.
7. **Extensibility:** New sources and mappings can be introduced without rebuilding the application.
8. **Controlled deployment:** Schema modifications should be committed to GitHub and deployed using reviewed scripts.

---

# 16. Current Limitations

The initial schema is a working proposal, not a production-approved physical data model.

Known limitations:

- The business unique key has not been confirmed.
- Historical opportunity snapshots are not stored.
- Review history does not capture every data change.
- ModifiedAt is not automatically updated by SQL on UPDATE.
- LastSeenAt must be maintained by ingestion logic.
- ReviewStatus and review-history writes must be coordinated.
- Grouping rules are not yet confirmed.
- FieldMappings is optional.
- The schema does not yet implement row-level security.
- Dashboard views are global and use UTC date calculations.
- Some view-based Power Apps queries may require a different server-side retrieval strategy for large datasets.
- Deployment rollback and schema migration conventions remain to be defined.

---

# 17. Next Development Tasks

- [x] Prepare SQL schema scripts
- [x] Prepare initial indexes
- [x] Prepare three read views
- [x] Document database design
- [ ] Deploy schema to Azure SQL
- [ ] Validate tables, constraints, and indexes
- [ ] Import sample or historical data
- [ ] Test Python ingestion
- [ ] Test Power Apps integration
- [ ] Perform query and performance testing
- [ ] Complete production deployment review

---

## Maintainers

**Project:** IBC RFx Opportunity Hub

**Database Platform:** Azure SQL Database

**Repository:** `ibc-rfx-database`

**Version:** 1.0 — Proposed Design

**Status:** Pending technical review and Azure environment provisioning
