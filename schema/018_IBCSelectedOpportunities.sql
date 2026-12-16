CREATE TABLE dbo.IBCSelectedOpportunities (
    SelectedID BIGINT IDENTITY(1,1) PRIMARY KEY,

    OpportunityID BIGINT NOT NULL UNIQUE,

    SelectedAt DATETIME2(3) NOT NULL
        DEFAULT SYSUTCDATETIME(),

    ModifiedAt DATETIME2(3) NULL,

    SyncStatus NVARCHAR(30) NOT NULL
        DEFAULT 'Pending',

    SharePointItemID INT NULL,

    CONSTRAINT FK_IBCSelectedOpportunities_Opportunities
        FOREIGN KEY (OpportunityID)
        REFERENCES dbo.Opportunities(OpportunityID),

    CONSTRAINT CK_IBCSelectedOpportunities_SyncStatus
        CHECK (SyncStatus IN ('Pending', 'Synced', 'Failed'))
);