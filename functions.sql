CREATE OR REPLACE FUNCTION notify_users_about_outage(p_outage_id INT)
RETURNS TABLE (
    user_id   INT,
    full_name TEXT,
    email     VARCHAR(255),
    message   TEXT
)
DECLARE
    v_status VARCHAR(50);
BEGIN
    SELECT status INTO v_status
    FROM Outage WHERE outage_id = p_outage_id;

    IF v_status IS NULL THEN
        RAISE EXCEPTION 'Outage % not found.', p_outage_id;
    END IF;

    RETURN QUERY
    SELECT
        u.user_id,
        (u.f_name || ' ' || u.l_name)::TEXT AS full_name,
        u.email,
        CASE v_status
            WHEN 'active'   THEN 'ALERT: An outage is active in your area (outage #' || p_outage_id || ').'
            WHEN 'resolved' THEN 'INFO: Outage #' || p_outage_id || ' in your area has been resolved.'
        END AS message
    FROM Users u
    JOIN LocationOutage lo ON lo.location_id = u.location_id
    WHERE lo.outage_id = p_outage_id;
END;
$$ LANGUAGE plpgsql AS $$;

-- Usage:
-- SELECT * FROM notify_users_about_outage(3);



CREATE OR REPLACE PROCEDURE generate_monthly_bills(
    p_amount   DECIMAL(10,2) DEFAULT 50.00
)
DECLARE
    v_due_date DATE := (DATE_TRUNC('month', NOW()) + INTERVAL '1 month - 1 day')::DATE;
BEGIN
    -- Insert one bill per user per utility type, skip if already billed this month
    INSERT INTO Bill (amount, due_date, status, user_id, utility_id)
    SELECT
        p_amount,
        v_due_date,
        'unpaid',
        u.user_id,
        ut.utility_id
    FROM Users u
    CROSS JOIN UtilityType ut
    WHERE NOT EXISTS (
        SELECT 1 FROM Bill b
        WHERE b.user_id = u.user_id
          AND b.utility_id = ut.utility_id
          AND DATE_TRUNC('month', b.due_date) = DATE_TRUNC('month', NOW())
    );

    RAISE NOTICE 'Monthly bills generated. Due date: %', v_due_date;
END;
$$ LANGUAGE plpgsql AS $$;

-- Usage (call once per month, e.g. via pg_cron):
-- CALL generate_monthly_bills(75.00);
