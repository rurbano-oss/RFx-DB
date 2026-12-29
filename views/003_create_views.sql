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
    gi.UpdateReviewStatus,
    gi.UpdateReviewedBy,
    gi.UpdateReviewedAt,

    o.FirstSeenAt,
    o.LastSeenAt,
    o.ModifiedAt,

    m.RFxID,
    m.NeedsScreeningReview

FROM dbo.OpportunityGroupItems AS gi

INNER JOIN dbo.OpportunityGroups AS g
    ON gi.GroupID = g.GroupID

INNER JOIN dbo.Opportunities AS o
    ON gi.OpportunityID = o.OpportunityID

INNER JOIN dbo.Sources AS s
    ON o.SourceID = s.SourceID

--------------------------------------------------
-- Resolve the current opportunity's stable identity
--------------------------------------------------

CROSS APPLY (
    SELECT
        CASE
            WHEN CHARINDEX('-V-', o.SourceRowID) > 0
            THEN LEFT(
                o.SourceRowID,
                CHARINDEX('-V-', o.SourceRowID) - 1
            )
            ELSE o.SourceRowID
        END AS BaseSourceRowID
) AS identityKey

--------------------------------------------------
-- Find existing RFx across opportunity versions
--------------------------------------------------

OUTER APPLY (
    SELECT TOP (1)
        r.RFxID,
        r.NeedsScreeningReview

    FROM dbo.RFxManagement AS r

    INNER JOIN dbo.Opportunities AS previous
        ON previous.OpportunityID = r.OpportunityID

    CROSS APPLY (
        SELECT
            CASE
                WHEN CHARINDEX('-V-', previous.SourceRowID) > 0
                THEN LEFT(
                    previous.SourceRowID,
                    CHARINDEX('-V-', previous.SourceRowID) - 1
                )
                ELSE previous.SourceRowID
            END AS BaseSourceRowID
    ) AS previousKey

    WHERE
        r.OpportunityID = o.OpportunityID

        OR
        (
            previous.SourceID = o.SourceID

            AND NULLIF(
                TRIM(identityKey.BaseSourceRowID),
                ''
            ) IS NOT NULL

            AND previousKey.BaseSourceRowID =
                identityKey.BaseSourceRowID
        )

    ORDER BY r.RFxID ASC

) AS m

--------------------------------------------------
-- Retrieve existing review history
--------------------------------------------------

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

--------------------------------------------------
-- 1. Current Eastern business date
--------------------------------------------------

WITH TodayET AS (
    SELECT
        CAST(
            SYSUTCDATETIME()
                AT TIME ZONE 'UTC'
                AT TIME ZONE 'Eastern Standard Time'
            AS DATE
        ) AS TodayDate
),

--------------------------------------------------
-- 2. Date boundaries
--------------------------------------------------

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
            CAST(
                DATEADD(DAY, 1, TodayDate)
                AS DATETIME2(3)
            )
                AT TIME ZONE 'Eastern Standard Time'
                AT TIME ZONE 'UTC'
            AS DATETIME2(3)
        ) AS TomorrowUTC,

        CAST(
            CAST(
                DATEADD(DAY, 7, TodayDate)
                AS DATETIME2(3)
            )
                AT TIME ZONE 'Eastern Standard Time'
                AT TIME ZONE 'UTC'
            AS DATETIME2(3)
        ) AS End7UTC

    FROM TodayET
),

--------------------------------------------------
-- 3. Overall opportunity statistics
--------------------------------------------------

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
                WHEN o.Deadline >= b.StartUTC
                 AND o.Deadline < b.End7UTC
                THEN 1
            END
        ) AS DueIn7Days

    FROM dbo.Opportunities AS o

    CROSS JOIN DateBounds AS b
),

--------------------------------------------------
-- 4. IS-046: Source Register opportunity totals
--------------------------------------------------

SourceRegisterTotals AS (
    SELECT

        COALESCE(
            SUM(CONVERT(BIGINT, OpportunityCount)),
            CONVERT(BIGINT, 0)
        ) AS TotalOpportunities

    FROM dbo.vwOpportunityGroups
),

--------------------------------------------------
-- 5. Today's source groups
--------------------------------------------------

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
),

--------------------------------------------------
-- 6. Overall group statistics
--------------------------------------------------

