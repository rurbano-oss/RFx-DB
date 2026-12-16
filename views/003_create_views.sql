-- RFx Opportunity Hub: reporting views
-- UTC timestamps; Eastern business dates. Group work status is stored in the table.
-- Group progress reflects current master opportunity review status.

CREATE OR ALTER VIEW dbo.vwOpportunityGroups
AS
SELECT
    g.GroupID,
    -- g.RunID,

    g.ExtractDate,
    s.SourceID,
    s.SourceName,

    COUNT_BIG(gi.OpportunityID) AS OpportunityCount,
    COUNT_BIG(gi.OpportunityID) AS TotalOpportunities,

    COUNT_BIG(
        CASE
            WHEN o.ReviewStatus IN ('Analyze', 'Skip')
            THEN 1
        END
    ) AS ReviewedCount,

    COUNT_BIG(
        CASE
            WHEN gi.OpportunityID IS NOT NULL
                 AND (
                     o.ReviewStatus IS NULL
                     OR o.ReviewStatus NOT IN ('Analyze', 'Skip')
                 )
            THEN 1
        END
    ) AS PendingCount,

    CAST(
        COALESCE(
            100.0 * COUNT_BIG(
                CASE
                    WHEN o.ReviewStatus IN ('Analyze', 'Skip')
                    THEN 1
                END
            ) / NULLIF(COUNT_BIG(gi.OpportunityID), 0),
            0
        )
        AS DECIMAL(5,2)
    ) AS ReviewProgress,

    g.GroupStatus,
    g.ModifiedBy,
    g.ModifiedAt

    -- Extraction health (disabled)
    -- ,r.StartedAt AS ExtractionStartedAt
    -- ,r.CompletedAt AS ExtractionCompletedAt
    -- ,r.RunStatus AS ExtractionStatus

FROM dbo.OpportunityGroups AS g

INNER JOIN dbo.Sources AS s
    ON g.SourceID = s.SourceID

-- Extraction run relationship (disabled)
-- LEFT JOIN dbo.ExtractionRuns AS r
--     ON g.RunID = r.RunID

LEFT JOIN dbo.OpportunityGroupItems AS gi
    ON g.GroupID = gi.GroupID

LEFT JOIN dbo.Opportunities AS o
    ON gi.OpportunityID = o.OpportunityID

GROUP BY
    g.GroupID,
    -- g.RunID,
    g.ExtractDate,
    s.SourceID,
    s.SourceName,
    g.GroupStatus,
    g.ModifiedBy,
    g.ModifiedAt

    -- ,r.StartedAt
    -- ,r.CompletedAt
    -- ,r.RunStatus
;
GO

CREATE OR ALTER VIEW dbo.vwOpportunityCatalog
AS
SELECT
    g.GroupID,
    g.ExtractDate,
    g.GroupStatus,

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

    s.SourceID,
    s.SourceName,
    s.SourceURL,

    o.ReviewStatus,
    o.AnalysisStatus,

    o.PursuitStatus,
    o.PursuitOwner,
    o.PursuitNextAction,
    o.PursuitNextActionDueAt,
    o.PursuitConfirmedAt,

    lastReview.Comments AS LatestReviewNote,
    lastReview.ReviewedBy AS LastReviewedBy,
    lastReview.ReviewedAt AS LastReviewedAt,

    gi.ReasonForInclusion,
    gi.LinkedAt,

    o.FirstSeenAt,
    o.LastSeenAt,
    o.ModifiedAt

FROM dbo.OpportunityGroupItems AS gi

INNER JOIN dbo.OpportunityGroups AS g
    ON gi.GroupID = g.GroupID

INNER JOIN dbo.Opportunities AS o
    ON gi.OpportunityID = o.OpportunityID

INNER JOIN dbo.Sources AS s
    ON o.SourceID = s.SourceID

OUTER APPLY (
    SELECT TOP (1)
        r.Comments,
        r.ReviewedBy,
        r.ReviewedAt
    FROM dbo.OpportunityReviews AS r
    WHERE r.OpportunityID = o.OpportunityID
    ORDER BY
        r.ReviewedAt DESC,
        r.ReviewID DESC
) AS lastReview;
GO

CREATE OR ALTER VIEW dbo.vwDashboardSummary
AS
WITH TodayET AS (
    SELECT
        CAST(
            SYSUTCDATETIME()
                AT TIME ZONE 'UTC'
                AT TIME ZONE 'Eastern Standard Time'
            AS DATE
        ) AS TodayDate
),

DateBounds AS (
    SELECT
        TodayDate,

        CAST(
            CAST(TodayDate AS DATETIME2(3))
                AT TIME ZONE 'Eastern Standard Time'
                AT TIME ZONE 'UTC'
            AS DATETIME2(3)
        ) AS StartUTC,

        CAST(
            CAST(DATEADD(DAY, 1, TodayDate) AS DATETIME2(3))
                AT TIME ZONE 'Eastern Standard Time'
                AT TIME ZONE 'UTC'
            AS DATETIME2(3)
        ) AS TomorrowUTC,

        CAST(
            CAST(DATEADD(DAY, 7, TodayDate) AS DATETIME2(3))
                AT TIME ZONE 'Eastern Standard Time'
                AT TIME ZONE 'UTC'
            AS DATETIME2(3)
        ) AS End7UTC

    FROM TodayET
),

