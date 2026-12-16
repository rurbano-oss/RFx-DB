-- IBC RFx Opportunity Hub | Read-only verification after full historical import
SET NOCOUNT ON;

-- A. Physical table counts
SELECT 'Sources' TableName, COUNT_BIG(*) RowCount FROM dbo.Sources
UNION ALL SELECT 'ExtractionRuns',COUNT_BIG(*) FROM dbo.ExtractionRuns
UNION ALL SELECT 'OpportunityGroups',COUNT_BIG(*) FROM dbo.OpportunityGroups
UNION ALL SELECT 'Opportunities',COUNT_BIG(*) FROM dbo.Opportunities
UNION ALL SELECT 'OpportunityGroupItems',COUNT_BIG(*) FROM dbo.OpportunityGroupItems
UNION ALL SELECT 'OpportunityReviews',COUNT_BIG(*) FROM dbo.OpportunityReviews
UNION ALL SELECT 'FieldMappings',COUNT_BIG(*) FROM dbo.FieldMappings;

-- B. Source/date group memberships and extraction outcomes
SELECT TOP (100) g.GroupID,s.SourceName,g.ExtractDate,g.GroupStatus,
       r.RunStatus,r.StartedAt,r.CompletedAt,r.RecordsExtracted,
       r.NewRecords,r.UpdatedRecords,COUNT_BIG(gi.OpportunityID) AS LinkedOpportunities
FROM dbo.OpportunityGroups g
JOIN dbo.ExtractionRuns r ON r.RunID=g.RunID
JOIN dbo.Sources s ON s.SourceID=r.SourceID
LEFT JOIN dbo.OpportunityGroupItems gi ON gi.GroupID=g.GroupID
GROUP BY g.GroupID,s.SourceName,g.ExtractDate,g.GroupStatus,r.RunStatus,
         r.StartedAt,r.CompletedAt,r.RecordsExtracted,r.NewRecords,r.UpdatedRecords
ORDER BY g.ExtractDate DESC,s.SourceName;

-- C. Status reconciliation
SELECT ReviewStatus,COUNT_BIG(*) AS Total FROM dbo.Opportunities GROUP BY ReviewStatus;
SELECT (SELECT COUNT_BIG(*) FROM dbo.Opportunities) AS TotalOpportunities,
       (SELECT COUNT_BIG(*) FROM dbo.Opportunities WHERE ReviewStatus IN('TBD','Pending','Analyze','Skip')) AS ClassifiedOpportunities;

-- D. Detect ambiguous master identifiers (expect 0 rows)
SELECT o.SourceID,o.SourceRowID,COUNT_BIG(*) DuplicateCount
FROM dbo.Opportunities o WHERE o.SourceRowID IS NOT NULL
GROUP BY o.SourceID,o.SourceRowID HAVING COUNT_BIG(*)>1;

-- E. Detect duplicate historical source/date groups (expect 0 rows)
SELECT r.SourceID,g.ExtractDate,COUNT_BIG(*) DuplicateGroups
FROM dbo.OpportunityGroups g JOIN dbo.ExtractionRuns r ON r.RunID=g.RunID
GROUP BY r.SourceID,g.ExtractDate HAVING COUNT_BIG(*)>1;

-- F. Detect opportunities whose source differs from associated group (expect 0 rows)
SELECT TOP (50) gi.GroupID,gi.OpportunityID,r.SourceID AS GroupSourceID,o.SourceID AS OpportunitySourceID
FROM dbo.OpportunityGroupItems gi
JOIN dbo.OpportunityGroups g ON g.GroupID=gi.GroupID
JOIN dbo.ExtractionRuns r ON r.RunID=g.RunID
JOIN dbo.Opportunities o ON o.OpportunityID=gi.OpportunityID
WHERE r.SourceID<>o.SourceID;

-- G. View contracts used by Screens A/B/C
SELECT TOP (1) * FROM dbo.vwDashboardSummary;
SELECT TOP (30) * FROM dbo.vwOpportunityGroups ORDER BY ExtractDate DESC,GroupID DESC;
SELECT TOP (30) * FROM dbo.vwOpportunityCatalog ORDER BY ExtractDate DESC,GroupID DESC,OpportunityID DESC;

-- H. Original input vs linked group membership (for a single, fresh, clean historical batch)
SELECT COUNT_BIG(*) AS StagingRows FROM dbo.RFxImportStaging_02;
SELECT COUNT_BIG(*) AS TotalGroupMemberships FROM dbo.OpportunityGroupItems;
GO
