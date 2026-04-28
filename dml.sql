INSERT INTO UtilityType (name) VALUES
('electricity'),
('water'),
('gas'),
('internet'),
('heating');

INSERT INTO Role (role_name) VALUES
('citizen'),
('admin'),
('stakeholder'),
('maintenance_staff');

INSERT INTO InfrastructureUnit (type) VALUES
('road'),
('traffic_light'),
('water_pipe'),
('power_line'),
('gas_pipe');

COPY Location (latitude, longitude, district)
FROM '/mnt/data/locations.csv'
DELIMITER ','
CSV HEADER;

COPY Users (first_name, last_name, phone_number, role_id, location_id)
FROM '/mnt/data/users.csv'
DELIMITER ','
CSV HEADER;

COPY EmergencyUnit (unit_type, contact_number, location_id)
FROM '/mnt/data/emergency_units.csv'
DELIMITER ','
CSV HEADER;

COPY Sensor (type, status, infr_id)
FROM '/mnt/data/sensor.csv'
DELIMITER ','
CSV HEADER;

COPY SensorData (timestamp, value, sensor_id)
FROM '/mnt/data/sensor_data.csv'
DELIMITER ','
CSV HEADER;

COPY MaintenanceRequest (reported_issue, status)
FROM '/mnt/data/maintenance_requests.csv'
DELIMITER ','
CSV HEADER;

COPY Outage (start_time, end_time, status, infr_id, request_id)
FROM '/mnt/data/outage.csv'
DELIMITER ','
CSV HEADER;

COPY Incident (reported_at, description, status, resolved_at, user_id, location_id, unit_id)
FROM '/mnt/data/incident.csv'
DELIMITER ','
CSV HEADER;

COPY MaintenanceHistory (action_taken, timestamp, request_id)
FROM '/mnt/data/maintenance_history.csv'
DELIMITER ','
CSV HEADER;

COPY Bill (amount, due_date, payment_status, user_id, utility_type_id)
FROM '/mnt/data/bill.csv'
DELIMITER ','
CSV HEADER;

COPY LocationOutage (location_id, outage_id)
FROM '/mnt/data/location_outage.csv'
DELIMITER ','
CSV HEADER;

COPY InfrUnit_MaintRequest_Incident (infr_id, request_id, incident_id)
FROM '/mnt/data/infr_request_incident.csv'
DELIMITER ','
CSV HEADER;


('internet'),
('heating');

INSERT INTO Role (role_name) VALUES
('citizen'),
('admin'),
('stakeholder'),
('maintenance_staff');

INSERT INTO InfrastructureUnit (type) VALUES
('road'),
('traffic_light'),
('water_pipe'),
('power_line'),
('gas_pipe');

COPY Location (latitude, longitude, district)
FROM '/mnt/data/locations.csv'
DELIMITER ','
CSV HEADER;

COPY Users (first_name, last_name, phone_number, role_id, location_id)
FROM '/mnt/data/users.csv'
DELIMITER ','
CSV HEADER;

COPY EmergencyUnit (unit_type, contact_number, location_id)
FROM '/mnt/data/emergency_units.csv'
DELIMITER ','
CSV HEADER;

COPY Sensor (type, status, infr_id)
FROM '/mnt/data/sensor.csv'
DELIMITER ','
CSV HEADER;

COPY SensorData (timestamp, value, sensor_id)
FROM '/mnt/data/sensor_data.csv'
DELIMITER ','
CSV HEADER;

COPY MaintenanceRequest (reported_issue, status)
FROM '/mnt/data/maintenance_requests.csv'
DELIMITER ','
CSV HEADER;

COPY Outage (start_time, end_time, status, infr_id, request_id)
FROM '/mnt/data/outage.csv'
DELIMITER ','
CSV HEADER;

COPY Incident (reported_at, description, status, resolved_at, user_id, location_id, unit_id)
FROM '/mnt/data/incident.csv'
DELIMITER ','
CSV HEADER;

COPY MaintenanceHistory (action_taken, timestamp, request_id)
FROM '/mnt/data/maintenance_history.csv'
DELIMITER ','
CSV HEADER;

COPY Bill (amount, due_date, payment_status, user_id, utility_type_id)
FROM '/mnt/data/bill.csv'
DELIMITER ','
CSV HEADER;

COPY LocationOutage (location_id, outage_id)
FROM '/mnt/data/location_outage.csv'
DELIMITER ','
CSV HEADER;

COPY InfrUnit_MaintRequest_Incident (infr_id, request_id, incident_id)
FROM '/mnt/data/infr_request_incident.csv'
DELIMITER ','
CSV HEADER;


('gas_pipe')
