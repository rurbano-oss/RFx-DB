SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @CreatedRuns TABLE (
        RunID BIGINT,
        GroupID BIGINT
    );

    DECLARE
        @GroupID BIGINT,
        @SourceID INT,
        @ExtractDate DATE,
        @RunID BIGINT,
        @Count INT;

    DECLARE group_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT
            GroupID,
            SourceID,
            ExtractDate
        FROM dbo.OpportunityGroups
        WHERE RunID IS NULL
        ORDER BY GroupID;

    OPEN group_cursor;

    FETCH NEXT FROM group_cursor
    INTO @GroupID, @SourceID, @ExtractDate;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SELECT @Count = COUNT(*)
        FROM dbo.OpportunityGroupItems
        WHERE GroupID = @GroupID;

        INSERT INTO dbo.ExtractionRuns (
            SourceID,
            ExtractDate,
            RunStatus,
            RecordsExtracted,
            NewRecords,
            UpdatedRecords,
            ErrorMessage
        )
        VALUES (
            @SourceID,
            @ExtractDate,
            'Success',
            @Count,
            @Count,
            0,
            'DEV SIMULATION - Historical CSV import'
        );

        SET @RunID = SCOPE_IDENTITY();

        UPDATE dbo.OpportunityGroups
        SET RunID = @RunID
        WHERE GroupID = @GroupID;

        INSERT INTO @CreatedRuns (RunID, GroupID)
        VALUES (@RunID, @GroupID);

        FETCH NEXT FROM group_cursor
        INTO @GroupID, @SourceID, @ExtractDate;
    END;

    CLOSE group_cursor;
    DEALLOCATE group_cursor;

    COMMIT TRANSACTION;

    SELECT COUNT(*) AS RunsCreated
    FROM @CreatedRuns;

END TRY
BEGIN CATCH
    IF CURSOR_STATUS('local', 'group_cursor') >= 0
        CLOSE group_cursor;

    IF CURSOR_STATUS('local', 'group_cursor') >= -1
        DEALLOCATE group_cursor;

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;

SELECT
    r.RunID,
    s.SourceName,
    r.ExtractDate,
    r.RunStatus,
    r.RecordsExtracted,
    r.NewRecords,
    r.UpdatedRecords
FROM dbo.ExtractionRuns AS r
INNER JOIN dbo.Sources AS s
    ON r.SourceID = s.SourceID
ORDER BY r.ExtractDate DESC;

SELECT
    COUNT(*) AS TotalGroups,
    COUNT(RunID) AS GroupsWithRunID,
    COUNT(*) - COUNT(RunID) AS GroupsWithoutRunID
FROM dbo.OpportunityGroups;
