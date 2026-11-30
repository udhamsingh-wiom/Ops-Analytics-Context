-- [01] inventory_model / Device funnel KPIs — standalone runnable (base snapshot + KPI layer)
-- Device inventory funnel (Summary_v2) — device-level snapshot as of a point in time.
-- One row per finance-invoice device (same grain as the Python left merge fn_x ⟕ df_tm).
-- LIVE: as_of = now in IST. For a month-end snapshot replace with e.g. '2026-10-01'::TIMESTAMP_NTZ
-- (the dashboard uses next_month_start_date, exclusive).
WITH params AS (
    SELECT CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::TIMESTAMP_NTZ AS as_of_date
),
u1 AS (
    SELECT DEVICE_ID, BUCKET, "DATE"
    FROM UNUSABLE_DEVICE_DATE, params
    WHERE BUCKET IN ('e_waste','traded','financial_written_off','ops_written_off','defective')
      AND "DATE" < as_of_date
    UNION ALL
    SELECT DEVICE_ID, 'obd', DATE '2001-01-01' FROM OLD_BUSINESS_DEVICES
    UNION ALL
    SELECT DEVICE_ID, 'retired', DATE '2001-01-01' FROM RETIRED_DEVICES WHERE IS_RETIRED = 1
    UNION ALL
    SELECT UPPER(TRIM(old_device_id)), 'rma_duplicate', "DATE" FROM RMA_DUPLICATE_DEVICES, params
    WHERE "DATE" < as_of_date
),
u_ranked AS (
    SELECT UPPER(TRIM(DEVICE_ID)) AS device_id,
           MIN(prio) AS bucket_rank,
           MIN(CASE WHEN BUCKET <> 'financial_written_off' THEN prio END) AS sub_bucket_rank
    FROM (
        SELECT DEVICE_ID, BUCKET,
               CASE BUCKET WHEN 'financial_written_off' THEN 1 WHEN 'traded' THEN 2 WHEN 'e_waste' THEN 3
                           WHEN 'rma_duplicate' THEN 4 WHEN 'ops_written_off' THEN 5 WHEN 'retired' THEN 6
                           WHEN 'obd' THEN 7 WHEN 'defective' THEN 8 END AS prio
        FROM u1
    )
    GROUP BY 1
),
u AS (
    SELECT device_id,
        CASE bucket_rank WHEN 1 THEN 'financial_written_off' WHEN 2 THEN 'traded' WHEN 3 THEN 'e_waste'
             WHEN 4 THEN 'rma_duplicate' WHEN 5 THEN 'ops_written_off' WHEN 6 THEN 'retired'
             WHEN 7 THEN 'obd' WHEN 8 THEN 'defective' END AS unusable_bucket,
        CASE WHEN bucket_rank = 1 THEN
            CASE sub_bucket_rank WHEN 2 THEN 'traded' WHEN 3 THEN 'e_waste' WHEN 4 THEN 'rma_duplicate'
                 WHEN 5 THEN 'ops_written_off' WHEN 6 THEN 'retired' WHEN 7 THEN 'obd' WHEN 8 THEN 'defective' END
        END AS unusable_sub_bucket
    FROM u_ranked
),
t AS (
    SELECT UPPER(TRIM(td.DEVICE_ID)) AS device_id,
        td.MAC AS mac_id, td.LCO_ACCOUNT_ID, td.USER_ACCOUNT_ID, td.csp_id,
        td.CONNECTION_ID, td.STATUS, td."SOURCE", td.CARRY_FEE_ACTIVE,
        IFF(td.STATUS IN ('WRITTEN_OFF','LOST','SALE_TO_PARTNER'),
            LAG(IFF(td.STATUS IN ('WRITTEN_OFF','LOST','SALE_TO_PARTNER') AND "SOURCE" = 2, NULL, td.id)) IGNORE NULLS
                OVER (PARTITION BY UPPER(TRIM(td.DEVICE_ID)) ORDER BY td.id),
            NULL) AS prev_ok_id
    FROM T_DEVICE_AUDIT td, params
    WHERE td.MODIFIED_TIME + INTERVAL '330 minutes' < as_of_date
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(td.DEVICE_ID)) ORDER BY td.id DESC) = 1
),
pnm AS (
    SELECT im.DEVICE_ID
    FROM INVENTORY_MODEL im
    JOIN (SELECT mac_id, device_id FROM INVENTORY_MODEL WHERE DEVICE_ID LIKE 'PNM%') t1
      ON t1.DEVICE_ID <> im.DEVICE_ID AND t1.mac_id = im.MAC_ID
),
fd AS (
    SELECT UPPER(TRIM(pidi.SERIALNO)) AS device_id, pidi.LOCATIONCODE, pidi.NO2
    FROM PYROPS_INBOUND_DATA__INWARD pidi
    LEFT JOIN pnm ON UPPER(TRIM(pnm.DEVICE_ID)) = UPPER(TRIM(pidi.SERIALNO))
    LEFT JOIN t ON t.DEVICE_ID = UPPER(TRIM(pidi.SERIALNO))
    CROSS JOIN params
    WHERE DATE(pidi.GRNREGISTEREDDATE) < as_of_date
      AND NO2 IN ('ONT','Router')
      AND DESCRIPTION2 = 'Normal BAU'
      AND pnm.DEVICE_ID IS NULL
      AND t.device_id IS NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(pidi.SERIALNO)) ORDER BY pidi.GRNREGISTEREDDATE DESC) = 1
),
cps_partners AS (
    SELECT DISTINCT ca.PARTNER_ID
    FROM CSP_GATEWAY_SERVICE_CSP_GATEWAY_SERVICE.CSP_ACCOUNT ca WHERE ca._FIVETRAN_ACTIVE
),
tt AS (
    SELECT t.device_id,
        CASE WHEN TRY_CAST(t.device_id AS INTEGER) > 9999 THEN 'Router'
             WHEN TRY_CAST(t.device_id AS INTEGER) IS NOT NULL THEN 'Invalid'
             WHEN t.device_id ILIKE 'sy%' OR t.device_id ILIKE 'gx%' THEN 'ONT'
             WHEN t.device_id ILIKE 'pnm%' THEN 'PNM'
             ELSE 'Invalid' END AS device_type,
        t.LCO_ACCOUNT_ID, t.USER_ACCOUNT_ID, t.CONNECTION_ID, t.CARRY_FEE_ACTIVE, t.csp_id,
        s.status1,
        CASE WHEN COALESCE(u.unusable_bucket,u3.unusable_bucket) IN ('financial_written_off','traded','e_waste') THEN COALESCE(u.unusable_bucket,u3.unusable_bucket)
             WHEN s.status1 = 'WRITTEN_OFF' THEN 'ops_written_off_system'
             ELSE COALESCE(u.unusable_bucket,u3.unusable_bucket) END AS unusable_bucket,
        CASE WHEN COALESCE(u.unusable_sub_bucket,u3.unusable_sub_bucket) IN ('traded','e_waste') THEN COALESCE(u.unusable_sub_bucket,u3.unusable_sub_bucket)
             WHEN s.status1 = 'WRITTEN_OFF' THEN 'ops_written_off_system'
             ELSE COALESCE(u.unusable_sub_bucket,u3.unusable_sub_bucket) END AS unusable_sub_bucket,
        CASE WHEN t.LCO_ACCOUNT_ID IS NULL AND t.source <> 2 THEN 'wiom'
             WHEN s.status1 IN ('RETURNED','PENDING_CSP_RECEIPT') THEN 'wiom'
             WHEN s.status1 IN ('CUSTODIED','IDLE','RETRIEVAL_PENDING') THEN 'partner'
             WHEN s.status1 IN ('CUSTOMER_RECOVERY_PENDING','DEPLOYED') THEN 'customer'
             WHEN s.status1 IN ('WRITTEN_OFF','LOST') AND pv.id IS NOT NULL THEN
                  CASE WHEN pv.LCO_ACCOUNT_ID IS NULL AND t.source <> 2 THEN 'wiom'
                       WHEN pv.STATUS IN ('RETURNED','IN_WAREHOUSE','PENDING_CSP_RECEIPT','IN_TRANSIT') THEN 'wiom'
                       WHEN pv.STATUS IN ('CUSTODIED','IDLE','RETRIEVAL_PENDING') THEN 'partner'
                       WHEN pv.STATUS IN ('CUSTOMER_RECOVERY_PENDING','TO_BE_PICKED_UP','DEPLOYED','INSTALLED') THEN 'customer'
                       WHEN pv.USER_ACCOUNT_ID IS NOT NULL THEN 'customer'
                       WHEN pv.LCO_ACCOUNT_ID IS NOT NULL THEN 'partner' END
             WHEN s.status1 IN ('WRITTEN_OFF','LOST') AND t.USER_ACCOUNT_ID IS NOT NULL THEN 'customer'
             WHEN s.status1 IN ('WRITTEN_OFF','LOST') AND t.USER_ACCOUNT_ID IS NULL THEN 'partner'
             WHEN t.USER_ACCOUNT_ID IS NOT NULL THEN 'customer'
             WHEN t.LCO_ACCOUNT_ID IS NOT NULL THEN 'partner' END AS location,
        CASE WHEN cp.PARTNER_ID IS NOT NULL THEN 'migrated_csp' WHEN t.LCO_ACCOUNT_ID IS NOT NULL THEN 'old_csp' END AS csp_type
    FROM t
    LEFT JOIN u ON t.device_id = u.device_id
    LEFT JOIN u u3 ON t.mac_id = u3.device_id
    LEFT JOIN cps_partners cp ON t.LCO_ACCOUNT_ID = cp.PARTNER_ID
    LEFT JOIN T_DEVICE_AUDIT pv ON pv.id = t.prev_ok_id
    CROSS JOIN LATERAL (
        SELECT CASE t.status WHEN 'SALE_TO_PARTNER' THEN 'WRITTEN_OFF' WHEN 'IN_WAREHOUSE' THEN 'RETURNED'
                    WHEN 'INSTALLED' THEN 'DEPLOYED' WHEN 'TO_BE_PICKED_UP' THEN 'CUSTOMER_RECOVERY_PENDING'
                    WHEN 'IN_TRANSIT' THEN 'PENDING_CSP_RECEIPT' ELSE t.status END AS status1
    ) s
),
trums AS (
    SELECT twc.ACCOUNT_ID, twc.NASID,
        MAX(trum.OTP_EXPIRY_TIME + INTERVAL '330 minutes') AS last_expiry,
        MAX(trum.OTP_EXPIRY_TIME + INTERVAL '330 minutes' + INTERVAL '15 days') AS churn_date
    FROM T_ROUTER_USER_MAPPING trum
    JOIN T_WG_CUSTOMER twc ON trum.ROUTER_NAS_ID = twc.NASID
    CROSS JOIN params
    WHERE OTP = 'DONE' AND DEVICE_LIMIT = 10
      AND trum.CREATED_ON + INTERVAL '330 minutes' < as_of_date
    GROUP BY 1,2
),
trumss AS (
    SELECT ACCOUNT_ID,
        IFF(last_expiry >= (SELECT as_of_date FROM params), 1, 0) AS is_paying,
        IFF(churn_date  >= (SELECT as_of_date FROM params), 1, 0) AS is_active,
        -- ageing in months since churn_date (= last expiry + 15d; was 25d in the sheet): 0-1 / 1-3 / 3-6 / 6-12 / 12-100.
        -- Reconstructed: the pasted script uses Active/0-6/6-12/12+ buckets, but agg_raw holds these;
        -- this version reproduces the Aug'26 Router churn ageing exactly (ONT within ±8).
        CASE WHEN DATEDIFF('day', churn_date, (SELECT as_of_date FROM params)) <= 30  THEN '0-1'
             WHEN DATEDIFF('day', churn_date, (SELECT as_of_date FROM params)) <= 90  THEN '1-3'
             WHEN DATEDIFF('day', churn_date, (SELECT as_of_date FROM params)) <= 180 THEN '3-6'
             WHEN DATEDIFF('day', churn_date, (SELECT as_of_date FROM params)) <= 360 THEN '6-12'
             WHEN churn_date IS NOT NULL THEN '12-100' END AS last_recharge_bucket,
        last_expiry, churn_date, NASID
    FROM trums
),
area_map AS (
    SELECT a.device_id,
        CASE WHEN hb.MIS_CITY = 'Delhi' OR hb.MIS_CITY IS NULL THEN 'Delhi' ELSE 'Bharat' END AS area
    FROM (
        SELECT UPPER(TRIM(tda.DEVICE_ID)) AS device_id, MAX_BY(tda.LCO_ACCOUNT_ID, tda.id) AS LCO_ACCOUNT_ID
        FROM T_DEVICE_AUDIT tda, params
        WHERE tda.LCO_ACCOUNT_ID IS NOT NULL
          AND tda.MODIFIED_TIME + INTERVAL '330 minutes' < as_of_date
        GROUP BY 1
    ) a
    LEFT JOIN HIERARCHY_BASE hb ON a.LCO_ACCOUNT_ID = hb.PARTNER_ACCOUNT_ID AND hb.DEDUP_FLAG = 1
),
ff AS (
    SELECT UPPER(TRIM(tt.device_id)) AS device_id, tt.device_type, 'ssot' AS inv_type,
        tt.location, tt.unusable_bucket, tt.unusable_sub_bucket, tt.status1,
        COALESCE(a2.area, CASE WHEN hb.PARTNER_ACCOUNT_ID IS NOT NULL AND (hb.MIS_CITY = 'Delhi' OR hb.MIS_CITY IS NULL) THEN 'Delhi'
                               WHEN hb.PARTNER_ACCOUNT_ID IS NOT NULL THEN 'Bharat' END, 'Delhi') AS area,
        CASE WHEN csp_type IS NULL AND cp.partner_id IS NOT NULL AND tt.LCO_ACCOUNT_ID IS NULL THEN 'old_csp' ELSE csp_type END AS csp_type,
        CASE WHEN tt.location = 'customer' THEN COALESCE(trumss.is_paying,0) ELSE 0 END AS is_paying,
        CASE WHEN tt.location = 'customer' THEN COALESCE(trumss.is_active,0) ELSE 0 END AS is_active,
        CASE WHEN tt.location = 'customer' THEN trumss.last_recharge_bucket END AS last_recharge_bucket,
        IFF(CARRY_FEE_ACTIVE, 1, 0) AS is_carry_fee_active
    FROM tt
    LEFT JOIN trumss ON trumss.account_id = tt.USER_ACCOUNT_ID
    LEFT JOIN area_map a2 ON a2.device_id = tt.device_id
    LEFT JOIN (SELECT csp_id, MAX_BY(partner_id, updated_at) AS partner_id
               FROM CSP_GATEWAY_SERVICE_CSP_GATEWAY_SERVICE.CSP_ACCOUNT
               GROUP BY 1
               HAVING MAX(IFF(_fivetran_active, 1, 0)) = 0) cp ON cp.csp_id = tt.csp_id
    LEFT JOIN HIERARCHY_BASE hb ON cp.partner_id = hb.PARTNER_ACCOUNT_ID AND hb.DEDUP_FLAG = 1
    UNION ALL
    SELECT UPPER(TRIM(fd.device_id)), fd.NO2, 'fresh_grn', 'wiom', NULL, NULL, NULL,
        CASE WHEN fd.LOCATIONCODE = '001-SAKET' THEN 'Delhi' ELSE 'Bharat' END,
        NULL, 0, 0, NULL, 0
    FROM fd
),
-- finance invoice universe (Python: fn[invoice_date < i] LEFT MERGE df_tm ON device_id)
dev AS (
    SELECT fn.device_id,
           fn.is_in_finance_invoice_date,
           COALESCE(NULLIF(fn.device_type_1, ''), ff.device_type)                    AS device_type,
           IFF(COALESCE(NULLIF(fn.device_type_1, ''), ff.device_type) IN ('ONT','PNM'), 'ONT', 'Router') AS device_group,
           ff.inv_type, ff.location, ff.unusable_bucket, ff.unusable_sub_bucket, ff.status1, ff.area,
           COALESCE(ff.is_paying, 0) AS is_paying, COALESCE(ff.is_active, 0) AS is_active,
           ff.csp_type, ff.last_recharge_bucket, COALESCE(ff.is_carry_fee_active, 0) AS is_carry_fee_active
    FROM finance_device_invoice_v1 fn
    LEFT JOIN ff ON ff.device_id = fn.device_id
    CROSS JOIN params
    WHERE TO_DATE(fn.invoice_date) < params.as_of_date
)
-- ======================================================================================================
-- KPI layer: every 🔴 / 🟡 inventory_model metric (#1–#22) and every new funnel KPI (N1–N13) of
-- DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md, computed with the NEW rules (F1–F5) as of `as_of_date`.
-- Output: kpi_id | kpi_name | ont | router | total   (ratios in %, 1 decimal)
-- The aging metrics (#19–#21) reuse the unchanged anchor columns of the dbt INVENTORY_MODEL
-- (last_partner_received_at / last_installed_date / last_warehouse_received_at / first_grn_date /
-- first_dispatched_date) — only their usable / location filter changes.
-- ======================================================================================================
, grn_first AS (   -- #22: first Normal BAU supplier GRN per serial, both Pyrops copies, dated by GRN (fixes B1/B4/B8)
    SELECT sn, MIN(grn_ts) AS first_grn_ts FROM (
        SELECT UPPER(TRIM(serialno)) AS sn, TRY_TO_TIMESTAMP(grnregistereddate) AS grn_ts
        FROM prod_db.public.pyrops_inbound_data__inward
        WHERE description2 = 'Normal BAU' AND no2 IN ('ONT','Router')
        UNION ALL
        SELECT UPPER(TRIM(serialno)), grnregistereddate
        FROM prod_db.pyrops.pyrops_inbound_data_inward
        WHERE description_2 = 'Normal BAU' AND no_2 IN ('ONT','Router') AND NOT COALESCE(_fivetran_deleted, FALSE)
    ) WHERE sn IS NOT NULL AND grn_ts IS NOT NULL GROUP BY 1
),
k AS (
    SELECT d.*,
        COALESCE(d.unusable_bucket, '')     AS b,
        COALESCE(d.unusable_sub_bucket, '') AS sb,
        COALESCE(d.location, '')            AS loc,
        IFF(COALESCE(d.unusable_bucket,'') IN ('financial_written_off','rma_duplicate'), 0, 1) AS is_usable,
        CASE COALESCE(d.unusable_bucket,'') WHEN '' THEN 'no flag'
             WHEN 'ops_written_off' THEN 'legacy_ops_written_off'
             WHEN 'ops_written_off_system' THEN 'new_system_ops_written_off'
             ELSE d.unusable_bucket END       AS usable_flag,
        CASE WHEN COALESCE(d.location,'') IN ('wiom','') THEN 'Warehouse' WHEN d.location = 'partner' THEN 'CSP'
             WHEN d.is_active = 1 THEN 'Customer - Active' ELSE 'Customer - Churn' END AS loc_group,
        DATEADD('minute', 330, CURRENT_TIMESTAMP())::DATE AS snapshot_date,
        im.last_partner_received_at, im.last_installed_date, im.last_warehouse_received_at,
        im.first_grn_date AS dbt_first_grn_date, im.first_dispatched_date, im.total_installed_customers,
        g.first_grn_ts
    FROM dev d
    LEFT JOIN prod_db.dbt_inventory_request.inventory_model im ON im.device_id = d.device_id
    LEFT JOIN grn_first g ON g.sn = d.device_id
),
aging AS (
    SELECT k.*,
        CASE WHEN x <= 30 THEN '0-30 days' WHEN x <= 60 THEN '31-60 days' WHEN x <= 90 THEN '61-90 days' ELSE '90+ days' END AS age_bucket
    FROM (SELECT k.*,
                 CASE loc_group WHEN 'CSP' THEN DATEDIFF('day', last_partner_received_at, snapshot_date)
                                WHEN 'Warehouse' THEN DATEDIFF('day', COALESCE(last_warehouse_received_at, IFF(first_dispatched_date IS NULL, COALESCE(first_grn_ts, dbt_first_grn_date), NULL)), snapshot_date)
                                ELSE DATEDIFF('day', last_installed_date, snapshot_date) END AS x
          FROM k) k
),
c AS (   -- one row per KPI: numerator per device group
    SELECT '#1'  AS kpi_id, 'total_devices (finance-invoice universe)'       AS kpi_name, device_group, COUNT(*) AS v FROM k GROUP BY ALL
    UNION ALL SELECT 'N1',  'Finance devices',                               device_group, COUNT_IF(is_in_finance_invoice_date = 'finance') FROM k GROUP BY ALL
    UNION ALL SELECT 'N2',  'System devices',                                device_group, COUNT(*) FROM k GROUP BY ALL
    UNION ALL SELECT '#2',  'usable_devices',                                device_group, SUM(is_usable) FROM k GROUP BY ALL
    UNION ALL SELECT '#3',  'unusable_devices (fwo + rma_duplicate)',        device_group, COUNT_IF(is_usable = 0) FROM k GROUP BY ALL
    UNION ALL SELECT '#4/N3','financial_written_off (top bucket)',           device_group, COUNT_IF(b = 'financial_written_off') FROM k GROUP BY ALL
    UNION ALL SELECT 'N5',  'rma_duplicate (top bucket)',                    device_group, COUNT_IF(b = 'rma_duplicate') FROM k GROUP BY ALL
    UNION ALL SELECT 'N4',  'fwo sub-bucket: ' || IFF(sb IN ('traded','e_waste','ops_written_off','ops_written_off_system'), sb, 'other'), device_group,
                            COUNT(*) FROM k WHERE b = 'financial_written_off' GROUP BY ALL
    UNION ALL SELECT '#5',  'traded: usable flag',                           device_group, COUNT_IF(b = 'traded') FROM k GROUP BY ALL
    UNION ALL SELECT '#5',  'traded: under fwo',                             device_group, COUNT_IF(b = 'financial_written_off' AND sb = 'traded') FROM k GROUP BY ALL
    UNION ALL SELECT '#6',  'e_waste: usable flag',                          device_group, COUNT_IF(b = 'e_waste') FROM k GROUP BY ALL
    UNION ALL SELECT '#6',  'e_waste: under fwo',                            device_group, COUNT_IF(b = 'financial_written_off' AND sb = 'e_waste') FROM k GROUP BY ALL
    UNION ALL SELECT '#7',  'legacy_ops_written_off: usable flag',           device_group, COUNT_IF(b = 'ops_written_off') FROM k GROUP BY ALL
    UNION ALL SELECT '#7',  'new_system_ops_written_off: usable flag',       device_group, COUNT_IF(b = 'ops_written_off_system') FROM k GROUP BY ALL
    UNION ALL SELECT '#7',  'legacy_ops_written_off: under fwo',             device_group, COUNT_IF(b = 'financial_written_off' AND sb = 'ops_written_off') FROM k GROUP BY ALL
    UNION ALL SELECT '#7',  'new_system_ops_written_off: under fwo',         device_group, COUNT_IF(b = 'financial_written_off' AND sb = 'ops_written_off_system') FROM k GROUP BY ALL
    UNION ALL SELECT '#8',  'obd: usable flag',                              device_group, COUNT_IF(b = 'obd') FROM k GROUP BY ALL
    UNION ALL SELECT '#9',  'retired: usable flag',                          device_group, COUNT_IF(b = 'retired') FROM k GROUP BY ALL
    UNION ALL SELECT 'N6',  'Usable - ' || usable_flag,                      device_group, COUNT(*) FROM k WHERE is_usable = 1 GROUP BY ALL
    UNION ALL SELECT 'N7',  'Usable at ' || loc_group,                       device_group, COUNT(*) FROM k WHERE is_usable = 1 GROUP BY ALL
    UNION ALL SELECT 'N8',  loc_group || ' x ' || usable_flag,               device_group, COUNT(*) FROM k WHERE is_usable = 1 GROUP BY ALL
    UNION ALL SELECT '#10', 'earning_devices (usable, customer, expiry >= as_of)', device_group, COUNT_IF(is_usable = 1 AND loc = 'customer' AND is_paying = 1) FROM k GROUP BY ALL
    UNION ALL SELECT '#11', 'customer_active_devices (usable, customer, expiry + 15d >= as_of)', device_group, COUNT_IF(is_usable = 1 AND loc = 'customer' AND is_active = 1) FROM k GROUP BY ALL
    UNION ALL SELECT '#12', 'active_vs_churned: ' || IFF(is_active = 1, 'Active', 'Churned'), device_group, COUNT(*) FROM k WHERE is_usable = 1 AND loc = 'customer' GROUP BY ALL
    UNION ALL SELECT '#13', 'non_earning_devices',                           device_group, COUNT_IF(is_usable = 1 AND NOT (loc = 'customer' AND is_paying = 1)) FROM k GROUP BY ALL
    UNION ALL SELECT '#16', 'partner_deployed_devices (usable, customer, DEPLOYED / CUSTOMER_RECOVERY_PENDING)', device_group,
                            COUNT_IF(is_usable = 1 AND loc = 'customer' AND status1 IN ('DEPLOYED','CUSTOMER_RECOVERY_PENDING')) FROM k GROUP BY ALL
    UNION ALL SELECT '#17', 'partner_pool_devices (usable, partner or customer)', device_group, COUNT_IF(is_usable = 1 AND loc IN ('partner','customer')) FROM k GROUP BY ALL
    UNION ALL SELECT '#19', 'partner_device_aging ' || age_bucket,          device_group, COUNT(*) FROM aging WHERE is_usable = 1 AND loc = 'partner' AND status1 = 'IDLE' GROUP BY ALL
    UNION ALL SELECT '#20', 'warehouse_device_aging ' || age_bucket,        device_group, COUNT(*) FROM aging WHERE is_usable = 1 AND loc_group = 'Warehouse' GROUP BY ALL
    UNION ALL SELECT '#21', 'customer_device_aging ' || age_bucket,         device_group, COUNT(*) FROM aging WHERE is_usable = 1 AND loc = 'customer' GROUP BY ALL
    UNION ALL SELECT '#22', 'fresh_grn_devices (Normal BAU, both copies, GRN date)', device_group,
                            COUNT_IF(first_grn_ts IS NOT NULL AND (first_grn_ts <= first_dispatched_date OR first_dispatched_date IS NULL)) FROM k GROUP BY ALL
    UNION ALL SELECT 'N9',  'CSP - ' || COALESCE(csp_type, 'Unspecified CSP'), device_group, COUNT(*) FROM k WHERE is_usable = 1 AND loc = 'partner' GROUP BY ALL
    UNION ALL SELECT 'N10', 'CSP carry fee applicable',                      device_group, COUNT_IF(is_usable = 1 AND loc = 'partner' AND is_carry_fee_active = 1) FROM k GROUP BY ALL
    UNION ALL SELECT 'N11', IFF(is_active = 1, 'Active CX - ', 'Churned CX - ') || COALESCE(csp_type, 'Unspecified CSP'), device_group, COUNT(*) FROM k WHERE is_usable = 1 AND loc = 'customer' GROUP BY ALL
    UNION ALL SELECT 'N12', 'Customer churn age ' || COALESCE(last_recharge_bucket, 'blank'), device_group, COUNT(*) FROM k WHERE is_usable = 1 AND loc = 'customer' AND is_active = 0 GROUP BY ALL
    UNION ALL SELECT 'N13', 'New-system ops WO churn age ' || COALESCE(last_recharge_bucket, 'blank'), device_group, COUNT(*) FROM k WHERE b = 'ops_written_off_system' AND loc = 'customer' AND is_active = 0 GROUP BY ALL
),
cnt AS (
    SELECT kpi_id, kpi_name, SUM(IFF(device_group = 'ONT', v, 0)) AS ont, SUM(IFF(device_group = 'Router', v, 0)) AS router, SUM(v) AS total
    FROM c GROUP BY 1, 2
),
ratio AS (   -- #14, #15, #18 (ratios of the counts above, in %)
    SELECT r.kpi_id, r.kpi_name,
           ROUND(100 * n.ont / NULLIF(d.ont, 0), 1), ROUND(100 * n.router / NULLIF(d.router, 0), 1), ROUND(100 * n.total / NULLIF(d.total, 0), 1)
    FROM (SELECT '#14' AS kpi_id, 'device_utilization_rate % (active ÷ usable)' AS kpi_name, '#11' AS num_id, '#2' AS den_id
          UNION ALL SELECT '#15', 'earning_device_percentage % (earning ÷ usable)', '#10', '#2'
          UNION ALL SELECT '#18', 'partner_device_efficiency % (deployed ÷ pool)', '#16', '#17') r
    JOIN cnt n ON n.kpi_id = r.num_id
    JOIN cnt d ON d.kpi_id = r.den_id
)
SELECT * FROM cnt
UNION ALL SELECT * FROM ratio
ORDER BY 1, 2