GroupTotals AS (
    SELECT

        COUNT_BIG(*) AS TotalGroups,

        COUNT_BIG(
            CASE
                WHEN GroupStatus = 'Open'
                THEN 1
            END
        ) AS OpenGroups,

        COUNT_BIG(
            CASE
                WHEN GroupStatus = 'In Progress'
                THEN 1
            END
        ) AS InProgressGroups,

        COUNT_BIG(
            CASE
                WHEN GroupStatus = 'Pending'
                THEN 1
            END
        ) AS PendingGroups,

        COUNT_BIG(
            CASE
                WHEN GroupStatus = 'Closed'
                THEN 1
            END
        ) AS ClosedGroups

    FROM dbo.OpportunityGroups
),

--------------------------------------------------
-- 7. Extraction-run statistics
--------------------------------------------------

ExtractionTotals AS (
    SELECT

        COUNT_BIG(
            CASE
                WHEN r.RunStatus = 'Success'
                THEN 1
            END
        ) AS SuccessfulRuns,

        COUNT_BIG(
            CASE
                WHEN r.RunStatus = 'NoNewRecords'
                THEN 1
            END
        ) AS NoNewRecordsRuns,

        COUNT_BIG(
            CASE
                WHEN r.RunStatus = 'Partial'
                THEN 1
            END
        ) AS PartialRuns,

        COUNT_BIG(
            CASE
                WHEN r.RunStatus = 'Failed'
                THEN 1
            END
        ) AS FailedRuns,

        MAX(r.ExtractDate) AS LastRunDate,

        MAX(
            CASE
                WHEN r.RunStatus = 'Success'
                THEN r.ExtractDate
            END
        ) AS LastSuccessfulExtractionDate,

        MAX(
            CASE
                WHEN r.RunStatus IN (
                    'Success',
                    'NoNewRecords',
                    'Partial'
                )
                THEN r.ExtractDate
            END
        ) AS LastAcceptedExtractionDate,

        COUNT_BIG(
            CASE
                WHEN r.RunStatus IN (
                    'Success',
                    'NoNewRecords'
                )
                THEN 1
            END
        ) AS AcceptedSuccessfulRuns,

        COUNT_BIG(
            CASE
                WHEN r.RunStatus IN (
                    'Success',
                    'NoNewRecords',
                    'Partial',
                    'Failed'
                )
                THEN 1
            END
        ) AS CompletedRuns,

        COUNT_BIG(
            CASE
                WHEN r.ExtractDate = b.TodayDate
                 AND r.RunStatus IN (
                     'Failed',
                     'Partial'
                 )
                THEN 1
            END
        ) AS ExtractionFailuresToday,

        COUNT_BIG(
            CASE
                WHEN r.ExtractDate = b.TodayDate
                 AND r.RunStatus = 'Failed'
                THEN 1
            END
        ) AS FailedRunsToday,

        COUNT_BIG(
            CASE
                WHEN r.ExtractDate = b.TodayDate
                 AND r.RunStatus = 'Partial'
                THEN 1
            END
        ) AS PartialRunsToday,

        COALESCE(
            SUM(
                CASE
                    WHEN r.ExtractDate = b.TodayDate
                     AND r.RunStatus IN (
                         'Success',
                         'NoNewRecords',
                         'Partial'
                     )
                    THEN CAST(r.NewRecords AS BIGINT)
                    ELSE 0
                END
            ),
            0
        ) AS NewOpportunitiesToday,

        COALESCE(
            SUM(
                CASE
                    WHEN r.ExtractDate = b.TodayDate
                     AND r.RunStatus IN (
                         'Success',
                         'NoNewRecords',
                         'Partial'
                     )
                    THEN CAST(r.UpdatedRecords AS BIGINT)
                    ELSE 0
                END
            ),
            0
        ) AS UpdatedOpportunitiesToday

    FROM dbo.ExtractionRuns AS r

    CROSS JOIN DateBounds AS b
)

--------------------------------------------------
-- 8. Final dashboard output
--------------------------------------------------

