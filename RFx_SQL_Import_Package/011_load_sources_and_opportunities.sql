-- RFx Opportunity Hub | Initial import of consolidated CSV into Sources and Opportunities
-- Only these two tables can be populated reliably until true Extract Date / Run metadata arrive.
-- Original raw CSV stays in dbo.RFxImportStaging_02.
-- Does not invent extraction runs or groups; does not overwrite review/pursuit status.
-- Can be re-run: existing SourceName + SourceRowID entries are skipped, not duplicated.
-- DATE POLICY: Published_Date is treated as a calendar date; Deadline / Updated_Date
-- are loaded as UTC only if an explicit ISO-8601 timezone designator (Z or +/-hh:mm)
-- is present. Naive dates/times are LEFT NULL pending an approved timezone policy.
-- To handle valid DATE-ONLY deadlines, obtain the approved date-only business rule first.

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.RFxImportStaging_02', N'U') IS NULL
    THROW 51000, 'dbo.RFxImportStaging_02 does not exist.', 1;

IF OBJECT_ID('tempdb..#Prepared') IS NOT NULL DROP TABLE #Prepared;

SELECT
    NULLIF(LTRIM(RTRIM(Row_ID)), '') AS SourceRowID,
    NULLIF(LTRIM(RTRIM(Source_Name)), '') AS SourceName,
    NULLIF(LTRIM(RTRIM(Source_URL)), '') AS SourceURL,
    NULLIF(LTRIM(RTRIM(Agency)), '') AS Agency,
    NULLIF(LTRIM(RTRIM(Solicitation_ID)), '') AS SolicitationID,
    NULLIF(LTRIM(RTRIM(Title)), '') AS Title,
    NULLIF(LTRIM(RTRIM(Description)), '') AS Description,
    NULLIF(LTRIM(RTRIM(Category)), '') AS Category,
    NULLIF(LTRIM(RTRIM(Division)), '') AS Division,
    NULLIF(LTRIM(RTRIM(Notification_Type)), '') AS ProcurementType,
    NULLIF(LTRIM(RTRIM(RFx_Type)), '') AS RFxType,
    NULLIF(LTRIM(RTRIM(Opportunity_URL)), '') AS OpportunityURL,
    NULLIF(LTRIM(RTRIM(Published_Date)), '') AS PublishedRaw,
    NULLIF(LTRIM(RTRIM(Deadline)), '') AS DeadlineRaw,
    NULLIF(LTRIM(RTRIM(Updated_Date)), '') AS UpdatedRaw
INTO #Prepared
FROM dbo.RFxImportStaging_02;

-- Refuse to make an incomplete import look successful.
IF EXISTS (
   SELECT 1 FROM #Prepared
   WHERE SourceName IS NULL OR SourceRowID IS NULL OR Title IS NULL
      OR LEN(SourceName) > 150 OR LEN(SourceRowID) > 100
      OR LEN(Agency) > 300 OR LEN(SolicitationID) > 255
      OR LEN(Title) > 1000 OR LEN(Category) > 255
      OR LEN(Division) > 255 OR LEN(ProcurementType) > 150
      OR LEN(RFxType) > 100 OR LEN(SourceURL) > 2048
      OR LEN(OpportunityURL) > 2048
)
    THROW 51001, 'Preflight failed: missing essential fields or values exceed production column lengths. Inspect 010_preflight_staging.sql and correct data before loading.', 1;

IF EXISTS (
    SELECT 1 FROM #Prepared GROUP BY SourceName, SourceRowID HAVING COUNT_BIG(*) > 1
)
    THROW 51002, 'Duplicate (SourceName, SourceRowID) within staging CSV. Resolve before loading.', 1;

IF EXISTS (
    SELECT 1 FROM dbo.Opportunities o
    JOIN dbo.Sources s ON s.SourceID=o.SourceID
    WHERE o.SourceRowID IS NOT NULL
    GROUP BY s.SourceName, o.SourceRowID
    HAVING COUNT_BIG(*) > 1
)
    THROW 51003, 'Existing master table contains duplicate source-scoped IDs. Resolve before loading.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT dbo.Sources (SourceName, SourceURL)
    SELECT p.SourceName, MAX(p.SourceURL)
    FROM #Prepared p
    WHERE NOT EXISTS (
      SELECT 1 FROM dbo.Sources s WITH (UPDLOCK, HOLDLOCK)
      WHERE s.SourceName = p.SourceName
    )
    GROUP BY p.SourceName;

    DECLARE @SourcesInserted INT = @@ROWCOUNT;

    ;WITH Parsed AS (
      SELECT p.*,
        COALESCE(TRY_CONVERT(DATETIME2(3), p.PublishedRaw, 23),
                 TRY_CONVERT(DATETIME2(3), p.PublishedRaw, 101),
                 TRY_CONVERT(DATETIME2(3), p.PublishedRaw, 126)) AS PublishedDateValue,
        CASE WHEN p.DeadlineRaw LIKE '%Z' OR p.DeadlineRaw LIKE '%[+-][0-9][0-9]:[0-9][0-9]'
          THEN CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3), p.DeadlineRaw, 127), '+00:00') AS DATETIME2(3))
          ELSE NULL END AS DeadlineUTC,
        CASE WHEN p.UpdatedRaw LIKE '%Z' OR p.UpdatedRaw LIKE '%[+-][0-9][0-9]:[0-9][0-9]'
          THEN CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3), p.UpdatedRaw, 127), '+00:00') AS DATETIME2(3))
          ELSE NULL END AS UpdatedUTC
      FROM #Prepared p
    )
    INSERT dbo.Opportunities (
      SourceID, SourceRowID, Agency, SolicitationID, Title, Description,
      Category, Division, ProcurementType, RFxType, PublishedDate,
      Deadline, OpportunityURL, UpdatedDate, ReviewStatus
    )
    SELECT s.SourceID, p.SourceRowID, p.Agency, p.SolicitationID,
           p.Title, p.Description, p.Category, p.Division, p.ProcurementType,
           p.RFxType, p.PublishedDateValue, p.DeadlineUTC,
           p.OpportunityURL, p.UpdatedUTC, 'TBD'
    FROM Parsed p
    JOIN dbo.Sources s ON s.SourceName = p.SourceName
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.Opportunities o WITH (UPDLOCK, HOLDLOCK)
        WHERE o.SourceID = s.SourceID AND o.SourceRowID = p.SourceRowID
    );

    DECLARE @OpportunitiesInserted INT = @@ROWCOUNT;
    COMMIT TRANSACTION;

    SELECT @SourcesInserted AS SourcesInserted,
           @OpportunitiesInserted AS OpportunitiesInserted,
           (SELECT COUNT_BIG(*) FROM dbo.Opportunities) AS TotalMasterOpportunities;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
