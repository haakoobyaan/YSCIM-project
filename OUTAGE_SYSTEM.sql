--------------------
-- OUTAGE SYSTEM  --
--------------------

-- This system automatically records sensor data, detects abnormal sensor values,
-- creates outages, links outages to locations, and notifies users in the affected district.

-- FUNCTIONS

-- 1. insert_sensor_data_with_location(p_value, p_sensor_id, p_location_id)
--      Inserts a new sensor reading into SensorData.
--      Checks if the sensor value is abnormal.
--      If value <= 0, it automatically creates an active outage.
--      Returns the new SensorData ID.

-- 2. create_outage_with_location(p_location_id, p_status)
--      Creates a new outage in the Outage table.
--      Connects the outage to a location through LocationOutage.
--      Returns the new outage ID.

-- 3. notify_users_when_active_outage_location_added()
--      Runs automatically after a new LocationOutage row is inserted.
--      Checks whether the outage status is active.
--      Finds the district of the affected location.
--      Sends/prints notifications for all users in that district.

-- 4. notify_users_when_outage_is_resolved()
--      Runs automatically after the status of an outage is updated.
--      Checks whether the new outage status is resolved.
--      Makes sure the status actually changed to resolved.
--      Finds the district where the outage happened through LocationOutage and Location.
--      Finds all users who live in the same district.
--      Sends/prints notifications for those users in the pgAdmin Messages tab.


-- TRIGGER

-- trigger_notify_users_when_active_outage_location_added
--      Runs AFTER INSERT on LocationOutage.
--      Calls notify_users_when_active_outage_location_added().
--      Automatically notifies users when an active outage is assigned to a location.

-- trigger_notify_users_when_outage_is_resolved
--      Runs AFTER UPDATE OF status on Outage.
--      Calls notify_users_when_outage_is_resolved().
--      Automatically notifies users when an existing outage status changes to resolved.

-- SUMMARY OF THE CYCLE

-- Sensor data is inserted
--   abnormal value is detected
--   active outage is created
--   outage is linked to a location
--   trigger runs automatically
--   users in the affected district are notified

-- Later, when the outage status is updated to resolved
--   resolved outage trigger runs automatically
--   affected district is found
--   users in the same district are found
--   users are notified that the outage is resolved
 

CREATE OR REPLACE FUNCTION insert_sensor_data_with_location(p_value NUMERIC, p_sensor_id INT, p_location_id INT)
RETURNS INT AS $$
DECLARE
    new_data_id INT;
    generated_outage_id INT;
BEGIN
    INSERT INTO SensorData (value, sensor_id)
    VALUES (p_value, p_sensor_id)
    RETURNING data_id INTO new_data_id;

    IF p_value <= 0 THEN
        generated_outage_id := create_outage_with_location(p_location_id, 'active');

        RAISE NOTICE
            'Abnormal sensor value %. SensorData ID %. Created outage ID % for location ID %.',
            p_value, new_data_id, generated_outage_id, p_location_id;
    ELSE
        RAISE NOTICE
            'SensorData ID % inserted normally. Value % is not abnormal.',
            new_data_id, p_value;
    END IF;

    RETURN new_data_id;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

CREATE OR REPLACE FUNCTION create_outage_with_location(p_location_id INT, p_status TEXT)
RETURNS INT AS $$
DECLARE
    new_outage_id INT;
BEGIN
    INSERT INTO Outage (status) VALUES (p_status)
    RETURNING outage_id INTO new_outage_id;
    INSERT INTO LocationOutage (location_id, outage_id)
    VALUES (p_location_id, new_outage_id);

    RAISE NOTICE 
        'Outage % was created with status % and assigned to location %.',
        new_outage_id, p_status, p_location_id;

    RETURN new_outage_id;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>
 
CREATE OR REPLACE FUNCTION notify_users_when_active_outage_location_added()
RETURNS TRIGGER AS $$
DECLARE
    user_record RECORD;
    outage_status TEXT;
    affected_district_id VARCHAR(100);
BEGIN
    SELECT status
    INTO outage_status
    FROM Outage
    WHERE outage_id = NEW.outage_id;

    IF outage_status = 'active' THEN

        SELECT district 
        INTO affected_district_id
        FROM Location
        WHERE location_id = NEW.location_id;

        FOR user_record IN
            SELECT u.user_id, u.f_name, u.l_name, u.email, u.phone 
            FROM Users u
            JOIN Location l ON u.location_id = l.location_id
            WHERE l.district = affected_district_id
        LOOP
            RAISE NOTICE 
                'Notification sent to user_id %: Dear % %, an outage is active in your district. Email: %, Phone: %',
                user_record.user_id, user_record.f_name, user_record.l_name, user_record.email, user_record.phone;
        END LOOP;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

DROP TRIGGER IF EXISTS trigger_notify_users_when_active_outage_location_added ON LocationOutage;

CREATE TRIGGER trigger_notify_users_when_active_outage_location_added
AFTER INSERT ON LocationOutage
FOR EACH ROW
EXECUTE FUNCTION notify_users_when_active_outage_location_added();

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

-- TESTING 
SELECT insert_sensor_data_with_location(-1, 1, 2);

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

CREATE OR REPLACE FUNCTION notify_users_when_outage_is_resolved()
RETURNS TRIGGER AS $$
DECLARE
    user_record RECORD;
    affected_district_id VARCHAR(100);
BEGIN
    IF NEW.status = 'resolved'
       AND OLD.status IS DISTINCT FROM NEW.status THEN

        SELECT l.district
        INTO affected_district_id
        FROM LocationOutage lo
        JOIN Location l ON lo.location_id = l.location_id
        WHERE lo.outage_id = NEW.outage_id
        LIMIT 1;

        FOR user_record IN
            SELECT u.user_id, u.f_name, u.l_name, u.email, u.phone
            FROM Users u
            JOIN Location l ON u.location_id = l.location_id
            WHERE l.district = affected_district_id
        LOOP
            RAISE NOTICE
                'Notification sent to user_id %: Dear % %, the outage in your district is resolved now. Email: %, Phone: %',
                user_record.user_id,
                user_record.f_name,
                user_record.l_name,
                user_record.email,
                user_record.phone;
        END LOOP;

    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

DROP TRIGGER IF EXISTS trigger_notify_users_when_outage_is_resolved ON Outage;

CREATE TRIGGER trigger_notify_users_when_outage_is_resolved
AFTER UPDATE OF status ON Outage
FOR EACH ROW
EXECUTE FUNCTION notify_users_when_outage_is_resolved();

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>

-- TESTING 
UPDATE Outage
SET status = 'resolved'
WHERE outage_id = 17;


 
