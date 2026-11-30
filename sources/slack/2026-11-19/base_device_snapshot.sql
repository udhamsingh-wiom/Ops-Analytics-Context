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
        tt.location, tt.unusable_bucket, tt.unusable_sub_bucket,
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
    SELECT UPPER(TRIM(fd.device_id)), fd.NO2, 'fresh_grn', 'wiom', NULL, NULL,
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
           ff.inv_type, ff.location, ff.unusable_bucket, ff.unusable_sub_bucket, ff.area,
           COALESCE(ff.is_paying, 0) AS is_paying, COALESCE(ff.is_active, 0) AS is_active,
           ff.csp_type, ff.last_recharge_bucket, COALESCE(ff.is_carry_fee_active, 0) AS is_carry_fee_active
    FROM finance_device_invoice_v1 fn
    LEFT JOIN ff ON ff.device_id = fn.device_id
    CROSS JOIN params
    WHERE TO_DATE(fn.invoice_date) < params.as_of_date
)
