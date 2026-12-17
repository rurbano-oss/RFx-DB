SELECT
    p.parameter_id,
    p.name AS ParameterName,
    TYPE_NAME(p.user_type_id) AS DataType,
    p.max_length,
    p.is_output
FROM sys.parameters AS p
WHERE p.object_id =
    OBJECT_ID('dbo.usp_SaveOpportunityReview')
ORDER BY p.parameter_id;