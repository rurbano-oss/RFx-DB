-- IBC RFx Opportunity Hub | Historical source/date CSV import
-- Destination: existing 7-table initial schema (no DDL changes).
-- Populates Sources, Opportunities, ExtractionRuns, OpportunityGroups,
-- OpportunityGroupItems; review history and optional FieldMappings remain untouched.
-- Assumptions: one completed successful historical run per Source_Name+Extraction_Date;
-- all rows of each source/day share real run start/end timestamps.
-- This script is designed for historical backfill, NOT repeated live extractor runs.
-- The script is rerunnable: it reuses groups by source/day, prevents duplicate
-- opportunities/memberships, and never resets ReviewStatus or GroupStatus.
-- IMPORTANT: Source_Name + Row_ID must be a STABLE key across extractions.
-- Date-only deadlines are not accepted; timestamps require timezone offsets.
-- Stage table required: dbo.RFxImportStaging_02 with all columns named in README.

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.RFxImportStaging_02', N'U') IS NULL
    THROW 52100, 'dbo.RFxImportStaging_02 does not exist.', 1;

-- Date parsing happens before the transaction; no target tables change on error.
DROP TABLE IF EXISTS #Raw;
SELECT
    NULLIF(Row_ID,'') AS SourceRowID,
    NULLIF(TRIM(Source_Name),'') AS SourceName,
    NULLIF(TRIM(Source_URL),'') AS SourceURL,
    NULLIF(TRIM(Agency),'') AS Agency,
    NULLIF(TRIM(Solicitation_ID),'') AS SolicitationID,
    NULLIF(TRIM(Title),'') AS Title,
    NULLIF(TRIM(Description),'') AS Description,
    NULLIF(TRIM(Category),'') AS Category,
    NULLIF(TRIM(Division),'') AS Division,
    NULLIF(TRIM(Notification_Type),'') AS ProcurementType,
    NULLIF(TRIM(RFx_Type),'') AS RFxType,
    NULLIF(TRIM(Opportunity_URL),'') AS OpportunityURL,
    NULLIF(TRIM(Published_Date),'') AS PublishedRaw,
    NULLIF(TRIM(Deadline),'') AS DeadlineRaw,
    NULLIF(TRIM(Updated_Date),'') AS UpdatedRaw,
    NULLIF(TRIM(Extraction_Date),'') AS ExtractDateRaw,
    -- NULLIF(TRIM(Extraction_Started_At_UTC),'') AS StartRaw,
    -- NULLIF(TRIM(Extraction_Completed_At_UTC),'') AS EndRaw,
    -- NULLIF(TRIM(Run_Status),'') AS RunStatus
INTO #Raw
FROM dbo.RFxImportStaging_02;

