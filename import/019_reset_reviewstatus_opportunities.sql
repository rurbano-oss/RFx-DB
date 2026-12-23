BEGIN TRANSACTION;

UPDATE dbo.Opportunities
SET
    ReviewStatus = 'Open',
    ModifiedAt = SYSUTCDATETIME()
WHERE ReviewStatus IS NULL
   OR ReviewStatus <> 'Open';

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
