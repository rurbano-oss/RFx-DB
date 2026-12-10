
-- ============================================
-- IBC RFx Opportunity Hub
-- 003 - CREATE VIEWS
-- ============================================

-- ============================================
-- 1. RFx OPPORTUNITY GROUPS
-- ============================================

CREATE OR ALTER VIEW dbo.vwOpportunityGroups
AS
SELECT
    g.GroupID,
    g.RunID,
    g.ExtractDate,

    s.SourceID,
    s.SourceName,

    COUNT(gi.OpportunityID) AS OpportunityCount,

    g.GroupStatus,
    g.ModifiedBy,
    g.ModifiedAt,

    r.StartedAt AS ExtractionStartedAt,
    r.CompletedAt AS ExtractionCompletedAt,
    r.RunStatus AS ExtractionStatus

FROM dbo.OpportunityGroups AS g

INNER JOIN dbo.ExtractionRuns AS r
    ON g.RunID = r.RunID

INNER JOIN dbo.Sources AS s
    ON r.SourceID = s.SourceID

LEFT JOIN dbo.OpportunityGroupItems AS gi
    ON g.GroupID = gi.GroupID

GROUP BY
    g.GroupID,
    g.RunID,
    g.ExtractDate,
    s.SourceID,
    s.SourceName,
    g.GroupStatus,
    g.ModifiedBy,
    g.ModifiedAt,
    r.StartedAt,
    r.CompletedAt,
    r.RunStatus;
GO



-- ============================================
-- 2. RFx OPPORTUNITY CATALOG
-- ============================================

CREATE OR ALTER VIEW dbo.vwOpportunityCatalog
AS
SELECT
    -- Group information
    g.GroupID,
    g.ExtractDate,
    g.GroupStatus,

    -- Opportunity information
    o.OpportunityID,
    o.SourceRowID,
    o.Agency,
    o.SolicitationID,
    o.Title,
    o.Description,
    o.Category,
    o.Division,
    o.ProcurementType,
    o.RFxType,
    o.PublishedDate,
    o.Deadline,

    -- Calculate days remaining using Eastern Time
    CASE
        WHEN o.Deadline IS NULL THEN NULL
        ELSE DATEDIFF(
            DAY,
            CAST(
                SYSUTCDATETIME()
                    AT TIME ZONE 'UTC'
                    AT TIME ZONE 'Eastern Standard Time'
                AS DATE
            ),
            CAST(
                o.Deadline
                    AT TIME ZONE 'UTC'
                    AT TIME ZONE 'Eastern Standard Time'
                AS DATE
            )
        )
    END AS DueInDays,

    o.OpportunityURL,
    o.UpdatedDate,

    -- Source
    s.SourceID,
    s.SourceName,
    s.SourceURL,

    -- Review status
    o.ReviewStatus,
    o.AnalysisStatus,

    -- Extraction details
    gi.ReasonForInclusion,
    gi.LinkedAt,

    -- Tracking
    o.FirstSeenAt,
    o.LastSeenAt,
    o.ModifiedAt

FROM dbo.OpportunityGroupItems AS gi

INNER JOIN dbo.OpportunityGroups AS g
    ON gi.GroupID = g.GroupID

INNER JOIN dbo.Opportunities AS o
    ON gi.OpportunityID = o.OpportunityID

INNER JOIN dbo.Sources AS s
    ON o.SourceID = s.SourceID;
GO


-- ============================================
-- 3. RFx DASHBOARD SUMMARY
-- ============================================

