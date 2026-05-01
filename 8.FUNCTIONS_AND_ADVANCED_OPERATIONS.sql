--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

-- FUNCTIONS 

-- Infrastructure Assessment
-- Evaluates every infrastructure unit, calculates a penalty score based 
-- on historical incidents and current outages, and assigns a dynamic letter grade.

-- =================================================================================================================================================================== 
 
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


CREATE OR REPLACE FUNCTION get_user_bill_summary(p_user_id INT)
RETURNS TABLE (
    utility_name    VARCHAR(100),
    total_owed      DECIMAL(10,2),
    overdue_count   INT,
    next_due_date   DATE
) AS $$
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
$$ LANGUAGE plpgsql;

-- Usage:
-- SELECT * FROM get_user_bill_summary(1);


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
FOR EACH ROW
EXECUTE FUNCTION mark_overdue_bills();


--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>


--------------------
-- OUTAGE SYSTEM  --
--------------------

-- This system automatically records sensor data, detects abnormal sensor values,
-- creates outages, links outages to locations, and notifies users in the affected district.

-- FUNCTIONS

-- 1. insert_sensor_data_with_location(p_value, p_sensor_id, p_location_id)
--      Inserts a new sensor reading into SensorData.
--      Checks if the sensor value is abnormal.
--      If value <= 0, it automatically creates an active outage.
--      Returns the new SensorData ID.

-- 2. create_outage_with_location(p_location_id, p_status)
--      Creates a new outage in the Outage table.
--      Connects the outage to a location through LocationOutage.
--      Returns the new outage ID.

-- 3. notify_users_when_active_outage_location_added()
--      Runs automatically after a new LocationOutage row is inserted.
--      Checks whether the outage status is active.
--      Finds the district of the affected location.
--      Sends/prints notifications for all users in that district.

-- 4. notify_users_when_outage_is_resolved()
--      Runs automatically after the status of an outage is updated.
--      Checks whether the new outage status is resolved.
--      Makes sure the status actually changed to resolved.
--      Finds the district where the outage happened through LocationOutage and Location.
--      Finds all users who live in the same district.
--      Sends/prints notifications for those users in the pgAdmin Messages tab.

-- TRIGGER

-- trigger_notify_users_when_active_outage_location_added
--      Runs AFTER INSERT on LocationOutage.
--      Calls notify_users_when_active_outage_location_added().
--      Automatically notifies users when an active outage is assigned to a location.

-- trigger_notify_users_when_outage_is_resolved
--      Runs AFTER UPDATE OF status on Outage.
--      Calls notify_users_when_outage_is_resolved().
--      Automatically notifies users when an existing outage status changes to resolved.

-- SUMMARY OF THE CYCLE

-- Sensor data is inserted
--   abnormal value is detected
--   active outage is created
--   outage is linked to a location
--   trigger runs automatically
--   users in the affected district are notified
-- Later, when the outage status is updated to resolved
--   resolved outage trigger runs automatically
--   affected district is found
--   users in the same district are found
--   users are notified that the outage is resolved
-- =================================================================================================================================================================== 

CREATE OR REPLACE FUNCTION insert_sensor_data_with_location(p_value NUMERIC, p_sensor_id INT, p_location_id INT)
RETURNS INT AS $$
DECLARE
    new_data_id INT;
    generated_outage_id INT;
BEGIN
    INSERT INTO SensorData (value, sensor_id)
    VALUES (p_value, p_sensor_id)
    RETURNING data_id INTO new_data_id;

    IF p_value <= 0 THEN
        generated_outage_id := create_outage_with_location(p_location_id, 'active');

        RAISE NOTICE
            'Abnormal sensor value %. SensorData ID %. Created outage ID % for location ID %.',
            p_value, new_data_id, generated_outage_id, p_location_id;
    ELSE
        RAISE NOTICE
            'SensorData ID % inserted normally. Value % is not abnormal.',
            new_data_id, p_value;
    END IF;

    RETURN new_data_id;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

CREATE OR REPLACE FUNCTION create_outage_with_location(p_location_id INT, p_status TEXT)
RETURNS INT AS $$
DECLARE
    new_outage_id INT;
BEGIN
    INSERT INTO Outage (status) VALUES (p_status)
    RETURNING outage_id INTO new_outage_id;
    INSERT INTO LocationOutage (location_id, outage_id)
    VALUES (p_location_id, new_outage_id);

    RAISE NOTICE 
        'Outage % was created with status % and assigned to location %.',
        new_outage_id, p_status, p_location_id;

    RETURN new_outage_id;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>
 
CREATE OR REPLACE FUNCTION notify_users_when_active_outage_location_added()
RETURNS TRIGGER AS $$
DECLARE
    user_record RECORD;
    outage_status TEXT;
    affected_district_id VARCHAR(100);
