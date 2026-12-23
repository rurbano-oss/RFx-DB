BEGIN TRANSACTION;

UPDATE dbo.Opportunities
SET
    ReviewStatus = 'TBD',
    ModifiedAt = SYSUTCDATETIME()
WHERE ReviewStatus IS NULL
   OR ReviewStatus <> 'TBD';

SELECT @@ROWCOUNT AS UpdatedRecords;

-- Verify before committing
SELECT
    ReviewStatus,
    COUNT(*) AS Total
FROM dbo.Opportunities
GROUP BY ReviewStatus;

-- If results are correct:
COMMIT TRANSACTION;

-- Otherwise, execute ROLLBACK instead of COMMIT.