IF NOT EXISTS (SELECT 1 FROM #Raw)
    THROW 52101, 'Staging is empty.', 1;

IF EXISTS (
 SELECT 1 FROM #Raw
 WHERE SourceName IS NULL OR SourceRowID IS NULL OR Title IS NULL
    OR ExtractDateRaw IS NULL OR StartRaw IS NULL OR EndRaw IS NULL OR RunStatus IS NULL
    OR LEN(SourceName)>150 OR LEN(SourceRowID)>100 OR LEN(SourceURL)>2048
    OR LEN(Agency)>300 OR LEN(SolicitationID)>255 OR LEN(Title)>1000
    OR LEN(Category)>255 OR LEN(Division)>255 OR LEN(ProcurementType)>150
    OR LEN(RFxType)>100 OR LEN(OpportunityURL)>2048
)
    THROW 52102, 'Missing required fields or values exceed production lengths. Review preflight.', 1;

IF EXISTS (SELECT 1 FROM #Raw GROUP BY SourceName,SourceRowID HAVING COUNT_BIG(*)>1)
    THROW 52103, 'Duplicate Source_Name + Row_ID in staging.', 1;

IF EXISTS (SELECT 1 FROM #Raw WHERE ExtractDateRaw NOT LIKE '[12][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]'
                                  OR TRY_CONVERT(DATE,ExtractDateRaw,23) IS NULL)
    THROW 52104, 'Extraction_Date must be a valid YYYY-MM-DD date.', 1;

IF EXISTS (SELECT 1 FROM #Raw WHERE RunStatus NOT IN ('Success','NoNewRecords','Partial'))
    THROW 52110, 'Historical run status must be Success, NoNewRecords or Partial; failed/empty runs need separate run log ingestion.', 1;

-- Strict explicit-timezone validation; do not reinterpret naive timestamps.
IF EXISTS (
 SELECT 1 FROM #Raw WHERE
  (RIGHT(StartRaw,1)<>'Z' AND RIGHT(StartRaw,6) NOT LIKE '[+-][0-9][0-9]:[0-9][0-9]')
  OR (RIGHT(EndRaw,1)<>'Z' AND RIGHT(EndRaw,6) NOT LIKE '[+-][0-9][0-9]:[0-9][0-9]')
  OR (DeadlineRaw IS NOT NULL AND RIGHT(DeadlineRaw,1)<>'Z' AND RIGHT(DeadlineRaw,6) NOT LIKE '[+-][0-9][0-9]:[0-9][0-9]')
  OR (UpdatedRaw IS NOT NULL AND RIGHT(UpdatedRaw,1)<>'Z' AND RIGHT(UpdatedRaw,6) NOT LIKE '[+-][0-9][0-9]:[0-9][0-9]')
  OR (PublishedRaw IS NOT NULL AND PublishedRaw NOT LIKE '[12][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]'
      AND RIGHT(PublishedRaw,1)<>'Z' AND RIGHT(PublishedRaw,6) NOT LIKE '[+-][0-9][0-9]:[0-9][0-9]')
)
    THROW 52105, 'Non-ISO date or timestamp missing explicit timezone. Keep raw strings in staging; ask Mohan to normalize.', 1;

DROP TABLE IF EXISTS #Prepared;
SELECT r.SourceRowID,r.SourceName,r.SourceURL,r.Agency,r.SolicitationID,r.Title,
       r.Description,r.Category,r.Division,r.ProcurementType,r.RFxType,r.OpportunityURL,
       TRY_CONVERT(DATE,r.ExtractDateRaw,23) AS ExtractDate,
       CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3),r.StartRaw,127),'+00:00') AS DATETIME2(3)) AS StartedUTC,
       CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3),r.EndRaw,127),'+00:00') AS DATETIME2(3)) AS CompletedUTC,
       CASE WHEN r.PublishedRaw IS NULL THEN CAST(NULL AS DATETIME2(3))
            WHEN LEN(r.PublishedRaw)=10 THEN TRY_CONVERT(DATETIME2(3),r.PublishedRaw,23)
            ELSE CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3),r.PublishedRaw,127),'+00:00') AS DATETIME2(3)) END AS PublishedDate,
       CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3),r.DeadlineRaw,127),'+00:00') AS DATETIME2(3)) AS Deadline,
       CAST(SWITCHOFFSET(TRY_CONVERT(DATETIMEOFFSET(3),r.UpdatedRaw,127),'+00:00') AS DATETIME2(3)) AS UpdatedDate,
       r.PublishedRaw,r.DeadlineRaw,r.UpdatedRaw,r.RunStatus
INTO #Prepared
FROM #Raw r;

IF EXISTS (
 SELECT 1 FROM #Prepared
 WHERE StartedUTC IS NULL OR CompletedUTC IS NULL OR CompletedUTC<StartedUTC
    OR (PublishedRaw IS NOT NULL AND PublishedDate IS NULL)
    OR (DeadlineRaw IS NOT NULL AND Deadline IS NULL)
    OR (UpdatedRaw IS NOT NULL AND UpdatedDate IS NULL)
)
    THROW 52106, 'Timestamp parsing failed or CompletedAt is before StartedAt.', 1;

