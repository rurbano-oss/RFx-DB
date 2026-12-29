/*
    RFx Opportunity Hub — Review Workflow

    Purpose:
    1. Save opportunity screening decisions.
    2. Record review history.
    3. Automatically update Opportunity Group status.
    4. Update group modification information.

    Opportunity ReviewStatus:
        Open      = Not reviewed
        TBD       = Reviewed
        Analyze   = Reviewed
        Skip      = Reviewed
        Pending   = Reserved / existing compatibility

    GroupStatus:
        Open        = No opportunities reviewed
        In Progress = Some opportunities reviewed
        Closed      = All opportunities reviewed
        Pending     = Preserved

    Notes:
    - Existing review history is preserved.
    - Comments = NULL saves an empty note.
    - An opportunity can belong to multiple groups.
    - Group status updates affect all related groups.
    - RFx handoff remains separate.
*/

CREATE OR ALTER PROCEDURE dbo.usp_SaveOpportunityReview
    @OpportunityID BIGINT,
    @ReviewDecision NVARCHAR(30),
    @Comments NVARCHAR(MAX) = NULL,
    @ReviewedBy NVARCHAR(255),
    @GroupID BIGINT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    --------------------------------------------------
    -- 1. Validate parameters
    --------------------------------------------------

    IF @OpportunityID IS NULL OR @OpportunityID < 1
        THROW 50011, 'Valid OpportunityID required.', 1;

    IF @ReviewDecision IS NULL
       OR @ReviewDecision NOT IN (
            'TBD',
            'Pending',
            'Analyze',
            'Skip'
       )
        THROW 50012, 'Invalid ReviewDecision.', 1;

    IF NULLIF(LTRIM(RTRIM(@ReviewedBy)), '') IS NULL
        THROW 50013, 'ReviewedBy is required.', 1;

    BEGIN TRY

        BEGIN TRANSACTION;

        DECLARE
            @OldStatus NVARCHAR(30),
            @OldNote NVARCHAR(MAX),
            @ReviewedAt DATETIME2(7) = SYSUTCDATETIME();

        --------------------------------------------------
        -- 2. Retrieve previous review status
        --------------------------------------------------

        SELECT
            @OldStatus = ReviewStatus
        FROM dbo.Opportunities WITH (UPDLOCK, HOLDLOCK)
        WHERE OpportunityID = @OpportunityID;

        IF @@ROWCOUNT = 0
            THROW 50014, 'Opportunity not found.', 1;

        --------------------------------------------------
        -- 3. Validate group membership
        --------------------------------------------------

        IF @GroupID IS NOT NULL
           AND NOT EXISTS (
                SELECT 1
                FROM dbo.OpportunityGroupItems
                WHERE GroupID = @GroupID
                  AND OpportunityID = @OpportunityID
           )
        BEGIN
            THROW 50015,
                'Opportunity does not belong to supplied group.',
                1;
        END;

        --------------------------------------------------
        -- 4. Retrieve previous review note
        --------------------------------------------------

        SELECT TOP (1)
            @OldNote = Comments
        FROM dbo.OpportunityReviews
        WHERE OpportunityID = @OpportunityID
        ORDER BY ReviewedAt DESC, ReviewID DESC;

        --------------------------------------------------
        -- 5. Update opportunity review status
        --------------------------------------------------

        UPDATE dbo.Opportunities
        SET
            ReviewStatus = @ReviewDecision,
            ModifiedAt = @ReviewedAt
        WHERE OpportunityID = @OpportunityID;

        --------------------------------------------------
        -- 6. Insert review history
        --------------------------------------------------

        INSERT INTO dbo.OpportunityReviews (
            OpportunityID,
            ReviewDecision,
            PreviousReviewDecision,
            Comments,
            PreviousComments,
            ReviewedBy,
            ReviewedAt,
            GroupID
        )
        VALUES (
            @OpportunityID,
            @ReviewDecision,
            @OldStatus,
            @Comments,
            @OldNote,
            @ReviewedBy,
            @ReviewedAt,
            @GroupID
        );

        --------------------------------------------------
        -- 7. Recalculate affected opportunity groups
        --------------------------------------------------

        ;WITH GroupProgress AS (
            SELECT
                gi.GroupID,

                COUNT(*) AS TotalCount,

                SUM(
                    CASE
                        WHEN o.ReviewStatus IN (
                            'TBD',
                            'Analyze',
                            'Skip'
                        )
                        THEN 1
                        ELSE 0
                    END
                ) AS ReviewedCount

            FROM dbo.OpportunityGroupItems AS gi

            INNER JOIN dbo.Opportunities AS o
                ON o.OpportunityID = gi.OpportunityID

            WHERE gi.GroupID IN (
                SELECT DISTINCT GroupID
                FROM dbo.OpportunityGroupItems
                WHERE OpportunityID = @OpportunityID
            )

            GROUP BY gi.GroupID
        ),

        NewStatuses AS (
            SELECT
                GroupID,

                CASE
                    WHEN ReviewedCount = 0
                        THEN 'Open'

                    WHEN ReviewedCount < TotalCount
                        THEN 'In Progress'

                    ELSE 'Closed'
                END AS NewGroupStatus

            FROM GroupProgress
        )

        --------------------------------------------------
        -- IS-041: Always update the current group's
        -- modification information
        --------------------------------------------------

        UPDATE g
        SET
            g.GroupStatus =
                CASE
                    WHEN g.GroupStatus = 'Pending'
                        THEN g.GroupStatus
                    ELSE ns.NewGroupStatus
                END,

            g.ModifiedBy = @ReviewedBy,
            g.ModifiedAt = @ReviewedAt

        FROM dbo.OpportunityGroups AS g

        INNER JOIN NewStatuses AS ns
            ON ns.GroupID = g.GroupID

        WHERE
            g.GroupID = @GroupID
            OR
            (
                g.GroupStatus <> 'Pending'
                AND g.GroupStatus <> ns.NewGroupStatus
            );

        --------------------------------------------------
        -- 8. Complete RFx Management handoff
        --------------------------------------------------

        EXEC dbo.usp_RFxHandoff
            @OpportunityID = @OpportunityID,
            @ReviewStatus = @ReviewDecision;

        --------------------------------------------------
        -- 9. Commit transaction
        --------------------------------------------------

        COMMIT TRANSACTION;

    END TRY

    BEGIN CATCH

        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;
GO



