
# IBC RFx Opportunity Hub — Azure SQL Database

## 1. Project Overview

The **IBC RFx Opportunity Hub** is an internal application designed to centralize procurement opportunities collected from multiple procurement platforms.

### Database Components

| Component | Count |
|---|---:|
| Tables | 7 |
| Explicit Performance Indexes | 9 |
| SQL Views | 3 |
| Stored Procedures | 2 |

Primary-key and unique-constraint indexes are additional to the nine explicitly defined performance indexes.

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
├── procedures/
│   └── 004_pagination.sql
├── migrations/
└── README.md
```

### 2.1 Folder Descriptions

| Folder | Description |
|---|---|
| schema | Table definitions, columns, keys, and constraints |
| indexes | Database indexes for query optimization |
| views | Read-oriented SQL views for Power Apps |
| procedures | Stored procedures for server-side data retrieval |
| migrations | Future schema changes and data migrations |

### 2.2 Deployment Sequence

Execute the SQL scripts in the following order:

1. `schema/001_create_tables.sql`
2. `indexes/002_create_indexes.sql`
3. `views/003_create_views.sql`
4. `procedures/004_pagination.sql`

The execution order matters because indexes reference tables, views reference tables, and procedures reference views.

---

# 3. System Architecture

## 3.1 Architecture Diagram

```mermaid
flowchart TD
    A["Procurement Sources"] --> B["Python Extraction Engine"]

    B --> C["Field Normalization"]

    C --> D["Azure SQL Database"]

    D --> E["SQL Tables"]

    E --> F["SQL Views"]

    F --> G["Pagination Stored Procedures"]

    G --> H["Power Apps Canvas App"]

    F --> H

    H --> I["RFx Overview"]
    H --> J["RFx Opportunity Groups"]
    H --> K["RFx Catalog"]

    H --> L["Opportunity Review Actions"]

    L --> M["Authorized Database Write Operation"]

    M --> D
