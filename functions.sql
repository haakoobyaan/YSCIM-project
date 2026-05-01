-- =================================================================================
-- ADVANCED FUNCTION 1 (UPGRADED): Autonomous Smart GPS Dispatcher
-- =================================================================================
-- Description: Takes ONLY an Incident ID. It automatically determines the incident's 
-- location and type, maps it to the correct emergency unit category, and calculates 
-- the exact distance to find the absolute closest available unit.

CREATE OR REPLACE FUNCTION find_closest_unit(p_incident_id INT)
RETURNS TABLE (
    unit_id INT, 
    unit_name VARCHAR, 
    assigned_type VARCHAR, 
    distance_km NUMERIC
) 
LANGUAGE plpgsql
AS $$
DECLARE
    v_inc_lat DECIMAL(9,6);
    v_inc_lon DECIMAL(9,6);
    v_incident_type VARCHAR;
    v_required_unit_type VARCHAR;
BEGIN
    -- Step 1: Look up the exact Latitude, Longitude, and Type of the reported Incident
    SELECT l.latitude, l.longitude, i.type 
    INTO v_inc_lat, v_inc_lon, v_incident_type
    FROM Incident i
    JOIN Location l ON i.location_id = l.location_id
    WHERE i.incident_id = p_incident_id;

    -- Step 2: AI-like Mapping Logic 
    -- Maps the random incident description to the strict Emergency Unit categories
    v_required_unit_type := CASE 
		WHEN v_incident_type = 'fire_alarm' THEN 'fire'
	    WHEN v_incident_type IN ('power_outage', 'sensor_failure', 'network_failure', 'water_leak') THEN 'utility'
	    WHEN v_incident_type = 'equipment_damage' THEN 'road_repair'
	    ELSE 'police'
    END; 

    -- Step 3: Run the Haversine Formula against only the correctly matched units
    RETURN QUERY 
    SELECT 
        eu.unit_id,
        eu.name,
        eu.type AS assigned_type, -- Show the dispatcher what type of unit we picked!
        (6371 * acos(
            cos(radians(v_inc_lat)) * cos(radians(l.latitude)) * 
            cos(radians(l.longitude) - radians(v_inc_lon)) + 
            sin(radians(v_inc_lat)) * sin(radians(l.latitude))
        ))::NUMERIC(10,2) AS distance_km
    FROM EmergencyUnit eu
    JOIN Location l ON eu.location_id = l.location_id
    WHERE eu.status = 'available' 
      AND eu.type = v_required_unit_type
    ORDER BY distance_km ASC
    LIMIT 1; -- Return only the closest one
END;
$$;
-- =================================================================================
-- 2: Dynamic Infrastructure Health Grader (NOT SURE ABOUT THIS ONE)
-- =================================================================================
-- Description: Evaluates every infrastructure unit, calculates a penalty score based 
-- on historical incidents and current outages, and assigns a dynamic letter grade.

CREATE OR REPLACE FUNCTION generate_infrastructure_health_report()
RETURNS TABLE (infr_id INT, type VARCHAR, penalty_score INT, health_grade VARCHAR) 
LANGUAGE plpgsql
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
        GROUP BY iu.infr_id, iu.type
    )
    SELECT 
        pd.infr_id,
        pd.type,
        pd.calculated_score::INT,
        -- The Grading Algorithm
        CASE 
            WHEN pd.calculated_score = 0 THEN 'A (Perfect)'
            WHEN pd.calculated_score <= 20 THEN 'B (Good)'
            WHEN pd.calculated_score <= 50 THEN 'C (Needs Inspection)'
            WHEN pd.calculated_score <= 100 THEN 'D (High Risk)'
            ELSE 'F (Critical Failure)'
        END::VARCHAR AS health_grade
    FROM PenaltyData pd
    ORDER BY pd.calculated_score DESC;
END;
$$;

--Vika--
CREATE OR REPLACE FUNCTION notify_users_about_outage(p_outage_id INT)
RETURNS TABLE (
    user_id   INT,
    full_name TEXT,
    email     VARCHAR(255),
    message   TEXT
)
DECLARE
    v_status VARCHAR(50);
BEGIN
    SELECT status INTO v_status
    FROM Outage WHERE outage_id = p_outage_id;

    IF v_status IS NULL THEN
        RAISE EXCEPTION 'Outage % not found.', p_outage_id;
    END IF;

    RETURN QUERY
    SELECT
        u.user_id,
        (u.f_name || ' ' || u.l_name)::TEXT AS full_name,
        u.email,
        CASE v_status
            WHEN 'active'   THEN 'ALERT: An outage is active in your area (outage #' || p_outage_id || ').'
            WHEN 'resolved' THEN 'INFO: Outage #' || p_outage_id || ' in your area has been resolved.'
        END AS message
    FROM Users u
    JOIN LocationOutage lo ON lo.location_id = u.location_id
    WHERE lo.outage_id = p_outage_id;
END;
$$ LANGUAGE plpgsql AS $$;

-- Usage:
-- SELECT * FROM notify_users_about_outage(3);



CREATE OR REPLACE PROCEDURE generate_monthly_bills(
    p_amount   DECIMAL(10,2) DEFAULT 50.00
)
DECLARE
    v_due_date DATE := (DATE_TRUNC('month', NOW()) + INTERVAL '1 month - 1 day')::DATE;
BEGIN
    -- Insert one bill per user per utility type, skip if already billed this month
    INSERT INTO Bill (amount, due_date, status, user_id, utility_id)
    SELECT
        p_amount,
        v_due_date,
        'unpaid',
        u.user_id,
        ut.utility_id
    FROM Users u
    CROSS JOIN UtilityType ut
    WHERE NOT EXISTS (
        SELECT 1 FROM Bill b
        WHERE b.user_id = u.user_id
          AND b.utility_id = ut.utility_id
          AND DATE_TRUNC('month', b.due_date) = DATE_TRUNC('month', NOW())
    );

    RAISE NOTICE 'Monthly bills generated. Due date: %', v_due_date;
END;
$$ LANGUAGE plpgsql AS $$;

-- Usage (call once per month, e.g. via pg_cron):
-- CALL generate_monthly_bills(75.00);


CREATE OR REPLACE FUNCTION get_user_bill_summary(p_user_id INT)
RETURNS TABLE (
    utility_name    VARCHAR(100),
    total_owed      DECIMAL(10,2),
    overdue_count   INT,
    next_due_date   DATE
)
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Users WHERE user_id = p_user_id) THEN
        RAISE EXCEPTION 'User % does not exist.', p_user_id;
    END IF;

    RETURN QUERY
    SELECT
        ut.name                             AS utility_name,
        SUM(b.amount)                       AS total_owed,
        COUNT(*) FILTER (
            WHERE b.status = 'overdue'
        )::INT                              AS overdue_count,
        MIN(b.due_date)
            FILTER (WHERE b.status != 'paid') AS next_due_date
    FROM Bill b
    JOIN UtilityType ut ON ut.utility_id = b.utility_id
    WHERE b.user_id = p_user_id
      AND b.status  != 'paid'
    GROUP BY ut.name;
END;
$$;

-- Usage:
-- SELECT * FROM get_user_bill_summary(1);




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
FOR EACH ROW
EXECUTE FUNCTION mark_overdue_bills();
