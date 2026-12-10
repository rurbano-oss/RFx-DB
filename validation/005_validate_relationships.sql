
-- ============================================================
-- IBC RFx Opportunity Hub
-- 005 - RELATIONSHIP VALIDATION
-- ============================================================

-- Detect opportunities linked to groups from different sources

SELECT
    gi.GroupID,
    gi.OpportunityID,

    r.SourceID AS GroupSourceID,
    gs.SourceName AS GroupSourceName,

    o.SourceID AS OpportunitySourceID,
    os.SourceName AS OpportunitySourceName,

    o.SolicitationID,
    o.Title

FROM dbo.OpportunityGroupItems AS gi

INNER JOIN dbo.OpportunityGroups AS g
    ON gi.GroupID = g.GroupID

INNER JOIN dbo.ExtractionRuns AS r
    ON g.RunID = r.RunID

INNER JOIN dbo.Opportunities AS o
    ON gi.OpportunityID = o.OpportunityID

INNER JOIN dbo.Sources AS gs
    ON r.SourceID = gs.SourceID

INNER JOIN dbo.Sources AS os
    ON o.SourceID = os.SourceID

WHERE r.SourceID <> o.SourceID;
