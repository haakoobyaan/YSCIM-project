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



CREATE OR REPLACE FUNCTION trg_create_maintenance_request_for_incident()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_request_id INT;
BEGIN
    -- Only create a maintenance request if the incident is tied to infrastructure
    IF NEW.infr_id IS NULL THEN
        RETURN NEW;
    END IF;

    INSERT INTO MaintenanceRequest (reported_issue, status)
    VALUES (NEW.type, 'pending')
    RETURNING request_id INTO v_request_id;

    INSERT INTO InfrUnit_MaintRequest_Incident (request_id, infr_id, incident_id)
    VALUES (v_request_id, NEW.infr_id, NEW.incident_id);

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS after_incident_insert_create_request ON Incident;

CREATE TRIGGER after_incident_insert_create_request
AFTER INSERT ON Incident
FOR EACH ROW
EXECUTE FUNCTION trg_create_maintenance_request_for_incident();


CREATE OR REPLACE PROCEDURE resolve_incident_with_nearest_unit(
    p_incident_id INT,
    p_action_taken TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_unit_id INT;
    v_unit_name VARCHAR;
    v_unit_type VARCHAR;
    v_distance NUMERIC;
    v_request_id INT;
    v_incident_status VARCHAR(50);
BEGIN
    -- Lock incident row
    SELECT status
    INTO v_incident_status
    FROM Incident
    WHERE incident_id = p_incident_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Incident % not found', p_incident_id;
    END IF;

    IF v_incident_status = 'resolved' THEN
        RAISE EXCEPTION 'Incident % is already resolved', p_incident_id;
    END IF;

    -- Find nearest matching emergency unit
    SELECT unit_id, unit_name, assigned_type, distance_km
    INTO v_unit_id, v_unit_name, v_unit_type, v_distance
    FROM find_closest_unit(p_incident_id);

    IF v_unit_id IS NULL THEN
        RAISE EXCEPTION 'No available emergency unit found for incident %', p_incident_id;
    END IF;

    -- Mark the unit as dispatched
    UPDATE EmergencyUnit
    SET status = 'dispatched'
    WHERE unit_id = v_unit_id;

    -- Assign unit to incident
    UPDATE Incident
    SET unit_id = v_unit_id,
        status = 'resolved',
        resolved_at = NOW()
    WHERE incident_id = p_incident_id;

    -- Find linked maintenance request
    SELECT request_id
    INTO v_request_id
    FROM InfrUnit_MaintRequest_Incident
    WHERE incident_id = p_incident_id
    LIMIT 1;

    -- Complete request if it exists
    IF v_request_id IS NOT NULL THEN
        UPDATE MaintenanceRequest
        SET status = 'completed'
        WHERE request_id = v_request_id;

        UPDATE Outage
        SET status = 'resolved',
            end_time = NOW()
        WHERE request_id = v_request_id
          AND status = 'active';

        INSERT INTO MaintenanceHistory (action_taken, timestamp, request_id)
        VALUES (p_action_taken, NOW(), v_request_id);
    END IF;

    -- Free the emergency unit
    UPDATE EmergencyUnit
    SET status = 'available'
    WHERE unit_id = v_unit_id;

    RAISE NOTICE 'Incident % resolved by unit % (%), distance % km',
        p_incident_id, v_unit_id, v_unit_type, v_distance;
END;
$$;




BEGIN;
CALL resolve_incident_with_nearest_unit(67, 'Repair completed and infrastructure restored.');
COMMIT;