BEGIN
    SELECT status
    INTO outage_status
    FROM Outage
    WHERE outage_id = NEW.outage_id;

    IF outage_status = 'active' THEN

        SELECT district 
        INTO affected_district_id
        FROM Location
        WHERE location_id = NEW.location_id;

        FOR user_record IN
            SELECT u.user_id, u.f_name, u.l_name, u.email, u.phone 
            FROM Users u
            JOIN Location l ON u.location_id = l.location_id
            WHERE l.district = affected_district_id
        LOOP
            RAISE NOTICE 
                'Notification sent to user_id %: Dear % %, an outage is active in your district. Email: %, Phone: %',
                user_record.user_id, user_record.f_name, user_record.l_name, user_record.email, user_record.phone;
        END LOOP;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

DROP TRIGGER IF EXISTS trigger_notify_users_when_active_outage_location_added ON LocationOutage;

CREATE TRIGGER trigger_notify_users_when_active_outage_location_added
AFTER INSERT ON LocationOutage
FOR EACH ROW EXECUTE FUNCTION notify_users_when_active_outage_location_added();

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

-- TESTING 
SELECT insert_sensor_data_with_location(-1, 1, 2);

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

CREATE OR REPLACE FUNCTION notify_users_when_outage_is_resolved()
RETURNS TRIGGER AS $$
DECLARE
    user_record RECORD;
    affected_district_id VARCHAR(100);
BEGIN
    IF NEW.status = 'resolved'
       AND OLD.status IS DISTINCT FROM NEW.status THEN

        SELECT l.district
        INTO affected_district_id
        FROM LocationOutage lo
        JOIN Location l ON lo.location_id = l.location_id
        WHERE lo.outage_id = NEW.outage_id
        LIMIT 1;

        FOR user_record IN
            SELECT u.user_id, u.f_name, u.l_name, u.email, u.phone
            FROM Users u
            JOIN Location l ON u.location_id = l.location_id
            WHERE l.district = affected_district_id
        LOOP
            RAISE NOTICE
                'Notification sent to user_id %: Dear % %, the outage in your district is resolved now. Email: %, Phone: %',
                user_record.user_id, user_record.f_name, user_record.l_name, user_record.email, user_record.phone;
        END LOOP;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

DROP TRIGGER IF EXISTS trigger_notify_users_when_outage_is_resolved ON Outage;

CREATE TRIGGER trigger_notify_users_when_outage_is_resolved
AFTER UPDATE OF status ON Outage
FOR EACH ROW EXECUTE FUNCTION notify_users_when_outage_is_resolved();

-- TESTING 
UPDATE Outage
SET status = 'resolved'
WHERE outage_id = 17;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

----------------------------------------
-- THE SMART CITY INCIDENT LIFECYCLE  --
----------------------------------------
-- This module fully automates the lifecycle of an Incident, touching 8 different ERD entities 
-- (Incident, Location, InfrastructureUnit, MaintenanceRequest, InfrUnit_MaintRequest_Incident, 
-- EmergencyUnit, Outage, and MaintenanceHistory) through a 2-Phase workflow:

   -- PHASE 1: AUTOMATED DISPATCH (Trigger: trg_after_incident_insert)
   -- ----------------------------------------------------------------------------------------------
   -- 1. A citizen inserts a new Incident (linked to a Location and Infrastructure).
   -- 2. The trigger instantly creates a 'pending' MaintenanceRequest.
   -- 3. It connects the Incident, Infrastructure, and Request in the junction table.
   -- 4. It runs the Haversine formula(we found this on internet, to be able to work with coordinates) to find the closest 'available' Emergency Unit.
   -- 5. It updates the Emergency Unit to 'dispatched' and links it to the Incident.

   -- PHASE 2: SAFE RESOLUTION (Stored Procedure: complete_incident_resolution)
   -- ----------------------------------------------------------------------------------------------
   -- 1. The dispatcher calls this procedure, which locks the row (FOR UPDATE).
   -- 2. The Incident is marked 'resolved' and timestamped.
   -- 3. The linked MaintenanceRequest is marked 'completed'.
   -- 4. Any active Outage linked to this request is automatically 'resolved'.
   -- 5. The dispatched Emergency Unit is returned to 'available' status.
   -- 6. The final repair notes are permanently saved into MaintenanceHistory.
-- ============================================================================================== 

CREATE OR REPLACE FUNCTION map_incident_to_unit_type(p_incident_type VARCHAR)
RETURNS VARCHAR
AS $$
BEGIN
    RETURN CASE
        WHEN p_incident_type = 'fire_alarm' THEN 'fire'
        WHEN p_incident_type IN ('power_outage', 'sensor_failure', 'network_failure', 'water_leak') THEN 'utility'
        WHEN p_incident_type = 'equipment_damage' THEN 'road_repair'
        ELSE 'police'
    END;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

