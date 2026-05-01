-- Index Optimization, Triggers, Stored Procedures, Functions, Transactions, and Concurrency Control. 

--------------------------------------------------------------------------------------------------------------------------------- 

--- INDEX PERFORMANCE TESTING ---
-- This script compares query execution before and after creating indexes.
-- DROP INDEX ensures the first EXPLAIN ANALYZE runs without indexes.
-- After each index is created, the same query is tested again.
-- The goal is to show reduced execution time and a better access path.

-------------------------------------------

DROP INDEX IF EXISTS idx_active_incidents;

EXPLAIN ANALYZE
SELECT *
FROM Incident
WHERE status IN ('open', 'in_progress');

CREATE INDEX idx_active_incidents 
ON Incident(status)
WHERE status IN ('open', 'in_progress');

EXPLAIN ANALYZE
SELECT *
FROM Incident
WHERE status IN ('open', 'in_progress');

-------------------------------------------

DROP INDEX IF EXISTS idx_sensordata_timestamp;

EXPLAIN ANALYZE
SELECT *
FROM SensorData
ORDER BY timestamp DESC
LIMIT 10;

CREATE INDEX idx_sensordata_timestamp 
ON SensorData(timestamp DESC);

EXPLAIN ANALYZE
SELECT *
FROM SensorData
ORDER BY timestamp DESC
LIMIT 10;

-------------------------------------------

DROP INDEX IF EXISTS idx_bill_user_status;

EXPLAIN ANALYZE
SELECT *
FROM Bill
WHERE user_id = 15 AND status = 'unpaid';

CREATE INDEX idx_bill_user_status 
ON Bill(user_id, status);

EXPLAIN ANALYZE
SELECT *
FROM Bill
WHERE user_id = 15 AND status = 'unpaid';

--------------------------------------------------------------------------------------------------------------------------------- 
 
-- STORED PROCEDURES (Transactions & Concurrency Control)
 

----------------------------------------------------------------

-- Complete Incident Resolution
-- Safely resolves an incident, completes the related maintenance request, frees the emergency unit, and records maintenance history.
-- Transaction: All updates happen together. If one part fails, the transaction can be rolled back.
-- Concurrency: FOR UPDATE locks the incident row so two users cannot resolve the same incident at the same time.

CREATE OR REPLACE PROCEDURE complete_incident_resolution( p_incident_id INT, p_action_taken TEXT) AS $$
DECLARE
    v_unit_id INT;
    v_request_id INT;
    v_incident_status VARCHAR(50);
BEGIN
    -- Lock the incident row and get its current status and assigned unit
    SELECT status, unit_id
    INTO v_incident_status, v_unit_id
    FROM Incident
    WHERE incident_id = p_incident_id
    FOR UPDATE;

    -- Stop if the incident does not exist
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Incident % not found', p_incident_id;
    END IF;

    -- Stop if the incident is already resolved
    IF v_incident_status = 'resolved' THEN
        RAISE EXCEPTION 'Incident % is already resolved', p_incident_id;
    END IF;

    -- Find the maintenance request connected to this incident
    SELECT request_id
    INTO v_request_id
    FROM InfrUnit_MaintRequest_Incident
    WHERE incident_id = p_incident_id
    LIMIT 1;

    -- Stop if there is no related maintenance request
    IF v_request_id IS NULL THEN
        RAISE EXCEPTION 'No maintenance request linked to incident %', p_incident_id;
    END IF;

    -- Mark the incident as resolved
    UPDATE Incident
    SET status = 'resolved',
        resolved_at = NOW()
    WHERE incident_id = p_incident_id;

    -- Mark the maintenance request as completed
    UPDATE MaintenanceRequest
    SET status = 'completed'
    WHERE request_id = v_request_id;

    -- Resolve related outage, if one exists for this request
    UPDATE Outage
    SET status = 'resolved',
        end_time = NOW()
    WHERE request_id = v_request_id
      AND status = 'active';

    -- Free the emergency unit, if the incident had one assigned
    UPDATE EmergencyUnit
    SET status = 'available'
    WHERE unit_id = v_unit_id;

    -- Insert a maintenance history record
    INSERT INTO MaintenanceHistory(action_taken, timestamp, request_id)
    VALUES (p_action_taken, NOW(), v_request_id);

    RAISE NOTICE 'Incident %, request %, and emergency unit % completed successfully',
        p_incident_id, v_request_id, v_unit_id;
END;
$$ LANGUAGE plpgsql;


BEGIN;
CALL complete_incident_resolution(67,'Repair completed and infrastructure restored.');
-- If the CALL succeeds:
COMMIT;

-- If the CALL fails, run:
-- ROLLBACK;

-- NOTICE:  Incident 67, request 519, and emergency unit 346 completed successfully

----------------------------------------------------------------

-- PROCEDURE 2: Generate Monthly Bills (Batch Processing)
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


-- ==============================================================================
-- PART 3: TRIGGERS & AUTOMATION (Smart City Logic)
-- ==============================================================================

