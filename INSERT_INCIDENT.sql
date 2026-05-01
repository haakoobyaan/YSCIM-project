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
 
 

 