CREATE OR ALTER VIEW dbo.vwDashboardSummary
AS
WITH OpportunityStats AS (
    SELECT
        COUNT_BIG(*) AS TotalOpportunities,

        -- New Today (Eastern Time)
        COUNT_BIG(CASE
            WHEN CAST(
                FirstSeenAt
                    AT TIME ZONE 'UTC'
                    AT TIME ZONE 'Eastern Standard Time'
                AS DATE
            ) = CAST(
                SYSUTCDATETIME()
                    AT TIME ZONE 'UTC'
                    AT TIME ZONE 'Eastern Standard Time'
                AS DATE
            )
            THEN 1
        END) AS NewToday,

        -- Pending Review
        COUNT_BIG(CASE
            WHEN ReviewStatus = 'TBD'
            THEN 1 END) AS PendingReview,

        -- Under Analysis
        COUNT_BIG(CASE
            WHEN AnalysisStatus = 'InProgress'
            THEN 1 END) AS UnderAnalysis,

        -- Due in 7 Days: today and next 6 Eastern calendar dates
        COUNT_BIG(CASE
            WHEN Deadline >= CAST(
                (
                    CAST(
                        CAST(
                            SYSUTCDATETIME() AT TIME ZONE 'UTC'
                                AT TIME ZONE 'Eastern Standard Time'
                            AS DATE
                        ) AS DATETIME2(3)
                    ) AT TIME ZONE 'Eastern Standard Time'
                        AT TIME ZONE 'UTC'
                ) AS DATETIME2(3)
            )
            AND Deadline < CAST(
                (
                    CAST(
                        DATEADD(
                            DAY, 7,
                            CAST(
                                SYSUTCDATETIME() AT TIME ZONE 'UTC'
                                    AT TIME ZONE 'Eastern Standard Time'
                                AS DATE
                            )
                        ) AS DATETIME2(3)
                    ) AT TIME ZONE 'Eastern Standard Time'
                        AT TIME ZONE 'UTC'
                ) AS DATETIME2(3)
            )
            THEN 1
        END) AS DueIn7Days,

        -- Review Summary
        COUNT_BIG(CASE
            WHEN ReviewStatus = 'TBD'
            THEN 1 END) AS ReviewTBD,

        COUNT_BIG(CASE
            WHEN ReviewStatus = 'Analyze'
            THEN 1 END) AS ReviewAnalyze,

        COUNT_BIG(CASE
            WHEN ReviewStatus = 'Skip'
            THEN 1 END) AS ReviewSkip

    FROM dbo.Opportunities
),
ExtractionStats AS (
    SELECT
        COUNT_BIG(CASE
            WHEN RunStatus = 'Success'
            THEN 1 END) AS SuccessfulRuns,

        COUNT_BIG(CASE
            WHEN RunStatus = 'NoNewRecords'
            THEN 1 END) AS NoNewRecordsRuns,

        COUNT_BIG(CASE
            WHEN RunStatus = 'Failed'
            THEN 1 END) AS FailedRuns,

        MAX(StartedAt) AS LastRunAt,

        MAX(CASE
            WHEN RunStatus = 'Success'
            THEN CompletedAt
        END) AS LastSuccessfulExtractionAt,

        -- Success includes runs with no new records
        CAST(
            100.0 * COUNT_BIG(CASE
                WHEN RunStatus IN ('Success', 'NoNewRecords')
                THEN 1 END)
            / NULLIF(
                COUNT_BIG(CASE
                    WHEN RunStatus IN (
                        'Success', 'NoNewRecords', 'Failed'
                    )
                    THEN 1 END),
                0
            )
            AS DECIMAL(5,2)
        ) AS SuccessRate

    FROM dbo.ExtractionRuns
)
SELECT
    o.TotalOpportunities,
    o.NewToday,
    o.PendingReview,
    o.UnderAnalysis,
    o.DueIn7Days,

    o.ReviewTBD,
    o.ReviewAnalyze,
    o.ReviewSkip,

    e.SuccessfulRuns,
    e.NoNewRecordsRuns,
    e.FailedRuns,
    e.LastRunAt,
    e.LastSuccessfulExtractionAt,
    e.SuccessRate

FROM OpportunityStats AS o
CROSS JOIN ExtractionStats AS e;
GO
