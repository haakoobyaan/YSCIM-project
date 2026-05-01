 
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


-- __________________________________________________
-- Usage (call once per month, e.g. via pg_cron):
-- CALL generate_monthly_bills(75.00);

-- PROCEDURE: Generate Monthly Bills (Batch Processing)
-- At the end of the month, automatically generate a flat utility 
-- fee for all active citizens based on their registered location.
CREATE OR REPLACE PROCEDURE generate_monthly_bills()
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO Bill (amount, due_date, status, user_id, utility_id)
    SELECT 
        15000.00 AS amount, -- Standard base rate in AMD
        CURRENT_DATE + INTERVAL '30 days' AS due_date,
        'unpaid' AS status,
        u.user_id,
        1 AS utility_id -- 1 = Electricity
    FROM Users u
    WHERE u.role_id = 1; -- Only charge standard citizens
    
    RAISE NOTICE 'Monthly utility bills successfully generated for all citizens.';
END;
$$;

--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>


CREATE OR REPLACE FUNCTION get_user_bill_summary(p_user_id INT)
RETURNS TABLE (
    utility_name    VARCHAR(100),
    total_owed      DECIMAL(10,2),
    overdue_count   INT,
    next_due_date   DATE
)
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Users WHERE user_id = p_user_id) THEN
        RAISE EXCEPTION 'User % does not exist.', p_user_id;
    END IF;

    RETURN QUERY
    SELECT
        ut.name                             AS utility_name,
        SUM(b.amount)                       AS total_owed,
        COUNT(*) FILTER (
            WHERE b.status = 'overdue'
        )::INT                              AS overdue_count,
        MIN(b.due_date)
            FILTER (WHERE b.status != 'paid') AS next_due_date
    FROM Bill b
    JOIN UtilityType ut ON ut.utility_id = b.utility_id
    WHERE b.user_id = p_user_id
      AND b.status  != 'paid'
    GROUP BY ut.name;
END;
$$;

-- Usage:
-- SELECT * FROM get_user_bill_summary(1);


--<><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><><>


CREATE OR REPLACE FUNCTION mark_overdue_bills()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    -- If the bill is unpaid and the due date has already passed, force overdue
    IF NEW.status = 'unpaid' AND NEW.due_date < CURRENT_DATE THEN
        NEW.status := 'overdue';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_bill_overdue
BEFORE INSERT OR UPDATE OF status, due_date ON Bill
FOR EACH ROW
EXECUTE FUNCTION mark_overdue_bills();
