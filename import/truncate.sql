USE [ibc-sql-dev-db];
GO

SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;

    -- Child tables first
    DELETE FROM dbo.OpportunityReviews;
    DELETE FROM dbo.OpportunityGroupItems;

    -- Parent tables
    DELETE FROM dbo.OpportunityGroups;
    DELETE FROM dbo.Opportunities;
    DELETE FROM dbo.ExtractionRuns;
    DELETE FROM dbo.Sources;

    COMMIT TRANSACTION;

    PRINT 'RFx operational tables cleared successfully.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
GO