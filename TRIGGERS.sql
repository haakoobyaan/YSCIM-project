-- 1.TRIGGER 
-- User calls create_outage_with_location(location_id, status)
-- New outage is inserted into Outage
-- Generated outage_id is saved
-- New row is inserted into LocationOutage
-- Trigger runs automatically
-- Trigger checks if outage status is active
-- System finds the affected district
-- System prints notifications for all users in that district
    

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
        new_outage_id,
        p_status,
        p_location_id;

    RETURN new_outage_id;
END;
$$ LANGUAGE plpgsql;
 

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
            SELECT 
                u.user_id,
                u.f_name,
                u.l_name,
                u.email,
                u.phone 
            FROM Users u
            JOIN Location l
                ON u.location_id = l.location_id
            WHERE l.district = affected_district_id
        LOOP
            RAISE NOTICE 
                'Notification sent to user_id %: Dear % %, an outage is active in your district. Email: %, Phone: %',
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

DROP TRIGGER IF EXISTS trg_notify_users_when_active_outage_location_added ON LocationOutage;

CREATE TRIGGER trg_notify_users_when_active_outage_location_added
AFTER INSERT ON LocationOutage
FOR EACH ROW
EXECUTE FUNCTION notify_users_when_active_outage_location_added();

-- example
-- SELECT create_outage_with_location(2, 'active');


 