CREATE OR REPLACE FUNCTION find_closest_unit(p_incident_id INT)
RETURNS TABLE (
    unit_id INT,
    unit_name VARCHAR,
    assigned_type VARCHAR,
    distance_km NUMERIC
)
AS $$
DECLARE
    v_inc_lat DECIMAL(9,6);
    v_inc_lon DECIMAL(9,6);
    v_incident_type VARCHAR;
    v_required_unit_type VARCHAR;
BEGIN
    SELECT l.latitude, l.longitude, i.type
    INTO v_inc_lat, v_inc_lon, v_incident_type
    FROM Incident i
    JOIN Location l ON i.location_id = l.location_id
    WHERE i.incident_id = p_incident_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Incident % not found or missing location', p_incident_id;
    END IF;

    v_required_unit_type := map_incident_to_unit_type(v_incident_type);

    RETURN QUERY
    SELECT 
        eu.unit_id,
        eu.name,
        eu.type AS assigned_type,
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
    LIMIT 1;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

CREATE OR REPLACE FUNCTION process_new_incident(p_incident_id INT)
RETURNS VOID
AS $$
DECLARE
    v_unit_id INT;
    v_unit_name VARCHAR;
    v_unit_type VARCHAR;
    v_distance NUMERIC;

    v_request_id INT;
    v_incident_status VARCHAR(50);
    v_infr_id INT;
BEGIN
    
    SELECT status, infr_id
    INTO v_incident_status, v_infr_id
    FROM Incident
    WHERE incident_id = p_incident_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Incident % not found', p_incident_id;
    END IF;

    IF v_incident_status = 'resolved' THEN
        RAISE EXCEPTION 'Incident % is already resolved', p_incident_id;
    END IF;

    IF v_infr_id IS NULL THEN
        RAISE EXCEPTION 'Incident % is not linked to any infrastructure unit', p_incident_id;
    END IF;

    
    INSERT INTO MaintenanceRequest (reported_issue, status)
    SELECT type, 'pending'
    FROM Incident
    WHERE incident_id = p_incident_id
    RETURNING request_id INTO v_request_id;

    
    INSERT INTO InfrUnit_MaintRequest_Incident (request_id, infr_id, incident_id)
    VALUES (v_request_id, v_infr_id, p_incident_id);

    
    SELECT unit_id, unit_name, assigned_type, distance_km
    INTO v_unit_id, v_unit_name, v_unit_type, v_distance
    FROM find_closest_unit(p_incident_id);

    IF v_unit_id IS NULL THEN
        RAISE EXCEPTION 'No available emergency unit found for incident %', p_incident_id;
    END IF;

    
    UPDATE EmergencyUnit
    SET status = 'dispatched'
    WHERE unit_id = v_unit_id;

    
    UPDATE Incident
    SET unit_id = v_unit_id
    WHERE incident_id = p_incident_id;

    RAISE NOTICE
        'Incident % assigned to unit % (%), distance % km',
        p_incident_id, v_unit_id, v_unit_type, v_distance;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

CREATE OR REPLACE FUNCTION trg_after_incident_insert()
RETURNS trigger
AS $$
BEGIN
    PERFORM process_new_incident(NEW.incident_id);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

DROP TRIGGER IF EXISTS after_incident_insert_process ON Incident;

CREATE TRIGGER after_incident_insert_process
AFTER INSERT ON Incident
FOR EACH ROW
EXECUTE FUNCTION trg_after_incident_insert();

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>
----------------------------------------
-- INCIDENT RESOLUTION  --
----------------------------------------
-- Safely resolves an incident, completes the related maintenance request, frees the emergency unit, and records maintenance history.
-- Transaction: All updates happen together. If one part fails, the transaction can be rolled back.
-- Concurrency: FOR UPDATE locks the incident row so two users cannot resolve the same incident at the same time.

CREATE OR REPLACE PROCEDURE complete_incident_resolution( p_incident_id INT, p_action_taken TEXT) AS $$
DECLARE
    v_unit_id INT;
    v_request_id INT;
    v_incident_status VARCHAR(50);
