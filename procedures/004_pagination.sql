
-- ============================================================
-- IBC RFx Opportunity Hub
-- 004 - SERVER-SIDE PAGINATION PROCEDURES
-- Azure SQL Database
-- ============================================================

-- ============================================================
-- 1. RFx OPPORTUNITY GROUPS - SCREEN B
-- ============================================================

CREATE OR ALTER PROCEDURE dbo.usp_GetOpportunityGroupsPaged
    @PageNumber INT = 1,
    @PageSize INT = 20,
    @Search NVARCHAR(255) = NULL,
    @SourceID INT = NULL,
    @FromDate DATE = NULL,
    @ToDate DATE = NULL,
    @Status NVARCHAR(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- Validate pagination
    IF @PageNumber IS NULL
        OR @PageNumber < 1
        OR @PageSize IS NULL
        OR @PageSize < 1
        OR @PageSize > 100
    BEGIN
        THROW 50001, 'Invalid pagination parameters.', 1;
    END;

    IF @FromDate IS NOT NULL
       AND @ToDate IS NOT NULL
       AND @FromDate > @ToDate
    BEGIN
        THROW 50002, 'FromDate cannot exceed ToDate.', 1;
    END;

    DECLARE @Offset BIGINT =
        (CAST(@PageNumber AS BIGINT) - 1) * @PageSize;

    SET @Search = NULLIF(LTRIM(RTRIM(@Search)), '');
    SET @Status = NULLIF(LTRIM(RTRIM(@Status)), '');

    -- Filter first, then paginate
    ;WITH FilteredGroups AS (
        SELECT
            g.GroupID,
            g.RunID,
            g.ExtractDate,
            g.SourceID,
            g.SourceName,
            g.OpportunityCount,
            g.GroupStatus,
            g.ModifiedBy,
            g.ModifiedAt,
            g.ExtractionStartedAt,
            g.ExtractionCompletedAt,
            g.ExtractionStatus

        FROM dbo.vwOpportunityGroups AS g

        WHERE
            (
                @Search IS NULL
                OR g.SourceName LIKE '%' + @Search + '%'
                OR CONVERT(NVARCHAR(30), g.GroupID) LIKE
                    '%' + @Search + '%'
            )

            AND (
                @SourceID IS NULL
                OR g.SourceID = @SourceID
            )

            AND (
                @FromDate IS NULL
                OR g.ExtractDate >= @FromDate
            )

            AND (
                @ToDate IS NULL
                OR g.ExtractDate <= @ToDate
            )

            AND (
                @Status IS NULL
                OR g.GroupStatus = @Status
            )
    ),
    NumberedGroups AS (
        SELECT
            *,
            ROW_NUMBER() OVER (
                ORDER BY ExtractDate DESC, GroupID DESC
            ) AS RowNum
        FROM FilteredGroups
    ),
    PaginationMetadata AS (
        SELECT COUNT_BIG(*) AS TotalRecords
        FROM FilteredGroups
    )
    SELECT
        g.GroupID,
        g.RunID,
        g.ExtractDate,
        g.SourceID,
        g.SourceName,
        g.OpportunityCount,
        g.GroupStatus,
        g.ModifiedBy,
        g.ModifiedAt,
        g.ExtractionStartedAt,
        g.ExtractionCompletedAt,
        g.ExtractionStatus,

        m.TotalRecords,
        @PageNumber AS PageNumber,
        @PageSize AS PageSize,

        CAST(
            CASE WHEN g.GroupID IS NULL THEN 0 ELSE 1 END
            AS BIT
        ) AS HasData

    FROM PaginationMetadata AS m
    LEFT JOIN NumberedGroups AS g
        ON g.RowNum > @Offset
       AND g.RowNum <= @Offset + @PageSize

    ORDER BY g.RowNum;
END;
GO


-- ============================================================
-- 2. RFx OPPORTUNITY CATALOG - SCREEN C
-- ============================================================

CREATE OR ALTER PROCEDURE dbo.usp_GetOpportunityCatalogPaged
    @GroupID BIGINT,
    @PageNumber INT = 1,
    @PageSize INT = 20,
    @Search NVARCHAR(255) = NULL,
    @ReviewStatus NVARCHAR(30) = NULL,
    @FromDate DATE = NULL,
    @ToDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- Validate pagination
    IF @GroupID IS NULL OR @GroupID < 1
    BEGIN
        THROW 50003, 'Valid GroupID is required.', 1;
    END;

    -- Validate pagination parameters
    IF @PageNumber IS NULL
        OR @PageNumber < 1
        OR @PageSize IS NULL
        OR @PageSize < 1
        OR @PageSize > 100
    BEGIN
        THROW 50004, 'Invalid pagination parameters.', 1;
    END;

    IF @FromDate IS NOT NULL
       AND @ToDate IS NOT NULL
       AND @FromDate > @ToDate
    BEGIN
        THROW 50005, 'FromDate cannot exceed ToDate.', 1;
    END;

    DECLARE @Offset BIGINT =
        (CAST(@PageNumber AS BIGINT) - 1) * @PageSize;

    SET @Search = NULLIF(LTRIM(RTRIM(@Search)), '');
    SET @ReviewStatus =
        NULLIF(LTRIM(RTRIM(@ReviewStatus)), '');

    -- Filter opportunities within the selected group
    ;WITH FilteredOpportunities AS (
        SELECT
            o.GroupID,
            o.ExtractDate,
            o.GroupStatus,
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
            o.DueInDays,
            o.OpportunityURL,
            o.UpdatedDate,
            o.SourceID,
            o.SourceName,
            o.SourceURL,
            o.ReviewStatus,
            o.AnalysisStatus,
            o.ReasonForInclusion,
            o.LinkedAt,
            o.FirstSeenAt,
            o.LastSeenAt,
            o.ModifiedAt

        FROM dbo.vwOpportunityCatalog AS o

        WHERE
            o.GroupID = @GroupID

            AND (
                @Search IS NULL
                OR o.Title LIKE '%' + @Search + '%'
                OR o.Agency LIKE '%' + @Search + '%'
                OR o.SolicitationID LIKE '%' + @Search + '%'
                OR CONVERT(NVARCHAR(30), o.OpportunityID)
                    LIKE '%' + @Search + '%'
            )

            AND (
                @ReviewStatus IS NULL
                OR o.ReviewStatus = @ReviewStatus
            )

            AND (
                @FromDate IS NULL
                OR o.Deadline >= @FromDate
            )

            AND (
                @ToDate IS NULL
                OR o.Deadline < DATEADD(
                    DAY, 1, CAST(@ToDate AS DATETIME2(3))
                )
            )
    ),
    NumberedOpportunities AS (
        SELECT
            *,
            ROW_NUMBER() OVER (
                ORDER BY OpportunityID DESC
            ) AS RowNum
        FROM FilteredOpportunities
    ),
    PaginationMetadata AS (
        SELECT COUNT_BIG(*) AS TotalRecords
        FROM FilteredOpportunities
    )
    SELECT
        o.GroupID,
        o.ExtractDate,
        o.GroupStatus,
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
        o.DueInDays,
        o.OpportunityURL,
        o.UpdatedDate,
        o.SourceID,
        o.SourceName,
        o.SourceURL,
        o.ReviewStatus,
        o.AnalysisStatus,
        o.ReasonForInclusion,
        o.LinkedAt,
        o.FirstSeenAt,
        o.LastSeenAt,
        o.ModifiedAt,

        m.TotalRecords,
        @PageNumber AS PageNumber,
        @PageSize AS PageSize,

        CAST(
            CASE
                WHEN o.OpportunityID IS NULL THEN 0
                ELSE 1
            END AS BIT
        ) AS HasData

    FROM PaginationMetadata AS m
    LEFT JOIN NumberedOpportunities AS o
        ON o.RowNum > @Offset
       AND o.RowNum <= @Offset + @PageSize

    ORDER BY o.RowNum;
END;
GO