```

## 3.2 Architecture Description

### Procurement Sources

The extraction system retrieves procurement opportunities from external platforms, including:

- PASSPort
- CROL
- SAM.gov

Additional sources may be introduced in the future.

### Python Extraction Engine

The Python extraction process retrieves procurement data from the supported platforms.

Its responsibilities include:

- Accessing procurement sources.
- Extracting available records.
- Processing source data.
- Identifying new and potentially updated opportunities.
- Normalizing source-specific fields.
- Preparing records for database ingestion.

### Field Normalization

Different procurement sources use different column names for similar information.

For example:

| Source Field | Standard Field |
|---|---|
| RFP Number | Solicitation ID |
| RFQ Number | Solicitation ID |
| Bid Number | Solicitation ID |
| Issue Date | Published Date |
| Release Date | Published Date |

The extraction layer performs field normalization before inserting records into Azure SQL.

The optional `FieldMappings` table can document these mappings or support future configuration-based mapping.

### Azure SQL Database

Stores normalized procurement information, extraction results, opportunity groups, and review history.

### SQL Views

Provide reusable read models that combine information from multiple tables.

### Stored Procedures

Execute server-side filtering and pagination for large datasets.

### Power Apps Canvas App

Provides the user-facing application, including:

- RFx Opportunity Overview
- RFx Opportunity Groups
- RFx Catalog
- Opportunity Details and Reviews

---

# 4. Entity Relationship Diagram

## 4.1 Complete ERD

```mermaid
erDiagram
    Sources ||--o{ ExtractionRuns : has
    Sources ||--o{ Opportunities : provides
    Sources |o--o{ FieldMappings : configures

    ExtractionRuns ||--o{ OpportunityGroups : creates

    OpportunityGroups ||--o{ OpportunityGroupItems : contains

    Opportunities ||--o{ OpportunityGroupItems : included_in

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
        datetime Deadline
        string ReviewStatus
        string AnalysisStatus
        datetime FirstSeenAt
        datetime LastSeenAt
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

## 4.2 Relationship Summary

| Parent | Child | Relationship |
|---|---|---|
| Sources | ExtractionRuns | One-to-Many |
| Sources | Opportunities | One-to-Many |
| Sources | FieldMappings | Optional One-to-Many |
| ExtractionRuns | OpportunityGroups | One-to-Many |
| OpportunityGroups | OpportunityGroupItems | One-to-Many |
| Opportunities | OpportunityGroupItems | One-to-Many |
| Opportunities | OpportunityReviews | One-to-Many |

### Group Membership Relationship

`OpportunityGroups` and `Opportunities` have a many-to-many relationship through `OpportunityGroupItems`.

An opportunity can appear in multiple extraction groups without duplicating the current master record.

**Design assumption:** The relationship supports repeated extraction of the same opportunity. The extraction team's exact grouping and deduplication rules require confirmation.

---

# 5. Database Tables

## 5.1 Table Summary

| No. | Table | Purpose |
|---|---|---|
| 1 | Sources | Procurement source information |
| 2 | ExtractionRuns | Extraction execution history |
| 3 | OpportunityGroups | Groups produced from extractions |
| 4 | Opportunities | Master opportunity data |
| 5 | OpportunityGroupItems | Group and opportunity associations |
| 6 | OpportunityReviews | Opportunity review history |
| 7 | FieldMappings | Optional field normalization configuration |

---

## 5.2 Sources

### Purpose

The `Sources` table stores the procurement platforms monitored by the extraction process.

### Columns

| Column | Data Type | Required | Description |
|---|---|---|---|
| SourceID | INT IDENTITY | Yes | Primary key |
| SourceName | NVARCHAR(150) | Yes | Unique source name |
| SourceURL | NVARCHAR(2048) | No | Source website |
| IsActive | BIT | Yes | Indicates active source |
| CreatedAt | DATETIME2(3) | Yes | Creation timestamp (UTC) |

### Constraints

| Constraint | Description |
|---|---|
| PK_Sources | Primary key on SourceID |
| UQ_Sources_SourceName | Unique source name |
| DF_Sources_IsActive | Defaults to 1 |
| DF_Sources_CreatedAt | Defaults to current UTC timestamp |

### Example Data

| SourceID | SourceName | IsActive |
|---|---|---|
| 1 | PASSPort | 1 |
| 2 | CROL | 1 |
| 3 | SAM.gov | 1 |

### Relationships

The SourceID is referenced by:

- ExtractionRuns
- Opportunities
- FieldMappings

---

## 5.3 ExtractionRuns

### Purpose

The `ExtractionRuns` table stores information about every extraction execution.

It provides the information needed for the Extraction Summary dashboard.

### Columns

| Column | Data Type | Required | Description |
|---|---|---|---|
| RunID | BIGINT IDENTITY | Yes | Primary key |
| SourceID | INT | Yes | Related procurement source |
| StartedAt | DATETIME2(3) | Yes | Execution start |
| CompletedAt | DATETIME2(3) | No | Execution completion |
| RunStatus | NVARCHAR(30) | Yes | Extraction status |
| RecordsExtracted | INT | Yes | Extracted record count |
| NewRecords | INT | Yes | Newly discovered records |
| UpdatedRecords | INT | Yes | Updated existing records |
| ErrorMessage | NVARCHAR(MAX) | No | Error details |

### Supported Statuses

| Status | Description |
|---|---|
| Running | Execution is in progress |
| Success | Execution completed successfully |
| NoNewRecords | Completed without new records |
| Failed | Execution encountered an error |

### Constraints

- Primary key on RunID.
- Foreign key to Sources.
- Status must be one of the supported values.
- Record counts must not be negative.
- Completion time cannot be earlier than start time.

### Example Data

| RunID | SourceID | RunStatus | NewRecords | UpdatedRecords |
|---|---|---|---|---|
| 100 | 1 | Success | 5 | 2 |
| 101 | 2 | NoNewRecords | 0 | 0 |
| 102 | 3 | Failed | 0 | 0 |

### Power Apps Usage

Supports:

- Successful extraction count.
- No New Records count.
- Failed extraction count.
- Last extraction run.
- Last successful extraction.
- Extraction success rate.

---

## 5.4 OpportunityGroups

### Purpose

The `OpportunityGroups` table represents a collection of opportunities associated with an extraction execution.

It supports Screen B: RFx Opportunity Groups.

### Columns

| Column | Data Type | Required | Description |
|---|---|---|---|
| GroupID | BIGINT IDENTITY | Yes | Primary key |
| RunID | BIGINT | Yes | Related extraction run |
| ExtractDate | DATE | Yes | Extraction date |
| GroupStatus | NVARCHAR(30) | Yes | Group status |
| ModifiedBy | NVARCHAR(255) | No | Last modifying user/process |
| ModifiedAt | DATETIME2(3) | Yes | Last modification timestamp |

### Supported Statuses

- Open
- Closed

### Relationships

Each opportunity group belongs to an extraction run.

The extraction run identifies the procurement source.

A group contains opportunities through the OpportunityGroupItems table.

### Example

| GroupID | RunID | ExtractDate | GroupStatus |
|---|---|---|---|
| 1001 | 100 | 2026-12-10 | Open |
| 1002 | 101 | 2026-12-10 | Open |

### Screen B Mapping

| UI Field | Database Source |
|---|---|
| OG ID | GroupID |
| Extract Date | ExtractDate |
| Source | ExtractionRuns → Sources |
| Count | OpportunityGroupItems |
| Status | GroupStatus |
| Modified By | ModifiedBy |
| Modified Date & Time | ModifiedAt |

The opportunity count is calculated rather than stored.

---

## 5.5 Opportunities

### Purpose

The `Opportunities` table stores normalized procurement opportunities.

It represents the current master record for each identified opportunity.

### Identification Columns

| Column | Data Type | Required | Description |
|---|---|---|---|
| OpportunityID | BIGINT IDENTITY | Yes | Internal primary key |
| SourceID | INT | Yes | Procurement source |
| SourceRowID | NVARCHAR(100) | No | Original source record identifier |

### Standardized Business Columns

| Column | Data Type | Description |
|---|---|---|
| Agency | NVARCHAR(300) | Procurement agency |
| SolicitationID | NVARCHAR(255) | Solicitation identifier |
| Title | NVARCHAR(1000) | Opportunity title |
| Description | NVARCHAR(MAX) | Opportunity details |
| Category | NVARCHAR(255) | Procurement category |
| Division | NVARCHAR(255) | Agency division |
| ProcurementType | NVARCHAR(150) | Procurement method |
| RFxType | NVARCHAR(100) | RFP, RFQ, RFI, etc. |
| PublishedDate | DATETIME2(3) | Publication date |
| Deadline | DATETIME2(3) | Submission deadline |
| OpportunityURL | NVARCHAR(2048) | Direct opportunity URL |
| UpdatedDate | DATETIME2(3) | Source-provided update date |

These business columns are nullable in the current proposed schema.

### Workflow Columns

| Column | Data Type | Default | Description |
|---|---|---|---|
| ReviewStatus | NVARCHAR(30) | TBD | Current review decision |
| AnalysisStatus | NVARCHAR(30) | NotStarted | Current analysis progress |

### ReviewStatus Values

- TBD
- Analyze
- Skip

### AnalysisStatus Values

- NotStarted
- InProgress
- Completed

### Tracking Columns

| Column | Data Type | Description |
|---|---|---|
| FirstSeenAt | DATETIME2(3) | Initial discovery timestamp |
| LastSeenAt | DATETIME2(3) | Latest encounter timestamp |
| CreatedAt | DATETIME2(3) | Database creation timestamp |
| ModifiedAt | DATETIME2(3) | Last database modification |

### Handling the 16 Consolidated Fields

| Original Field | Database Implementation |
|---|---|
| Row ID | SourceRowID |
| Agency | Agency |
| Solicitation ID | SolicitationID |
| Title | Title |
| Description | Description |
| Category | Category |
| Division | Division |
| Procurement Type | ProcurementType |
| RFx Type | RFxType |
| Due in | Calculated from Deadline |
| Published Date | PublishedDate |
| Deadline | Deadline |
| Opportunity URL | OpportunityURL |
| Updated Date | UpdatedDate |
| Source Name | Retrieved from Sources |
| Source URL | Retrieved from Sources |

### Duplicate Identification

The authoritative business matching key is not yet finalized.

Candidate keys include:

- SourceID + SourceRowID
- SourceID + SolicitationID
- A source-specific composite identifier

A unique business index should be introduced only after uniqueness and NULL-handling rules are confirmed.

### Power Apps Usage

This table supports:

- New Today
- Pending Review
- Under Analysis
- Due in 7 Days
- Review Summary
- RFx Catalog
- Opportunity Details

---

## 5.6 OpportunityGroupItems

### Purpose

The `OpportunityGroupItems` table connects opportunities to their extraction groups.

It enables one opportunity to be associated with multiple groups.

### Columns

| Column | Data Type | Required | Description |
|---|---|---|---|
| GroupID | BIGINT | Yes | Group foreign key |
| OpportunityID | BIGINT | Yes | Opportunity foreign key |
| ReasonForInclusion | NVARCHAR(MAX) | No | Reason for inclusion |
| LinkedAt | DATETIME2(3) | Yes | Association timestamp |

### Primary Key

The table uses a composite primary key:

```sql
PRIMARY KEY (GroupID, OpportunityID)
```

This prevents the same opportunity from being linked twice to the same group.

### Example

| GroupID | OpportunityID | ReasonForInclusion |
|---|---|---|
| 1001 | 501 | Newly discovered |
| 1001 | 502 | Newly discovered |
| 1002 | 501 | Deadline updated |

### Relationship Diagram

```mermaid
flowchart TD
    A["OpportunityGroups"] --> B["OpportunityGroupItems"]
    C["Opportunities"] --> B
```

### Historical Data Limitation

The association records which opportunities appeared in which group.

It does not preserve historical values of every opportunity field.

For example, if the master opportunity's deadline changes, older groups will display the current deadline unless a separate snapshot mechanism is introduced.

---

## 5.7 OpportunityReviews

### Purpose

Stores historical review decisions for each procurement opportunity.

### Columns

| Column | Data Type | Required | Description |
|---|---|---|---|
| ReviewID | BIGINT IDENTITY | Yes | Primary key |
| OpportunityID | BIGINT | Yes | Related opportunity |
| ReviewDecision | NVARCHAR(30) | Yes | Review decision |
| ReviewedBy | NVARCHAR(255) | No | Reviewer identifier |
| Comments | NVARCHAR(MAX) | No | Review comments |
| ReviewedAt | DATETIME2(3) | Yes | Review timestamp |

### Relationship

One opportunity can have multiple review records.

```mermaid
flowchart TD
    A["Opportunities
    OpportunityID PK"] -->|"1 : N"| B["OpportunityReviews
    ReviewID PK
    OpportunityID FK"]
```

### Example

| ReviewID | OpportunityID | ReviewDecision |
|---|---|---|
| 1 | 501 | TBD |
| 2 | 501 | Analyze |

### Review Update Process

When a review decision changes:

1. Update Opportunities.ReviewStatus.
2. Insert a new OpportunityReviews record.
3. Commit the operations in one transaction.
4. Refresh the opportunity details and review history.

### Power Apps UI

Review history is intended to appear inside the Opportunity Details interface.

The UI can display:

- Current review decision.
- Reviewer.
- Review timestamp.
- Review comments.
- Previous decisions.

---

## 5.8 FieldMappings (Optional)

### Purpose

Stores mappings between source-specific extraction column names and the standardized fields.

The Python extraction layer currently performs normalization.

This table can serve as documentation or future configuration.

### Columns

| Column | Data Type | Required | Description |
|---|---|---|---|
| MappingID | INT IDENTITY | Yes | Primary key |
| SourceID | INT | No | Optional source association |
| OriginalFieldName | NVARCHAR(255) | Yes | Original field name |
| ConsolidatedFieldName | NVARCHAR(100) | Yes | Standard field name |
| Priority | INT | Yes | Mapping precedence metadata |
| IsActive | BIT | Yes | Mapping status |
| CreatedAt | DATETIME2(3) | Yes | Creation timestamp |

### Example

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

### Important

The FieldMappings table does not automatically transform data.

If the application later uses SQL-managed mappings, the extraction process must explicitly read and apply them.

Until then, the Python normalization logic remains the operational source of truth.

---

# 6. Database Indexes

Indexes are defined in:

`indexes/002_create_indexes.sql`

## 6.1 Index Summary

| No. | Index | Table | Purpose |
|---|---|---|---|
| 1 | IX_ExtractionRuns_Source_Started | ExtractionRuns | Extraction history |
| 2 | IX_OpportunityGroups_ExtractDate | OpportunityGroups | Group pagination |
| 3 | IX_Opportunities_SourceRowID | Opportunities | Opportunity matching |
| 4 | IX_Opportunities_ReviewStatus | Opportunities | Review filtering |
| 5 | IX_Opportunities_Deadline | Opportunities | Deadline filtering |
| 6 | IX_Opportunities_FirstSeenAt | Opportunities | New Today KPI |
| 7 | IX_OpportunityGroupItems_Opportunity | OpportunityGroupItems | Reverse membership lookup |
| 8 | IX_OpportunityReviews_Opportunity | OpportunityReviews | Review history |
| 9 | IX_FieldMappings_Lookup | FieldMappings | Mapping lookup |

## 6.2 Detailed Index Descriptions

### Index 1 — IX_ExtractionRuns_Source_Started

**Columns:** SourceID, StartedAt DESC

Supports finding recent extraction executions for a selected source.

Typical use:

- Extraction history.
- Recent execution lookup.
- Source-level monitoring.

### Index 2 — IX_OpportunityGroups_ExtractDate

**Columns:** ExtractDate DESC, GroupID DESC

Supports ordering groups by extraction date.

The GroupID serves as a deterministic tie-breaker.

Typical use:

- Screen B sorting.
- Server-side pagination.
- Recent group listings.

### Index 3 — IX_Opportunities_SourceRowID

**Columns:** SourceID, SourceRowID

A filtered non-unique index that excludes NULL SourceRowID values.

Supports matching newly extracted records against existing opportunities.

It does not by itself prevent duplicates.

### Index 4 — IX_Opportunities_ReviewStatus

**Columns:** ReviewStatus, AnalysisStatus

Supports review and analysis filtering.

Typical use:

- Pending Review KPI.
- Under Analysis KPI.
- Review summary.

### Index 5 — IX_Opportunities_Deadline

**Column:** Deadline

Supports deadline-based range queries.

Typical use:

- Due in 7 Days.
- Deadline filtering.
- Upcoming opportunity lists.

### Index 6 — IX_Opportunities_FirstSeenAt

**Column:** FirstSeenAt

Supports identifying opportunities first discovered during a specified period.

Typical use:

- New Today KPI.
- Discovery date reports.

### Index 7 — IX_OpportunityGroupItems_Opportunity

**Column:** OpportunityID

Supports finding extraction groups associated with one opportunity.

The composite primary key already supports finding opportunities by GroupID.

### Index 8 — IX_OpportunityReviews_Opportunity

**Columns:** OpportunityID, ReviewedAt DESC, ReviewID DESC

Supports retrieving review history in newest-first order.

### Index 9 — IX_FieldMappings_Lookup

**Columns:** OriginalFieldName, SourceID

Supports source-field mapping lookup.

Used only when the optional FieldMappings configuration is required.

## 6.3 Index Performance Diagram

```mermaid
flowchart TD
    A["Power Apps Query"] --> B["Azure SQL Query Optimizer"]
    B --> C{"Suitable Index Available?"}

    C -->|Yes| D["Possible Index Seek"]
    C -->|No| E["Possible Scan"]

    D --> F["Return Results"]
    E --> F
```

The SQL optimizer determines the actual execution plan.

Indexes can improve performance but do not guarantee an index seek.

Index effectiveness must be validated using actual query plans and workloads.

---

# 7. SQL Views

Views are defined in:

`views/003_create_views.sql`

Three views support the Power Apps screens.

| View | Screen | Purpose |
|---|---|---|
| vwOpportunityGroups | Screen B | Group listing |
| vwOpportunityCatalog | Screen C | Catalog listing |
| vwDashboardSummary | Screen A | KPI summary |

---

## 7.1 vwOpportunityGroups

### Purpose

Provides the RFx Opportunity Groups dataset.

Combines group, source, extraction, and opportunity membership information.

### Source Tables

- OpportunityGroups
- ExtractionRuns
- Sources
- OpportunityGroupItems

### Returned Columns

| Column | Description |
|---|---|
| GroupID | Opportunity group identifier |
| RunID | Extraction run identifier |
| ExtractDate | Extraction date |
| SourceID | Source identifier |
| SourceName | Source name |
| OpportunityCount | Associated opportunity count |
| GroupStatus | Group status |
| ModifiedBy | Last modifying user/process |
| ModifiedAt | Modification timestamp |
| ExtractionStartedAt | Extraction start |
| ExtractionCompletedAt | Extraction completion |
| ExtractionStatus | Run status |

### View Diagram

```mermaid
flowchart TD
    A["OpportunityGroups"] --> D["vwOpportunityGroups"]
    B["ExtractionRuns + Sources"] --> D
    C["OpportunityGroupItems"] --> D

    D --> E["RFx Opportunity Groups"]
```

### Example Query

```sql
SELECT *
FROM dbo.vwOpportunityGroups
ORDER BY ExtractDate DESC, GroupID DESC;
```

### Pagination

This view does not perform pagination itself.

The `usp_GetOpportunityGroupsPaged` procedure performs filtering, ordering, and pagination using the view.

---

## 7.2 vwOpportunityCatalog

### Purpose

Returns opportunities associated with an extraction group.

### Source Tables

- OpportunityGroupItems
- OpportunityGroups
- Opportunities
- Sources

### Returned Information

- Group identifier.
- Extraction date.
- Opportunity identifier.
- Agency.
- Solicitation ID.
- Title.
- Description.
- Procurement type.
- RFx type.
- Published date.
- Deadline.
- Calculated days remaining.
- Source information.
- Review status.
- Analysis status.
- Reason for inclusion.
- Tracking timestamps.

### View Diagram

```mermaid
flowchart TD
    A["OpportunityGroupItems"] --> D["vwOpportunityCatalog"]
    B["Opportunities"] --> D
    C["OpportunityGroups + Sources"] --> D

    D --> E["RFx Catalog"]
```

### Example Query

```sql
SELECT *
FROM dbo.vwOpportunityCatalog
WHERE GroupID = 1001
ORDER BY OpportunityID DESC;
```

### DueInDays Calculation

The view calculates the number of calendar days remaining until the deadline.

A negative value means the deadline date has already passed.

The current implementation uses UTC calendar dates.

### Pagination

The `usp_GetOpportunityCatalogPaged` procedure handles pagination for a selected group.

---

## 7.3 vwDashboardSummary

### Purpose

Returns a single summary row for the Home Overview dashboard.

### Source Tables

- Opportunities
- ExtractionRuns

### Opportunity Metrics

| Metric | Description |
|---|---|
| TotalOpportunities | Master opportunity count |
| NewToday | First discovered today |
| PendingReview | ReviewStatus = TBD |
| UnderAnalysis | AnalysisStatus = InProgress |
| DueIn7Days | Opportunities due within the configured period |
| ReviewTBD | Opportunities marked TBD |
| ReviewAnalyze | Opportunities marked Analyze |
| ReviewSkip | Opportunities marked Skip |

### Extraction Metrics

| Metric | Description |
|---|---|
| SuccessfulRuns | Successful executions |
| NoNewRecordsRuns | Completed runs without new records |
| FailedRuns | Failed executions |
| LastRunAt | Latest execution start |
| LastSuccessfulExtractionAt | Latest successful completion |
| SuccessRate | Successful completed runs / total completed runs |

### Success Rate Formula

```text
SuccessRate =
    (Success + NoNewRecords)
    ------------------------ × 100
    (Success + NoNewRecords + Failed)
```

Running executions are excluded.

### View Diagram

```mermaid
flowchart TD
    A["Opportunities"] --> C["Opportunity Statistics"]
    B["ExtractionRuns"] --> D["Extraction Statistics"]

    C --> E["vwDashboardSummary"]
    D --> E

    E --> F["RFx Overview Dashboard"]
```

### Example Query

```sql
SELECT *
FROM dbo.vwDashboardSummary;
```

### Notes

- Returns one row.
- Calculates metrics across all sources.
- Uses UTC date calculations.
- Does not require pagination.
- SuccessRate includes NoNewRecords as a successful execution.
- The seven-day deadline window requires final business confirmation.

---

# 8. Stored Procedures

Stored procedures are defined in:

`procedures/004_pagination.sql`

The current implementation contains two stored procedures.

| No. | Stored Procedure | Screen | Purpose |
|---|---|---|---|
| 1 | usp_GetOpportunityGroupsPaged | Screen B | Group filtering and pagination |
| 2 | usp_GetOpportunityCatalogPaged | Screen C | Catalog filtering and pagination |

## 8.1 Why Stored Procedures Are Used

The application may contain thousands of procurement opportunities and extraction groups.

Retrieving the entire dataset for every screen interaction would increase:

- Database traffic.
- Power Apps data transfer.
- Application memory usage.
- Initial loading time.
- Client-side filtering overhead.

Stored procedures allow the database to return only the requested page of records.

### General Pagination Flow

```mermaid
flowchart TD
    A["Power Apps Request"] --> B["Stored Procedure"]

    B --> C["SQL View"]

    C --> D["Apply Filters"]

    D --> E["Calculate TotalRecords"]

    E --> F["Order Records"]

    F --> G["Select Requested Page"]

    G --> H["Return Page Data"]

    H --> I["Update Power Apps Gallery"]
```

### Common Pagination Parameters

| Parameter | Description |
|---|---|
| PageNumber | Requested page number |
| PageSize | Number of records per page |
| Search | Optional search text |
| Filters | Source, status, dates, and other criteria |

### Common Response Columns

| Column | Description |
|---|---|
| TotalRecords | Total records matching filters |
| PageNumber | Requested page |
| PageSize | Requested page size |
| Other columns | Records for the requested page |

---

# 9. Stored Procedure 1 — usp_GetOpportunityGroupsPaged

## 9.1 Purpose

The `usp_GetOpportunityGroupsPaged` stored procedure provides server-side filtering and pagination for Screen B: RFx Opportunity Groups.

Instead of retrieving every group, it returns only the records requested by the application.

## 9.2 Data Source

```sql
dbo.vwOpportunityGroups
```

The view combines:

- OpportunityGroups
- ExtractionRuns
- Sources
- OpportunityGroupItems

## 9.3 Input Parameters

| Parameter | SQL Type | Default | Description |
|---|---|---|---|
| @PageNumber | INT | 1 | Requested page |
| @PageSize | INT | 20 | Number of rows |
| @Search | NVARCHAR(255) | NULL | Search text |
| @SourceID | INT | NULL | Procurement source |
| @FromDate | DATE | NULL | Minimum extraction date |
| @ToDate | DATE | NULL | Maximum extraction date |
| @Status | NVARCHAR(30) | NULL | Group status |

### PageNumber

Controls which page is returned.

Example:

- 1 = First page
- 2 = Second page
- 3 = Third page

### PageSize

Controls how many records are returned.

Supported values: 1 through 100.

Example:

- PageSize = 10
- PageSize = 20
- PageSize = 50
- PageSize = 100

### Search

Searches the following fields:

- SourceName
- GroupID

Search is implemented using SQL LIKE.

### SourceID

Filters groups for one procurement source.

When NULL, groups from all sources are included.

### FromDate and ToDate

Restrict results by ExtractDate.

Both boundaries are inclusive.

### Status

Filters groups by GroupStatus.

Current supported values:

- Open
- Closed

## 9.4 Processing Logic

The procedure performs these steps:

1. Validate page number and page size.
2. Validate the extraction date range.
3. Normalize blank search and status parameters to NULL.
4. Read records from vwOpportunityGroups.
5. Apply search and filter conditions.
6. Calculate TotalRecords before pagination.
7. Order by ExtractDate DESC and GroupID DESC.
8. Assign row numbers.
9. Return only rows belonging to the requested page.

### Processing Diagram

```mermaid
flowchart TD
    A["Request Groups"] --> B["Validate Parameters"]

    B --> C["Read vwOpportunityGroups"]

    C --> D["Apply Search and Filters"]

    D --> E["COUNT_BIG TotalRecords"]

    E --> F["Sort by ExtractDate DESC, GroupID DESC"]

    F --> G["Select PageNumber and PageSize"]

    G --> H["Return Filtered Page"]
```

## 9.5 Sorting

The procedure uses:

```sql
ORDER BY ExtractDate DESC, GroupID DESC
```

This ensures:

- Most recent extraction dates appear first.
- Groups with identical dates have deterministic ordering.

## 9.6 Pagination Calculation

```sql
DECLARE @Offset BIGINT =
    (CAST(@PageNumber AS BIGINT) - 1) * @PageSize;
```

For example:

| PageNumber | PageSize | Offset |
|---|---:|---:|
| 1 | 20 | 0 |
| 2 | 20 | 20 |
| 3 | 20 | 40 |
| 4 | 20 | 60 |

The procedure returns rows after the calculated offset, up to PageSize records.

## 9.7 Returned Columns

| Column | Purpose |
|---|---|
| GroupID | Group identifier |
| RunID | Extraction execution |
| ExtractDate | Extraction date |
| SourceID | Source identifier |
| SourceName | Source display name |
| OpportunityCount | Associated opportunity count |
| GroupStatus | Group status |
| ModifiedBy | Last modifying user/process |
| ModifiedAt | Modification timestamp |
| ExtractionStartedAt | Extraction start |
| ExtractionCompletedAt | Extraction completion |
| ExtractionStatus | Execution status |
| TotalRecords | Total matching group count |
| PageNumber | Requested page |
| PageSize | Requested page size |

## 9.8 Example Execution

```sql
EXEC dbo.usp_GetOpportunityGroupsPaged
    @PageNumber = 1,
    @PageSize = 20,
    @Search = NULL,
    @SourceID = NULL,
    @FromDate = NULL,
    @ToDate = NULL,
    @Status = NULL;
```

### Filtered Example

```sql
EXEC dbo.usp_GetOpportunityGroupsPaged
    @PageNumber = 2,
    @PageSize = 20,
    @Search = 'PASSPort',
    @SourceID = 1,
    @FromDate = '2026-12-01',
    @ToDate = '2026-12-31',
    @Status = 'Open';
```

The example searches PASSPort groups from December 2026 and returns page 2.

## 9.9 Power Apps Screen B Mapping

| Screen B Element | Procedure Field |
|---|---|
| OG ID | GroupID |
| Extract Date | ExtractDate |
| Source | SourceName |
| Count | OpportunityCount |
| Status | GroupStatus |
| Modified By | ModifiedBy |
| Modified Date & Time | ModifiedAt |
| Total Records | TotalRecords |
| Current Page | PageNumber |
| Page Size | PageSize |

The View Opportunities action passes GroupID to Screen C.

---

# 10. Stored Procedure 2 — usp_GetOpportunityCatalogPaged

## 10.1 Purpose

The `usp_GetOpportunityCatalogPaged` stored procedure returns a paginated list of opportunities belonging to the selected extraction group.

It supports Screen C: RFx Catalog.

## 10.2 Data Source

```sql
dbo.vwOpportunityCatalog
```

The view combines:

- OpportunityGroupItems
- OpportunityGroups
- Opportunities
- Sources

## 10.3 Input Parameters

| Parameter | SQL Type | Default | Description |
|---|---|---|---|
| @GroupID | BIGINT | Required | Selected group |
| @PageNumber | INT | 1 | Requested page |
| @PageSize | INT | 20 | Number of rows |
| @Search | NVARCHAR(255) | NULL | Search text |
| @ReviewStatus | NVARCHAR(30) | NULL | Review decision |
| @FromDate | DATE | NULL | Minimum deadline |
| @ToDate | DATE | NULL | Maximum deadline |

### GroupID

Required.

Identifies the extraction group selected from Screen B.

The stored procedure returns only opportunities belonging to this group.

### Search

Searches the following fields:

- Title
- Agency
- SolicitationID
- OpportunityID

### ReviewStatus

Filters opportunities by current review decision.

Supported values:

- TBD
- Analyze
- Skip

### Date Filters

The current procedure filters by Deadline.

This is separate from the ExtractDate filters used on Screen B.

The ToDate condition includes all times on the selected end date.

## 10.4 Processing Logic

1. Validate GroupID.
2. Validate pagination parameters.
3. Validate deadline date range.
4. Read records from vwOpportunityCatalog.
5. Filter by GroupID.
6. Apply search and review filters.
7. Apply deadline range.
8. Calculate TotalRecords.
9. Sort by OpportunityID descending.
10. Return only the requested page.

### Processing Diagram

```mermaid
flowchart TD
    A["Select Group in Screen B"] --> B["Pass GroupID"]

    B --> C["usp_GetOpportunityCatalogPaged"]

    C --> D["Read vwOpportunityCatalog"]

    D --> E["Filter by GroupID"]

    E --> F["Apply Search, Review, Deadline Filters"]

    F --> G["Calculate TotalRecords"]

    G --> H["Order by OpportunityID DESC"]

    H --> I["Select Requested Page"]

    I --> J["RFx Catalog"]
```

## 10.5 Sorting

```sql
ORDER BY OpportunityID DESC
```

Opportunities with higher internal identifiers appear first.

This is deterministic but does not necessarily represent the latest publication or discovery date.

## 10.6 Returned Columns

### Group Information

- GroupID
- ExtractDate
- GroupStatus

### Opportunity Information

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

### Source Information

- SourceID
- SourceName
- SourceURL

### Workflow Information

- ReviewStatus
- AnalysisStatus

### Tracking Information

- ReasonForInclusion
- LinkedAt
- FirstSeenAt
- LastSeenAt
- ModifiedAt

### Pagination Information

- TotalRecords
- PageNumber
- PageSize

## 10.7 Example Execution

```sql
EXEC dbo.usp_GetOpportunityCatalogPaged
    @GroupID = 1001,
    @PageNumber = 1,
    @PageSize = 20,
    @Search = NULL,
    @ReviewStatus = NULL,
    @FromDate = NULL,
    @ToDate = NULL;
```

### Filtered Example

```sql
EXEC dbo.usp_GetOpportunityCatalogPaged
    @GroupID = 1001,
    @PageNumber = 2,
    @PageSize = 20,
    @Search = 'IT',
    @ReviewStatus = 'TBD',
    @FromDate = '2026-12-01',
    @ToDate = '2026-12-31';
```

This returns the second page of matching opportunities from the selected group.

## 10.8 Power Apps Screen C Mapping

| Screen C Element | Procedure Field |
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
| Total Records | TotalRecords |
| Current Page | PageNumber |
| Page Size | PageSize |

---

# 11. Pagination Design

## 11.1 Page Number Pagination

The current implementation uses page-number-based pagination.

Users can select:

- Previous page
- Next page
- Different page sizes

Each page request retrieves only a subset of matching records.

## 11.2 Pagination Example

Assume:

- TotalRecords = 1,085
- PageSize = 20
- PageNumber = 1

Total pages:

```text
TotalPages = CEILING(1085 / 20)
           = 55
```

### Example Page Ranges

| Page | Records |
|---|---|
| 1 | 1–20 |
| 2 | 21–40 |
| 3 | 41–60 |
| 54 | 1061–1080 |
| 55 | 1081–1085 |

## 11.3 Power Apps Pagination Variables

Recommended variables:

| Variable | Purpose |
|---|---|
| varPageNumber | Current page |
| varPageSize | Requested page size |
| varTotalRecords | Matching record count |
| varTotalPages | Calculated total pages |
| varSelectedGroupID | Current group |

### Calculate Total Pages

```powerfx
Set(
    varTotalPages,
    RoundUp(varTotalRecords / varPageSize, 0)
)
```

### Next Page

```powerfx
If(
    varPageNumber < varTotalPages,
    Set(varPageNumber, varPageNumber + 1)
)
```

### Previous Page

```powerfx
If(
    varPageNumber > 1,
    Set(varPageNumber, varPageNumber - 1)
)
```

After updating the page number, the application must invoke the relevant stored procedure to load the new page.

## 11.4 Reset Pagination When Filters Change

When a user changes search criteria or filters:

1. Reset PageNumber to 1.
2. Apply the selected filters.
3. Call the stored procedure.
4. Update the displayed records.
5. Recalculate TotalPages.

This prevents an outdated page number from requesting a page beyond the new filtered result set.

## 11.5 Pagination and TotalRecords

The current stored procedures return TotalRecords as a repeated column on each result row.

For example:

| GroupID | SourceName | TotalRecords | PageNumber |
|---|---|---:|---:|
| 1001 | PASSPort | 1085 | 1 |
| 1002 | CROL | 1085 | 1 |
| 1003 | SAM.gov | 1085 | 1 |

The application reads TotalRecords from the returned data.

### Empty Page Limitation

When a request returns no rows, TotalRecords is not available in the result.

This can happen when:

- No records match the filters.
- The requested page exceeds the last available page.
- Records are deleted or filtered while the user navigates.

A future enhancement may use:

- A separate count procedure.
- An output parameter, after connector compatibility validation.
- A unified result structure containing pagination metadata.

## 11.6 OFFSET vs. Keyset Pagination

The current design implements page-number pagination using a ROW_NUMBER-based query.

This allows navigation to arbitrary page numbers.

For very large datasets, keyset pagination can offer better performance for sequential navigation.

Keyset pagination may be considered later if dataset size or query latency increases significantly.

## 11.7 Query Performance Considerations

Search conditions using:

```sql
LIKE '%' + @Search + '%'
```

may require scanning candidate rows.

The performance impact depends on:

- Record count.
- Search selectivity.
- Available indexes.
- Query execution plans.
- Source data distribution.

Further optimization may include:

- Full-text search.
- Dedicated search columns.
- Additional composite indexes.
- Query restructuring.
- Alternate pagination strategies.

---

# 12. Power Apps Integration

## 12.1 Screen Mapping

| Screen | SQL Source | Operation |
|---|---|---|
| RFx Overview | vwDashboardSummary | Read |
| RFx Opportunity Groups | usp_GetOpportunityGroupsPaged | Read |
| RFx Catalog | usp_GetOpportunityCatalogPaged | Read |
| Opportunity Details | Opportunities | Read |
| Review History | OpportunityReviews | Read |
| Save Review | Authorized transactional operation | Write |

## 12.2 Integration Diagram

```mermaid
flowchart TD
    A["Power Apps Canvas App"] --> B["Overview"]
    A --> C["RFx Groups"]
    A --> D["RFx Catalog"]

    B --> E["vwDashboardSummary"]

    C --> F["usp_GetOpportunityGroupsPaged"]

    D --> G["usp_GetOpportunityCatalogPaged"]

    F --> H["vwOpportunityGroups"]

    G --> I["vwOpportunityCatalog"]

    E --> J["Azure SQL Tables"]
    H --> J
    I --> J
```

## 12.3 Integration Notes

- The SQL Server connector is a Premium Power Apps connector.
- Connection permissions must follow least privilege.
- Views are used as read-oriented datasets.
- Stored procedures are used for filtered pagination.
- Result-set behavior must be tested in the actual Power Apps connector.
- SQL connector output size and execution limits must be considered.
- Application writes should use authorized transactional operations.
- Large data retrieval should remain server-side where possible.

---

# 13. Data Ingestion and Deduplication

## 13.1 Proposed Ingestion Flow

```mermaid
flowchart TD
    A["Extract Opportunity"] --> B["Normalize Fields"]

    B --> C{"Matching Opportunity Exists?"}

    C -->|No| D["INSERT New Opportunity"]

    C -->|Yes| E{"Business Fields Changed?"}

    E -->|Yes| F["UPDATE Opportunity"]

    E -->|No| G["No Business Field Update"]

    D --> H["Record Group Membership"]
    F --> H

    H --> I["Update Extraction Results"]
```

## 13.2 Matching Existing Opportunities

The ingestion process must identify existing opportunities using an agreed business key.

Candidate identifiers:

- SourceID + SourceRowID
- SourceID + SolicitationID
- Another source-specific key

The final matching key remains subject to validation.

## 13.3 Change Detection

For a matching opportunity, compare relevant business fields:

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

Exclude system-managed identifiers and workflow statuses from ordinary source-change detection.

## 13.4 Write Operations

| Condition | SQL Operation |
|---|---|
| No matching opportunity | INSERT |
| Matching opportunity with changed fields | UPDATE |
| Matching opportunity without changes | No business update |

## 13.5 Data Integrity Considerations

- Use database transactions.
- Avoid inserting duplicate opportunity records.
- Preserve source identifiers.
- Apply consistent NULL-handling rules.
- Avoid overwriting review decisions during ingestion.
- Update tracking timestamps according to agreed semantics.
- Keep extraction counts consistent with committed records.

---

# 14. SQLite to Azure SQL Migration

## 14.1 Migration Overview

Existing extraction data is stored in SQLite.

The initial migration will transfer appropriate historical data to Azure SQL.

## 14.2 Migration Diagram

```mermaid
flowchart TD
    A["SQLite Database"] --> B["Inspect Existing Schema"]

    B --> C["Map Columns and Relationships"]

    C --> D["Create Azure SQL Tables"]

    D --> E["Import Historical Records"]

    E --> F["Validate Data"]

    F --> G["Configure Ongoing Ingestion"]

    G --> H["Connect Power Apps"]
```

## 14.3 Migration Steps

1. Inspect SQLite database tables.
2. Identify relevant extraction records.
3. Determine required target mappings.
4. Prepare the Azure SQL schema.
5. Import source and opportunity data.
6. Populate extraction histories and groups where supported.
7. Validate identifiers and record counts.
8. Verify date and timestamp handling.
9. Verify foreign-key relationships.
10. Configure ongoing extraction ingestion.
11. Test Power Apps retrieval.

## 14.4 Validation Requirements

Validate:

- Total source records.
- Total opportunities.
- Unique identifiers.
- Published dates.
- Deadlines.
- Source relationships.
- Group memberships.
- Extraction records.
- Duplicate handling.
- Data completeness.

The SQLite schema and its actual contents must be inspected before a production migration script can be finalized.

---

# 15. Database Security

## 15.1 Access Responsibilities

Recommended access categories:

| Role | Responsibility |
|---|---|
| Database Administrator | Database provisioning and maintenance |
| Extraction Service | Authorized data ingestion |
| Application Reader | Read appropriate records |
| Review Service | Authorized review updates |
| Deployment Operator | Apply reviewed schema changes |

## 15.2 Security Requirements

- Encrypt database connections.
- Do not commit passwords or secrets.
- Use secure credential management.
- Restrict database access.
- Use least-privilege permissions.
- Validate input parameters.
- Use parameterized SQL statements.
- Maintain review history.
- Monitor extraction errors.

## 15.3 Data Integrity

Primary keys uniquely identify records.

Foreign keys enforce relationships between tables.

Check constraints validate supported status values and numeric ranges.

Application-level business rules remain necessary for workflow-specific validation.


## Timezone and Date Handling

### Overview

The RFx Opportunity Hub uses:

- **UTC** for database timestamp storage.
- **Eastern Time (America/New_York)** for dashboard reporting.
- **Source-defined timezone** for interpreting procurement deadlines before conversion.

Azure SQL Server uses `Eastern Standard Time` as its Windows timezone identifier, which automatically handles Eastern Standard Time (EST) and Eastern Daylight Time (EDT).

### Timestamp Storage

| Field | Storage Convention |
|---|---|
| ExtractionRuns.StartedAt | UTC |
| ExtractionRuns.CompletedAt | UTC |
| Opportunities.FirstSeenAt | UTC |
| Opportunities.LastSeenAt | UTC |
| Opportunities.CreatedAt | UTC |
| Opportunities.ModifiedAt | UTC |
| OpportunityGroups.ModifiedAt | UTC |
| OpportunityGroupItems.LinkedAt | UTC |
| OpportunityReviews.ReviewedAt | UTC |
| Opportunities.PublishedDate | UTC when timezone is known |
| Opportunities.Deadline | UTC when original timezone is known |
| Opportunities.UpdatedDate | UTC when timezone is known |
| OpportunityGroups.ExtractDate | Eastern calendar date |

### Data Ingestion Requirements

The Python extraction process should:

1. Identify the original source timezone.
2. Convert timezone-aware timestamps to UTC.
3. Preserve the actual deadline instant.
4. Avoid interpreting timezone-naive timestamps as UTC without confirmation.
5. Preserve date-only deadlines as calendar dates until their meaning is established.
6. Populate operational timestamps in UTC.

### Power Apps Reporting

Dashboard calculations use Eastern Time:

| KPI | Reporting Rule |
|---|---|
| New Today | Opportunities first discovered on the current Eastern calendar date |
| Due in 7 Days | Opportunities due today or during the next six Eastern calendar dates |
| DueInDays | Difference between the deadline's Eastern date and today's Eastern date |
| Last Run | UTC timestamp, converted for display where appropriate |

### SQL Timezone Conversion

```sql
SELECT
    SYSUTCDATETIME() AS CurrentUTC,
    SYSUTCDATETIME()
        AT TIME ZONE 'UTC'
        AT TIME ZONE 'Eastern Standard Time'
        AS CurrentEasternTime;
```

### Important Assumptions

- `DATETIME2` does not retain timezone information.
- The current SQL views assume stored deadline timestamps are UTC.
- A source-specific timezone strategy is required before production ingestion.
- Date-only deadlines must not automatically be interpreted as midnight UTC.
- Historical timestamps imported from SQLite require timezone validation.

### Open Decision

The extraction team must confirm whether source deadlines contain timezone offsets, local times, or date-only values.

---

# 16. Deployment Instructions

## 16.1 Prerequisites

Before deployment, ensure:

- An Azure subscription is available.
- An Azure SQL Database has been created.
- Authorized database access has been granted.
- A compatible SQL client is configured.
- The proposed schema has been reviewed.

## 16.2 Script Execution Order

```text
1. schema/001_create_tables.sql
2. indexes/002_create_indexes.sql
3. views/003_create_views.sql
4. procedures/004_pagination.sql
```

## 16.3 Verify Tables

```sql
SELECT name
FROM sys.tables
WHERE schema_id = SCHEMA_ID('dbo')
ORDER BY name;
```

## 16.4 Verify Indexes

```sql
SELECT
    OBJECT_NAME(object_id) AS TableName,
    name AS IndexName,
    type_desc AS IndexType
FROM sys.indexes
WHERE name IS NOT NULL
ORDER BY TableName, IndexName;
```

## 16.5 Verify Views

```sql
SELECT name
FROM sys.views
WHERE schema_id = SCHEMA_ID('dbo')
ORDER BY name;
```

## 16.6 Verify Stored Procedures

```sql
SELECT name
FROM sys.procedures
WHERE schema_id = SCHEMA_ID('dbo')
ORDER BY name;
```

## 16.7 Test Dashboard View

```sql
SELECT *
FROM dbo.vwDashboardSummary;
```

## 16.8 Test Group Pagination

```sql
EXEC dbo.usp_GetOpportunityGroupsPaged
    @PageNumber = 1,
    @PageSize = 20;
```

## 16.9 Test Catalog Pagination

```sql
EXEC dbo.usp_GetOpportunityCatalogPaged
    @GroupID = 1001,
    @PageNumber = 1,
    @PageSize = 20;
```

Replace the sample GroupID with a valid group identifier.

## 16.10 Deployment Considerations

The initial table script uses CREATE TABLE statements and is intended for deployment to a new database.

It is not designed to be repeatedly executed against an existing database without modification.

Future schema changes should use migration scripts with explicit upgrade and rollback considerations.

---

# 17. Open Design Decisions

The following items require confirmation before production deployment.

| Decision | Status |
|---|---|
| Final opportunity matching key | Pending |
| Extraction group creation rules | Pending |
| Master records versus historical snapshots | Pending |
| FieldMappings operational usage | Pending |
| Date and timezone normalization | Pending |
| Review action authorization | Pending |
| Seven-day KPI definition | Pending |
| Azure SQL subscription and access | Pending |
| Power Apps Premium licensing | Pending |
| Stored procedure connector compatibility | Pending |
| Empty-page pagination metadata handling | Pending |
| Final ERD and schema approval | Pending |

---

# 18. Current Design Limitations

The database design is a proposed initial implementation.

Known limitations include:

1. The unique business opportunity key is not finalized.
2. Complete historical opportunity snapshots are not stored.
3. Review history records decisions, not every data modification.
4. ModifiedAt requires explicit update logic.
5. LastSeenAt requires ingestion maintenance.
6. The mapping table does not perform automatic normalization.
7. Group creation rules are not finalized.
8. Dashboard calculations currently use UTC.
9. Search uses wildcard matching that may require scanning.
10. Pagination count metadata is unavailable when no rows are returned.
11. Large OFFSET/page-number requests may become more expensive.
12. Concurrent inserts or updates may change page membership between requests.
13. Stored procedure output must be tested with the actual Power Apps SQL connector.
14. Database-level unique business constraints remain pending.
15. Row-level security has not been implemented.
16. Production migration and rollback procedures remain to be completed.

---

# 19. Next Development Tasks

- [x] Define initial database tables
- [x] Define primary and foreign keys
- [x] Prepare indexes
- [x] Prepare SQL views
- [x] Prepare pagination stored procedures
- [x] Document database architecture
- [x] Document ERD and relationships
- [x] Document pagination behavior
- [ ] Review and approve database design
- [ ] Confirm ingestion matching rules
- [ ] Obtain Azure SQL access
- [ ] Deploy the database schema
- [ ] Verify tables, constraints, and indexes
- [ ] Test SQL views
- [ ] Test pagination procedures
- [ ] Validate Power Apps connector outputs
- [ ] Import sample or historical data
- [ ] Validate extraction ingestion
- [ ] Complete application integration
- [ ] Conduct performance testing
- [ ] Complete production readiness review

---

# 20. Project Information

| Property | Value |
|---|---|
| Project | IBC RFx Opportunity Hub |
| Database | Azure SQL Database |
| Repository | ibc-rfx-database |
| Schema Version | 1.1 |
| Design Status | Proposed |
| Application | Microsoft Power Apps |
| Extraction Platform | Python |

This documentation describes the proposed Azure SQL database architecture and should be updated whenever approved database changes are introduced.
