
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

\copy Location (location_id, latitude, longitude, district) FROM '/Users/milenamkrtumyan/Desktop/data/locations.csv' DELIMITER ',' CSV HEADER;
\copy Users (user_id, f_name, l_name, email, phone, password, role_id, location_id) FROM '/Users/milenamkrtumyan/Desktop/data/users.csv' DELIMITER ',' CSV HEADER;
\copy EmergencyUnit (unit_id, name, type, status, location_id) FROM '/Users/milenamkrtumyan/Desktop/data/emergency_units.csv' DELIMITER ',' CSV HEADER;
\copy Sensor (sensor_id, sensor_type, infr_id) FROM '/Users/milenamkrtumyan/Desktop/data/sensor.csv' DELIMITER ',' CSV HEADER;
\copy SensorData (data_id, value, timestamp, sensor_id) FROM '/Users/milenamkrtumyan/Desktop/data/sensor_data.csv' DELIMITER ',' CSV HEADER;
\copy MaintenanceRequest (request_id, reported_issue, status) FROM '/Users/milenamkrtumyan/Desktop/data/maintenance_requests.csv' DELIMITER ',' CSV HEADER;
\copy Outage (outage_id, status, start_time, end_time, infr_id, request_id) FROM '/Users/milenamkrtumyan/Desktop/data/outage.csv' DELIMITER ',' CSV HEADER;
\copy Incident (incident_id, type, status, created_at, resolved_at, reported_by, location_id, infr_id, unit_id) FROM '/Users/milenamkrtumyan/Desktop/data/incident.csv' DELIMITER ',' CSV HEADER;
\copy Bill (bill_id, amount, due_date, status, user_id, utility_id) FROM '/Users/milenamkrtumyan/Desktop/data/bill.csv' DELIMITER ',' CSV HEADER;
\copy MaintenanceHistory (history_id, action_taken, timestamp, request_id) FROM '/Users/milenamkrtumyan/Desktop/data/maintenance_history.csv' DELIMITER ',' CSV HEADER;
\copy InfrUnit_MaintRequest_Incident (request_id, infr_id, incident_id) FROM '/Users/milenamkrtumyan/Desktop/data/infr_request_incident.csv' DELIMITER ',' CSV HEADER;
\copy LocationOutage (location_id, outage_id) FROM '/Users/milenamkrtumyan/Desktop/data/location_outage.csv' DELIMITER ',' CSV HEADER;
