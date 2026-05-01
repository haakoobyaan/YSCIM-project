--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

-- FUNCTIONS 

-- Infrastructure Assessment
-- Evaluates every infrastructure unit, calculates a penalty score based 
-- on historical incidents and current outages, and assigns a dynamic letter grade.
 
CREATE OR REPLACE FUNCTION generate_infrastructure_health_report()
RETURNS TABLE (infr_id INT, type VARCHAR, penalty_score INT, health_grade VARCHAR) 
AS $$
BEGIN
    RETURN QUERY
    WITH PenaltyData AS (
        SELECT 
            iu.infr_id,
            iu.type,
            -- Penalty Math: 10 points for every past incident, 50 points if currently causing an outage!
            (COUNT(i.incident_id) * 10) + 
            (SELECT COUNT(*) FROM Outage o WHERE o.infr_id = iu.infr_id AND o.status = 'active') * 50 AS calculated_score
        FROM InfrastructureUnit iu
        LEFT JOIN Incident i ON iu.infr_id = i.infr_id
        GROUP BY iu.infr_id, iu.type)
    SELECT 
        pd.infr_id,
        pd.type,
        pd.calculated_score::INT,
        -- The Grading Algorithm
        CASE 
            WHEN pd.calculated_score <= 2000 THEN 'A (Perfect)'
            WHEN pd.calculated_score <= 4500 THEN 'B (Good)'
            WHEN pd.calculated_score <= 5000 THEN 'C (Needs Inspection)'
            WHEN pd.calculated_score <= 6000 THEN 'D (High Risk)'
            ELSE 'F (Critical Failure)'
        END::VARCHAR AS health_grade
    FROM PenaltyData pd
    ORDER BY pd.calculated_score DESC;
END;
$$ LANGUAGE plpgsql;


SELECT * 
FROM generate_infrastructure_health_report();


--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>
