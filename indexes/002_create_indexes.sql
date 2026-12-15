
-- ============================================
-- IBC RFx Opportunity Hub
-- 002 - CREATE INDEXES
-- ============================================

-- 1. Extraction history by source and date
CREATE NONCLUSTERED INDEX IX_ExtractionRuns_Source_Started
ON dbo.ExtractionRuns (
    SourceID,
    StartedAt DESC
);

-- 2. RFx Groups sorting and pagination
CREATE NONCLUSTERED INDEX IX_OpportunityGroups_ExtractDate
ON dbo.OpportunityGroups (
    ExtractDate DESC,
    GroupID DESC
);

-- 3. Opportunity matching by source row ID
CREATE NONCLUSTERED INDEX IX_Opportunities_SourceRowID
ON dbo.Opportunities (
    SourceID,
    SourceRowID
)
WHERE SourceRowID IS NOT NULL;

-- 4. Review dashboard filtering
CREATE NONCLUSTERED INDEX IX_Opportunities_ReviewStatus
ON dbo.Opportunities (
    ReviewStatus,
    AnalysisStatus
);

-- 5. Due in 7 days KPI and deadline filtering
CREATE NONCLUSTERED INDEX IX_Opportunities_Deadline
ON dbo.Opportunities (
    Deadline
);

-- 6. New Today KPI
CREATE NONCLUSTERED INDEX IX_Opportunities_FirstSeenAt
ON dbo.Opportunities (
    FirstSeenAt
);

-- 7. RFx Catalog group membership lookup
CREATE NONCLUSTERED INDEX IX_OpportunityGroupItems_Opportunity
ON dbo.OpportunityGroupItems (
    OpportunityID
);

-- 8. Opportunity review history
CREATE NONCLUSTERED INDEX IX_OpportunityReviews_Opportunity
ON dbo.OpportunityReviews (
    OpportunityID,
    ReviewedAt DESC,
    ReviewID DESC
);

-- 9. Field mapping lookup
CREATE NONCLUSTERED INDEX IX_FieldMappings_Lookup
ON dbo.FieldMappings (
    OriginalFieldName,
    SourceID
);

-- 10. Pursued opportunity deadlines
CREATE NONCLUSTERED INDEX IX_Opportunities_PursuitStatus_Deadline
ON dbo.Opportunities (PursuitStatus, Deadline);
