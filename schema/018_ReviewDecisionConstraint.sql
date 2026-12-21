BEGIN TRANSACTION;

-- 1. Drop existing constraints
ALTER TABLE dbo.OpportunityReviews
DROP CONSTRAINT CK_OpportunityReviews_ReviewDecision;

ALTER TABLE dbo.OpportunityReviews
DROP CONSTRAINT CK_OpportunityReviews_PreviousDecision;


-- 2. Update ReviewDecision constraint
ALTER TABLE dbo.OpportunityReviews
WITH CHECK ADD CONSTRAINT CK_OpportunityReviews_ReviewDecision
CHECK (
    ReviewDecision IN (
        'TBD',
        'Open',
        'Pending',
        'Analyze',
        'Skip'
    )
);


-- 3. Update PreviousReviewDecision constraint
ALTER TABLE dbo.OpportunityReviews
WITH CHECK ADD CONSTRAINT CK_OpportunityReviews_PreviousDecision
CHECK (
    PreviousReviewDecision IS NULL
    OR PreviousReviewDecision IN (
        'TBD',
        'Open',
        'Pending',
        'Analyze',
        'Skip'
    )
);

COMMIT TRANSACTION;