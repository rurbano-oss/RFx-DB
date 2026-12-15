-- IBC RFx Opportunity Hub
-- Azure SQL Database Schema
-- Initial database definition

-- ============================================
-- 1. SOURCES
-- ============================================

CREATE TABLE dbo.Sources (
    SourceID INT IDENTITY(1,1) NOT NULL,
    SourceName NVARCHAR(150) NOT NULL,
    SourceURL NVARCHAR(2048) NULL,
    IsActive BIT NOT NULL
        CONSTRAINT DF_Sources_IsActive DEFAULT (1),
    CreatedAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_Sources_CreatedAt DEFAULT (SYSUTCDATETIME()),

    CONSTRAINT PK_Sources PRIMARY KEY (SourceID),
    CONSTRAINT UQ_Sources_SourceName UNIQUE (SourceName)
);

-- ============================================
-- 2. EXTRACTION RUNS
-- ============================================

CREATE TABLE dbo.ExtractionRuns (
    RunID BIGINT IDENTITY(1,1) NOT NULL,
    SourceID INT NOT NULL,

    StartedAt DATETIME2(3) NOT NULL,
    CompletedAt DATETIME2(3) NULL,

    RunStatus NVARCHAR(30) NOT NULL
        CONSTRAINT DF_ExtractionRuns_RunStatus DEFAULT ('Running'),

    RecordsExtracted INT NOT NULL
        CONSTRAINT DF_ExtractionRuns_RecordsExtracted DEFAULT (0),

    NewRecords INT NOT NULL
        CONSTRAINT DF_ExtractionRuns_NewRecords DEFAULT (0),

    UpdatedRecords INT NOT NULL
        CONSTRAINT DF_ExtractionRuns_UpdatedRecords DEFAULT (0),

    ErrorMessage NVARCHAR(MAX) NULL,

    CONSTRAINT PK_ExtractionRuns
        PRIMARY KEY (RunID),

    CONSTRAINT FK_ExtractionRuns_Sources
        FOREIGN KEY (SourceID)
        REFERENCES dbo.Sources(SourceID),

    CONSTRAINT CK_ExtractionRuns_RunStatus
        CHECK (RunStatus IN (
            'Running',
            'Success',
            'Failed',
            'NoNewRecords',
            'Partial'
        )),

    CONSTRAINT CK_ExtractionRuns_RecordCounts
        CHECK (
            RecordsExtracted >= 0
            AND NewRecords >= 0
            AND UpdatedRecords >= 0
        ),

    CONSTRAINT CK_ExtractionRuns_CompletedAt
        CHECK (CompletedAt IS NULL OR CompletedAt >= StartedAt)
);


-- ============================================
-- 3. OPPORTUNITY GROUPS
-- ============================================

CREATE TABLE dbo.OpportunityGroups (
    GroupID BIGINT IDENTITY(1,1) NOT NULL,
    RunID BIGINT NOT NULL,

    ExtractDate DATE NOT NULL,

    GroupStatus NVARCHAR(30) NOT NULL
        CONSTRAINT DF_OpportunityGroups_GroupStatus
        DEFAULT ('Open'),

    ModifiedBy NVARCHAR(255) NULL,

    ModifiedAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_OpportunityGroups_ModifiedAt
        DEFAULT (SYSUTCDATETIME()),

    CONSTRAINT PK_OpportunityGroups
        PRIMARY KEY (GroupID),

    CONSTRAINT FK_OpportunityGroups_ExtractionRuns
        FOREIGN KEY (RunID)
        REFERENCES dbo.ExtractionRuns(RunID),

    CONSTRAINT CK_OpportunityGroups_GroupStatus
        CHECK (GroupStatus IN ('Open', 'In Progress', 'Pending', 'Closed'))
);


-- ============================================
-- 4. OPPORTUNITIES
-- ============================================

CREATE TABLE dbo.Opportunities (
    OpportunityID BIGINT IDENTITY(1,1) NOT NULL,
    SourceID INT NOT NULL,

    -- Consolidated extraction fields
    SourceRowID NVARCHAR(100) NULL,
    Agency NVARCHAR(300) NULL,
    SolicitationID NVARCHAR(255) NULL,
    Title NVARCHAR(1000) NULL,
    Description NVARCHAR(MAX) NULL,
    Category NVARCHAR(255) NULL,
    Division NVARCHAR(255) NULL,
    ProcurementType NVARCHAR(150) NULL,
    RFxType NVARCHAR(100) NULL,
    PublishedDate DATETIME2(3) NULL,
    Deadline DATETIME2(3) NULL,
    OpportunityURL NVARCHAR(2048) NULL,
    UpdatedDate DATETIME2(3) NULL,

    -- Review workflow
    ReviewStatus NVARCHAR(30) NOT NULL
        CONSTRAINT DF_Opportunities_ReviewStatus DEFAULT ('TBD'),

    AnalysisStatus NVARCHAR(30) NOT NULL
        CONSTRAINT DF_Opportunities_AnalysisStatus DEFAULT ('NotStarted'),

    -- Confirmed pursuit is distinct from preliminary Analyze screening.
    PursuitStatus NVARCHAR(20) NOT NULL
        CONSTRAINT DF_Opportunities_PursuitStatus DEFAULT ('NotPursued'),
    PursuitOwner NVARCHAR(255) NULL,
    PursuitNextAction NVARCHAR(1000) NULL,
    PursuitNextActionDueAt DATETIME2(3) NULL,
    PursuitConfirmedAt DATETIME2(3) NULL,

    -- Record tracking
    FirstSeenAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_Opportunities_FirstSeenAt
        DEFAULT (SYSUTCDATETIME()),

    LastSeenAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_Opportunities_LastSeenAt
        DEFAULT (SYSUTCDATETIME()),

    CreatedAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_Opportunities_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    ModifiedAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_Opportunities_ModifiedAt
        DEFAULT (SYSUTCDATETIME()),

    -- Keys and constraints
    CONSTRAINT PK_Opportunities
        PRIMARY KEY (OpportunityID),

    CONSTRAINT FK_Opportunities_Sources
        FOREIGN KEY (SourceID)
        REFERENCES dbo.Sources(SourceID),

    CONSTRAINT CK_Opportunities_ReviewStatus
        CHECK (ReviewStatus IN (
            'TBD', 'Pending', 'Analyze', 'Skip'
        )),

    CONSTRAINT CK_Opportunities_AnalysisStatus
        CHECK (AnalysisStatus IN (
            'NotStarted', 'InProgress', 'Completed'
        )),

    CONSTRAINT CK_Opportunities_PursuitStatus
        CHECK (PursuitStatus IN ('NotPursued', 'Pursued'))
);


