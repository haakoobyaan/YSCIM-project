-- IN THIS FILE YOU WILL FIND:
-- 1. Analytics
-- 2. 3 types of Joins
-- 3. 3 types of subqueries 

 

--- Analytical Tasks ---

 
-- 1: Infrastructure Vulnerability  
-- Identifies aging infrastructure by counting which units have the most incidents, broken down by district.
-- Useful for city planners deciding where to allocate replacement budgets.

SELECT 
    iu.infr_id, 
    iu.type AS infrastructure_type, 
	l.district,
    COUNT(i.incident_id) AS total_incidents
FROM InfrastructureUnit iu 
JOIN Incident i ON iu.infr_id = i.infr_id 
JOIN location l ON l.location_id = i.location_id
GROUP BY iu.infr_id, iu.type, l.district 
ORDER BY total_incidents DESC
LIMIT 10;


-- 2: Emergency Unit Efficiency
-- Measures how efficiently each emergency unit resolves incidents.
-- Calculates the average resolution time for completed incidents only.
-- Useful for identifying the fastest-performing units and units that may need more resources, training, or process improvements. (ORDER BY avg_resolution_time ASC/DESC)

SELECT 
    eu.name AS unit_name, 
    eu.type AS unit_type, 
    COUNT(i.incident_id) AS incidents_handled,
    AVG(i.resolved_at - i.created_at) AS avg_resolution_time
FROM EmergencyUnit eu
JOIN Incident i ON eu.unit_id = i.unit_id
WHERE i.status = 'resolved'
GROUP BY eu.name, eu.type
ORDER BY avg_resolution_time ASC;


-- 3: Utility Revenue Tracking
-- Shows how much money the government has collected and how much is still unpaid for each utility.
-- Help the government plan expenses and manage budgets.

SELECT 
    ut.name AS utility_type,
    SUM(CASE WHEN b.status = 'paid' THEN b.amount ELSE 0 END) AS total_collected_amd,
    SUM(CASE WHEN b.status = 'unpaid' THEN b.amount ELSE 0 END) AS total_pending_amd
FROM UtilityType ut
JOIN Bill b ON ut.utility_id = b.utility_id
GROUP BY ut.name
ORDER BY total_collected_amd DESC;


-- 4: Sensors with Frequent Abnormalities
-- Identifies sensors that frequently report abnormal (value <= zero) readings.
-- Useful for detecting sensors with the most frequent abnormalities and prioritizing maintenance.
 
SELECT 
    s.sensor_id,
    s.sensor_type,
    COUNT(sd.data_id) AS abnormal_readings_count
FROM Sensor s
JOIN SensorData sd ON s.sensor_id = sd.sensor_id
WHERE sd.value <= 0
GROUP BY s.sensor_id, s.sensor_type 
ORDER BY abnormal_readings_count DESC
LIMIT 10;



----------------------------------------------------------------------------------------------

---  JOIN SPECIFICATIONS (3 Different Types of Joins) ---
 

-- 1. INNER JOIN:  
-- Shows all active incidents with their district and assigned emergency unit to support real-time dispatch decisions.

SELECT 
    i.incident_id,
    i.type AS emergency_type,
    l.district,
    eu.name AS responding_unit
FROM Incident i
INNER JOIN Location l ON i.location_id = l.location_id
INNER JOIN EmergencyUnit eu ON i.unit_id = eu.unit_id
WHERE i.status = 'open' OR i.status = 'in_progress';


-- 2. LEFT JOIN 
-- Shows each citizen and their total billed amount.
-- Includes citizens even if they do not have any bills yet.
-- Useful for checking billing coverage and understanding who has not entered the billing system.

SELECT 
    u.user_id,
    u.f_name,
    u.l_name,
    COUNT(b.bill_id) AS total_bills,
    COALESCE(SUM(b.amount), 0) AS total_billed_amd       -- COALESCE replaces NULL with 0
FROM Users u
LEFT JOIN Bill b ON u.user_id = b.user_id
GROUP BY u.user_id, u.f_name, u.l_name
ORDER BY total_billed_amd ASC;


-- 3. LEFT JOIN EXCLUDING INNER JOIN
-- Sensors Without Recent Data
-- Finds sensors that have not sent any readings in the last 7 days.
-- Useful for detecting offline, broken, or disconnected sensors.

 SELECT 
    s.sensor_id,
    s.sensor_type,
    s.infr_id
FROM Sensor s
LEFT JOIN SensorData sd 
    ON s.sensor_id = sd.sensor_id
   AND sd.timestamp >= CURRENT_DATE - INTERVAL '7 days'
