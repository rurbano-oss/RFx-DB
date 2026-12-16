-- IBC RFx Opportunity Hub | Preflight for historical CSV import
-- Read-only. Expected staging table: dbo.RFxImportStaging_03.
-- Required CSV columns: Row_ID, Source_Name, Source_URL, Agency,
-- Solicitation_ID, Title, Description, Category, Division,
-- Notification_Type, RFx_Type, Published_Date, Deadline,
-- Opportunity_URL, Updated_Date, Extraction_Date,
-- Extraction_Started_At_UTC, Extraction_Completed_At_UTC, Run_Status.
-- All timestamps must be ISO 8601 with explicit Z or +hh:mm/-hh:mm offset.
-- Published_Date may be YYYY-MM-DD; optional date/time requires an offset.
-- NULL dates are permitted; nonempty malformed dates fail import.

SET NOCOUNT ON;
IF OBJECT_ID(N'dbo.RFxImportStaging_03', N'U') IS NULL
    THROW 52000, 'Missing staging table dbo.RFxImportStaging_03.', 1;

SELECT COUNT_BIG(*) AS StagingRows,
       COUNT_BIG(DISTINCT CONCAT(COALESCE(Source_Name,'<NULL>'),'|',COALESCE(Row_ID,'<NULL>'))) AS DistinctCandidateKeys,
       SUM(CASE WHEN NULLIF(TRIM(Source_Name),'') IS NULL THEN 1 ELSE 0 END) AS MissingSources,
       SUM(CASE WHEN NULLIF(TRIM(Row_ID),'') IS NULL THEN 1 ELSE 0 END) AS MissingRowIDs,
       SUM(CASE WHEN NULLIF(TRIM(Title),'') IS NULL THEN 1 ELSE 0 END) AS MissingTitles,
       SUM(CASE WHEN NULLIF(TRIM(Extraction_Date),'') IS NULL THEN 1 ELSE 0 END) AS MissingExtractDates,
       SUM(CASE WHEN NULLIF(TRIM(Extraction_Started_At_UTC),'') IS NULL THEN 1 ELSE 0 END) AS MissingRunStarts,
       SUM(CASE WHEN NULLIF(TRIM(Extraction_Completed_At_UTC),'') IS NULL THEN 1 ELSE 0 END) AS MissingRunEnds,
       SUM(CASE WHEN NULLIF(TRIM(Run_Status),'') IS NULL THEN 1 ELSE 0 END) AS MissingRunStatuses
FROM dbo.RFxImportStaging_03;

SELECT TRIM(Source_Name) AS SourceName, TRIM(Row_ID) AS SourceRowID, COUNT_BIG(*) AS DuplicateCount
FROM dbo.RFxImportStaging_03
GROUP BY TRIM(Source_Name), TRIM(Row_ID)
HAVING COUNT_BIG(*) > 1;

-- One historical extraction run per source + extraction date.
-- If data contains several distinct runs on the same day, stop: the existing
-- schema cannot maintain one logical source/date group and all run history.
SELECT TRIM(Source_Name) AS SourceName, TRIM(Extraction_Date) AS ExtractionDate,
       COUNT_BIG(DISTINCT CONCAT(TRIM(Extraction_Started_At_UTC),'|',TRIM(Extraction_Completed_At_UTC))) AS DistinctRuns
FROM dbo.RFxImportStaging_03
GROUP BY TRIM(Source_Name), TRIM(Extraction_Date)
HAVING COUNT_BIG(DISTINCT CONCAT(TRIM(Extraction_Started_At_UTC),'|',TRIM(Extraction_Completed_At_UTC))) > 1;

-- Long source identifiers and text need a decision BEFORE importing.
SELECT TOP (50) Row_ID, Source_Name, Title,
       LEN(TRIM(Row_ID)) AS RowIDLength,
       LEN(TRIM(Source_Name)) AS SourceNameLength,
       LEN(Title) AS TitleLength,
       LEN(Solicitation_ID) AS SolicitationIDLength
FROM dbo.RFxImportStaging_03
WHERE LEN(TRIM(Row_ID)) > 100 OR LEN(TRIM(Source_Name)) > 150
   OR LEN(Title) > 1000 OR LEN(Solicitation_ID) > 255
ORDER BY Row_ID;
GO
