INSERT INTO dbo.IBCSelectedOpportunities (
    OpportunityID
)
SELECT
    o.OpportunityID
FROM dbo.Opportunities AS o
WHERE o.ReviewStatus IN ('TBD', 'Analyze')
  AND NOT EXISTS (
      SELECT 1
      FROM dbo.IBCSelectedOpportunities AS s
      WHERE s.OpportunityID = o.OpportunityID
  );


  SELECT
    o.ReviewStatus,
    COUNT(*) AS Total
FROM dbo.IBCSelectedOpportunities AS s
INNER JOIN dbo.Opportunities AS o
    ON s.OpportunityID = o.OpportunityID
GROUP BY o.ReviewStatus;