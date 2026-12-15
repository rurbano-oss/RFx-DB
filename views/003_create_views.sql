-- RFx Opportunity Hub: reporting views
-- UTC timestamps; Eastern business dates. Group work status is stored in the table.
-- Group progress reflects current master opportunity review status.

CREATE OR ALTER VIEW dbo.vwOpportunityGroups AS
SELECT
    g.GroupID, g.RunID, g.ExtractDate, s.SourceID, s.SourceName,
    COUNT_BIG(gi.OpportunityID) AS OpportunityCount,
    COUNT_BIG(gi.OpportunityID) AS TotalOpportunities,
    COUNT_BIG(CASE WHEN o.ReviewStatus IN ('Analyze','Skip') THEN 1 END) AS ReviewedCount,
    COUNT_BIG(CASE WHEN gi.OpportunityID IS NOT NULL AND
        (o.ReviewStatus IS NULL OR o.ReviewStatus IN ('TBD','Pending')) THEN 1 END) AS PendingCount,
    CAST(COALESCE(100.0 *
        COUNT_BIG(CASE WHEN o.ReviewStatus IN ('Analyze','Skip') THEN 1 END)
        / NULLIF(COUNT_BIG(gi.OpportunityID),0),0) AS DECIMAL(5,2)) AS ReviewProgress,
    g.GroupStatus, g.ModifiedBy, g.ModifiedAt,
    r.StartedAt AS ExtractionStartedAt,
    r.CompletedAt AS ExtractionCompletedAt,
    r.RunStatus AS ExtractionStatus
FROM dbo.OpportunityGroups g
JOIN dbo.ExtractionRuns r ON g.RunID = r.RunID
JOIN dbo.Sources s ON r.SourceID = s.SourceID
LEFT JOIN dbo.OpportunityGroupItems gi ON gi.GroupID = g.GroupID
LEFT JOIN dbo.Opportunities o ON o.OpportunityID = gi.OpportunityID
GROUP BY g.GroupID,g.RunID,g.ExtractDate,s.SourceID,s.SourceName,
    g.GroupStatus,g.ModifiedBy,g.ModifiedAt,r.StartedAt,r.CompletedAt,r.RunStatus;
GO

