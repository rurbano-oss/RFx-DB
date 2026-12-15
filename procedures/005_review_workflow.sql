-- RFx Opportunity Hub: save current screening decision and append audit history.
-- GroupStatus is not changed by this procedure; its transition rules require approval.
-- Comments=NULL saves an empty/missing note for this review rather than carrying forward the prior note.

CREATE OR ALTER PROCEDURE dbo.usp_SaveOpportunityReview
 @OpportunityID BIGINT,
 @ReviewDecision NVARCHAR(30),
 @Comments NVARCHAR(MAX) = NULL,
 @ReviewedBy NVARCHAR(255),
 @GroupID BIGINT = NULL
AS
BEGIN
 SET NOCOUNT ON;
 SET XACT_ABORT ON;
 IF @OpportunityID IS NULL OR @OpportunityID<1
    THROW 50011,'Valid OpportunityID required.',1;
 IF @ReviewDecision IS NULL OR @ReviewDecision NOT IN ('TBD','Pending','Analyze','Skip')
    THROW 50012,'Invalid ReviewDecision.',1;
 IF NULLIF(LTRIM(RTRIM(@ReviewedBy)),'') IS NULL
    THROW 50013,'ReviewedBy is required.',1;
 BEGIN TRY
   BEGIN TRANSACTION;
   DECLARE @OldStatus NVARCHAR(30), @OldNote NVARCHAR(MAX);
   SELECT @OldStatus=ReviewStatus
   FROM dbo.Opportunities WITH (UPDLOCK,HOLDLOCK)
   WHERE OpportunityID=@OpportunityID;
   IF @@ROWCOUNT = 0 THROW 50014,'Opportunity not found.',1;
   IF @GroupID IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM dbo.OpportunityGroupItems WHERE GroupID=@GroupID AND OpportunityID=@OpportunityID)
      THROW 50015,'Opportunity does not belong to supplied group.',1;
   SELECT TOP(1) @OldNote=Comments
   FROM dbo.OpportunityReviews
   WHERE OpportunityID=@OpportunityID
   ORDER BY ReviewedAt DESC,ReviewID DESC;
   UPDATE dbo.Opportunities
      SET ReviewStatus=@ReviewDecision,ModifiedAt=SYSUTCDATETIME()
      WHERE OpportunityID=@OpportunityID;
   INSERT INTO dbo.OpportunityReviews
      (OpportunityID,ReviewDecision,PreviousReviewDecision,
       Comments,PreviousComments,ReviewedBy,ReviewedAt,GroupID)
   VALUES
      (@OpportunityID,@ReviewDecision,@OldStatus,
       @Comments,@OldNote,@ReviewedBy,SYSUTCDATETIME(),@GroupID);
   COMMIT TRANSACTION;
 END TRY
 BEGIN CATCH
   IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
   THROW;
 END CATCH;
END;
GO