OpportunityTotals AS (
    SELECT
        COUNT_BIG(*) AS TotalOpportunities,

        COUNT_BIG(
            CASE
                WHEN o.ReviewStatus IS NULL
                     OR o.ReviewStatus = 'TBD'
                THEN 1
            END
        ) AS ReviewTBD,

        COUNT_BIG(
            CASE
                WHEN o.ReviewStatus = 'Pending'
                THEN 1
            END
        ) AS ReviewPending,

        COUNT_BIG(
            CASE
                WHEN o.ReviewStatus = 'Analyze'
                THEN 1
            END
        ) AS ReviewAnalyze,

        COUNT_BIG(
            CASE
                WHEN o.ReviewStatus = 'Skip'
                THEN 1
            END
        ) AS ReviewSkip,

        COUNT_BIG(
            CASE
                WHEN o.AnalysisStatus = 'InProgress'
                THEN 1
            END
        ) AS UnderAnalysis,

        COUNT_BIG(
            CASE
                WHEN o.FirstSeenAt >= b.StartUTC
                     AND o.FirstSeenAt < b.TomorrowUTC
                THEN 1
            END
        ) AS NewToday,

        COUNT_BIG(
            CASE
                WHEN o.PursuitStatus = 'Pursued'
                     AND o.Deadline >= b.StartUTC
                     AND o.Deadline < b.End7UTC
                THEN 1
            END
        ) AS DueIn7Days

    FROM dbo.Opportunities AS o
    CROSS JOIN DateBounds AS b
),

TodayGroups AS (
    SELECT
        COUNT_BIG(DISTINCT g.SourceID)
            AS SourcesReceivedToday,

        COUNT_BIG(gi.OpportunityID)
            AS OpportunitiesReceivedToday

    FROM dbo.OpportunityGroups AS g

    LEFT JOIN dbo.OpportunityGroupItems AS gi
        ON g.GroupID = gi.GroupID

    CROSS JOIN DateBounds AS b

    WHERE g.ExtractDate = b.TodayDate

    -- Extraction run filtering (disabled)
    -- AND EXISTS (
    --     SELECT 1
    --     FROM dbo.ExtractionRuns AS r
    --     WHERE r.RunID = g.RunID
    --       AND r.RunStatus IN (
    --           'Success',
    --           'NoNewRecords',
    --           'Partial'
    --       )
    -- )
),

GroupTotals AS (
    SELECT
        COUNT_BIG(*) AS TotalGroups,

        COUNT_BIG(
            CASE WHEN GroupStatus = 'Open'
            THEN 1 END
        ) AS OpenGroups,

        COUNT_BIG(
            CASE WHEN GroupStatus = 'In Progress'
            THEN 1 END
        ) AS InProgressGroups,

        COUNT_BIG(
            CASE WHEN GroupStatus = 'Pending'
            THEN 1 END
        ) AS PendingGroups,

        COUNT_BIG(
            CASE WHEN GroupStatus = 'Closed'
            THEN 1 END
        ) AS ClosedGroups

    FROM dbo.OpportunityGroups
)

SELECT
    o.TotalOpportunities,
    o.NewToday,

    (o.ReviewTBD + o.ReviewPending) AS PendingReview,

    o.UnderAnalysis,
    o.DueIn7Days,

    o.ReviewTBD,
    o.ReviewPending,
    o.ReviewAnalyze,
    o.ReviewSkip,

    t.SourcesReceivedToday,
    t.OpportunitiesReceivedToday,

    g.TotalGroups,
    g.OpenGroups,
    g.InProgressGroups,
    g.PendingGroups,
    g.ClosedGroups,

    -- Preserve extraction-health output columns as NULL
    -- until the ExtractionRuns integration is enabled.
    CAST(NULL AS BIGINT) AS SuccessfulRuns,
    CAST(NULL AS BIGINT) AS NoNewRecordsRuns,
    CAST(NULL AS BIGINT) AS PartialRuns,
    CAST(NULL AS BIGINT) AS FailedRuns,

    CAST(NULL AS DATETIME2(3)) AS LastRunAt,
    CAST(NULL AS DATETIME2(3))
        AS LastSuccessfulExtractionAt,
    CAST(NULL AS DATETIME2(3))
        AS LastAcceptedExtractionAt,

    CAST(NULL AS DECIMAL(5,2)) AS SuccessRate,

    CAST(NULL AS BIGINT) AS ExtractionFailuresToday,
    CAST(NULL AS BIGINT) AS FailedRunsToday,
    CAST(NULL AS BIGINT) AS PartialRunsToday,

    CAST(NULL AS BIGINT) AS NewOpportunitiesToday,
    CAST(NULL AS BIGINT) AS UpdatedOpportunitiesToday

    -- Extraction-run calculations (disabled)
    -- FROM dbo.ExtractionRuns
    -- RunStatus, StartedAt, CompletedAt,
    -- NewRecords, UpdatedRecords

FROM OpportunityTotals AS o
CROSS JOIN TodayGroups AS t
CROSS JOIN GroupTotals AS g;
GO


-- Source Register
SELECT TOP (20) *
FROM dbo.vwOpportunityGroups
ORDER BY ExtractDate DESC, GroupID DESC;

-- Opportunity Review
SELECT TOP (20) *
FROM dbo.vwOpportunityCatalog
ORDER BY OpportunityID DESC;

-- Home Dashboard
SELECT *
FROM dbo.vwDashboardSummary;