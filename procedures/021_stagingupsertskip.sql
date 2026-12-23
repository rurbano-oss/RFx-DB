CREATE OR ALTER PROCEDURE dbo.usp_UpsertSharePointRFxStaging
    @SharePointID INT,
    @Label NVARCHAR(500) = NULL,
    @InternalID NVARCHAR(200) = NULL,
    @SPStatus NVARCHAR(100) = NULL,
    @SPStage NVARCHAR(150) = NULL,
    @SourceName NVARCHAR(200) = NULL,
    @RFPURL NVARCHAR(2000) = NULL,
    @SPModifiedAt DATETIME2 = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRANSACTION;

    UPDATE dbo.SharePointRFxStaging
    SET
        Label = @Label,
        InternalID = @InternalID,
        SPStatus = @SPStatus,
        SPStage = @SPStage,
        SourceName = @SourceName,
        RFPURL = @RFPURL,
        SPModifiedAt = @SPModifiedAt,
        SyncedAt = SYSUTCDATETIME()
    WHERE SharePointID = @SharePointID;

    IF @@ROWCOUNT = 0
    BEGIN
        INSERT INTO dbo.SharePointRFxStaging (
            SharePointID,
            Label,
            InternalID,
            SPStatus,
            SPStage,
            SourceName,
            RFPURL,
            SPModifiedAt
        )
        VALUES (
            @SharePointID,
            @Label,
            @InternalID,
            @SPStatus,
            @SPStage,
            @SourceName,
            @RFPURL,
            @SPModifiedAt
        );
    END;

    COMMIT TRANSACTION;
END;
GO