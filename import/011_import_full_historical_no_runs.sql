-- RFx Opportunity Hub | Consolidated CSV backfill
-- Source: dbo.RFxImportStaging_02
-- Loads dbo.Sources, dbo.Opportunities, dbo.OpportunityGroups and dbo.OpportunityGroupItems.
-- ExtractionRuns is intentionally not populated; GroupID is keyed by SourceID + provisional Extraction_Date.
-- Six records with no Source_Name are assigned the explicit DEV placeholder
-- UNIDENTIFIED; resolve their identities before using this data as production truth.
-- Extraction_Date in staging is an Updated_Date proxy. Groups are PROVISIONAL, NOT verified extraction history.
-- Text dates without reliable timezone information are left NULL in UTC columns.

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.RFxImportStaging_02', N'U') IS NULL
    THROW 52100, 'Staging table dbo.RFxImportStaging_02 is missing.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.RFxImportStaging_02)
    THROW 52101, 'Staging table dbo.RFxImportStaging_02 is empty.', 1;

-- Required for group creation without an extraction run.
IF COL_LENGTH(N'dbo.OpportunityGroups', N'SourceID') IS NULL
    THROW 52110, 'OpportunityGroups.SourceID missing. Apply the agreed group schema change first.', 1;
IF EXISTS (
    SELECT 1 FROM sys.columns
    WHERE object_id = OBJECT_ID(N'dbo.OpportunityGroups')
      AND name = N'RunID' AND is_nullable = 0
)
    THROW 52111, 'OpportunityGroups.RunID is NOT NULL. Make it nullable before importing groups.', 1;


DROP TABLE IF EXISTS #Prepared;
SELECT
    NULLIF(TRIM(CONVERT(NVARCHAR(100), Row_ID)), N'') AS SourceRowID,
    COALESCE(NULLIF(TRIM(Source_Name), N''), N'UNIDENTIFIED') AS SourceName,
    NULLIF(TRIM(Source_URL), N'') AS SourceURL,
    NULLIF(TRIM(Agency), N'') AS Agency,
    NULLIF(TRIM(Solicitation_ID), N'') AS SolicitationID,
    NULLIF(TRIM(Title), N'') AS Title,
    NULLIF(TRIM(Description), N'') AS Description,
    NULLIF(TRIM(Category), N'') AS Category,
    NULLIF(TRIM(Division), N'') AS Division,
    NULLIF(TRIM(Notification_Type), N'') AS ProcurementType,
    NULLIF(TRIM(RFx_Type), N'') AS RFxType,
    NULLIF(TRIM(Opportunity_URL), N'') AS OpportunityURL,
    Extraction_Date AS ProvisionalExtractDate,
    NULLIF(TRIM(Published_Date), N'') AS PublishedRaw,
    NULLIF(TRIM(Deadline), N'') AS DeadlineRaw,
    NULLIF(TRIM(Updated_Date), N'') AS UpdatedRaw,
    CASE WHEN NULLIF(TRIM(Source_Name), N'') IS NULL THEN 1 ELSE 0 END AS UsedUnknownSource
INTO #Prepared
FROM dbo.RFxImportStaging_02;

ALTER TABLE #Prepared ADD
    PublishedDate DATETIME2(3) NULL,
    DeadlineUTC DATETIME2(3) NULL,
    UpdatedDateUTC DATETIME2(3) NULL;

-- A published date with no time can still be represented as a calendar date.
-- Only explicitly offset-bearing timestamps are converted to UTC.
-- Date-only and timezone-ambiguous deadlines remain NULL, not midnight.
UPDATE p SET
    PublishedDate = CASE
        WHEN p.PublishedRaw IS NULL THEN NULL
        WHEN LEN(p.PublishedRaw) = 10
            THEN COALESCE(TRY_CONVERT(DATETIME2(3), p.PublishedRaw, 23),
                          TRY_CONVERT(DATETIME2(3), p.PublishedRaw, 101))
        WHEN RIGHT(p.PublishedRaw, 1) = N'Z' OR RIGHT(p.PublishedRaw, 6) LIKE N'[+-][0-9][0-9]:[0-9][0-9]'
            THEN CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3), p.PublishedRaw), N'+00:00') AS DATETIME2(3))
        ELSE NULL END,
    DeadlineUTC = CASE
        WHEN RIGHT(p.DeadlineRaw, 1) = N'Z' OR RIGHT(p.DeadlineRaw, 6) LIKE N'[+-][0-9][0-9]:[0-9][0-9]'
            THEN CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3), p.DeadlineRaw), N'+00:00') AS DATETIME2(3))
        ELSE NULL END,
    UpdatedDateUTC = CASE
        WHEN RIGHT(p.UpdatedRaw, 1) = N'Z' OR RIGHT(p.UpdatedRaw, 6) LIKE N'[+-][0-9][0-9]:[0-9][0-9]'
            THEN CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3), p.UpdatedRaw), N'+00:00') AS DATETIME2(3))
        ELSE NULL END
