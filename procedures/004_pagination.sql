-- RFx Opportunity Hub: server-side pagination
-- Page responses include an empty metadata row (HasData=0) when no records match.
-- Catalog date filters use Eastern calendar dates with UTC timestamp boundaries.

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
       OR @PageSize NOT BETWEEN 1 AND 100
        THROW 50001, 'Invalid pagination parameters.', 1;

    -- Validate date range
    IF @FromDate IS NOT NULL
       AND @ToDate IS NOT NULL
       AND @FromDate > @ToDate
        THROW 50002, 'FromDate cannot exceed ToDate.', 1;

    DECLARE @Offset BIGINT =
        (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize;

    SET @Search = NULLIF(LTRIM(RTRIM(@Search)), '');
    SET @Status = NULLIF(LTRIM(RTRIM(@Status)), '');

    ;WITH Filtered AS
    (
        SELECT
            g.GroupID,
            g.ExtractDate,
            g.SourceID,
            g.SourceName,
            g.OpportunityCount,
            g.TotalOpportunities,
            g.ReviewedCount,
            g.PendingCount,
            g.ReviewProgress,
            g.GroupStatus,
            g.ModifiedBy,
            CAST(
                g.ModifiedAt AT TIME ZONE 'UTC'
                            AT TIME ZONE 'Eastern Standard Time'
                AS DATETIME2(3)
            ) AS ModifiedAt

        FROM dbo.vwOpportunityGroups AS g

        WHERE
            (
                @Search IS NULL
                OR g.SourceName LIKE '%' + @Search + '%'
                OR CONVERT(NVARCHAR(30), g.GroupID)
                    LIKE '%' + @Search + '%'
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

    Ranked AS
    (
        SELECT
            *,
            ROW_NUMBER() OVER (
                ORDER BY ExtractDate DESC, GroupID DESC
            ) AS RowNum
        FROM Filtered
    ),

    Meta AS
    (
        SELECT
            COUNT_BIG(*) AS TotalRecords
        FROM Filtered
    )

    SELECT
        g.GroupID,
        g.ExtractDate,
        g.SourceID,
        g.SourceName,

        g.OpportunityCount,
        g.TotalOpportunities,
        g.ReviewedCount,
        g.PendingCount,
        g.ReviewProgress,

        g.GroupStatus,
        g.ModifiedBy,
        g.ModifiedAt,

        m.TotalRecords,

        @PageNumber AS PageNumber,
        @PageSize AS PageSize,

        CONVERT(
            BIT,
            CASE
                WHEN g.GroupID IS NULL THEN 0
                ELSE 1
            END
        ) AS HasData

    FROM Meta AS m

    LEFT JOIN Ranked AS g
        ON g.RowNum > @Offset
       AND g.RowNum <= @Offset + @PageSize

    ORDER BY g.RowNum;

END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetOpportunityCatalogPaged
 @GroupID BIGINT,
 @PageNumber INT=1, @PageSize INT=20,
 @Search NVARCHAR(255)=NULL,@ReviewStatus NVARCHAR(30)=NULL,
 @FromDate DATE=NULL,@ToDate DATE=NULL
AS
BEGIN
 SET NOCOUNT ON;
 IF @GroupID IS NULL OR @GroupID<1 THROW 50003,'Valid GroupID is required.',1;
 IF @PageNumber IS NULL OR @PageNumber<1 OR @PageSize IS NULL OR @PageSize NOT BETWEEN 1 AND 100
    THROW 50004,'Invalid pagination parameters.',1;
 IF @FromDate IS NOT NULL AND @ToDate IS NOT NULL AND @FromDate>@ToDate
    THROW 50005,'FromDate cannot exceed ToDate.',1;
 DECLARE @Offset BIGINT=(CONVERT(BIGINT,@PageNumber)-1)*@PageSize;
 DECLARE @FromUTC DATETIME2(3)=NULL,@ToUTC DATETIME2(3)=NULL;
 IF @FromDate IS NOT NULL SET @FromUTC=CONVERT(DATETIME2(3),
    CONVERT(DATETIME2(3),@FromDate) AT TIME ZONE 'Eastern Standard Time' AT TIME ZONE 'UTC');
 IF @ToDate IS NOT NULL SET @ToUTC=CONVERT(DATETIME2(3),
    CONVERT(DATETIME2(3),DATEADD(DAY,1,@ToDate)) AT TIME ZONE 'Eastern Standard Time' AT TIME ZONE 'UTC');
 SET @Search=NULLIF(LTRIM(RTRIM(@Search)),'');
 SET @ReviewStatus=NULLIF(LTRIM(RTRIM(@ReviewStatus)),'');
 ;WITH Filtered AS (
   SELECT o.GroupID,o.ExtractDate,o.GroupStatus,o.OpportunityID,o.SourceRowID,o.Agency,
      o.SolicitationID,o.Title,o.Description,o.Category,o.Division,o.ProcurementType,o.RFxType,
      o.PublishedDate,o.Deadline,o.DueInDays,o.OpportunityURL,o.UpdatedDate,
      o.SourceID,o.SourceName,o.SourceURL,o.ReviewStatus,o.AnalysisStatus,
      o.PursuitStatus,o.PursuitOwner,o.PursuitNextAction,o.PursuitNextActionDueAt,
      o.PursuitConfirmedAt,o.LatestReviewNote,o.LastReviewedBy,o.LastReviewedAt,
      o.ReasonForInclusion,o.LinkedAt,o.FirstSeenAt,o.LastSeenAt,o.ModifiedAt,o.RFxID,o.NeedsScreeningReview,
      o.UpdateReviewStatus,o.UpdateReviewedBy,o.UpdateReviewedAt
   FROM dbo.vwOpportunityCatalog o
   WHERE o.GroupID=@GroupID
     AND (@Search IS NULL OR o.Title LIKE '%'+@Search+'%' OR o.Agency LIKE '%'+@Search+'%'
          OR o.SolicitationID LIKE '%'+@Search+'%'
          OR CONVERT(NVARCHAR(30),o.OpportunityID) LIKE '%'+@Search+'%')
     AND (@ReviewStatus IS NULL OR o.ReviewStatus=@ReviewStatus)
     AND (@FromUTC IS NULL OR o.Deadline>=@FromUTC)
     AND (@ToUTC IS NULL OR o.Deadline<@ToUTC)
 ), Ranked AS (
   SELECT *,ROW_NUMBER() OVER (ORDER BY OpportunityID DESC) AS RowNum FROM Filtered
 ), Meta AS (SELECT COUNT_BIG(*) AS TotalRecords FROM Filtered)
 SELECT o.GroupID,o.ExtractDate,o.GroupStatus,o.OpportunityID,o.SourceRowID,o.Agency,
      o.SolicitationID,o.Title,o.Description,o.Category,o.Division,o.ProcurementType,o.RFxType,
      o.PublishedDate,o.Deadline,o.DueInDays,o.OpportunityURL,o.UpdatedDate,
      o.SourceID,o.SourceName,o.SourceURL,o.ReviewStatus,o.AnalysisStatus,
      o.PursuitStatus,o.PursuitOwner,o.PursuitNextAction,o.PursuitNextActionDueAt,
      o.PursuitConfirmedAt,o.LatestReviewNote,o.LastReviewedBy,o.LastReviewedAt,
      o.ReasonForInclusion,o.LinkedAt,o.FirstSeenAt,o.LastSeenAt,o.ModifiedAt,o.RFxID,o.NeedsScreeningReview,
      o.UpdateReviewStatus,o.UpdateReviewedBy,o.UpdateReviewedAt,
      m.TotalRecords,@PageNumber AS PageNumber,@PageSize AS PageSize,
      CONVERT(BIT,CASE WHEN o.OpportunityID IS NULL THEN 0 ELSE 1 END) AS HasData
 FROM Meta m LEFT JOIN Ranked o ON o.RowNum > @Offset AND o.RowNum <= @Offset+@PageSize
 ORDER BY o.RowNum;
END;
GO