BEGIN
    
    SELECT status, unit_id
    INTO v_incident_status, v_unit_id
    FROM Incident
    WHERE incident_id = p_incident_id
    FOR UPDATE;

    
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Incident % not found', p_incident_id;
    END IF;

    
    IF v_incident_status = 'resolved' THEN
        RAISE EXCEPTION 'Incident % is already resolved', p_incident_id;
    END IF;

    
    SELECT request_id
    INTO v_request_id
    FROM InfrUnit_MaintRequest_Incident
    WHERE incident_id = p_incident_id
    LIMIT 1;

    
    IF v_request_id IS NULL THEN
        RAISE EXCEPTION 'No maintenance request linked to incident %', p_incident_id;
    END IF;

    
    UPDATE Incident
    SET status = 'resolved',
        resolved_at = NOW()
    WHERE incident_id = p_incident_id;

    
    UPDATE MaintenanceRequest
    SET status = 'completed'
    WHERE request_id = v_request_id;


    UPDATE Outage
    SET status = 'resolved',
        end_time = NOW()
    WHERE request_id = v_request_id
      AND status = 'active';


    UPDATE EmergencyUnit
    SET status = 'available'
    WHERE unit_id = v_unit_id;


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

-- <><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

----------------------------------------
-- INDEX --
----------------------------------------
-- This script compares query execution before and after creating indexes.
-- DROP INDEX ensures the first EXPLAIN ANALYZE runs without indexes.
-- After each index is created, the same query is tested again.
-- The goal is to show reduced execution time and a better access path.

-- =================================================================================================================================================================== 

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

-- <><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

----------------------------------------
--VIEW --
----------------------------------------

--User View--
CREATE OR REPLACE VIEW citizen_view AS
SELECT
    -- User information
    u.user_id,
    u.f_name,
    u.l_name,
    l.district,

    -- Bills
    b.bill_id,
    b.amount,
    b.due_date,
    b.status AS bill_status,
    ut.name AS utility_type,

    -- Incidents in their district
    i.incident_id,
    i.type AS incident_type,
    i.status AS incident_status,
    i.created_at,

    -- Outages affecting their location
    o.outage_id,
    o.status AS outage_status,
    o.start_time,

    -- Their own reported incidents
    my_i.incident_id AS my_incident_id,
    my_i.type AS my_incident_type,
    my_i.status AS my_incident_status

FROM Users u
LEFT JOIN Location l
       ON u.location_id = l.location_id
LEFT JOIN Bill b
       ON b.user_id = u.user_id
LEFT JOIN UtilityType ut
       ON ut.utility_id = b.utility_id
LEFT JOIN Incident i
       ON i.location_id = l.location_id
LEFT JOIN LocationOutage lo
       ON lo.location_id = l.location_id
LEFT JOIN Outage o
       ON o.outage_id = lo.outage_id
LEFT JOIN Incident my_i
       ON my_i.reported_by = u.user_id

WHERE u.user_id = 1 AND o.status = 'active' AND i.status = 'open';

----------------------------------------------------------------------------------------------------------------------------------------------------------------

-- Stakeholder View -- showing what is broken, where it is, and how fast it is being fixed without exposing raw tables
CREATE OR REPLACE VIEW Stakeholder_Infrastructure_Dashboard AS
SELECT 
    iu.infr_id,
    iu.type AS infrastructure_type,
    l.district,
    
    -- 1. Incident Monitoring
    i.incident_id,
    i.type AS incident_type,
    i.status AS incident_status,
    
    -- 2. Maintenance & Assignments
    mr.request_id,
    mr.reported_issue,
    mr.status AS maintenance_status,
    eu.name AS assigned_unit,
    
    -- 3. Outage & Service Impact
    o.status AS outage_status,
    o.start_time AS outage_start,
    
    -- 4. Sensor Data & Abnormality Detection 
    sd.value AS current_reading,
    CASE 
        WHEN sd.value > 100 THEN 'CRITICAL: High Reading'
        WHEN sd.value < 0 THEN 'WARNING: Malfunction'
        ELSE 'Normal'
    END AS sensor_health_status,
    
    -- 5. Performance Metrics
    COALESCE(
        AGE(i.resolved_at, i.created_at), 
        AGE(NOW(), i.created_at)
    ) AS response_duration

FROM InfrastructureUnit iu
JOIN Location l ON iu.infr_id = l.location_id 
LEFT JOIN Incident i ON iu.infr_id = i.infr_id 
LEFT JOIN EmergencyUnit eu ON i.unit_id = eu.unit_id 
LEFT JOIN InfrUnit_MaintRequest_Incident junc ON i.incident_id = junc.incident_id 
LEFT JOIN MaintenanceRequest mr ON junc.request_id = mr.request_id 
LEFT JOIN Outage o ON iu.infr_id = o.infr_id 
LEFT JOIN Sensor s ON iu.infr_id = s.infr_id 
LEFT JOIN SensorData sd ON s.sensor_id = sd.sensor_id 

WHERE sd.timestamp = (
    SELECT MAX(timestamp) 
    FROM SensorData 
    WHERE sensor_id = s.sensor_id
) OR sd.timestamp IS NULL;

