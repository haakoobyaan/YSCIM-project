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
 

-- PROCEDURE 1: Complete Incident Resolution (With Transaction & Concurrency)
-- Business Logic: When a repair is done, this safely closes the incident, frees up 
-- the emergency unit, and logs the history.

CREATE OR REPLACE PROCEDURE resolve_incident_safely(
    p_incident_id INT, 
    p_action_taken TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_unit_id INT;
BEGIN
    -- CONCURRENCY CONTROL: Lock the incident row so no other dispatcher can edit it at the same time
    SELECT unit_id INTO v_unit_id 
    FROM Incident 
    WHERE incident_id = p_incident_id 
    FOR UPDATE; 

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Incident % does not exist.', p_incident_id;
    END IF;

    -- Update the incident to resolved
    UPDATE Incident 
    SET status = 'resolved', resolved_at = NOW() 
    WHERE incident_id = p_incident_id;

    -- Free up the emergency unit so they can take new calls
    IF v_unit_id IS NOT NULL THEN
        UPDATE EmergencyUnit 
        SET status = 'available' 
        WHERE unit_id = v_unit_id;
    END IF;

    -- Log the action into Maintenance History (using a dummy request_id for demonstration)
    INSERT INTO MaintenanceHistory (action_taken, timestamp, request_id)
    VALUES (p_action_taken, NOW(), (SELECT MAX(request_id) FROM MaintenanceRequest));

    -- TRANSACTION MANAGEMENT: If everything above succeeds, it automatically commits.
EXCEPTION
    WHEN OTHERS THEN
        -- If ANY error happens (e.g., database crash), roll back all changes safely!
        RAISE NOTICE 'Transaction Failed. Rolling back changes. Error: %', SQLERRM;
        ROLLBACK;
END;
$$;


-- PROCEDURE 2: Generate Monthly Bills (Batch Processing)
-- Business Logic: At the end of the month, automatically generate a flat utility 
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

-- END OF SCRIPT
