CREATE OR REPLACE FUNCTION map_incident_to_unit_type(p_incident_type VARCHAR)
RETURNS VARCHAR
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN CASE
        WHEN p_incident_type = 'fire_alarm' THEN 'fire'
        WHEN p_incident_type IN ('power_outage', 'sensor_failure', 'network_failure', 'water_leak') THEN 'utility'
        WHEN p_incident_type = 'equipment_damage' THEN 'road_repair'
        ELSE 'police'
    END;
END;
$$;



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
$$;



-- 3) Main workflow:
--    create request -> assign closest unit -> resolve incident -> complete request
CREATE OR REPLACE FUNCTION process_new_incident(p_incident_id INT)
RETURNS VOID
LANGUAGE plpgsql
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
    -- Lock incident and read the needed values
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

    -- Create exactly one maintenance request
    INSERT INTO MaintenanceRequest (reported_issue, status)
    SELECT type, 'pending'
    FROM Incident
    WHERE incident_id = p_incident_id
    RETURNING request_id INTO v_request_id;

    -- Link request + infrastructure + incident
    INSERT INTO InfrUnit_MaintRequest_Incident (request_id, infr_id, incident_id)
    VALUES (v_request_id, v_infr_id, p_incident_id);

    -- Find the nearest matching emergency unit
    SELECT unit_id, unit_name, assigned_type, distance_km
    INTO v_unit_id, v_unit_name, v_unit_type, v_distance
    FROM find_closest_unit(p_incident_id);

    IF v_unit_id IS NULL THEN
        RAISE EXCEPTION 'No available emergency unit found for incident %', p_incident_id;
    END IF;

    -- Dispatch unit
    UPDATE EmergencyUnit
    SET status = 'dispatched'
    WHERE unit_id = v_unit_id;

    -- Assign unit to incident
    UPDATE Incident
    SET unit_id = v_unit_id
    WHERE incident_id = p_incident_id;

    -- Resolve the incident
    UPDATE Incident
    SET status = 'resolved',
        resolved_at = NOW()
    WHERE incident_id = p_incident_id;

    -- Complete maintenance request
    UPDATE MaintenanceRequest
    SET status = 'completed'
    WHERE request_id = v_request_id;

    -- Resolve any linked outage
    UPDATE Outage
    SET status = 'resolved',
        end_time = NOW()
    WHERE request_id = v_request_id
      AND status = 'active';

    -- Log maintenance history
    INSERT INTO MaintenanceHistory (action_taken, timestamp, request_id)
    VALUES ('Incident handled by assigned emergency unit and resolved.', NOW(), v_request_id);

    -- Free the unit again
    UPDATE EmergencyUnit
    SET status = 'available'
    WHERE unit_id = v_unit_id;

    RAISE NOTICE
        'Incident % assigned to unit % (%), distance % km, request % completed',
        p_incident_id, v_unit_id, v_unit_type, v_distance, v_request_id;
END;
$$;


-- 4) Trigger function: automatically run after a new incident is inserted
CREATE OR REPLACE FUNCTION trg_after_incident_insert()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM process_new_incident(NEW.incident_id);
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS after_incident_insert_process ON Incident;

CREATE TRIGGER after_incident_insert_process
AFTER INSERT ON Incident
FOR EACH ROW
EXECUTE FUNCTION trg_after_incident_insert();
