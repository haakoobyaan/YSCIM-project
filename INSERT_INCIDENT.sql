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



-- 3) Main workflow:
--    create request -> assign closest unit -> resolve incident -> complete request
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

    RAISE NOTICE
        'Incident % assigned to unit % (%), distance % km',
        p_incident_id, v_unit_id, v_unit_type, v_distance;
END;
$$ LANGUAGE plpgsql;


-- 4) Trigger function: automatically run after a new incident is inserted
CREATE OR REPLACE FUNCTION trg_after_incident_insert()
RETURNS trigger
AS $$
BEGIN
    PERFORM process_new_incident(NEW.incident_id);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS after_incident_insert_process ON Incident;

CREATE TRIGGER after_incident_insert_process
AFTER INSERT ON Incident
FOR EACH ROW
EXECUTE FUNCTION trg_after_incident_insert();

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>
 
-- Incident Resolution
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

-- TRANSACTION MANAGEMENT: If everything above succeeds, it automatically commits.
EXCEPTION
    WHEN OTHERS THEN
        -- If ANY error happens (e.g., database crash), roll back all changes safely!
        RAISE NOTICE 'Transaction Failed. Rolling back changes. Error: %', SQLERRM;
        ROLLBACK;
END;
$$ LANGUAGE plpgsql;


BEGIN;
CALL complete_incident_resolution(67,'Repair completed and infrastructure restored.');
-- If the CALL succeeds:
COMMIT;

-- If the CALL fails, run:
-- ROLLBACK;

-- NOTICE:  Incident 67, request 519, and emergency unit 346 completed successfully

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>
 
 

 
