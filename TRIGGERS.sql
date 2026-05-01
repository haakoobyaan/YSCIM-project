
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


-- 1.TRIGGER 
-- New outage is inserted into Outage
-- Generated outage_id is saved
-- New row is inserted into LocationOutage
-- Trigger runs automatically
-- Trigger checks if outage status is active
-- System finds the affected district
-- System prints notifications for all users in that district
    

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
        new_outage_id,
        p_status,
        p_location_id;

    RETURN new_outage_id;
END;
$$ LANGUAGE plpgsql;
 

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

DROP TRIGGER IF EXISTS trg_notify_users_when_active_outage_location_added ON LocationOutage;
CREATE TRIGGER trg_notify_users_when_active_outage_location_added
AFTER INSERT ON LocationOutage
FOR EACH ROW
EXECUTE FUNCTION notify_users_when_active_outage_location_added();

-- example
-- SELECT create_outage_with_location(2, 'active');


--===================================================================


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


-----------------------------------------------------------------------------------------------
















-- FUNCTION FOR CREATING AN INCIDENT (DONE BY THE USER WHEN REPORTING AN INCIDENT)




-- Function: create_incident_with_unit
-- Creates a new incident and assigns the closest available matching emergency unit.
-- If no unit is available, the incident is created without a unit.

CREATE OR REPLACE FUNCTION create_incident_with_unit(p_location_id INT, p_type VARCHAR)
RETURNS TABLE (
    incident_id INT,
    location_id INT,
    type VARCHAR,
    status VARCHAR,
    unit_id INT) AS $$
DECLARE
    closest_unit RECORD;
    v_inc_lat DECIMAL(9,6);
    v_inc_lon DECIMAL(9,6);
    v_required_unit_type VARCHAR;
BEGIN
    SELECT l.latitude, l.longitude
    INTO v_inc_lat, v_inc_lon
    FROM Location l
    WHERE l.location_id = p_location_id;

    IF v_inc_lat IS NULL OR v_inc_lon IS NULL THEN
        RAISE EXCEPTION 'Location with id % does not exist or has missing coordinates.', p_location_id;
    END IF;

    v_required_unit_type := CASE 
        WHEN p_type = 'fire_alarm' THEN 'fire'
        WHEN p_type IN ('power_outage', 'sensor_failure', 'network_failure', 'water_leak') THEN 'utility'
        WHEN p_type = 'equipment_damage' THEN 'road_repair'
        ELSE 'police'
    END;

    SELECT eu.unit_id, eu.name, eu.type AS unit_type,
        (6371 * acos(LEAST(1, GREATEST(-1, cos(radians(v_inc_lat)) * cos(radians(unit_loc.latitude))  * cos(radians(unit_loc.longitude) - radians(v_inc_lon))
                        + sin(radians(v_inc_lat))  * sin(radians(unit_loc.latitude))))))::NUMERIC(10,2) AS distance_km
    INTO closest_unit
    FROM EmergencyUnit eu
    JOIN Location unit_loc ON eu.location_id = unit_loc.location_id
    WHERE eu.status = 'available' AND eu.type = v_required_unit_type
    ORDER BY distance_km ASC
    LIMIT 1;

   
    IF closest_unit.unit_id IS NOT NULL THEN

        RETURN QUERY
        INSERT INTO Incident (location_id, type, status, unit_id)
        VALUES (p_location_id, p_type, 'in_progress', closest_unit.unit_id)
        RETURNING 
            Incident.incident_id,
            Incident.location_id,
            Incident.type,
            Incident.status,
            Incident.unit_id;

        UPDATE EmergencyUnit
        SET status = 'dispatched'
        WHERE EmergencyUnit.unit_id = closest_unit.unit_id;

        RAISE NOTICE 
            'New incident created and assigned to emergency unit % (%), distance: % km.',
            closest_unit.name,
            closest_unit.unit_type,
            closest_unit.distance_km;

    ELSE
        RETURN QUERY
        INSERT INTO Incident (location_id, type, status, unit_id)
        VALUES (p_location_id, p_type, 'open', NULL) 
        RETURNING 
            Incident.incident_id,
            Incident.location_id,
            Incident.type,
            Incident.status,
            Incident.unit_id;
        RAISE NOTICE 
            'New incident created, but no available matching emergency unit was found.';

    END IF;
END;

$$ LANGUAGE plpgsql;

SELECT *
FROM create_incident_with_unit(5, 'fire_alarm');
 
 

 
