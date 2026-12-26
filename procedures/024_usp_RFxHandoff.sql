ALTER PROCEDURE [dbo].[usp_RFxHandoff]
    @OpportunityID BIGINT,
    @ReviewStatus NVARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @RFxID BIGINT,
            @Action NVARCHAR(50);

    IF @ReviewStatus IS NULL
       OR @ReviewStatus NOT IN (N'TBD', N'Pending', N'Analyze', N'Skip')
    BEGIN
        THROW 50010, 'ReviewStatus must be TBD, Pending, Analyze or Skip.', 1;
    END;

    IF NOT EXISTS (SELECT 1 FROM dbo.Opportunities WHERE OpportunityID = @OpportunityID)
    BEGIN
        THROW 50011, 'The OpportunityID does not exist.', 1;
    END;

    BEGIN TRANSACTION;

    /* Lock the key so that two users cannot create the same record */
    SELECT @RFxID = RFxID
    FROM dbo.RFxManagement WITH (UPDLOCK, HOLDLOCK)
    WHERE OpportunityID = @OpportunityID;

    /* NEW: Prevent handoff if an RFx Management record already exists */
    IF @RFxID IS NOT NULL
    BEGIN
        THROW 50012,
            'This opportunity is already linked to RFx Management. Please use Mark as Reviewed instead.',
            1;
    END;

    IF @ReviewStatus IN (N'TBD', N'Analyze')
    BEGIN
        IF @RFxID IS NULL
        BEGIN
            INSERT INTO dbo.RFxManagement (OpportunityID)
            VALUES (@OpportunityID);

            SET @RFxID = SCOPE_IDENTITY();
            SET @Action = N'Created';
        END
        ELSE
        BEGIN
            UPDATE dbo.RFxManagement
            SET NeedsScreeningReview = 0,
                ModifiedBy = SUSER_SNAME(),
                ModifiedAt = SYSUTCDATETIME()
            WHERE RFxID = @RFxID
              AND NeedsScreeningReview = 1;

            SET @Action = CASE WHEN @@ROWCOUNT = 1 THEN N'Review flag cleared'
                               ELSE N'Already exists, no change' END;
        END;
    END
    ELSE
    BEGIN
        IF @RFxID IS NULL
            SET @Action = N'No record created';
        ELSE
        BEGIN
            UPDATE dbo.RFxManagement
            SET NeedsScreeningReview = 1,
                ModifiedBy = SUSER_SNAME(),
                ModifiedAt = SYSUTCDATETIME()
            WHERE RFxID = @RFxID
              AND NeedsScreeningReview = 0;

            SET @Action = CASE WHEN @@ROWCOUNT = 1 THEN N'Flagged for review'
                               ELSE N'Already flagged, no change' END;
        END;
    END;

    COMMIT TRANSACTION;

    SELECT @RFxID AS RFxID, @Action AS ActionTaken;
END;