-- ============================================
-- 5. OPPORTUNITY GROUP ITEMS
-- ============================================

CREATE TABLE dbo.OpportunityGroupItems (
    GroupID BIGINT NOT NULL,
    OpportunityID BIGINT NOT NULL,

    ReasonForInclusion NVARCHAR(MAX) NULL,

    LinkedAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_OpportunityGroupItems_LinkedAt
        DEFAULT (SYSUTCDATETIME()),

    -- Composite primary key
    CONSTRAINT PK_OpportunityGroupItems
        PRIMARY KEY (GroupID, OpportunityID),

    -- Foreign key to OpportunityGroups
    CONSTRAINT FK_OpportunityGroupItems_Groups
        FOREIGN KEY (GroupID)
        REFERENCES dbo.OpportunityGroups(GroupID),

    -- Foreign key to Opportunities
    CONSTRAINT FK_OpportunityGroupItems_Opportunities
        FOREIGN KEY (OpportunityID)
        REFERENCES dbo.Opportunities(OpportunityID)
);


-- ============================================
-- 6. OPPORTUNITY REVIEWS
-- ============================================

CREATE TABLE dbo.OpportunityReviews (
    ReviewID BIGINT IDENTITY(1,1) NOT NULL,
    OpportunityID BIGINT NOT NULL,

    ReviewDecision NVARCHAR(30) NOT NULL,

    -- Latest review note is stored here, not duplicated in Opportunities.
    ReviewedBy NVARCHAR(255) NULL,
    Comments NVARCHAR(MAX) NULL,
    PreviousReviewDecision NVARCHAR(30) NULL,
    PreviousComments NVARCHAR(MAX) NULL,
    GroupID BIGINT NULL,

    ReviewedAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_OpportunityReviews_ReviewedAt
        DEFAULT (SYSUTCDATETIME()),

    -- Primary Key
    CONSTRAINT PK_OpportunityReviews
        PRIMARY KEY (ReviewID),

    -- Foreign Key
    CONSTRAINT FK_OpportunityReviews_Opportunities
        FOREIGN KEY (OpportunityID)
        REFERENCES dbo.Opportunities(OpportunityID),

    CONSTRAINT FK_OpportunityReviews_Groups
        FOREIGN KEY (GroupID)
        REFERENCES dbo.OpportunityGroups(GroupID),

    -- Review decision validation
    CONSTRAINT CK_OpportunityReviews_ReviewDecision
        CHECK (ReviewDecision IN (
            'TBD',
            'Pending',
            'Analyze',
            'Skip'
        )),

    CONSTRAINT CK_OpportunityReviews_PreviousDecision
        CHECK (PreviousReviewDecision IS NULL
            OR PreviousReviewDecision IN ('TBD', 'Pending', 'Analyze', 'Skip'))
);


-- ============================================
-- 7. FIELD MAPPINGS (OPTIONAL)
-- ============================================

CREATE TABLE dbo.FieldMappings (
    MappingID INT IDENTITY(1,1) NOT NULL,

    -- NULL means mapping applies to all sources
    SourceID INT NULL,

    OriginalFieldName NVARCHAR(255) NOT NULL,
    ConsolidatedFieldName NVARCHAR(100) NOT NULL,

    Priority INT NOT NULL
        CONSTRAINT DF_FieldMappings_Priority
        DEFAULT (100),

    IsActive BIT NOT NULL
        CONSTRAINT DF_FieldMappings_IsActive
        DEFAULT (1),

    CreatedAt DATETIME2(3) NOT NULL
        CONSTRAINT DF_FieldMappings_CreatedAt
        DEFAULT (SYSUTCDATETIME()),

    CONSTRAINT PK_FieldMappings
        PRIMARY KEY (MappingID),

    CONSTRAINT FK_FieldMappings_Sources
        FOREIGN KEY (SourceID)
        REFERENCES dbo.Sources(SourceID),

    CONSTRAINT CK_FieldMappings_Priority
        CHECK (Priority >= 0)
);