WHERE sd.data_id IS NULL
ORDER BY s.sensor_type, s.infr_id;


----------------------------------------------------------------------------------------------
-- SUBQUERY SPECIFICATIONS (3 Different Types of Subqueries)
 

-- 1. CORRELATED SUBQUERY: Latest Sensor Readings
-- Gets only the absolute most recent data value for every sensor with its corresponding type. This helps to check what is happening across sensors right now.
SELECT 
    s.sensor_id, 
    s.sensor_type, 
    sd1.value AS latest_reading, 
    sd1.timestamp
FROM Sensor s
LEFT JOIN SensorData sd1 ON s.sensor_id = sd1.sensor_id
WHERE sd1.timestamp = (
    SELECT MAX(sd2.timestamp)
    FROM SensorData sd2
    WHERE sd2.sensor_id = s.sensor_id
) OR sd1.timestamp IS NULL
ORDER BY s.sensor_id ASC;


-- 2. EXISTS SUBQUERY
-- Finds user-reported incidents that have remained unresolved for more than 7 days, and checks whether the same infrastructure unit later experienced an outage.
-- Useful for identifying cases where delayed response to citizen reports may have allowed infrastructure problems to grow into larger service failures.

SELECT 
    i.incident_id,
    i.type AS incident_type,
    i.status AS incident_status,
    i.created_at,
    i.resolved_at,
    u.user_id,
    u.f_name,
    u.l_name,
    iu.infr_id,
    iu.type AS infrastructure_type
FROM Incident i
JOIN Users u 
    ON i.reported_by = u.user_id
JOIN InfrastructureUnit iu 
    ON i.infr_id = iu.infr_id
WHERE (NOW() > i.created_at + INTERVAL '7 days' and i.status <> 'resolved')
AND EXISTS (
    SELECT 1
    FROM Outage o
	WHERE o.infr_id = i.infr_id
        AND o.start_time > i.created_at + INTERVAL '7 days')
ORDER BY i.created_at;


-- 3. IN SUBQUERY: Civic Engagement Reward System
-- Rewards citizens whose incident reports led to completed maintenance work.
-- The more useful reports a citizen submitted, the higher discount percentage they receive.

SELECT 
    u.user_id, 
    u.f_name, 
    u.l_name, 
    u.email,
    COUNT(i.incident_id) AS useful_reports_count,

    CASE
        WHEN COUNT(i.incident_id) BETWEEN 1 AND 2 THEN '5% discount'
        WHEN COUNT(i.incident_id) BETWEEN 3 AND 5 THEN '10% discount'
        WHEN COUNT(i.incident_id) BETWEEN 6 AND 10 THEN '15% discount'
        WHEN COUNT(i.incident_id) > 10 THEN '20% discount'
        ELSE 'No discount'
    END AS discount_reward

FROM Users u
JOIN Incident i 
    ON u.user_id = i.reported_by
JOIN InfrUnit_MaintRequest_Incident imri 
    ON i.incident_id = imri.incident_id
JOIN MaintenanceRequest mr 
    ON imri.request_id = mr.request_id
WHERE u.role_id = 1
  AND mr.status = 'completed'
GROUP BY u.user_id, u.f_name, u.l_name, u.email
ORDER BY useful_reports_count DESC;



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

-- PROCEDURE: Generate Monthly Bills (Batch Processing)
-- At the end of the month, automatically generate a flat utility 
-- fee for all active citizens based on their registered location.
CREATE OR REPLACE PROCEDURE generate_monthly_bills()
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO Bill (amount, due_date, status, user_id, utility_id)
    SELECT 
        15000.00 AS amount, -- Standard base rate in AMD
        CURRENT_DATE + INTERVAL '30 days' AS due_date,
        'unpaid' AS status,
        u.user_id,
        1 AS utility_id -- 1 = Electricity
    FROM Users u
    WHERE u.role_id = 1; -- Only charge standard citizens
    
    RAISE NOTICE 'Monthly utility bills successfully generated for all citizens.';
END;
$$;











--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

CREATE OR REPLACE FUNCTION mark_overdue_bills()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    -- If the bill is unpaid and the due date has already passed, force overdue
    IF NEW.status = 'unpaid' AND NEW.due_date < CURRENT_DATE THEN
        NEW.status := 'overdue';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_bill_overdue
BEFORE INSERT OR UPDATE OF status, due_date ON Bill
FOR EACH ROW EXECUTE FUNCTION mark_overdue_bills();