CREATE OR ALTER VIEW dbo.vwOpportunityCatalog AS
SELECT
    g.GroupID,g.ExtractDate,g.GroupStatus,
    o.OpportunityID,o.SourceRowID,o.Agency,o.SolicitationID,o.Title,o.Description,
    o.Category,o.Division,o.ProcurementType,o.RFxType,o.PublishedDate,o.Deadline,
    CASE WHEN o.Deadline IS NULL THEN NULL ELSE DATEDIFF(DAY,
        CAST(SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Eastern Standard Time' AS DATE),
        CAST(o.Deadline AT TIME ZONE 'UTC' AT TIME ZONE 'Eastern Standard Time' AS DATE)
    ) END AS DueInDays,
    o.OpportunityURL,o.UpdatedDate,s.SourceID,s.SourceName,s.SourceURL,
    o.ReviewStatus,o.AnalysisStatus,o.PursuitStatus,
    o.PursuitOwner,o.PursuitNextAction,o.PursuitNextActionDueAt,o.PursuitConfirmedAt,
    lastReview.Comments AS LatestReviewNote,
    lastReview.ReviewedBy AS LastReviewedBy,
    lastReview.ReviewedAt AS LastReviewedAt,
    gi.ReasonForInclusion,gi.LinkedAt,o.FirstSeenAt,o.LastSeenAt,o.ModifiedAt
FROM dbo.OpportunityGroupItems gi
JOIN dbo.OpportunityGroups g ON gi.GroupID=g.GroupID
JOIN dbo.Opportunities o ON gi.OpportunityID=o.OpportunityID
JOIN dbo.Sources s ON o.SourceID=s.SourceID
OUTER APPLY (
    SELECT TOP (1) r.Comments,r.ReviewedBy,r.ReviewedAt
    FROM dbo.OpportunityReviews r
    WHERE r.OpportunityID=o.OpportunityID
    ORDER BY r.ReviewedAt DESC,r.ReviewID DESC
) lastReview;
GO

CREATE OR ALTER VIEW dbo.vwDashboardSummary AS
WITH TodayET AS (
    SELECT CAST(SYSUTCDATETIME() AT TIME ZONE 'UTC'
        AT TIME ZONE 'Eastern Standard Time' AS DATE) AS D
), Bounds AS (
    SELECT D,
      CAST(CAST(D AS DATETIME2(3)) AT TIME ZONE 'Eastern Standard Time'
          AT TIME ZONE 'UTC' AS DATETIME2(3)) AS StartUTC,
      CAST(CAST(DATEADD(DAY,1,D) AS DATETIME2(3)) AT TIME ZONE 'Eastern Standard Time'
          AT TIME ZONE 'UTC' AS DATETIME2(3)) AS TomorrowUTC,
      CAST(CAST(DATEADD(DAY,7,D) AS DATETIME2(3)) AT TIME ZONE 'Eastern Standard Time'
          AT TIME ZONE 'UTC' AS DATETIME2(3)) AS End7UTC
    FROM TodayET
), OpportunityTotals AS (
 SELECT COUNT_BIG(*) AS TotalOpportunities,
    COUNT_BIG(CASE WHEN o.ReviewStatus IS NULL OR NULLIF(LTRIM(RTRIM(o.ReviewStatus)),'') IS NULL OR o.ReviewStatus='TBD' THEN 1 END) AS ReviewTBD,
    COUNT_BIG(CASE WHEN o.ReviewStatus='Pending' THEN 1 END) AS ReviewPending,
    COUNT_BIG(CASE WHEN o.ReviewStatus='Analyze' THEN 1 END) AS ReviewAnalyze,
    COUNT_BIG(CASE WHEN o.ReviewStatus='Skip' THEN 1 END) AS ReviewSkip,
    COUNT_BIG(CASE WHEN o.AnalysisStatus='InProgress' THEN 1 END) AS UnderAnalysis,
    COUNT_BIG(CASE WHEN o.FirstSeenAt >= b.StartUTC AND o.FirstSeenAt < b.TomorrowUTC THEN 1 END) AS NewToday,
    COUNT_BIG(CASE WHEN o.PursuitStatus='Pursued' AND o.Deadline >= b.StartUTC
                    AND o.Deadline < b.End7UTC THEN 1 END) AS DueIn7Days
 FROM dbo.Opportunities o CROSS JOIN Bounds b
), RunTotals AS (
 SELECT
    COUNT_BIG(CASE WHEN r.RunStatus='Success' THEN 1 END) AS SuccessfulRuns,
    COUNT_BIG(CASE WHEN r.RunStatus='NoNewRecords' THEN 1 END) AS NoNewRecordsRuns,
    COUNT_BIG(CASE WHEN r.RunStatus='Partial' THEN 1 END) AS PartialRuns,
    COUNT_BIG(CASE WHEN r.RunStatus='Failed' THEN 1 END) AS FailedRuns,
    MAX(r.StartedAt) AS LastRunAt,
    MAX(CASE WHEN r.RunStatus IN ('Success','NoNewRecords') THEN r.CompletedAt END)
        AS LastSuccessfulExtractionAt,
    MAX(CASE WHEN r.RunStatus IN ('Success','NoNewRecords','Partial') THEN r.CompletedAt END) AS LastAcceptedExtractionAt,
    CAST(100.0 * COUNT_BIG(CASE WHEN r.RunStatus IN ('Success','NoNewRecords') THEN 1 END)
        / NULLIF(COUNT_BIG(CASE WHEN r.RunStatus IN ('Success','NoNewRecords','Partial','Failed') THEN 1 END),0)
        AS DECIMAL(5,2)) AS SuccessRate,
    COUNT_BIG(CASE WHEN r.RunStatus IN ('Failed','Partial') AND r.StartedAt >= b.StartUTC
                    AND r.StartedAt < b.TomorrowUTC THEN 1 END) AS ExtractionFailuresToday,
    COUNT_BIG(CASE WHEN r.RunStatus='Failed' AND r.StartedAt >= b.StartUTC
                    AND r.StartedAt < b.TomorrowUTC THEN 1 END) AS FailedRunsToday,
    COUNT_BIG(CASE WHEN r.RunStatus='Partial' AND r.StartedAt >= b.StartUTC
                    AND r.StartedAt < b.TomorrowUTC THEN 1 END) AS PartialRunsToday,
    COALESCE(SUM(CASE WHEN r.RunStatus IN ('Success','NoNewRecords','Partial')
         AND r.StartedAt >= b.StartUTC AND r.StartedAt < b.TomorrowUTC
         THEN CONVERT(BIGINT,r.NewRecords) ELSE CONVERT(BIGINT,0) END),0) AS NewOpportunitiesToday,
    COALESCE(SUM(CASE WHEN r.RunStatus IN ('Success','NoNewRecords','Partial')
         AND r.StartedAt >= b.StartUTC AND r.StartedAt < b.TomorrowUTC
         THEN CONVERT(BIGINT,r.UpdatedRecords) ELSE CONVERT(BIGINT,0) END),0) AS UpdatedOpportunitiesToday
 FROM dbo.ExtractionRuns r CROSS JOIN Bounds b
), TodayGroups AS (
 SELECT COUNT_BIG(DISTINCT r.SourceID) AS SourcesReceivedToday,
        COUNT_BIG(gi.OpportunityID) AS OpportunitiesReceivedToday
 FROM dbo.OpportunityGroups g
 JOIN dbo.ExtractionRuns r ON r.RunID=g.RunID
 LEFT JOIN dbo.OpportunityGroupItems gi ON gi.GroupID=g.GroupID
 CROSS JOIN Bounds b
 WHERE g.ExtractDate=b.D AND r.RunStatus IN ('Success','NoNewRecords','Partial')
), GroupTotals AS (
 SELECT COUNT_BIG(*) AS TotalGroups,
    COUNT_BIG(CASE WHEN GroupStatus='Open' THEN 1 END) AS OpenGroups,
    COUNT_BIG(CASE WHEN GroupStatus='In Progress' THEN 1 END) AS InProgressGroups,
    COUNT_BIG(CASE WHEN GroupStatus='Pending' THEN 1 END) AS PendingGroups,
    COUNT_BIG(CASE WHEN GroupStatus='Closed' THEN 1 END) AS ClosedGroups
 FROM dbo.OpportunityGroups
)
SELECT o.TotalOpportunities,o.NewToday,
       (o.ReviewTBD+o.ReviewPending) AS PendingReview,
       o.UnderAnalysis,o.DueIn7Days,
       o.ReviewTBD,o.ReviewPending,o.ReviewAnalyze,o.ReviewSkip,
       r.SuccessfulRuns,r.NoNewRecordsRuns,r.PartialRuns,r.FailedRuns,
       r.LastRunAt,r.LastSuccessfulExtractionAt,r.LastAcceptedExtractionAt,r.SuccessRate,
       r.ExtractionFailuresToday,r.FailedRunsToday,r.PartialRunsToday,
       r.NewOpportunitiesToday,r.UpdatedOpportunitiesToday,
       t.SourcesReceivedToday,t.OpportunitiesReceivedToday,
       g.TotalGroups,g.OpenGroups,g.InProgressGroups,g.PendingGroups,g.ClosedGroups
FROM OpportunityTotals o CROSS JOIN RunTotals r CROSS JOIN TodayGroups t CROSS JOIN GroupTotals g;
GO
