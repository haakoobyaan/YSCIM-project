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


-- Stakeholder View -- showing what is broken, where it is, and how fast it is being fixed without exposing raw tables
CREATE OR REPLACE VIEW Stakeholder_Infrastructure_Dashboard AS
SELECT 
    iu.infr_id,
    iu.type AS infrastructure_type,
    l.district,
    
    -- 1. INCIDENT MONITORING
    i.incident_id,
    i.type AS incident_type,
    i.status AS incident_status,
    
    -- 2. MAINTENANCE & ASSIGNMENTS
    mr.request_id,
    mr.reported_issue,
    mr.status AS maintenance_status,
    eu.name AS assigned_unit,
    
    -- 3. OUTAGE & SERVICE IMPACT
    o.status AS outage_status,
    o.start_time AS outage_start,
    
    -- 4. SENSOR DATA & ABNORMALITY DETECTION
    -- We use a CASE statement to flag readings higher than a threshold (e.g., > 100)
    sd.value AS current_reading,
    CASE 
        WHEN sd.value > 100 THEN 'CRITICAL: High Reading'
        WHEN sd.value < 0 THEN 'WARNING: Malfunction'
        ELSE 'Normal'
    END AS sensor_health_status,
    
    -- 5. PERFORMANCE METRICS (Resolution Delays)
    -- Calculates how long an incident took to resolve, or how long it's been open
    COALESCE(
        AGE(i.resolved_at, i.created_at), 
        AGE(NOW(), i.created_at)
    ) AS response_duration

FROM InfrastructureUnit iu
JOIN Location l ON iu.infr_id = l.location_id -- Link to geography
LEFT JOIN Incident i ON iu.infr_id = i.infr_id -- Show incidents even if none exist
LEFT JOIN EmergencyUnit eu ON i.unit_id = eu.unit_id -- Find the assigned team
LEFT JOIN InfrUnit_MaintRequest_Incident junc ON i.incident_id = junc.incident_id -- Bridge to maintenance
LEFT JOIN MaintenanceRequest mr ON junc.request_id = mr.request_id -- Maintenance details
LEFT JOIN Outage o ON iu.infr_id = o.infr_id -- Outage status
LEFT JOIN Sensor s ON iu.infr_id = s.infr_id -- Linked sensors
LEFT JOIN SensorData sd ON s.sensor_id = sd.sensor_id -- Latest sensor reading

-- This ensures we only see the MOST RECENT sensor reading in the view
WHERE sd.timestamp = (
    SELECT MAX(timestamp) 
    FROM SensorData 
    WHERE sensor_id = s.sensor_id
) OR sd.timestamp IS NULL;





