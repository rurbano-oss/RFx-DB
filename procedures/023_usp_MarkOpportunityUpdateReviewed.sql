CREATE OR ALTER PROCEDURE dbo.usp_MarkOpportunityUpdateReviewed
    @GroupID BIGINT,
    @OpportunityID BIGINT,
    @ReviewedBy NVARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NULLIF(LTRIM(RTRIM(@ReviewedBy)), '') IS NULL
        THROW 51001, 'Reviewer is required.', 1;

    BEGIN TRY

        BEGIN TRANSACTION;

        DECLARE @CurrentStatus NVARCHAR(20);
        DECLARE @MatchCount BIGINT;
        DECLARE @ReviewedAt DATETIME2(7) = SYSUTCDATETIME();

        --------------------------------------------------
        -- 1. Lock current group
        --------------------------------------------------

        IF NOT EXISTS (
            SELECT 1
            FROM dbo.OpportunityGroups
                WITH (UPDLOCK, HOLDLOCK)
            WHERE GroupID = @GroupID
        )
            THROW 51006, 'Opportunity group not found.', 1;

        --------------------------------------------------
        -- 2. Validate group relationship
        --------------------------------------------------

        SELECT @MatchCount = COUNT_BIG(*)
        FROM dbo.OpportunityGroupItems
            WITH (UPDLOCK, HOLDLOCK)
        WHERE GroupID = @GroupID
          AND OpportunityID = @OpportunityID;

        IF @MatchCount <> 1
            THROW 51002,
                'Invalid or duplicate group relationship.',
                1;

        SELECT @CurrentStatus = UpdateReviewStatus
        FROM dbo.OpportunityGroupItems
        WHERE GroupID = @GroupID
          AND OpportunityID = @OpportunityID;

        IF @CurrentStatus IS NOT NULL
            THROW 51003,
                'This update has already been reviewed.',
                1;

        --------------------------------------------------
        -- 3. Validate RFx Management record
        --------------------------------------------------

        IF NOT EXISTS (
            SELECT 1
            FROM dbo.RFxManagement
                WITH (UPDLOCK, HOLDLOCK)
            WHERE OpportunityID = @OpportunityID
        )
            THROW 51004,
                'No existing RFx Management record found.',
                1;

        --------------------------------------------------
        -- 4. Mark opportunity update as reviewed
        --------------------------------------------------

        UPDATE dbo.OpportunityGroupItems
        SET
            UpdateReviewStatus = 'Reviewed',
            UpdateReviewedBy = @ReviewedBy,
            UpdateReviewedAt = @ReviewedAt
        WHERE GroupID = @GroupID
          AND OpportunityID = @OpportunityID
          AND UpdateReviewStatus IS NULL;

        IF @@ROWCOUNT <> 1
            THROW 51005,
                'Unable to mark update as reviewed.',
                1;

        --------------------------------------------------
        -- 5. Recalculate opportunity group status
        --------------------------------------------------

        DECLARE @TotalCount BIGINT;
        DECLARE @ReviewedCount BIGINT;
        DECLARE @NewGroupStatus NVARCHAR(30);

        SELECT
            @TotalCount = COUNT_BIG(*),

            @ReviewedCount = COUNT_BIG(
                CASE
                    WHEN UpdateReviewStatus = 'Reviewed'
                    THEN 1
                END
            )

        FROM dbo.OpportunityGroupItems
        WHERE GroupID = @GroupID;

        SET @NewGroupStatus =
            CASE
                WHEN @ReviewedCount = 0
                    THEN 'Open'

                WHEN @ReviewedCount < @TotalCount
                    THEN 'In Progress'

                ELSE 'Closed'
            END;

        --------------------------------------------------
        -- IS-041: Always update modification information
        --------------------------------------------------

        UPDATE dbo.OpportunityGroups
        SET
            GroupStatus =
                CASE
                    WHEN GroupStatus = 'Pending'
                        THEN GroupStatus
                    ELSE @NewGroupStatus
                END,

            ModifiedBy = @ReviewedBy,
            ModifiedAt = @ReviewedAt

        WHERE GroupID = @GroupID;

        --------------------------------------------------
        -- 6. Commit transaction
        --------------------------------------------------

        COMMIT TRANSACTION;

        SELECT
            GroupID,
            OpportunityID,
            UpdateReviewStatus,
            UpdateReviewedBy,
            UpdateReviewedAt,
            'Success' AS Result
        FROM dbo.OpportunityGroupItems
        WHERE GroupID = @GroupID
          AND OpportunityID = @OpportunityID;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;
GO