FROM #Prepared p;

-- Verify against actual deployed column capacities before writing.
-- NVARCHAR(MAX) is max_length=-1; sys.columns.max_length is in BYTES.
IF EXISTS (
    SELECT 1
    FROM #Prepared p
    CROSS APPLY (VALUES
        (N'Sources', N'SourceName', DATALENGTH(p.SourceName)),
        (N'Sources', N'SourceURL', DATALENGTH(p.SourceURL)),
        (N'Opportunities', N'SourceRowID', DATALENGTH(p.SourceRowID)),
        (N'Opportunities', N'Agency', DATALENGTH(p.Agency)),
        (N'Opportunities', N'SolicitationID', DATALENGTH(p.SolicitationID)),
        (N'Opportunities', N'Title', DATALENGTH(p.Title)),
        (N'Opportunities', N'Description', DATALENGTH(p.Description)),
        (N'Opportunities', N'Category', DATALENGTH(p.Category)),
        (N'Opportunities', N'Division', DATALENGTH(p.Division)),
        (N'Opportunities', N'ProcurementType', DATALENGTH(p.ProcurementType)),
        (N'Opportunities', N'RFxType', DATALENGTH(p.RFxType)),
        (N'Opportunities', N'OpportunityURL', DATALENGTH(p.OpportunityURL))
    ) v(TableName, ColumnName, ValueBytes)
    JOIN sys.tables t ON t.name=v.TableName AND SCHEMA_NAME(t.schema_id)=N'dbo'
    JOIN sys.columns c ON c.object_id=t.object_id AND c.name=v.ColumnName
    WHERE c.max_length <> -1 AND v.ValueBytes > c.max_length
)
    THROW 52102, 'Some staging text exceeds the corresponding deployed SQL column capacity.', 1;

