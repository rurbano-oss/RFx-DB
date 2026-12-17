/*
IBC RFx Opportunity Hub - 011 Full historical import + extraction-run backfill
Target: Azure SQL / dbo.RFxImportStaging_02

IMPORTANT
- This is a reconstructed script for the CURRENT modified DEV schema, not a byte-for-byte
  reproduction of an earlier repository 011 script.
- Requires dbo.OpportunityGroups.SourceID and nullable RunID.
- Requires dbo.ExtractionRuns.ExtractDate, and RunStatus='Success' must be allowed.
- Historical Extraction_Date in staging was provisionally derived from Updated_Date.
  It is NOT verified extraction history. Backfilled runs are marked DEV SIMULATION.
- NewRecords/UpdatedRecords are set to zero (unknown), NOT invented values.
- Assumes (SourceID, SourceRowID) is a stable cross-import identifier. If not, STOP:
  agree on a stable identifier with Mohan before running.
- This script does NOT update review decisions, modify SharePoint, or populate
  dbo.IBCSelectedOpportunities.
- Run preflight first; entire load is transactional.
*/

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'ibc-sql-dev-db'
    THROW 51000, 'Unexpected database. Select ibc-sql-dev-db.', 1;

IF OBJECT_ID(N'dbo.RFxImportStaging_02', 'U') IS NULL
    THROW 51001, 'Missing staging table dbo.RFxImportStaging_02.', 1;

IF COL_LENGTH(N'dbo.OpportunityGroups', N'SourceID') IS NULL
    THROW 51002, 'OpportunityGroups.SourceID is required.', 1;

IF COL_LENGTH(N'dbo.ExtractionRuns', N'ExtractDate') IS NULL
    THROW 51003, 'ExtractionRuns.ExtractDate is required. Apply simplified schema migration first.', 1;

