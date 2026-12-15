/* RFx Opportunity Hub — read-only UI parity checks.
   These queries do not modify the database.
   Assumes defined views have been successfully created.
*/
DECLARE @TodayET DATE = CAST(
    SYSUTCDATETIME() AT TIME ZONE 'UTC'
    AT TIME ZONE 'Eastern Standard Time' AS DATE);

-- Screen A: overall KPI snapshot (one row)
SELECT * FROM dbo.vwDashboardSummary;

-- Screen A: status buckets should reconcile with total opportunities.
SELECT
    TotalOpportunities,
    ReviewTBD,
    ReviewPending,
    ReviewAnalyze,
    ReviewSkip,
    (ReviewTBD + ReviewPending + ReviewAnalyze + ReviewSkip) AS CategorizedTotal,
    TotalOpportunities -
      (ReviewTBD + ReviewPending + ReviewAnalyze + ReviewSkip) AS Unaccounted
FROM dbo.vwDashboardSummary;

-- Screen A: only today's groups by Eastern extraction calendar date.
SELECT TOP (20)
    GroupID, ExtractDate, SourceName, OpportunityCount,
    ReviewedCount, PendingCount, ReviewProgress, GroupStatus
FROM dbo.vwOpportunityGroups
WHERE ExtractDate = @TodayET
ORDER BY SourceName, GroupID;

-- Screen B: historical groups including each group's current status.
EXEC dbo.usp_GetOpportunityGroupsPaged
    @PageNumber = 1,
    @PageSize = 20,
    @Status = NULL;

-- Screen C: inspect latest review comments for recently linked opportunities.
SELECT TOP (20)
    GroupID, OpportunityID, Title, ReviewStatus, LatestReviewNote,
    LastReviewedBy, LastReviewedAt, PursuitStatus, DueInDays
FROM dbo.vwOpportunityCatalog
ORDER BY LinkedAt DESC, OpportunityID DESC;
GO
