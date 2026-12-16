-- RFx Opportunity Hub | Read-only tests after 011_load_sources_and_opportunities.sql
SELECT 'Sources' AS TableName, COUNT_BIG(*) AS RowCount FROM dbo.Sources
UNION ALL SELECT 'Opportunities', COUNT_BIG(*) FROM dbo.Opportunities
UNION ALL SELECT 'ExtractionRuns', COUNT_BIG(*) FROM dbo.ExtractionRuns
UNION ALL SELECT 'OpportunityGroups', COUNT_BIG(*) FROM dbo.OpportunityGroups
UNION ALL SELECT 'OpportunityGroupItems', COUNT_BIG(*) FROM dbo.OpportunityGroupItems
UNION ALL SELECT 'OpportunityReviews', COUNT_BIG(*) FROM dbo.OpportunityReviews;
GO
SELECT s.SourceName, COUNT_BIG(*) AS Opportunities
FROM dbo.Opportunities o JOIN dbo.Sources s ON s.SourceID=o.SourceID
GROUP BY s.SourceName ORDER BY Opportunities DESC;
GO
SELECT ReviewStatus, COUNT_BIG(*) AS Opportunities
FROM dbo.Opportunities GROUP BY ReviewStatus ORDER BY ReviewStatus;
GO
SELECT
    COUNT_BIG(*) AS TotalMasterOpportunities,
    SUM(CASE WHEN Deadline IS NULL THEN 1 ELSE 0 END) AS MissingOrUnnormalizedDeadline,
    SUM(CASE WHEN PublishedDate IS NULL THEN 1 ELSE 0 END) AS MissingOrUnnormalizedPublished,
    SUM(CASE WHEN UpdatedDate IS NULL THEN 1 ELSE 0 END) AS MissingOrUnnormalizedUpdated
FROM dbo.Opportunities;
GO
SELECT s.SourceName, o.SourceRowID, COUNT_BIG(*) AS DuplicateCount
FROM dbo.Opportunities o JOIN dbo.Sources s ON s.SourceID=o.SourceID
WHERE o.SourceRowID IS NOT NULL
GROUP BY s.SourceName, o.SourceRowID HAVING COUNT_BIG(*) > 1;
GO
SELECT (SELECT COUNT_BIG(*) FROM dbo.RFxImportStaging_02) AS StagingRows,
       (SELECT COUNT_BIG(*) FROM dbo.Opportunities) AS MasterRows;
GO
-- Catalog/groups are expected to be empty until real Extract Date and run/group
-- metadata are available; this is NOT a failure of the Sources/Opportunities import.
SELECT COUNT_BIG(*) AS CatalogRows FROM dbo.vwOpportunityCatalog;
SELECT COUNT_BIG(*) AS GroupRows FROM dbo.vwOpportunityGroups;
SELECT * FROM dbo.vwDashboardSummary;
GO