SELECT

    -- IS-046: Match Source Register total
    sr.TotalOpportunities,

    -- Overall opportunities
    o.NewToday,

    (o.ReviewTBD + o.ReviewPending)
        AS PendingReview,

    o.UnderAnalysis,
    o.DueIn7Days,

    o.ReviewTBD,
    o.ReviewPending,
    o.ReviewAnalyze,
    o.ReviewSkip,

    -- Today's sources
    t.SourcesReceivedToday,
    t.OpportunitiesReceivedToday,

    -- Group statistics
    g.TotalGroups,
    g.OpenGroups,
    g.InProgressGroups,
    g.PendingGroups,
    g.ClosedGroups,

    -- Extraction statistics
    e.SuccessfulRuns,
    e.NoNewRecordsRuns,
    e.PartialRuns,
    e.FailedRuns,

    -- Extraction dates
    e.LastRunDate,
    e.LastSuccessfulExtractionDate,
    e.LastAcceptedExtractionDate,

    -- Backward-compatible datetime fields
    CAST(e.LastRunDate AS DATETIME2(3))
        AS LastRunAt,

    CAST(
        e.LastSuccessfulExtractionDate
        AS DATETIME2(3)
    ) AS LastSuccessfulExtractionAt,

    CAST(
        e.LastAcceptedExtractionDate
        AS DATETIME2(3)
    ) AS LastAcceptedExtractionAt,

    CAST(
        COALESCE(
            100.0 * e.AcceptedSuccessfulRuns
            / NULLIF(e.CompletedRuns, 0),
            0
        )
        AS DECIMAL(5,2)
    ) AS SuccessRate,

    e.ExtractionFailuresToday,
    e.FailedRunsToday,
    e.PartialRunsToday,
    e.NewOpportunitiesToday,
    e.UpdatedOpportunitiesToday

FROM OpportunityTotals AS o

CROSS JOIN SourceRegisterTotals AS sr

CROSS JOIN TodayGroups AS t

CROSS JOIN GroupTotals AS g

CROSS JOIN ExtractionTotals AS e;
GO

CREATE OR ALTER VIEW dbo.vwTodayExtractionFailures
AS
WITH TodayET AS (
    SELECT
        CAST(
            SYSUTCDATETIME()
                AT TIME ZONE 'UTC'
                AT TIME ZONE 'Eastern Standard Time'
            AS DATE
        ) AS TodayDate
)
SELECT
    r.RunID,
    r.SourceID,
    s.SourceName,
    s.SourceURL,

    r.ExtractDate,
    r.StartedAt,
    r.CompletedAt,

    r.RunStatus,
    r.RecordsExtracted,
    r.NewRecords,
    r.UpdatedRecords,
    r.ErrorMessage

FROM dbo.ExtractionRuns AS r

INNER JOIN dbo.Sources AS s
    ON r.SourceID = s.SourceID

CROSS JOIN TodayET AS t

WHERE r.ExtractDate = t.TodayDate
  AND r.RunStatus IN ('Failed', 'Partial');
GO

CREATE OR ALTER VIEW dbo.vwUpcomingDeadlines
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
            CAST(
                DATEADD(DAY, 7, TodayDate)
                AS DATETIME2(3)
            )
                AT TIME ZONE 'Eastern Standard Time'
                AT TIME ZONE 'UTC'
            AS DATETIME2(3)
        ) AS End7UTC

    FROM TodayET
)
SELECT
    o.OpportunityID,
    o.SourceRowID,

    o.SourceID,
    s.SourceName,

    o.Agency,
    o.SolicitationID,
    o.Title,
    o.Category,
    o.RFxType,

    o.PublishedDate,
    o.Deadline,

    DATEDIFF(
        DAY,
        b.TodayDate,
        CAST(
            o.Deadline
                AT TIME ZONE 'UTC'
                AT TIME ZONE 'Eastern Standard Time'
            AS DATE
        )
    ) AS DueInDays,

    o.ReviewStatus,
    o.AnalysisStatus,

    o.OpportunityURL,
    o.ModifiedAt

FROM dbo.Opportunities AS o

INNER JOIN dbo.Sources AS s
    ON o.SourceID = s.SourceID

CROSS JOIN DateBounds AS b

WHERE o.Deadline >= b.StartUTC
  AND o.Deadline < b.End7UTC;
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

SELECT *
FROM dbo.vwTodayExtractionFailures
ORDER BY ExtractDate DESC, RunID DESC;

SELECT *
FROM dbo.vwUpcomingDeadlines
ORDER BY Deadline ASC, OpportunityID ASC;


