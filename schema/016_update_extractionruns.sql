-- Remove the constraint referencing the timestamps
IF EXISTS (
    SELECT 1
    FROM sys.check_constraints
    WHERE name = 'CK_ExtractionRuns_CompletedAt'
      AND parent_object_id = OBJECT_ID('dbo.ExtractionRuns')
)
BEGIN
    ALTER TABLE dbo.ExtractionRuns
    DROP CONSTRAINT CK_ExtractionRuns_CompletedAt;
END;
GO

-- Remove unused timestamp columns
ALTER TABLE dbo.ExtractionRuns
DROP COLUMN StartedAt, CompletedAt;
GO

-- Add extraction date
IF COL_LENGTH('dbo.ExtractionRuns', 'ExtractDate') IS NULL
BEGIN
    ALTER TABLE dbo.ExtractionRuns
    ADD ExtractDate DATE NULL;
END;
GO

