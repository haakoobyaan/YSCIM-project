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
 
 

 
