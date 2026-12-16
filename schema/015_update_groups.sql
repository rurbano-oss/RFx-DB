IF COL_LENGTH('dbo.OpportunityGroups', 'SourceID') IS NULL
BEGIN
    ALTER TABLE dbo.OpportunityGroups
    ADD SourceID INT NULL;
END;
GO

ALTER TABLE dbo.OpportunityGroups
ALTER COLUMN RunID BIGINT NULL;
GO

IF NOT EXISTS (
    SELECT 1
    FROM sys.foreign_keys
    WHERE name = 'FK_OpportunityGroups_Sources'
      AND parent_object_id = OBJECT_ID('dbo.OpportunityGroups')
)
BEGIN
    ALTER TABLE dbo.OpportunityGroups
    ADD CONSTRAINT FK_OpportunityGroups_Sources
    FOREIGN KEY (SourceID)
    REFERENCES dbo.Sources(SourceID);
END;
GO

SELECT
    COLUMN_NAME,
    DATA_TYPE,
    IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'dbo'
  AND TABLE_NAME = 'OpportunityGroups'
  AND COLUMN_NAME IN ('SourceID', 'RunID');
  