-- Confirm exactly one timestamp pair per source/extraction date.
IF EXISTS (
 SELECT 1 FROM #Prepared
 GROUP BY SourceName,ExtractDate
 HAVING MIN(StartedUTC)<>MAX(StartedUTC) OR MIN(CompletedUTC)<>MAX(CompletedUTC)
    OR MIN(RunStatus)<>MAX(RunStatus)
)
    THROW 52107, 'Multiple extraction runs detected for same source/day; this backfill format expects one.', 1;

-- A single master opportunity may reappear in different historical days.
-- It is not allowed to duplicate within the same input CSV, but when loading
-- multiple days together, we must allow repeats across dates. Check that a
-- stable source+row identifier maps to the same source/solicitation identity.
-- (The staging duplicate check above assumes one row per source+row for this load.)

BEGIN TRY
 BEGIN TRANSACTION;

 -- Existing source-scoped keys must be unambiguous before upsert.
 IF EXISTS (
   SELECT 1 FROM dbo.Opportunities o JOIN dbo.Sources s ON s.SourceID=o.SourceID
   WHERE o.SourceRowID IS NOT NULL
   GROUP BY s.SourceName,o.SourceRowID HAVING COUNT_BIG(*)>1
 ) THROW 52108, 'Master opportunities contain duplicate source-scoped Row IDs.', 1;

 INSERT dbo.Sources(SourceName,SourceURL)
 SELECT p.SourceName,MAX(p.SourceURL)
 FROM #Prepared p
 WHERE NOT EXISTS (SELECT 1 FROM dbo.Sources s WITH (UPDLOCK,HOLDLOCK) WHERE s.SourceName=p.SourceName)
 GROUP BY p.SourceName;
 DECLARE @SourcesInserted INT=@@ROWCOUNT;

 DROP TABLE IF EXISTS #Mapped;
 SELECT p.*,s.SourceID
 INTO #Mapped
 FROM #Prepared p JOIN dbo.Sources s ON s.SourceName=p.SourceName;

 -- Save newly inserted keys separately for accurate per-run counters.
 CREATE TABLE #New (SourceID INT NOT NULL, SourceRowID NVARCHAR(100) NOT NULL, OpportunityID BIGINT NOT NULL);

 INSERT dbo.Opportunities(
     SourceID,SourceRowID,Agency,SolicitationID,Title,Description,Category,Division,
     ProcurementType,RFxType,PublishedDate,Deadline,OpportunityURL,UpdatedDate,
     ReviewStatus,FirstSeenAt,LastSeenAt,CreatedAt,ModifiedAt
 )
 OUTPUT inserted.SourceID,inserted.SourceRowID,inserted.OpportunityID
 INTO #New(SourceID,SourceRowID,OpportunityID)
 SELECT p.SourceID,p.SourceRowID,p.Agency,p.SolicitationID,p.Title,p.Description,
        p.Category,p.Division,p.ProcurementType,p.RFxType,p.PublishedDate,p.Deadline,
        p.OpportunityURL,p.UpdatedDate,'TBD',p.CompletedUTC,p.CompletedUTC,p.CompletedUTC,p.CompletedUTC
 FROM #Mapped p
 WHERE NOT EXISTS (
   SELECT 1 FROM dbo.Opportunities o WITH (UPDLOCK,HOLDLOCK)
   WHERE o.SourceID=p.SourceID AND o.SourceRowID=p.SourceRowID
 );
 DECLARE @OpportunitiesInserted INT=@@ROWCOUNT;

 -- Capture only changed existing records, not rows simply re-seen.
 CREATE TABLE #Changed(SourceID INT NOT NULL,SourceRowID NVARCHAR(100) NOT NULL);
 INSERT #Changed(SourceID,SourceRowID)
 SELECT p.SourceID,p.SourceRowID
 FROM #Mapped p
 JOIN dbo.Opportunities o ON o.SourceID=p.SourceID AND o.SourceRowID=p.SourceRowID
 WHERE p.CompletedUTC >= o.LastSeenAt
   AND NOT EXISTS (SELECT 1 FROM #New n WHERE n.SourceID=p.SourceID AND n.SourceRowID=p.SourceRowID)
   AND EXISTS (
       SELECT p.Agency,p.SolicitationID,p.Title,p.Description,p.Category,p.Division,
              p.ProcurementType,p.RFxType,p.PublishedDate,p.Deadline,p.OpportunityURL,p.UpdatedDate
       EXCEPT
       SELECT o.Agency,o.SolicitationID,o.Title,o.Description,o.Category,o.Division,
              o.ProcurementType,o.RFxType,o.PublishedDate,o.Deadline,o.OpportunityURL,o.UpdatedDate
   );
 DECLARE @OpportunitiesChanged INT=@@ROWCOUNT;

 UPDATE o SET
   Agency=p.Agency,SolicitationID=p.SolicitationID,Title=p.Title,Description=p.Description,
   Category=p.Category,Division=p.Division,ProcurementType=p.ProcurementType,RFxType=p.RFxType,
   PublishedDate=p.PublishedDate,Deadline=p.Deadline,OpportunityURL=p.OpportunityURL,
   UpdatedDate=p.UpdatedDate,ModifiedAt=SYSUTCDATETIME(),
   LastSeenAt=CASE WHEN o.LastSeenAt<p.CompletedUTC THEN p.CompletedUTC ELSE o.LastSeenAt END
 FROM dbo.Opportunities o
 JOIN #Mapped p ON p.SourceID=o.SourceID AND p.SourceRowID=o.SourceRowID
 JOIN #Changed c ON c.SourceID=p.SourceID AND c.SourceRowID=p.SourceRowID;

 -- Update LastSeenAt on unchanged existing records, but do not change
 -- ReviewStatus, AnalysisStatus, pursuit decisions, or review history.
 UPDATE o SET LastSeenAt=p.CompletedUTC
 FROM dbo.Opportunities o
 JOIN #Mapped p ON p.SourceID=o.SourceID AND p.SourceRowID=o.SourceRowID
 WHERE o.LastSeenAt<p.CompletedUTC;

 -- One historical source/day run is associated with one group.
 -- A re-execution reuses the existing group and does not create another run.
 DROP TABLE IF EXISTS #RunMetadata;
 SELECT p.SourceID,p.ExtractDate,MIN(p.StartedUTC) AS StartedUTC,MAX(p.CompletedUTC) AS CompletedUTC,
        COUNT(*) AS RecordsExtracted,
        COUNT(n.OpportunityID) AS NewRecords,
        COUNT(c.SourceRowID) AS UpdatedRecords,
        MIN(p.RunStatus) AS RunStatus
 INTO #RunMetadata
 FROM #Mapped p
 LEFT JOIN #New n ON n.SourceID=p.SourceID AND n.SourceRowID=p.SourceRowID
 LEFT JOIN #Changed c ON c.SourceID=p.SourceID AND c.SourceRowID=p.SourceRowID
 GROUP BY p.SourceID,p.ExtractDate;

 -- Refuse pre-existing multiple groups for the same source/day.
 IF EXISTS (
  SELECT 1 FROM dbo.OpportunityGroups g
  JOIN dbo.ExtractionRuns r ON r.RunID=g.RunID
  JOIN #RunMetadata m ON m.SourceID=r.SourceID AND m.ExtractDate=g.ExtractDate
  GROUP BY r.SourceID,g.ExtractDate HAVING COUNT_BIG(*)>1
 ) THROW 52109, 'Existing source/day has multiple groups. Manual reconciliation needed.', 1;

 -- Link newly created RunID and GroupID without assuming identity values.
 DECLARE @SourceID INT,@ExtractDate DATE,@StartUTC DATETIME2(3),@EndUTC DATETIME2(3);
 DECLARE @Records INT,@NewCount INT,@UpdatedCount INT,@RunID BIGINT,@RunStatus NVARCHAR(30);
 DECLARE run_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT m.SourceID,m.ExtractDate,m.StartedUTC,m.CompletedUTC,
           m.RecordsExtracted,m.NewRecords,m.UpdatedRecords,m.RunStatus
    FROM #RunMetadata m
    WHERE NOT EXISTS (
       SELECT 1 FROM dbo.OpportunityGroups g
       JOIN dbo.ExtractionRuns r ON r.RunID=g.RunID
       WHERE r.SourceID=m.SourceID AND g.ExtractDate=m.ExtractDate
    );
 OPEN run_cursor;
 FETCH NEXT FROM run_cursor INTO @SourceID,@ExtractDate,@StartUTC,@EndUTC,@Records,@NewCount,@UpdatedCount,@RunStatus;
 WHILE @@FETCH_STATUS=0
 BEGIN
   INSERT dbo.ExtractionRuns(SourceID,StartedAt,CompletedAt,RunStatus,RecordsExtracted,NewRecords,UpdatedRecords)
   VALUES (@SourceID,@StartUTC,@EndUTC,@RunStatus,@Records,@NewCount,@UpdatedCount);
   SET @RunID=CONVERT(BIGINT,SCOPE_IDENTITY());
   INSERT dbo.OpportunityGroups(RunID,ExtractDate,GroupStatus)
   VALUES(@RunID,@ExtractDate,'Open');
   FETCH NEXT FROM run_cursor INTO @SourceID,@ExtractDate,@StartUTC,@EndUTC,@Records,@NewCount,@UpdatedCount,@RunStatus;
 END
 CLOSE run_cursor;
 DEALLOCATE run_cursor;

 INSERT dbo.OpportunityGroupItems(GroupID,OpportunityID,ReasonForInclusion)
 SELECT g.GroupID,o.OpportunityID,
        CASE WHEN n.OpportunityID IS NOT NULL THEN 'New'
             WHEN c.SourceRowID IS NOT NULL THEN 'Updated'
             ELSE 'Observed' END
 FROM #Mapped p
 JOIN dbo.Opportunities o ON o.SourceID=p.SourceID AND o.SourceRowID=p.SourceRowID
 JOIN dbo.ExtractionRuns r ON r.SourceID=p.SourceID
 JOIN dbo.OpportunityGroups g ON g.RunID=r.RunID AND g.ExtractDate=p.ExtractDate
 LEFT JOIN #New n ON n.SourceID=p.SourceID AND n.SourceRowID=p.SourceRowID
 LEFT JOIN #Changed c ON c.SourceID=p.SourceID AND c.SourceRowID=p.SourceRowID
 WHERE NOT EXISTS (
  SELECT 1 FROM dbo.OpportunityGroupItems gi WITH (UPDLOCK,HOLDLOCK)
  WHERE gi.GroupID=g.GroupID AND gi.OpportunityID=o.OpportunityID
 );
 DECLARE @GroupLinksInserted INT=@@ROWCOUNT;

 COMMIT TRANSACTION;
 SELECT @SourcesInserted AS SourcesInserted,
        @OpportunitiesInserted AS OpportunitiesInserted,
        @OpportunitiesChanged AS OpportunitiesChanged,
        @GroupLinksInserted AS GroupLinksInserted,
        (SELECT COUNT_BIG(*) FROM dbo.ExtractionRuns) AS TotalExtractionRuns,
        (SELECT COUNT_BIG(*) FROM dbo.OpportunityGroups) AS TotalOpportunityGroups;
END TRY
BEGIN CATCH
 IF CURSOR_STATUS('local','run_cursor') >= 0 BEGIN CLOSE run_cursor; DEALLOCATE run_cursor; END
 ELSE IF CURSOR_STATUS('local','run_cursor') = -1 DEALLOCATE run_cursor;
 IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
 THROW;
END CATCH;
GO
