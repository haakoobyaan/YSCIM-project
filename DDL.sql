-- Drop Junction Tables
DROP TABLE IF EXISTS InfrUnit_MaintRequest_Incident CASCADE;
DROP TABLE IF EXISTS LocationOutage CASCADE;

-- Drop Tables with High Dependencies
DROP TABLE IF EXISTS MaintenanceHistory CASCADE;
DROP TABLE IF EXISTS SensorData CASCADE;
DROP TABLE IF EXISTS Bill CASCADE;
DROP TABLE IF EXISTS Incident CASCADE;
DROP TABLE IF EXISTS MaintenanceRequest CASCADE;

-- Drop Intermediate Tables
DROP TABLE IF EXISTS Sensor CASCADE;
DROP TABLE IF EXISTS Outage CASCADE;
DROP TABLE IF EXISTS Users CASCADE;
DROP TABLE IF EXISTS InfrastructureUnit CASCADE;

-- Drop Independent/Parent Tables
DROP TABLE IF EXISTS Role CASCADE;
DROP TABLE IF EXISTS Location CASCADE;
DROP TABLE IF EXISTS EmergencyUnit CASCADE;
DROP TABLE IF EXISTS UtilityType CASCADE;

CREATE TABLE Role (
    role_id     SERIAL          PRIMARY KEY,
    role_name   VARCHAR(50)     NOT NULL UNIQUE 
);

CREATE TABLE Location (
    location_id SERIAL          PRIMARY KEY,
    latitude    DECIMAL(9, 6)   NOT NULL,
    longitude   DECIMAL(9, 6)   NOT NULL,
    district    VARCHAR(100)
);

CREATE TABLE Users (
    user_id     SERIAL          PRIMARY KEY,
    f_name      VARCHAR(100)    NOT NULL,
    l_name      VARCHAR(100)    NOT NULL,
    email       VARCHAR(255)    NOT NULL UNIQUE,
    phone       VARCHAR(20),
    password    VARCHAR(255)    NOT NULL,
    role_id     INT             
                    REFERENCES Role(role_id)
                    ON DELETE SET NULL,
    location_id INT
                    REFERENCES Location(location_id)
                    ON DELETE SET NULL
);
ALTER TABLE Users 
ALTER COLUMN role_id SET DEFAULT 1;

CREATE TABLE InfrastructureUnit (
    infr_id     SERIAL          PRIMARY KEY,
    type        VARCHAR(100)    NOT NULL
);

ALTER TABLE InfrastructureUnit
ADD CONSTRAINT chk_infrastructure_type CHECK (type IN ('road', 'traffic_light', 'water_pipe', 'power_line', 'gas_pipe'));

CREATE TABLE EmergencyUnit (
    unit_id     SERIAL          PRIMARY KEY,
    name        VARCHAR(100)    NOT NULL,
    type        VARCHAR(100)    NOT NULL,
    status      VARCHAR(50)     NOT NULL DEFAULT 'available'
                    CHECK (status IN ('available', 'dispatched', 'offline')),
    location_id INT
                    REFERENCES Location(location_id)
                    ON DELETE SET NULL
);
ALTER TABLE EmergencyUnit
ADD CONSTRAINT chk_emergency_type CHECK (type IN ('fire', 'medical', 'police', 'utility', 'road_repair'));

CREATE TABLE Incident (
    incident_id SERIAL          PRIMARY KEY,
    type        VARCHAR(100)    NOT NULL,
    status      VARCHAR(50)     NOT NULL DEFAULT 'open'
                    CHECK (status IN ('open', 'in_progress', 'resolved')),
    created_at  TIMESTAMP       NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMP,
    reported_by INT            
                    REFERENCES Users(user_id)
                    ON DELETE SET NULL,
    location_id INT             NOT NULL
                    REFERENCES Location(location_id)
                    ON DELETE CASCADE,
    infr_id     INT
                    REFERENCES InfrastructureUnit(infr_id)
                    ON DELETE CASCADE,
    unit_id     INT
                    REFERENCES EmergencyUnit(unit_id)
                    ON DELETE SET NULL
);


