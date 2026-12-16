SELECT TOP (20)
    Row_ID,
    Updated_Date,
    TRY_CONVERT(DATETIMEOFFSET, Updated_Date) AS ParsedUpdatedDate,
    CAST(
        TRY_CONVERT(DATETIMEOFFSET, Updated_Date)
        AS DATE
    ) AS ProposedExtractionDate
FROM dbo.RFxImportStaging_02;

IF COL_LENGTH('dbo.RFxImportStaging_02', 'Extraction_Date') IS NULL
BEGIN
    ALTER TABLE dbo.RFxImportStaging_02
    ADD Extraction_Date DATE NULL;
END;
GO

UPDATE dbo.RFxImportStaging_02
SET Extraction_Date =
    CAST(
        TRY_CONVERT(DATETIMEOFFSET, Updated_Date)
        AS DATE
    )
WHERE Updated_Date IS NOT NULL;

SELECT
    COUNT(*) AS TotalRecords,
    COUNT(Extraction_Date) AS PopulatedDates,
    COUNT(*) - COUNT(Extraction_Date) AS MissingDates,
    MIN(Extraction_Date) AS EarliestDate,
    MAX(Extraction_Date) AS LatestDate
FROM dbo.RFxImportStaging_02;