 
INSERT INTO Role (role_id, role_name) VALUES
(1, 'citizen'),
(2, 'admin'),
(3, 'stakeholder'),
(4, 'maintenance_staff');

INSERT INTO InfrastructureUnit (infr_id, type) VALUES
(1, 'road'),
(2, 'traffic_light'),
(3, 'water_pipe'),
(4, 'power_line'),
(5, 'gas_pipe');

INSERT INTO UtilityType (utility_id, name) VALUES
(1, 'electricity'),
(2, 'water'),
(3, 'gas'),
(4, 'internet'),
(5, 'heating');

\copy Location (latitude, longitude, district) FROM './data/locations.csv' DELIMITER ',' CSV HEADER;
\copy Users (f_name, l_name, email, phone, password, role_id, location_id) FROM './data/users.csv' DELIMITER ',' CSV HEADER;
\copy EmergencyUnit (name, type, status, location_id) FROM './data/emergency_units.csv' DELIMITER ',' CSV HEADER;
\copy Sensor (sensor_type, infr_id) FROM './data/sensor.csv' DELIMITER ',' CSV HEADER;
\copy SensorData (value, timestamp, sensor_id) FROM './data/sensor_data.csv' DELIMITER ',' CSV HEADER;
\copy MaintenanceRequest (reported_issue, status, unit_id) FROM './data/maintenance_requests.csv' DELIMITER ',' CSV HEADER;
\copy Outage (status, start_time, end_time, infr_id, request_id) FROM './data/outage.csv' DELIMITER ',' CSV HEADER;
\copy Incident (type, status, created_at, resolved_at, reported_by, location_id, infr_id, unit_id) FROM './data/incident.csv' DELIMITER ',' CSV HEADER;
\copy Bill (amount, due_date, status, user_id, utility_id) FROM './data/bill.csv' DELIMITER ',' CSV HEADER;
\copy MaintenanceHistory (action_taken, timestamp, request_id) FROM './data/maintenance_history.csv' DELIMITER ',' CSV HEADER;
\copy InfrUnit_MaintRequest_Incident (request_id, infr_id, incident_id) FROM './data/infr_request_incident.csv' DELIMITER ',' CSV HEADER;
\copy LocationOutage (location_id, outage_id) FROM './data/location_outage.csv' DELIMITER ',' CSV HEADER;
