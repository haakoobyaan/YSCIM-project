 
----------------------------------------------------------------

-- PROCEDURE 2: Generate Monthly Bills (Batch Processing)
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

 
