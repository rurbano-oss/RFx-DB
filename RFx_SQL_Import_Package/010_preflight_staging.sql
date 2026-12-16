-- RFx Opportunity Hub | Initial CSV staging preflight
-- Read-only. Run against ibc-sql-dev-db before loading business tables.
SELECT COUNT_BIG(*) AS StagingRows,
       COUNT_BIG(DISTINCT NULLIF(LTRIM(RTRIM(Row_ID)),'')) AS DistinctRowIDs,
       SUM(CASE WHEN NULLIF(LTRIM(RTRIM(Source_Name)),'') IS NULL THEN 1 ELSE 0 END) AS MissingSourceName,
       SUM(CASE WHEN NULLIF(LTRIM(RTRIM(Row_ID)),'') IS NULL THEN 1 ELSE 0 END) AS MissingRowID,
       SUM(CASE WHEN NULLIF(LTRIM(RTRIM(Title)),'') IS NULL THEN 1 ELSE 0 END) AS MissingTitle,
       SUM(CASE WHEN LEN(LTRIM(RTRIM(Source_Name))) > 150 THEN 1 ELSE 0 END) AS SourceNameTooLong,
       SUM(CASE WHEN LEN(LTRIM(RTRIM(Row_ID))) > 100 THEN 1 ELSE 0 END) AS RowIDTooLong,
       SUM(CASE WHEN LEN(Title) > 1000 THEN 1 ELSE 0 END) AS TitleTooLong
FROM dbo.RFxImportStaging_02;
GO
SELECT Source_Name, Row_ID, COUNT_BIG(*) AS Occurrences
FROM dbo.RFxImportStaging_02
GROUP BY Source_Name, Row_ID
HAVING COUNT_BIG(*) > 1;
GO
SELECT Row_ID, Source_Name, Title, Opportunity_URL
FROM dbo.RFxImportStaging_02
WHERE NULLIF(LTRIM(RTRIM(Source_Name)),'') IS NULL
   OR NULLIF(LTRIM(RTRIM(Row_ID)),'') IS NULL
   OR NULLIF(LTRIM(RTRIM(Title)),'') IS NULL;
GO
-- Confirm no existing master records with the same source-scoped ID.
SELECT s.SourceName, o.SourceRowID, COUNT_BIG(*) AS MasterMatches
FROM dbo.Opportunities o JOIN dbo.Sources s ON s.SourceID=o.SourceID
WHERE o.SourceRowID IS NOT NULL
GROUP BY s.SourceName, o.SourceRowID
HAVING COUNT_BIG(*) > 1;
GO