-- Verify the staging columns and correct the source SELECT below if the CSV header changed.
IF EXISTS (
    SELECT required.name
    FROM (VALUES (N'Row_ID'),(N'Source_Name'),(N'Source_URL'),(N'Agency'),
                 (N'Solicitation_ID'),(N'Title'),(N'Description'),(N'Category'),
                 (N'Division'),(N'Notification_Type'),(N'RFx_Type'),
                 (N'Published_Date'),(N'Deadline'),(N'Opportunity_URL'),
                 (N'Updated_Date'),(N'Extraction_Date')) AS required(name)
    WHERE COL_LENGTH(N'dbo.RFxImportStaging_02', required.name) IS NULL
)
    THROW 51004, 'Staging columns do not match the import mapping. Inspect INFORMATION_SCHEMA.COLUMNS.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    -- 1. Normalize the staged records. SourceName UNKNOWN is DEV-only, not a validated source.
    SELECT
        CONVERT(NVARCHAR(150), LEFT(COALESCE(NULLIF(LTRIM(RTRIM(CONVERT(NVARCHAR(MAX), st.Source_Name))), N''), N'UNIDENTIFIED'), 150)) AS SourceName,
        CONVERT(NVARCHAR(2048), NULLIF(LTRIM(RTRIM(CONVERT(NVARCHAR(MAX), st.Source_URL))), N'')) AS SourceURL,
        CONVERT(NVARCHAR(100), NULLIF(LTRIM(RTRIM(CONVERT(NVARCHAR(MAX), st.Row_ID))), N'')) AS SourceRowID,
        CONVERT(NVARCHAR(300), NULLIF(LTRIM(RTRIM(CONVERT(NVARCHAR(MAX), st.Agency))), N'')) AS Agency,
        CONVERT(NVARCHAR(255), NULLIF(LTRIM(RTRIM(CONVERT(NVARCHAR(MAX), st.Solicitation_ID))), N'')) AS SolicitationID,
        CONVERT(NVARCHAR(MAX), st.Title) AS Title,
        CONVERT(NVARCHAR(MAX), st.Description) AS Description,
        CONVERT(NVARCHAR(255), st.Category) AS Category,
        CONVERT(NVARCHAR(255), st.Division) AS Division,
        CONVERT(NVARCHAR(150), st.Notification_Type) AS ProcurementType,
        CONVERT(NVARCHAR(100), st.RFx_Type) AS RFxType,
        TRY_CONVERT(DATETIME2(3), NULLIF(CONVERT(NVARCHAR(100), st.Published_Date), N'')) AS PublishedDate,
        TRY_CONVERT(DATETIME2(3), NULLIF(CONVERT(NVARCHAR(100), st.Deadline), N'')) AS Deadline,
        CONVERT(NVARCHAR(2048), st.Opportunity_URL) AS OpportunityURL,
        TRY_CONVERT(DATETIME2(3), NULLIF(CONVERT(NVARCHAR(100), st.Updated_Date), N'')) AS UpdatedDate,
        TRY_CONVERT(DATE, st.Extraction_Date) AS ExtractDate
    INTO #RawStage
    FROM dbo.RFxImportStaging_02 AS st;

    IF EXISTS (SELECT 1 FROM #RawStage WHERE SourceRowID IS NULL OR ExtractDate IS NULL)
        THROW 51005, 'Null Row_ID or Extraction_Date found: resolve before importing.', 1;

    -- A Row_ID generated independently for each CSV is not stable across imports.
    -- Duplicate source/row/date values are rejected rather than arbitrarily discarded.
    IF EXISTS (
        SELECT 1 FROM #RawStage
        GROUP BY SourceName, SourceRowID, ExtractDate
        HAVING COUNT(*) > 1
    ) THROW 51006, 'Duplicate (Source, Row_ID, ExtractDate) in staging.', 1;

    -- 2. Source directory: insert missing sources, preserve existing source names and IDs.
    INSERT dbo.Sources (SourceName, SourceURL)
    SELECT r.SourceName, MAX(r.SourceURL)
    FROM #RawStage r
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.Sources s WITH (UPDLOCK, HOLDLOCK)
        WHERE s.SourceName = r.SourceName
    )
    GROUP BY r.SourceName;

    -- Source ID mapping, including existing records.
    SELECT r.*, s.SourceID
    INTO #Stage
    FROM #RawStage r
    JOIN dbo.Sources s ON s.SourceName = r.SourceName;

    -- Rows can recur on different dates. A single master opportunity is identified
    -- by SourceID + SourceRowID; choose latest staged version as master details.
    SELECT *
    INTO #MasterStage
    FROM (
        SELECT st.*, ROW_NUMBER() OVER (
            PARTITION BY st.SourceID, st.SourceRowID
            ORDER BY st.ExtractDate DESC, st.UpdatedDate DESC
        ) AS rn
        FROM #Stage st
    ) ranked
    WHERE rn = 1;

    -- Prevent ambiguous updates if existing master contains duplicated match keys.
    IF EXISTS (
        SELECT 1 FROM dbo.Opportunities o
        JOIN (SELECT DISTINCT SourceID, SourceRowID FROM #MasterStage) st
          ON st.SourceID = o.SourceID AND st.SourceRowID = o.SourceRowID
        GROUP BY o.SourceID, o.SourceRowID
        HAVING COUNT(*) > 1
    ) THROW 51007, 'Master has multiple Opportunities for same SourceID/SourceRowID.', 1;

    -- 3. Insert previously unseen master opportunities.
    -- Import never overwrites ReviewStatus / analysis / pursuit / review history.
    INSERT dbo.Opportunities (
        SourceID, SourceRowID, Agency, SolicitationID, Title, Description,
        Category, Division, ProcurementType, RFxType, PublishedDate,
        Deadline, OpportunityURL, UpdatedDate
    )
    SELECT
        st.SourceID, st.SourceRowID, st.Agency, st.SolicitationID, st.Title,
        st.Description, st.Category, st.Division, st.ProcurementType,
        st.RFxType, st.PublishedDate, st.Deadline, st.OpportunityURL, st.UpdatedDate
    FROM #MasterStage st
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.Opportunities o WITH (UPDLOCK, HOLDLOCK)
        WHERE o.SourceID = st.SourceID AND o.SourceRowID = st.SourceRowID
    );
    DECLARE @NewMasterRows INT = @@ROWCOUNT;

    -- Existing matched records are left unchanged in this historical backfill.
    -- Normal production UPSERT policy should be implemented separately with Mohan.

    -- 4. Create missing opportunity groups (one per source + provisional extract date).
    INSERT dbo.OpportunityGroups (SourceID, ExtractDate)
    SELECT DISTINCT st.SourceID, st.ExtractDate
    FROM #Stage st
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.OpportunityGroups g WITH (UPDLOCK, HOLDLOCK)
        WHERE g.SourceID = st.SourceID AND g.ExtractDate = st.ExtractDate
    );
    DECLARE @NewGroups INT = @@ROWCOUNT;

    -- 5. Create missing group-to-master mappings; no duplicate group memberships.
    INSERT dbo.OpportunityGroupItems (GroupID, OpportunityID)
    SELECT DISTINCT g.GroupID, o.OpportunityID
    FROM #Stage st
    JOIN dbo.OpportunityGroups g
      ON g.SourceID = st.SourceID AND g.ExtractDate = st.ExtractDate
    JOIN dbo.Opportunities o
      ON o.SourceID = st.SourceID AND o.SourceRowID = st.SourceRowID
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.OpportunityGroupItems gi WITH (UPDLOCK, HOLDLOCK)
        WHERE gi.GroupID = g.GroupID AND gi.OpportunityID = o.OpportunityID
    );
    DECLARE @NewGroupItems INT = @@ROWCOUNT;

    -- 6. Backfill a DEV SIMULATION run for groups with no RunID.
    -- No real run logs exist for historical CSVs, so Success is a test placeholder.
    -- Do not claim historical NewRecords/UpdatedRecords statistics: both are zero.
    DECLARE @GroupID BIGINT, @SourceID INT, @ExtractDate DATE,
            @RunID BIGINT, @Extracted INT, @CreatedRuns INT = 0;

    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
        SELECT DISTINCT g.GroupID, g.SourceID, g.ExtractDate
        FROM dbo.OpportunityGroups g
        JOIN (SELECT DISTINCT SourceID, ExtractDate FROM #Stage) st
          ON g.SourceID = st.SourceID AND g.ExtractDate = st.ExtractDate
        WHERE g.RunID IS NULL
        ORDER BY g.GroupID;

    OPEN c;
    FETCH NEXT FROM c INTO @GroupID, @SourceID, @ExtractDate;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SELECT @Extracted = COUNT(*)
        FROM dbo.OpportunityGroupItems
        WHERE GroupID = @GroupID;

        INSERT dbo.ExtractionRuns
            (SourceID, ExtractDate, RunStatus, RecordsExtracted,
             NewRecords, UpdatedRecords, ErrorMessage)
        VALUES
            (@SourceID, @ExtractDate, N'Success', @Extracted,
             0, 0, N'DEV SIMULATION - historical CSV import; extraction date is provisional');

        SET @RunID = CONVERT(BIGINT, SCOPE_IDENTITY());
        UPDATE dbo.OpportunityGroups SET RunID = @RunID WHERE GroupID = @GroupID;
        SET @CreatedRuns += 1;
        FETCH NEXT FROM c INTO @GroupID, @SourceID, @ExtractDate;
    END;
    CLOSE c;
    DEALLOCATE c;

    COMMIT TRANSACTION;

    SELECT @NewMasterRows AS NewOpportunities,
           @NewGroups AS NewGroups,
           @NewGroupItems AS NewGroupItems,
           @CreatedRuns AS BackfilledDevRuns;

    SELECT N'Sources' AS TableName, COUNT_BIG(*) AS TotalRows FROM dbo.Sources
    UNION ALL SELECT N'Opportunities', COUNT_BIG(*) FROM dbo.Opportunities
    UNION ALL SELECT N'OpportunityGroups', COUNT_BIG(*) FROM dbo.OpportunityGroups
    UNION ALL SELECT N'OpportunityGroupItems', COUNT_BIG(*) FROM dbo.OpportunityGroupItems
    UNION ALL SELECT N'ExtractionRuns', COUNT_BIG(*) FROM dbo.ExtractionRuns;

    SELECT r.RunStatus, COUNT(*) AS RunCount, SUM(r.RecordsExtracted) AS Extracted
    FROM dbo.ExtractionRuns r
    GROUP BY r.RunStatus;
END TRY
BEGIN CATCH
    IF CURSOR_STATUS('local','c') >= 0 CLOSE c;
    IF CURSOR_STATUS('local','c') >= -1 DEALLOCATE c;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
