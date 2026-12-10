
-- ============================================
-- RFx Opportunity Hub
-- 007 - TIMEZONE VALIDATION
-- ============================================

DECLARE @CurrentUTC DATETIME2(3) = SYSUTCDATETIME();

DECLARE @CurrentEastern DATETIMEOFFSET =
    @CurrentUTC
        AT TIME ZONE 'UTC'
        AT TIME ZONE 'Eastern Standard Time';

DECLARE @TodayEastern DATE =
    CAST(@CurrentEastern AS DATE);

DECLARE @StartUTC DATETIME2(3) =
    CAST(
        CAST(@TodayEastern AS DATETIME2(3))
            AT TIME ZONE 'Eastern Standard Time'
            AT TIME ZONE 'UTC'
        AS DATETIME2(3)
    );

DECLARE @EndUTC DATETIME2(3) =
    CAST(
        CAST(DATEADD(DAY, 7, @TodayEastern) AS DATETIME2(3))
            AT TIME ZONE 'Eastern Standard Time'
            AT TIME ZONE 'UTC'
        AS DATETIME2(3)
    );

SELECT
    @CurrentUTC AS CurrentUTC,
    @CurrentEastern AS CurrentEastern,
    @TodayEastern AS TodayEastern,
    @StartUTC AS DueWindowStartUTC,
    @EndUTC AS DueWindowEndUTC;
