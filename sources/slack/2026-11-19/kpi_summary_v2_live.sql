-- Summary_v2 KPIs, live. Prepend base_device_snapshot.sql (everything up to and including the `dev` CTE).
-- Each KPI = COUNT of finance-invoice devices matching the filter in its row.
-- device_group: ONT = device_type IN (ONT, PNM); Router = Router, Invalid or blank.
-- "wiom" location includes blank location (finance devices not found in the system).
-- Unusable = financial_written_off + rma_duplicate. Every other bucket is Usable, reported as a flag.
, k AS (
    SELECT
        d.*,
        COALESCE(unusable_bucket, '')     AS b,
        COALESCE(unusable_sub_bucket, '') AS sb,
        COALESCE(location, '')            AS loc,
        CASE WHEN COALESCE(location,'') IN ('wiom','') THEN 'Warehouse'
             WHEN location = 'partner' THEN 'CSP'
             WHEN location = 'customer' AND is_active = 1 THEN 'Customer - Active'
             WHEN location = 'customer' THEN 'Customer - Churn' END AS loc_group,
        IFF(COALESCE(unusable_bucket,'') NOT IN ('financial_written_off','rma_duplicate'), 1, 0) AS is_usable,
        CASE COALESCE(unusable_bucket,'')
             WHEN ''                       THEN 'no flag'
             WHEN 'ops_written_off'        THEN 'legacy_ops_written_off'
             WHEN 'ops_written_off_system' THEN 'new_system_ops_written_off'
             ELSE unusable_bucket END AS usable_flag   -- traded / e_waste / retired / obd / defective
    FROM dev d
)
SELECT kpi_section, kpi_name, device_group, value FROM (
    -- 1. Inventory
    SELECT 'Inventory' AS kpi_section, 'Finance' AS kpi_name, device_group, COUNT_IF(is_in_finance_invoice_date = 'finance') AS value FROM k GROUP BY ALL
    UNION ALL SELECT 'Inventory', 'System', device_group, COUNT(*) FROM k GROUP BY ALL
    UNION ALL SELECT 'Inventory', 'Delta between Finance and System', device_group, COUNT_IF(is_in_finance_invoice_date = 'finance') - COUNT(*) FROM k GROUP BY ALL
    -- 2. Unusable = financial write-off + RMA duplicate
    UNION ALL SELECT 'Unusable', 'Unusable (total)', device_group, COUNT_IF(is_usable = 0) FROM k GROUP BY ALL
    UNION ALL SELECT 'Unusable', 'financial_written_off', device_group, COUNT_IF(b='financial_written_off') FROM k GROUP BY ALL
    UNION ALL SELECT 'Unusable', 'fwo - traded', device_group, COUNT_IF(b='financial_written_off' AND sb='traded') FROM k GROUP BY ALL
    UNION ALL SELECT 'Unusable', 'fwo - e_waste', device_group, COUNT_IF(b='financial_written_off' AND sb='e_waste') FROM k GROUP BY ALL
    UNION ALL SELECT 'Unusable', 'fwo - legacy_ops_written_off', device_group, COUNT_IF(b='financial_written_off' AND sb='ops_written_off') FROM k GROUP BY ALL
    UNION ALL SELECT 'Unusable', 'fwo - new_system_ops_written_off', device_group, COUNT_IF(b='financial_written_off' AND sb='ops_written_off_system') FROM k GROUP BY ALL
    UNION ALL SELECT 'Unusable', 'fwo - other', device_group, COUNT_IF(b='financial_written_off' AND sb NOT IN ('traded','e_waste','ops_written_off','ops_written_off_system')) FROM k GROUP BY ALL
    UNION ALL SELECT 'Unusable', 'rma_duplicate', device_group, COUNT_IF(b='rma_duplicate') FROM k GROUP BY ALL
    -- 3. Usable (everything else) and its flags
    UNION ALL SELECT 'Usable', 'Usable (total)', device_group, SUM(is_usable) FROM k GROUP BY ALL
    UNION ALL SELECT 'Usable flag', 'Usable - ' || usable_flag, device_group, COUNT(*) FROM k WHERE is_usable = 1 GROUP BY ALL
    -- 4. Usable by location, and location x flag
    UNION ALL SELECT 'Usable location', loc_group, device_group, COUNT(*) FROM k WHERE is_usable = 1 GROUP BY ALL
    UNION ALL SELECT 'Usable location', 'Customer (total)', device_group, COUNT_IF(loc='customer') FROM k WHERE is_usable = 1 GROUP BY ALL
    UNION ALL SELECT 'Usable location x flag', loc_group || ' - ' || usable_flag, device_group, COUNT(*) FROM k WHERE is_usable = 1 GROUP BY ALL
    -- 5. CSP type split (usable only)
    UNION ALL SELECT 'CSP breakdown', 'CSP - ' || COALESCE(csp_type,'Unspecified CSP'), device_group, COUNT_IF(is_usable=1 AND loc='partner') FROM k GROUP BY ALL
    UNION ALL SELECT 'CSP breakdown', 'Active CX - ' || COALESCE(csp_type,'Unspecified CSP'), device_group, COUNT_IF(is_usable=1 AND loc='customer' AND is_active=1) FROM k GROUP BY ALL
    UNION ALL SELECT 'CSP breakdown', 'Churned CX - ' || COALESCE(csp_type,'Unspecified CSP'), device_group, COUNT_IF(is_usable=1 AND loc='customer' AND is_active=0) FROM k GROUP BY ALL
    -- 6. Carry fee on partner devices
    UNION ALL SELECT 'Carry fee', 'CSP ' || COALESCE(csp_type,'Unspecified') || ' - carry fee ' || IFF(is_carry_fee_active=1,'applicable','not applicable'), device_group, COUNT_IF(is_usable=1 AND loc='partner') FROM k GROUP BY ALL
    -- 7. Churn ageing (months since churn_date)
    UNION ALL SELECT 'Churn ageing', 'Customer churn ' || COALESCE(last_recharge_bucket,'blank'), device_group, COUNT_IF(is_usable=1 AND loc='customer' AND is_active=0) FROM k GROUP BY ALL
    UNION ALL SELECT 'Churn ageing', 'new_system_ops_wo churn ' || COALESCE(last_recharge_bucket,'blank'), device_group, COUNT_IF(b='ops_written_off_system' AND loc='customer' AND is_active=0) FROM k GROUP BY ALL
)
WHERE value <> 0
ORDER BY kpi_section, kpi_name, device_group;
