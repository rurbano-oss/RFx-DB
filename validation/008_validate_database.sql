/* Non-destructive validation queries; run after DDL and data loads. */
SELECT name,type_desc FROM sys.objects
WHERE name IN ('Sources','ExtractionRuns','OpportunityGroups','Opportunities',
 'OpportunityGroupItems','OpportunityReviews','FieldMappings',
 'vwOpportunityGroups','vwOpportunityCatalog','vwDashboardSummary',
 'usp_GetOpportunityGroupsPaged','usp_GetOpportunityCatalogPaged','usp_SaveOpportunityReview')
ORDER BY type_desc,name;

-- Current review status totals must reconcile to the master count.
SELECT ReviewStatus,COUNT_BIG(*) AS OpportunityCount
FROM dbo.Opportunities GROUP BY ReviewStatus;
SELECT * FROM dbo.vwDashboardSummary;

-- Current group's reported progress vs classification.
SELECT TOP(20) GroupID,ExtractDate,SourceName,OpportunityCount,
 ReviewedCount,PendingCount,ReviewProgress,GroupStatus
FROM dbo.vwOpportunityGroups ORDER BY ExtractDate DESC,GroupID DESC;

-- Duplicate source identifiers (informational ONLY until matching contract is approved).
SELECT SourceID,SourceRowID,COUNT_BIG(*) AS DuplicateCount
FROM dbo.Opportunities WHERE SourceRowID IS NOT NULL
GROUP BY SourceID,SourceRowID HAVING COUNT_BIG(*)>1;

-- Flag group/opportunity source inconsistencies.
SELECT gi.GroupID,gi.OpportunityID,r.SourceID AS GroupSourceID,
       o.SourceID AS OpportunitySourceID
FROM dbo.OpportunityGroupItems gi
JOIN dbo.OpportunityGroups g ON g.GroupID=gi.GroupID
JOIN dbo.ExtractionRuns r ON r.RunID=g.RunID
JOIN dbo.Opportunities o ON o.OpportunityID=gi.OpportunityID
WHERE r.SourceID<>o.SourceID;

-- Test empty-page metadata (HasData = 0 should still include TotalRecords).
EXEC dbo.usp_GetOpportunityGroupsPaged @PageNumber=100000,@PageSize=20;
-- Requires a valid GroupID from existing data:
-- EXEC dbo.usp_GetOpportunityCatalogPaged @GroupID=2157,@PageNumber=100000,@PageSize=20;
GO