-- TRIGGER 1: Autonomous Sensor Anomaly Detection
-- Business Logic: If a water pipe or power line sensor reports a catastrophic '0' value,
-- the database automatically triggers a City Outage without human intervention.
CREATE OR REPLACE FUNCTION trg_sensor_anomaly_check()
RETURNS TRIGGER AS $$
DECLARE
    v_infr_id INT;
BEGIN
    -- Check for critical failure value (e.g., 0 pressure / 0 voltage)
    IF NEW.value <= 0.00 THEN
        -- Find which infrastructure unit this sensor belongs to
        SELECT infr_id INTO v_infr_id FROM Sensor WHERE sensor_id = NEW.sensor_id;
        
        -- Automatically declare an active outage!
        INSERT INTO Outage (status, start_time, infr_id)
        VALUES ('active', NOW(), v_infr_id);
        
        RAISE NOTICE 'CRITICAL ALERT: Sensor % reported total failure. Outage automatically generated.', NEW.sensor_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_sensor_anomaly
BEFORE INSERT ON SensorData
FOR EACH ROW
EXECUTE FUNCTION trg_sensor_anomaly_check();


-- TRIGGER 2: Auto-Dispatch Emergency Units
-- Business Logic: As soon as a citizen reports an incident, find the first 'available' 
-- Emergency Unit and instantly dispatch them to the location.
CREATE OR REPLACE FUNCTION trg_auto_dispatch()
RETURNS TRIGGER AS $$
DECLARE
    v_available_unit_id INT;
BEGIN
    -- Find an available unit (Assuming police for general incidents for simplicity)
    SELECT unit_id INTO v_available_unit_id
    FROM EmergencyUnit
    WHERE status = 'available'
    LIMIT 1;

    IF v_available_unit_id IS NOT NULL THEN
        -- Assign the unit to the new incident
        NEW.unit_id := v_available_unit_id;
        NEW.status := 'in_progress';

        -- Mark the unit as dispatched
        UPDATE EmergencyUnit SET status = 'dispatched' WHERE unit_id = v_available_unit_id;
        
        RAISE NOTICE 'Unit % automatically dispatched to Incident %', v_available_unit_id, NEW.incident_id;
    ELSE
        RAISE NOTICE 'No emergency units available for Incident %. Placed in queue.', NEW.incident_id;
    END IF;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_incident_dispatch
BEFORE INSERT ON Incident
FOR EACH ROW
EXECUTE FUNCTION trg_auto_dispatch();


-- TRIGGER 3: Automated History Logging on Request Completion
-- Business Logic: When a repair worker updates a Maintenance Request to 'completed',
-- the system automatically generates an audit log timestamp.
CREATE OR REPLACE FUNCTION trg_log_maintenance()
RETURNS TRIGGER AS $$
BEGIN
    -- Only trigger if the status was just changed to 'completed'
    IF NEW.status = 'completed' AND OLD.status != 'completed' THEN
        INSERT INTO MaintenanceHistory (action_taken, timestamp, request_id)
        VALUES ('Automated System Log: Repair marked completed by staff.', NOW(), NEW.request_id);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trigger_maintenance_history
AFTER UPDATE ON MaintenanceRequest
FOR EACH ROW
EXECUTE FUNCTION trg_log_maintenance();




==================================================================================================================================================================

-- FUNCTIONS LYUDA
1: Find Nearest Emergency Unit (Using Spherical Trigonometry, this is a cool thing we can use for calculations, as we have coordinate system)
-- =================================================================================
-- Description: Takes an incident's location and required emergency type, calculates 
-- the exact distance in Kilometers to all available units using the Haversine formula, 
-- and returns the closest one.

CREATE OR REPLACE FUNCTION get_closest_emergency_unit(
    p_incident_location_id INT, 
    p_required_type VARCHAR
)
-- Notice this function RETURNS A TABLE (This is a massive flex in SQL!)
RETURNS TABLE (unit_id INT, unit_name VARCHAR, distance_km NUMERIC) 
LANGUAGE plpgsql
AS $$
DECLARE
    v_inc_lat DECIMAL(9,6);
    v_inc_lon DECIMAL(9,6);
BEGIN
    -- Step 1: Find the exact Latitude and Longitude of the reported Incident
    SELECT latitude, longitude INTO v_inc_lat, v_inc_lon
    FROM Location 
    WHERE location_id = p_incident_location_id;

    -- Step 2: Calculate the distance to all available units of the required type
    RETURN QUERY 
    SELECT 
        eu.unit_id,
        eu.name,
        -- The Haversine Formula (Calculates distance on a sphere in Kilometers)
        (6371 * acos(
            cos(radians(v_inc_lat)) * cos(radians(l.latitude)) * 
            cos(radians(l.longitude) - radians(v_inc_lon)) + 
            sin(radians(v_inc_lat)) * sin(radians(l.latitude))
        ))::NUMERIC(10,2) AS distance_km
    FROM EmergencyUnit eu
    JOIN Location l ON eu.location_id = l.location_id
    WHERE eu.status = 'available' 
      AND eu.type = p_required_type
    ORDER BY distance_km ASC
    LIMIT 1; -- Only return the absolute closest one!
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
