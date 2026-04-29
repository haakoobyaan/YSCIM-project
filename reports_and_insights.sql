-- DATABASE PROJECT: REAL-LIFE DATA OPERATIONS & REPORTS
-- Description: This script generates meaningful business insights, 
-- fulfilling the Join and Subquery requirements from Phase 3.

-- ==============================================================================
-- PART 1: ANALYTICAL BUSINESS REPORTS (Meaningful Insights)
-- ==============================================================================

-- REPORT 1: Infrastructure Vulnerability Report
-- Insight: Identifies aging infrastructure by counting which units have the most incidents.
-- Useful for city planners deciding where to allocate replacement budgets.
SELECT 
    iu.infr_id, 
    iu.type AS infrastructure_type, 
    COUNT(i.incident_id) AS total_incidents
FROM InfrastructureUnit iu
LEFT JOIN Incident i ON iu.infr_id = i.infr_id
GROUP BY iu.infr_id, iu.type
ORDER BY total_incidents DESC
LIMIT 10;

-- REPORT 2: Emergency Unit Efficiency
-- Insight: Calculates the average time it takes for emergency units to resolve an incident.
SELECT 
    eu.name AS unit_name, 
    eu.type AS unit_type, 
    COUNT(i.incident_id) AS incidents_handled,
    AVG(i.resolved_at - i.created_at) AS avg_resolution_time
FROM EmergencyUnit eu
JOIN Incident i ON eu.unit_id = i.unit_id
WHERE i.status = 'resolved'
GROUP BY eu.name, eu.type
ORDER BY avg_resolution_time ASC;

-- REPORT 3: Utility Revenue Tracking
-- Insight: Calculates the total expected vs. collected revenue for each utility type.
SELECT 
    ut.name AS utility_type,
    SUM(CASE WHEN b.status = 'paid' THEN b.amount ELSE 0 END) AS total_collected_amd,
    SUM(CASE WHEN b.status = 'unpaid' THEN b.amount ELSE 0 END) AS total_pending_amd
FROM UtilityType ut
JOIN Bill b ON ut.utility_id = b.utility_id
GROUP BY ut.name
ORDER BY total_collected_amd DESC;


-- ==============================================================================
-- PART 2: JOIN SPECIFICATIONS (3 Different Types of Joins)
-- ==============================================================================

-- 1. INNER JOIN: Active Incident Dispatch Dashboard
-- Business Logic: Live dashboard for dispatchers showing open incidents and units.
SELECT 
    i.incident_id,
    i.type AS emergency_type,
    l.district,
    eu.name AS responding_unit
FROM Incident i
INNER JOIN Location l ON i.location_id = l.location_id
INNER JOIN EmergencyUnit eu ON i.unit_id = eu.unit_id
WHERE i.status = 'open' OR i.status = 'in_progress';

-- 2. LEFT JOIN: Unblemished Infrastructure
-- Business Logic: Finds infrastructure units that have NEVER caused an outage.
SELECT 
    iu.infr_id, 
    iu.type
FROM InfrastructureUnit iu
LEFT JOIN Outage o ON iu.infr_id = o.infr_id
WHERE o.outage_id IS NULL;

-- 3. LEFT JOIN EXCLUDING INNER (Anti-Join): Compliant Citizens
-- Business Logic: Finds "perfect" citizens who have NO unpaid bills.
SELECT 
    u.user_id, 
    u.f_name, 
    u.l_name, 
    u.phone
FROM Users u
LEFT JOIN Bill b ON u.user_id = b.user_id AND b.status = 'unpaid'
WHERE b.bill_id IS NULL;


-- ==============================================================================
-- PART 3: SUBQUERY SPECIFICATIONS (3 Different Types of Subqueries)
-- ==============================================================================

-- 1. CORRELATED SUBQUERY: Latest Sensor Readings
-- Business Logic: Gets only the absolute most recent data value for every sensor.
SELECT 
    sd1.sensor_id, 
    sd1.value AS latest_reading, 
    sd1.timestamp
FROM SensorData sd1
WHERE sd1.timestamp = (
    SELECT MAX(sd2.timestamp)
    FROM SensorData sd2
    WHERE sd1.sensor_id = sd2.sensor_id
);

-- 2. EXISTS SUBQUERY: Active Outage Alert Routing
-- Business Logic: Finds all user emails who live in a district currently experiencing an outage.
SELECT 
    u.f_name, 
    u.l_name, 
    u.email
FROM Users u
WHERE EXISTS (
    SELECT 1 
    FROM LocationOutage lo
    JOIN Outage o ON lo.outage_id = o.outage_id
    WHERE lo.location_id = u.location_id 
    AND o.status = 'active'
);

-- 3. IN SUBQUERY: "Hero" Citizens (Civic Engagement Reward System)
-- Business Logic: Finds citizens whose reported incidents resulted in a fully 
-- completed maintenance repair. The city uses this to issue utility bill discounts 
-- as a reward for active civic engagement.
SELECT 
    user_id, 
    f_name, 
    l_name, 
    email
FROM Users
WHERE role_id = 1  -- Only standard citizens (Role 1 = citizen)
AND user_id IN (
    SELECT i.reported_by
    FROM Incident i
    JOIN InfrUnit_MaintRequest_Incident imri ON i.incident_id = imri.incident_id
    JOIN MaintenanceRequest mr ON imri.request_id = mr.request_id
    WHERE mr.status = 'completed'
);