IF EXISTS (SELECT 1 FROM #Prepared WHERE SourceRowID IS NULL OR Title IS NULL)
    THROW 52103, 'Missing required Row_ID or Title. Review staging data.', 1;
IF EXISTS (SELECT 1 FROM #Prepared GROUP BY SourceName, SourceRowID HAVING COUNT_BIG(*) > 1)
    THROW 52104, 'Duplicate SourceName + Row_ID in staging.', 1;

IF EXISTS (SELECT 1 FROM #Prepared WHERE ProvisionalExtractDate IS NULL)
    THROW 52112, 'Extraction_Date missing in staging. Grouping requires a date for every row.', 1;


-- Report any data-quality exceptions; preserve staging raw values.
SELECT
    COUNT_BIG(*) AS StagingRows,
    SUM(UsedUnknownSource) AS PlaceholderSourceRows,
    SUM(CASE WHEN PublishedRaw IS NOT NULL AND PublishedDate IS NULL THEN 1 ELSE 0 END) AS UnparsedPublishedDates,
    SUM(CASE WHEN DeadlineRaw IS NOT NULL AND DeadlineUTC IS NULL THEN 1 ELSE 0 END) AS UnparsedOrTimezoneUnknownDeadlines,
    SUM(CASE WHEN UpdatedRaw IS NOT NULL AND UpdatedDateUTC IS NULL THEN 1 ELSE 0 END) AS UnparsedOrTimezoneUnknownUpdatedDates
FROM #Prepared;

BEGIN TRY
    BEGIN TRANSACTION;

    IF EXISTS (
        SELECT 1 FROM dbo.Opportunities WHERE SourceRowID IS NOT NULL
        GROUP BY SourceID, SourceRowID HAVING COUNT_BIG(*) > 1
    ) THROW 52105, 'Existing Opportunities contain duplicate source-scoped keys.', 1;

    INSERT INTO dbo.Sources (SourceName, SourceURL)
    SELECT p.SourceName, MAX(p.SourceURL)
    FROM #Prepared p
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.Sources s WITH (UPDLOCK, HOLDLOCK)
        WHERE s.SourceName=p.SourceName
    )
    GROUP BY p.SourceName;
    DECLARE @SourcesInserted INT=@@ROWCOUNT;

    DROP TABLE IF EXISTS #Mapped;
    SELECT p.*, s.SourceID
    INTO #Mapped
    FROM #Prepared p
    JOIN dbo.Sources s ON s.SourceName=p.SourceName;

    CREATE TABLE #New (SourceID INT, SourceRowID NVARCHAR(100), OpportunityID BIGINT);

    INSERT INTO dbo.Opportunities (
        SourceID, SourceRowID, Agency, SolicitationID, Title, Description,
        Category, Division, ProcurementType, RFxType, PublishedDate, Deadline,
        OpportunityURL, UpdatedDate, ReviewStatus
    )
    OUTPUT inserted.SourceID, inserted.SourceRowID, inserted.OpportunityID
      INTO #New (SourceID, SourceRowID, OpportunityID)
    SELECT p.SourceID, p.SourceRowID, p.Agency, p.SolicitationID,
       p.Title, p.Description, p.Category, p.Division, p.ProcurementType,
       p.RFxType, p.PublishedDate, p.DeadlineUTC, p.OpportunityURL,
       p.UpdatedDateUTC, N'TBD'
    FROM #Mapped p
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.Opportunities o WITH (UPDLOCK, HOLDLOCK)
        WHERE o.SourceID=p.SourceID AND o.SourceRowID=p.SourceRowID
    );
    DECLARE @OpportunitiesInserted INT=@@ROWCOUNT;

    -- Existing reviewer decisions and history remain unchanged.
    -- Update source fields only when changed. Never replace non-NULL
    -- normalized dates with NULL caused by ambiguous raw input.
    UPDATE o SET
        Agency=p.Agency,
        SolicitationID=p.SolicitationID,
        Title=p.Title,
        Description=p.Description,
        Category=p.Category,
        Division=p.Division,
        ProcurementType=p.ProcurementType,
        RFxType=p.RFxType,
        PublishedDate=COALESCE(p.PublishedDate, o.PublishedDate),
        Deadline=COALESCE(p.DeadlineUTC, o.Deadline),
        OpportunityURL=p.OpportunityURL,
        UpdatedDate=COALESCE(p.UpdatedDateUTC, o.UpdatedDate),
        ModifiedAt=SYSUTCDATETIME(),
        LastSeenAt=SYSUTCDATETIME()
    FROM dbo.Opportunities o
    JOIN #Mapped p ON p.SourceID=o.SourceID AND p.SourceRowID=o.SourceRowID
    WHERE NOT EXISTS (SELECT 1 FROM #New n
        WHERE n.SourceID=o.SourceID AND n.SourceRowID=o.SourceRowID)
      AND EXISTS (
        SELECT p.Agency, p.SolicitationID, p.Title, p.Description, p.Category,
            p.Division, p.ProcurementType, p.RFxType,
            COALESCE(p.PublishedDate, o.PublishedDate),
            COALESCE(p.DeadlineUTC, o.Deadline), p.OpportunityURL,
            COALESCE(p.UpdatedDateUTC, o.UpdatedDate)
        EXCEPT
        SELECT o.Agency, o.SolicitationID, o.Title, o.Description, o.Category,
            o.Division, o.ProcurementType, o.RFxType,
            o.PublishedDate, o.Deadline, o.OpportunityURL, o.UpdatedDate
    );
    DECLARE @OpportunitiesUpdated INT=@@ROWCOUNT;

    -- Reject ambiguous pre-existing group keys rather than link opportunities arbitrarily.
    IF EXISTS (
        SELECT g.SourceID, g.ExtractDate
        FROM dbo.OpportunityGroups AS g
        GROUP BY g.SourceID, g.ExtractDate
        HAVING COUNT_BIG(*) > 1
    ) THROW 52113, 'Existing OpportunityGroups contain duplicate SourceID + ExtractDate pairs.', 1;

    -- One group per source and (provisional) extraction date.
    -- Keep RunID NULL; this does not record an actual extraction run.
    INSERT INTO dbo.OpportunityGroups (SourceID, RunID, ExtractDate, GroupStatus)
    SELECT DISTINCT m.SourceID, NULL, m.ProvisionalExtractDate, N'Open'
    FROM #Mapped AS m
    WHERE NOT EXISTS (
        SELECT 1
        FROM dbo.OpportunityGroups AS g WITH (UPDLOCK, HOLDLOCK)
        WHERE g.SourceID = m.SourceID
          AND g.ExtractDate = m.ProvisionalExtractDate
    );
    DECLARE @GroupsInserted INT = @@ROWCOUNT;

    -- Link every staged opportunity to its source/date group.
    -- The composite primary key protects against duplicate memberships.
    INSERT INTO dbo.OpportunityGroupItems (GroupID, OpportunityID, ReasonForInclusion)
    SELECT DISTINCT g.GroupID, o.OpportunityID, N'Historical CSV import (provisional extraction date)'
    FROM #Mapped AS m
    JOIN dbo.Opportunities AS o
      ON o.SourceID = m.SourceID AND o.SourceRowID = m.SourceRowID
    JOIN dbo.OpportunityGroups AS g
      ON g.SourceID = m.SourceID AND g.ExtractDate = m.ProvisionalExtractDate
    WHERE NOT EXISTS (
        SELECT 1
        FROM dbo.OpportunityGroupItems AS gi WITH (UPDLOCK, HOLDLOCK)
        WHERE gi.GroupID = g.GroupID AND gi.OpportunityID = o.OpportunityID
    );
    DECLARE @GroupItemsInserted INT = @@ROWCOUNT;

    COMMIT TRANSACTION;
    SELECT @SourcesInserted AS SourcesInserted,
           @OpportunitiesInserted AS OpportunitiesInserted,
           @OpportunitiesUpdated AS OpportunitiesUpdated,
           @GroupsInserted AS GroupsInserted,
           @GroupItemsInserted AS GroupItemsInserted;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