CREATE TABLE Sensor (
    sensor_id   SERIAL          PRIMARY KEY,
    sensor_type VARCHAR(100)    NOT NULL,
    infr_id     INT
                    REFERENCES InfrastructureUnit(infr_id)
                    ON DELETE CASCADE
);

CREATE TABLE SensorData (
    data_id     SERIAL          PRIMARY KEY,
    value       DECIMAL(10, 4)  NOT NULL,
    timestamp   TIMESTAMP       NOT NULL DEFAULT NOW(),
    sensor_id   INT             NOT NULL
                    REFERENCES Sensor(sensor_id)
                    ON DELETE CASCADE
);

CREATE TABLE UtilityType (
    utility_id  SERIAL          PRIMARY KEY,
    name        VARCHAR(100)    NOT NULL UNIQUE
);
ALTER TABLE UtilityType
ADD CONSTRAINT chk_utility_type CHECK (name IN ('electricity', 'water', 'gas', 'internet', 'heating'));

CREATE TABLE Bill (
    bill_id     SERIAL          PRIMARY KEY,
    amount      DECIMAL(10, 2)  NOT NULL,
    due_date    DATE            NOT NULL,
    status      VARCHAR(50)     NOT NULL DEFAULT 'unpaid'
                    CHECK (status IN ('unpaid', 'paid', 'overdue')),
    user_id     INT             NOT NULL
                    REFERENCES Users(user_id)
                    ON DELETE CASCADE,
    utility_id  INT             NOT NULL
                    REFERENCES UtilityType(utility_id)
                    ON DELETE CASCADE
);

CREATE TABLE MaintenanceRequest (  
    request_id      SERIAL      PRIMARY KEY,
    reported_issue  TEXT        NOT NULL,
    status          VARCHAR(50) NOT NULL DEFAULT 'pending'
                        CHECK (status IN ('pending', 'in_progress', 'completed'))
);

ALTER TABLE MaintenanceRequest ADD unit_id INT REFERENCES EmergencyUnit(unit_id) ON DELETE SET NULL

CREATE TABLE Outage (
    outage_id   SERIAL          PRIMARY KEY,
    status      VARCHAR(50)     NOT NULL DEFAULT 'active'
                    CHECK (status IN ('active', 'resolved')),
    start_time  TIMESTAMP       NOT NULL DEFAULT NOW(),
    end_time    TIMESTAMP,
    infr_id     INT     
                    REFERENCES InfrastructureUnit(infr_id) 
                    ON DELETE CASCADE,
    request_id INT REFERENCES MaintenanceRequest(request_id) 
                    ON DELETE SET NULL
);

CREATE TABLE MaintenanceHistory (
    history_id   SERIAL         PRIMARY KEY,
    action_taken TEXT           NOT NULL,
    timestamp    TIMESTAMP      NOT NULL DEFAULT NOW(),
    request_id   INT            NOT NULL
                    REFERENCES MaintenanceRequest(request_id)
                    ON DELETE CASCADE
);

--Junction Tables
CREATE TABLE InfrUnit_MaintRequest_Incident (
    request_id INT REFERENCES MaintenanceRequest(request_id) ON DELETE CASCADE,
    infr_id  INT REFERENCES InfrastructureUnit(infr_id ) ON DELETE CASCADE,
    incident_id  INT REFERENCES Incident(incident_id ) ON DELETE CASCADE,
    PRIMARY KEY (request_id, infr_id, incident_id)
);

CREATE TABLE LocationOutage (
    location_id INT REFERENCES Location(location_id) ON DELETE CASCADE,
    outage_id INT REFERENCES outage(outage_id) ON DELETE CASCADE,
    PRIMARY KEY (location_id, outage_id)
);




 --- INDEX  ---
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

 
 

