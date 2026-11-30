-- ======================================================================================================
-- [03] Device state movement — 🔴 changed #41, #42, #43 and 🆕 new M1–M19
--      (DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md §2.3 and §4.2; target dbt model: fct_device_state_movement)
-- Standalone, Snowflake PROD_DB. Window = month-to-date IST (edit `params` for a full month).
-- Rules: unusable = financial_written_off + rma_duplicate only (others usable, shown as usable_flag);
--        active = last recharge expiry + 15 days (account-based); location from audit status.
-- Output: kpi_id | kpi_name | total | ont | router   (ONT = ONT+PNM, Router = Router+Invalid+blank)
-- Part 1 is movement_base.sql verbatim (CTE chain ending in `raw`); part 2 is the KPI layer.
-- ======================================================================================================
-- Movement Overview V1 — device-level movement rows (the `raw` tab), as a CTE chain ending in `raw`.
-- Same logic as the Python movement script (v10). Only the params are changed:
--   LIVE: month-to-date, month_start = 1st of the current IST month, month_end = today (IST).
--   CLOSING is therefore the state at the start of tomorrow (today's audit rows included).
--   For a full month replace with e.g. '2026-10-01'::DATE / '2026-10-31'::DATE.
-- Rules changed vs the sheet's script: unusable = financial_written_off + rma_duplicate only (all other
--   buckets stay usable, reported via usable_flag); active = last expiry + 15 days (was 25).
WITH params AS (
    SELECT DATE_TRUNC('month', CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE) AS month_start_date,
           CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE                     AS month_end_date
),
days AS (
    SELECT as_of_date
    FROM (
        SELECT DATEADD(day, ROW_NUMBER() OVER (ORDER BY SEQ4()) - 1, p.month_start_date) AS as_of_date,
               p.month_end_date
        FROM TABLE(GENERATOR(ROWCOUNT => 400)) g
        CROSS JOIN params p
    )
    WHERE as_of_date <= DATEADD(day, 1, month_end_date)
),
audit_vis AS (
    SELECT UPPER(TRIM(td.DEVICE_ID)) AS device_id,
           DATEADD(day, 1, CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::DATE) AS visible_from,
           MAX(td.id) AS max_id
    FROM T_DEVICE_AUDIT td
    CROSS JOIN params p
    WHERE CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::DATE <= p.month_end_date
    GROUP BY 1, 2
),
audit_first AS (
    SELECT device_id, MIN(visible_from) AS first_visible_from FROM audit_vis GROUP BY 1
),
audit_int AS (
    SELECT av.device_id, av.visible_from,
           LEAD(av.visible_from) OVER (PARTITION BY av.device_id ORDER BY av.visible_from) AS visible_to,
           MAX(av.max_id) OVER (PARTITION BY av.device_id ORDER BY av.visible_from
                                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cur_id
    FROM audit_vis av
    CROSS JOIN params p
    QUALIFY COALESCE(visible_to, '9999-12-31'::DATE) > p.month_start_date
),
wo_prev AS (
    SELECT h.id,
           CASE WHEN pv.LCO_ACCOUNT_ID IS NULL AND h.source <> 2 THEN 'wiom'
                WHEN pv.STATUS IN ('RETURNED','IN_WAREHOUSE','PENDING_CSP_RECEIPT','IN_TRANSIT') THEN 'wiom'
                WHEN pv.STATUS IN ('CUSTODIED','IDLE','RETRIEVAL_PENDING') THEN 'partner'
                WHEN pv.STATUS IN ('CUSTOMER_RECOVERY_PENDING','TO_BE_PICKED_UP','DEPLOYED','INSTALLED') THEN 'customer'
                WHEN pv.USER_ACCOUNT_ID IS NOT NULL THEN 'customer'
                WHEN pv.LCO_ACCOUNT_ID IS NOT NULL THEN 'partner' END AS prev_ok_location
    FROM (
        SELECT td.id, td.STATUS, td."SOURCE" AS source,
               LAG(IFF(td.STATUS IN ('WRITTEN_OFF','LOST','SALE_TO_PARTNER') AND td."SOURCE" = 2, NULL, td.id)) IGNORE NULLS
                   OVER (PARTITION BY UPPER(TRIM(td.DEVICE_ID)) ORDER BY td.id) AS prev_ok_id
        FROM T_DEVICE_AUDIT td
        CROSS JOIN params p
        WHERE CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::DATE <= p.month_end_date
          AND UPPER(TRIM(td.DEVICE_ID)) IN (SELECT UPPER(TRIM(DEVICE_ID)) FROM T_DEVICE_AUDIT
                                            WHERE STATUS IN ('WRITTEN_OFF','LOST','SALE_TO_PARTNER'))
    ) h
    JOIN T_DEVICE_AUDIT pv ON pv.id = h.prev_ok_id
    WHERE h.STATUS IN ('WRITTEN_OFF','LOST','SALE_TO_PARTNER')
),
lco_vis AS (
    SELECT UPPER(TRIM(td.DEVICE_ID)) AS device_id,
           DATEADD(day, 1, CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::DATE) AS visible_from,
           MAX(td.id) AS max_lco_id,
           MAX_BY(td.LCO_ACCOUNT_ID, td.id) AS lco_at_max
    FROM T_DEVICE_AUDIT td
    CROSS JOIN params p
    WHERE td.LCO_ACCOUNT_ID IS NOT NULL
      AND CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::DATE <= p.month_end_date
    GROUP BY 1, 2
),
lco_int AS (
    SELECT lv.device_id, lv.visible_from,
           LEAD(lv.visible_from) OVER (PARTITION BY lv.device_id ORDER BY lv.visible_from) AS visible_to,
           MAX(lv.max_lco_id) OVER (PARTITION BY lv.device_id ORDER BY lv.visible_from
                                    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cur_lco_id
    FROM lco_vis lv
    CROSS JOIN params p
    QUALIFY COALESCE(visible_to, '9999-12-31'::DATE) > p.month_start_date
),
lco_map AS (
    SELECT li.device_id, li.visible_from, li.visible_to, lv.lco_at_max AS area_lco_account_id
    FROM lco_int li
    JOIN lco_vis lv ON lv.device_id = li.device_id AND lv.max_lco_id = li.cur_lco_id
),
hb_area AS (
    SELECT PARTNER_ACCOUNT_ID, MIS_CITY FROM HIERARCHY_BASE WHERE DEDUP_FLAG = 1
),
cps_partners AS (
    SELECT DISTINCT ca.PARTNER_ID
    FROM CSP_GATEWAY_SERVICE_CSP_GATEWAY_SERVICE.CSP_ACCOUNT ca
    WHERE ca._FIVETRAN_ACTIVE
),
t_daily AS (
    SELECT ai.device_id, d.as_of_date,
           TRUE AS is_snapshot, NULL::NUMBER AS event_id, NULL::TIMESTAMP_NTZ AS event_ts_ist,
           td.MAC AS mac_id, td.LCO_ACCOUNT_ID, td.USER_ACCOUNT_ID,
           td."SOURCE" AS source, td.CARRY_FEE_ACTIVE,
           wp.id IS NOT NULL AS has_prev_ok, wp.prev_ok_location,
           lm.area_lco_account_id,
           CASE td.STATUS
                WHEN 'SALE_TO_PARTNER' THEN 'WRITTEN_OFF'
                WHEN 'IN_WAREHOUSE'    THEN 'RETURNED'
                WHEN 'INSTALLED'       THEN 'DEPLOYED'
                WHEN 'TO_BE_PICKED_UP' THEN 'CUSTOMER_RECOVERY_PENDING'
                WHEN 'IN_TRANSIT'      THEN 'PENDING_CSP_RECEIPT'
                ELSE td.STATUS END AS status1
    FROM audit_int ai
    JOIN T_DEVICE_AUDIT td ON td.id = ai.cur_id
    LEFT JOIN wo_prev wp ON wp.id = td.id
    JOIN days d ON d.as_of_date >= ai.visible_from
               AND (ai.visible_to IS NULL OR d.as_of_date < ai.visible_to)
    LEFT JOIN lco_map lm ON lm.device_id = ai.device_id
                        AND d.as_of_date >= lm.visible_from
                        AND (lm.visible_to IS NULL OR d.as_of_date < lm.visible_to)
),
audit_prior AS (
    SELECT av.device_id, MAX(av.max_id) AS prior_max_id
    FROM audit_vis av
    CROSS JOIN params p
    WHERE av.visible_from <= p.month_start_date
    GROUP BY 1
),
audit_events AS (
    SELECT e.device_id, e.as_of_date, FALSE AS is_snapshot, e.id AS event_id, e.event_ts_ist,
           e.mac_id, e.LCO_ACCOUNT_ID, e.USER_ACCOUNT_ID, e.source, e.CARRY_FEE_ACTIVE,
           wp.id IS NOT NULL AS has_prev_ok, wp.prev_ok_location,
           COALESCE(e.LCO_ACCOUNT_ID, lm.area_lco_account_id) AS area_lco_account_id,
           e.status1
    FROM (
        SELECT UPPER(TRIM(td.DEVICE_ID)) AS device_id, td.id,
               CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::TIMESTAMP_NTZ AS event_ts_ist,
               DATEADD(day, 1, CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::DATE) AS as_of_date,
               td.MAC AS mac_id, td.LCO_ACCOUNT_ID, td.USER_ACCOUNT_ID,
               td."SOURCE" AS source, td.CARRY_FEE_ACTIVE,
               CASE td.STATUS
                    WHEN 'SALE_TO_PARTNER' THEN 'WRITTEN_OFF'
                    WHEN 'IN_WAREHOUSE'    THEN 'RETURNED'
                    WHEN 'INSTALLED'       THEN 'DEPLOYED'
                    WHEN 'TO_BE_PICKED_UP' THEN 'CUSTOMER_RECOVERY_PENDING'
                    WHEN 'IN_TRANSIT'      THEN 'PENDING_CSP_RECEIPT'
                    ELSE td.STATUS END AS status1,
               MAX(td.id) OVER (PARTITION BY UPPER(TRIM(td.DEVICE_ID))
                                ORDER BY CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::DATE, td.id
                                ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prev_max_in_month
        FROM T_DEVICE_AUDIT td
        CROSS JOIN params p
        WHERE CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME)::DATE BETWEEN p.month_start_date AND p.month_end_date
    ) e
    LEFT JOIN audit_prior ap ON ap.device_id = e.device_id
    LEFT JOIN wo_prev wp ON wp.id = e.id
    LEFT JOIN lco_map lm ON lm.device_id = e.device_id
                        AND DATEADD(day, -1, e.as_of_date) >= lm.visible_from
                        AND (lm.visible_to IS NULL OR DATEADD(day, -1, e.as_of_date) < lm.visible_to)
    WHERE e.id > GREATEST(COALESCE(ap.prior_max_id, 0), COALESCE(e.prev_max_in_month, 0))
),
t_all AS (
    SELECT device_id, as_of_date, is_snapshot, event_id, event_ts_ist, mac_id, LCO_ACCOUNT_ID, USER_ACCOUNT_ID,
           source, CARRY_FEE_ACTIVE, has_prev_ok, prev_ok_location, area_lco_account_id, status1
    FROM t_daily
    UNION ALL
    SELECT device_id, as_of_date, is_snapshot, event_id, event_ts_ist, mac_id, LCO_ACCOUNT_ID, USER_ACCOUNT_ID,
           source, CARRY_FEE_ACTIVE, has_prev_ok, prev_ok_location, area_lco_account_id, status1
    FROM audit_events
),
u_src AS (
    SELECT UPPER(TRIM(DEVICE_ID)) AS key_id, BUCKET AS bucket, DATEADD(day, 1, "DATE") AS visible_from
    FROM UNUSABLE_DEVICE_DATE
    WHERE BUCKET IN ('e_waste','traded','financial_written_off','ops_written_off','defective')
    UNION ALL
    SELECT UPPER(TRIM(DEVICE_ID)), 'obd', DATE '2001-01-02' FROM OLD_BUSINESS_DEVICES
    UNION ALL
    SELECT UPPER(TRIM(DEVICE_ID)), 'retired', DATE '2001-01-02' FROM RETIRED_DEVICES WHERE IS_RETIRED = 1
    UNION ALL
    SELECT UPPER(TRIM(OLD_DEVICE_ID)), 'rma_duplicate', DATEADD(day, 1, TRY_TO_DATE("DATE")) FROM RMA_DUPLICATE_DEVICES
),
u_pts AS (
    SELECT key_id, visible_from,
           MIN(prio) AS day_rank,
           MIN(IFF(bucket <> 'financial_written_off', prio, NULL)) AS day_sub_rank
    FROM (
        SELECT us.key_id, us.bucket, us.visible_from,
               CASE us.bucket
                    WHEN 'financial_written_off' THEN 1 WHEN 'traded' THEN 2 WHEN 'e_waste' THEN 3
                    WHEN 'rma_duplicate' THEN 4 WHEN 'ops_written_off' THEN 5 WHEN 'retired' THEN 6
                    WHEN 'obd' THEN 7 WHEN 'defective' THEN 8 END AS prio
        FROM u_src us
        CROSS JOIN params p
        WHERE us.visible_from <= DATEADD(day, 1, p.month_end_date)
    )
    GROUP BY 1, 2
),
u_int AS (
    SELECT up.key_id, up.visible_from,
           LEAD(up.visible_from) OVER (PARTITION BY up.key_id ORDER BY up.visible_from) AS visible_to,
           MIN(up.day_rank)     OVER (PARTITION BY up.key_id ORDER BY up.visible_from
                                      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS bucket_rank,
           MIN(up.day_sub_rank) OVER (PARTITION BY up.key_id ORDER BY up.visible_from
                                      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS sub_bucket_rank
    FROM u_pts up
    CROSS JOIN params p
    QUALIFY COALESCE(visible_to, '9999-12-31'::DATE) > p.month_start_date
),
u AS (
    SELECT key_id, visible_from, visible_to,
           CASE bucket_rank WHEN 1 THEN 'financial_written_off' WHEN 2 THEN 'traded' WHEN 3 THEN 'e_waste'
                WHEN 4 THEN 'rma_duplicate' WHEN 5 THEN 'ops_written_off' WHEN 6 THEN 'retired'
                WHEN 7 THEN 'obd' WHEN 8 THEN 'defective' END AS unusable_bucket,
           CASE WHEN bucket_rank = 1 THEN
                CASE sub_bucket_rank WHEN 2 THEN 'traded' WHEN 3 THEN 'e_waste' WHEN 4 THEN 'rma_duplicate'
                     WHEN 5 THEN 'ops_written_off' WHEN 6 THEN 'retired' WHEN 7 THEN 'obd' WHEN 8 THEN 'defective' END
           END AS unusable_sub_bucket
    FROM u_int
),
trum_vis AS (
    SELECT twc.ACCOUNT_ID,
           DATEADD(day, 1, (trum.CREATED_ON + INTERVAL '330 minutes')::DATE) AS visible_from,
           MAX(trum.OTP_EXPIRY_TIME + INTERVAL '330 minutes') AS max_expiry
    FROM T_ROUTER_USER_MAPPING trum
    JOIN T_WG_CUSTOMER twc ON trum.ROUTER_NAS_ID = twc.NASID
    CROSS JOIN params p
    WHERE trum.OTP = 'DONE'
      AND trum.DEVICE_LIMIT = 10
      AND (trum.CREATED_ON + INTERVAL '330 minutes')::DATE <= p.month_end_date
    GROUP BY 1, 2
),
trum_int AS (
    SELECT tv.ACCOUNT_ID, tv.visible_from,
           LEAD(tv.visible_from) OVER (PARTITION BY tv.ACCOUNT_ID ORDER BY tv.visible_from) AS visible_to,
           MAX(tv.max_expiry) OVER (PARTITION BY tv.ACCOUNT_ID ORDER BY tv.visible_from
                                    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS last_expiry
    FROM trum_vis tv
    CROSS JOIN params p
    QUALIFY COALESCE(visible_to, '9999-12-31'::DATE) > p.month_start_date
),
pnm AS (
    SELECT im.DEVICE_ID
    FROM INVENTORY_MODEL im
    JOIN (SELECT mac_id, device_id FROM INVENTORY_MODEL WHERE DEVICE_ID LIKE 'PNM%') t1
      ON t1.DEVICE_ID <> im.DEVICE_ID AND t1.mac_id = im.MAC_ID
),
grn_rows AS (
    SELECT UPPER(TRIM(pidi.SERIALNO)) AS device_id,
           DATEADD(day, 1, DATE(pidi.GRNREGISTEREDDATE)) AS visible_from,
           pidi.LOCATIONCODE, pidi.NO2
    FROM PYROPS_INBOUND_DATA__INWARD pidi
    LEFT JOIN pnm ON UPPER(TRIM(pnm.DEVICE_ID)) = UPPER(TRIM(pidi.SERIALNO))
    CROSS JOIN params p
    WHERE DATE(pidi.GRNREGISTEREDDATE) <= p.month_end_date
      AND pidi.NO2 IN ('ONT','Router')
      AND pidi.DESCRIPTION2 = 'Normal BAU'
      AND pnm.DEVICE_ID IS NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(pidi.SERIALNO)), DATE(pidi.GRNREGISTEREDDATE)
                               ORDER BY pidi.GRNREGISTEREDDATE DESC) = 1
),
grn_int AS (
    SELECT device_id, visible_from, LOCATIONCODE, NO2,
           LEAD(visible_from) OVER (PARTITION BY device_id ORDER BY visible_from) AS visible_to
    FROM grn_rows
),
grn_first AS (
    SELECT device_id, MIN(visible_from) AS visible_from FROM grn_rows GROUP BY 1
),
fd_int AS (
    SELECT g.device_id, g.visible_from, af.first_visible_from AS visible_to
    FROM grn_first g
    LEFT JOIN audit_first af ON af.device_id = g.device_id
    CROSS JOIN params p
    WHERE COALESCE(af.first_visible_from, '9999-12-31'::DATE) > p.month_start_date
),
inv AS (
    SELECT UPPER(TRIM(DEVICE_ID)) AS device_id,
           DATEADD(day, 1, MIN(TRY_TO_DATE(INVOICE_DATE))) AS visible_from
    FROM FINANCE_DEVICE_INVOICE_V1
    GROUP BY 1
),
inv_gap AS (
    SELECT i.device_id, i.visible_from,
           LEAST(COALESCE(af.first_visible_from, '9999-12-31'::DATE),
                 COALESCE(gf.visible_from,      '9999-12-31'::DATE)) AS visible_to
    FROM inv i
    LEFT JOIN audit_first af ON af.device_id = i.device_id
    LEFT JOIN grn_first   gf ON gf.device_id = i.device_id
),
swap_src AS (
    SELECT 'CSP_DEVICE_SWAP' AS swap_source, 1 AS swap_priority, ds.SWAP_ID AS swap_ref,
           UPPER(TRIM(ds.OLD_DEVICE_ID)) AS old_device_id,
           UPPER(TRIM(ds.NEW_DEVICE_ID)) AS new_device_id,
           CONVERT_TIMEZONE('Asia/Kolkata', COALESCE(ds.COMMITTED_AT, ds.CREATED_AT))::TIMESTAMP_NTZ AS swap_ts_ist
    FROM PROD_DB.CSP_ASSET_CUSTODY_SERVICE_CSP_ASSET_CUSTODY_SERVICE.DEVICE_SWAP ds
    WHERE ds._FIVETRAN_ACTIVE = TRUE
      AND ds.STATE = 'COMMITTED'
    UNION ALL
    SELECT 'DEVICE_SWAP_AUDIT', 2, dsa.ID::VARCHAR,
           UPPER(TRIM(dsa.FROM_DEVICE_ID)), UPPER(TRIM(dsa.TO_DEVICE_ID)), dsa.SWAPPED_AT
    FROM PROD_DB.POSTGRES_RDS_INVENTORY_INVENTORY.DEVICE_SWAP_AUDIT dsa
    WHERE COALESCE(dsa._FIVETRAN_DELETED, FALSE) = FALSE
),
state_daily AS (
    SELECT t.device_id, t.as_of_date, t.is_snapshot, t.event_id, t.event_ts_ist,
           'ssot' AS inv_type,
           CASE WHEN TRY_CAST(t.device_id AS INTEGER) > 9999 THEN 'Router'
                WHEN TRY_CAST(t.device_id AS INTEGER) IS NOT NULL THEN 'Invalid'
                WHEN t.device_id ILIKE 'sy%' OR t.device_id ILIKE 'gx%' THEN 'ONT'
                WHEN t.device_id ILIKE 'pnm%' THEN 'PNM'
                ELSE 'Invalid' END AS device_type,
           CASE WHEN t.LCO_ACCOUNT_ID IS NULL AND t.source <> 2 THEN 'wiom'
                WHEN t.status1 IN ('RETURNED','PENDING_CSP_RECEIPT') THEN 'wiom'
                WHEN t.status1 IN ('CUSTODIED','IDLE','RETRIEVAL_PENDING') THEN 'partner'
                WHEN t.status1 IN ('CUSTOMER_RECOVERY_PENDING','DEPLOYED') THEN 'customer'
                WHEN t.status1 IN ('WRITTEN_OFF','LOST') AND t.has_prev_ok THEN t.prev_ok_location
                WHEN t.status1 IN ('WRITTEN_OFF','LOST') AND t.USER_ACCOUNT_ID IS NOT NULL THEN 'customer'
                WHEN t.status1 IN ('WRITTEN_OFF','LOST') AND t.USER_ACCOUNT_ID IS NULL THEN 'partner'
                WHEN t.USER_ACCOUNT_ID IS NOT NULL THEN 'customer'
                WHEN t.LCO_ACCOUNT_ID IS NOT NULL THEN 'partner' END AS location,
           CASE WHEN COALESCE(ud.unusable_bucket, um.unusable_bucket) IN ('financial_written_off','traded','e_waste')
                     THEN COALESCE(ud.unusable_bucket, um.unusable_bucket)
                WHEN t.status1 = 'WRITTEN_OFF' THEN 'ops_written_off_system'
                ELSE COALESCE(ud.unusable_bucket, um.unusable_bucket) END AS unusable_bucket,
           CASE WHEN COALESCE(ud.unusable_sub_bucket, um.unusable_sub_bucket) IN ('traded','e_waste')
                     THEN COALESCE(ud.unusable_sub_bucket, um.unusable_sub_bucket)
                WHEN t.status1 = 'WRITTEN_OFF' THEN 'ops_written_off_system'
                ELSE COALESCE(ud.unusable_sub_bucket, um.unusable_sub_bucket) END AS unusable_sub_bucket,
           IFF(COALESCE(ha.MIS_CITY, 'Delhi') = 'Delhi', 'Delhi', 'Bharat') AS area,
           CASE WHEN cp.PARTNER_ID IS NOT NULL THEN 'migrated_csp'
                WHEN t.LCO_ACCOUNT_ID IS NOT NULL THEN 'old_csp' END AS csp_type,
           t.LCO_ACCOUNT_ID AS lco_account_id,
           t.USER_ACCOUNT_ID AS user_account_id,
           tr.last_expiry,
           IFF(t.CARRY_FEE_ACTIVE, 1, 0) AS is_carry_fee_active
    FROM t_all t
    JOIN inv i ON i.device_id = t.device_id
    LEFT JOIN u ud ON ud.key_id = t.device_id
                  AND t.as_of_date >= ud.visible_from
                  AND (ud.visible_to IS NULL OR t.as_of_date < ud.visible_to)
    LEFT JOIN u um ON um.key_id = t.mac_id
                  AND t.as_of_date >= um.visible_from
                  AND (um.visible_to IS NULL OR t.as_of_date < um.visible_to)
    LEFT JOIN hb_area ha ON ha.PARTNER_ACCOUNT_ID = t.area_lco_account_id
    LEFT JOIN cps_partners cp ON cp.PARTNER_ID = t.LCO_ACCOUNT_ID
    LEFT JOIN trum_int tr ON tr.ACCOUNT_ID = t.USER_ACCOUNT_ID
                         AND t.as_of_date >= tr.visible_from
                         AND (tr.visible_to IS NULL OR t.as_of_date < tr.visible_to)
    UNION ALL
    SELECT fr.device_id, d.as_of_date, TRUE, NULL, NULL,
           'fresh_grn', gi.NO2,
           'wiom', NULL, NULL,
           IFF(gi.LOCATIONCODE = '001-SAKET', 'Delhi', 'Bharat'),
           NULL, NULL, NULL, NULL, 0
    FROM fd_int fr
    JOIN inv i ON i.device_id = fr.device_id
    JOIN days d ON d.as_of_date >= fr.visible_from
               AND (fr.visible_to IS NULL OR d.as_of_date < fr.visible_to)
    JOIN grn_int gi ON gi.device_id = fr.device_id
                   AND d.as_of_date >= gi.visible_from
                   AND (gi.visible_to IS NULL OR d.as_of_date < gi.visible_to)
    UNION ALL
    SELECT g.device_id, d.as_of_date, TRUE, NULL, NULL,
           'invoice_only',
           CASE WHEN TRY_CAST(g.device_id AS INTEGER) > 9999 THEN 'Router'
                WHEN TRY_CAST(g.device_id AS INTEGER) IS NOT NULL THEN 'Invalid'
                WHEN g.device_id ILIKE 'sy%' OR g.device_id ILIKE 'gx%' THEN 'ONT'
                WHEN g.device_id ILIKE 'pnm%' THEN 'PNM'
                ELSE 'Invalid' END,
           'wiom', NULL, NULL, 'Delhi',
           NULL, NULL, NULL, NULL, 0
    FROM inv_gap g
    JOIN days d ON d.as_of_date >= g.visible_from
               AND d.as_of_date <  g.visible_to
),
state AS (
    SELECT sd.*,
           CASE WHEN sd.unusable_bucket IN ('financial_written_off','rma_duplicate') THEN 'unusable'   -- only fwo + RMA duplicate are unusable; other buckets stay usable and are carried as a flag
                WHEN sd.location = 'customer'
                     THEN IFF(sd.last_expiry + INTERVAL '15 days' >= sd.as_of_date, 'active', 'inactive')
                ELSE sd.location END AS state,
           IFF(sd.location = 'customer', IFF(sd.last_expiry >= sd.as_of_date, 1, 0), 0)                       AS is_paying,
           IFF(sd.location = 'customer', IFF(sd.last_expiry + INTERVAL '15 days' >= sd.as_of_date, 1, 0), 0)  AS is_active,
           CASE WHEN sd.location = 'customer' THEN
                CASE WHEN DATEDIFF('day', sd.last_expiry + INTERVAL '15 days', sd.as_of_date) <= 30  THEN '0-1'
                     WHEN DATEDIFF('day', sd.last_expiry + INTERVAL '15 days', sd.as_of_date) <= 90  THEN '1-3'
                     WHEN DATEDIFF('day', sd.last_expiry + INTERVAL '15 days', sd.as_of_date) <= 180 THEN '3-6'
                     WHEN DATEDIFF('day', sd.last_expiry + INTERVAL '15 days', sd.as_of_date) <= 360 THEN '6-12'
                     WHEN DATEDIFF('day', sd.last_expiry + INTERVAL '15 days', sd.as_of_date) >  360 THEN '12-100'
                END
           END AS last_recharge_bucket
    FROM state_daily sd
),
seq AS (
    SELECT s.*,
           COALESCE(LAG(s.as_of_date) OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id)
                    >= DATEADD(day, -1, s.as_of_date), FALSE)                                                         AS is_contiguous,
           LAG(s.state)               OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id) AS lag_state,
           LAG(s.location)            OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id) AS lag_location,
           LAG(s.unusable_bucket)     OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id) AS lag_unusable_bucket,
           LAG(s.unusable_sub_bucket) OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id) AS lag_unusable_sub_bucket,
           LAG(s.lco_account_id)      OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id) AS lag_lco_account_id,
           LAG(s.user_account_id)     OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id) AS lag_user_account_id,
           LAG(s.last_expiry)         OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id) AS lag_last_expiry,
           LEAD(s.as_of_date)         OVER (PARTITION BY s.device_id ORDER BY s.as_of_date, s.is_snapshot, s.event_id) AS next_as_of
    FROM state s
),
mv AS (
    SELECT device_id, as_of_date, is_snapshot, event_id, event_ts_ist, next_as_of,
           state, location, unusable_bucket, unusable_sub_bucket, lco_account_id, user_account_id, last_expiry,
           inv_type, device_type, area, csp_type, is_paying, is_active, last_recharge_bucket, is_carry_fee_active,
           IFF(is_contiguous, lag_state, 'new')              AS prev_state,
           IFF(is_contiguous, lag_location, NULL)            AS prev_location,
           IFF(is_contiguous, lag_unusable_bucket, NULL)     AS prev_unusable_bucket,
           IFF(is_contiguous, lag_unusable_sub_bucket, NULL) AS prev_unusable_sub_bucket,
           IFF(is_contiguous, lag_lco_account_id, NULL)      AS prev_lco_account_id,
           IFF(is_contiguous, lag_user_account_id, NULL)     AS prev_user_account_id,
           IFF(is_contiguous, lag_last_expiry, NULL)         AS prev_last_expiry,
           CASE WHEN is_contiguous
                     AND lag_state IN ('active','inactive') AND state IN ('active','inactive')
                     AND lag_user_account_id IS NOT NULL AND user_account_id IS NOT NULL
                     AND lag_user_account_id <> user_account_id
                     THEN 'customer_to_customer'
                WHEN IFF(is_contiguous, lag_state, 'new') <> state
                     THEN IFF(is_contiguous, lag_state, 'new') || '_to_' || state
                WHEN state = 'partner' AND lag_lco_account_id IS DISTINCT FROM lco_account_id
                     THEN 'partner_to_partner'
                WHEN is_contiguous AND state = 'unusable' AND lag_unusable_bucket IS DISTINCT FROM unusable_bucket
                     THEN 'unusable_to_unusable'
           END AS movement
    FROM seq
),
movements AS (
    SELECT m.device_id, DATEADD(day, -1, m.as_of_date) AS event_date, m.movement,
           m.prev_state, m.state, m.prev_location, m.location,
           m.prev_unusable_bucket, m.unusable_bucket,
           m.prev_lco_account_id, m.lco_account_id,
           m.prev_last_expiry AS expiry_at_departure,
           m.event_id AS audit_event_id, m.event_ts_ist,
           m.prev_user_account_id, m.user_account_id,
           m.prev_unusable_sub_bucket, m.unusable_sub_bucket,
           m.device_type, m.inv_type, m.area, m.csp_type,
           m.is_paying, m.is_active, m.last_recharge_bucket, m.is_carry_fee_active
    FROM mv m CROSS JOIN params p
    WHERE m.as_of_date > p.month_start_date
      AND m.movement IS NOT NULL
    UNION ALL
    SELECT m.device_id, m.as_of_date, m.state || '_to_removed',
           m.state, 'removed', m.location, NULL,
           m.unusable_bucket, NULL, m.lco_account_id, NULL,
           m.last_expiry, NULL, NULL,
           m.user_account_id, NULL, m.unusable_sub_bucket, NULL,
           m.device_type, m.inv_type, m.area, m.csp_type,
           NULL, NULL, NULL, NULL
    FROM mv m CROSS JOIN params p
    WHERE m.is_snapshot
      AND m.as_of_date <= p.month_end_date
      AND COALESCE(m.next_as_of, '9999-12-31'::DATE) > DATEADD(day, 1, m.as_of_date)
),
mv_cust AS (
    SELECT mo.*,
           COALESCE(mo.audit_event_id, -1) AS movement_seq,
           CASE WHEN mo.movement = 'customer_to_customer' THEN 'customer_to_customer'
                WHEN mo.prev_location = 'customer' AND COALESCE(mo.location, 'removed') <> 'customer' THEN 'customer_to_other'
                WHEN COALESCE(mo.prev_location, 'new') <> 'customer' AND mo.location = 'customer' THEN 'other_to_customer'
           END AS customer_move_type
    FROM movements mo
),
swap_cand AS (
    SELECT mc.device_id, mc.event_date, mc.movement, mc.movement_seq,
           s.swap_source, s.swap_priority, s.swap_ref, s.swap_ts_ist,
           IFF(mc.customer_move_type = 'customer_to_other', s.new_device_id, s.old_device_id) AS swap_counterpart_device_id,
           ABS(DATEDIFF('minute', s.swap_ts_ist,
                        COALESCE(mc.event_ts_ist, DATEADD('hour', 12, mc.event_date::TIMESTAMP_NTZ)))) AS gap_minutes
    FROM mv_cust mc
    JOIN swap_src s
      ON s.swap_ts_ist::DATE BETWEEN DATEADD(day, -1, mc.event_date) AND DATEADD(day, 1, mc.event_date)
     AND (   (mc.customer_move_type = 'customer_to_other' AND s.old_device_id = mc.device_id)
          OR (mc.customer_move_type = 'other_to_customer' AND s.new_device_id = mc.device_id))
    UNION ALL
    SELECT mc.device_id, mc.event_date, mc.movement, mc.movement_seq,
           'INFERRED_SAME_ACCOUNT', 3, NULL, o.event_ts_ist, o.device_id,
           ABS(DATEDIFF('minute', o.event_ts_ist, mc.event_ts_ist))
    FROM mv_cust mc
    JOIN mv_cust o
      ON o.customer_move_type = 'customer_to_other'
     AND o.prev_user_account_id = mc.user_account_id
     AND o.device_id <> mc.device_id
     AND ABS(DATEDIFF('minute', o.event_ts_ist, mc.event_ts_ist)) <= 1440
    WHERE mc.customer_move_type = 'other_to_customer'
    UNION ALL
    SELECT mc.device_id, mc.event_date, mc.movement, mc.movement_seq,
           'INFERRED_SAME_ACCOUNT', 3, NULL, n.event_ts_ist, n.device_id,
           ABS(DATEDIFF('minute', n.event_ts_ist, mc.event_ts_ist))
    FROM mv_cust mc
    JOIN mv_cust n
      ON n.customer_move_type = 'other_to_customer'
     AND n.user_account_id = mc.prev_user_account_id
     AND n.device_id <> mc.device_id
     AND ABS(DATEDIFF('minute', n.event_ts_ist, mc.event_ts_ist)) <= 1440
    WHERE mc.customer_move_type = 'customer_to_other'
),
swap_match AS (
    SELECT device_id, event_date, movement, movement_seq,
           swap_source, swap_ref, swap_ts_ist, swap_counterpart_device_id
    FROM swap_cand
    QUALIFY ROW_NUMBER() OVER (PARTITION BY device_id, event_date, movement, movement_seq
                               ORDER BY swap_priority, gap_minutes) = 1
),
movements_enriched AS (
    SELECT mc.*,
           IFF(mc.customer_move_type IS NULL, NULL, sm.device_id IS NOT NULL) AS is_swap,
           sm.swap_source, sm.swap_ref, sm.swap_ts_ist, sm.swap_counterpart_device_id
    FROM mv_cust mc
    LEFT JOIN swap_match sm ON sm.device_id = mc.device_id AND sm.event_date = mc.event_date
                           AND sm.movement = mc.movement AND sm.movement_seq = mc.movement_seq
),
-- `raw` = one row per device per record (OPENING / CLOSING / MOVEMENT); the sheet's raw tab is this, grouped and counted.
raw AS (
    -- usable_flag: the device's unusable bucket when it is still usable (traded / e_waste / obd / retired /
    -- defective / legacy or new-system ops write-off), 'no flag' otherwise; the bucket itself for unusable rows
    SELECT m.device_id, 'OPENING' AS record_type, NULL::VARCHAR AS movement,
           NULL::VARCHAR AS prev_state, m.state, NULL::VARCHAR AS prev_location, m.location,
           NULL::VARCHAR AS customer_move_type, NULL::BOOLEAN AS is_swap, m.device_type,
           CASE COALESCE(m.unusable_bucket,'') WHEN '' THEN 'no flag' WHEN 'ops_written_off' THEN 'legacy_ops_written_off' WHEN 'ops_written_off_system' THEN 'new_system_ops_written_off' ELSE m.unusable_bucket END AS usable_flag
    FROM mv m CROSS JOIN params p
    WHERE m.is_snapshot AND m.as_of_date = p.month_start_date
    UNION ALL
    SELECT m.device_id, 'CLOSING', NULL, NULL, m.state, NULL, m.location, NULL, NULL, m.device_type,
           CASE COALESCE(m.unusable_bucket,'') WHEN '' THEN 'no flag' WHEN 'ops_written_off' THEN 'legacy_ops_written_off' WHEN 'ops_written_off_system' THEN 'new_system_ops_written_off' ELSE m.unusable_bucket END
    FROM mv m CROSS JOIN params p
    WHERE m.is_snapshot AND m.as_of_date = DATEADD(day, 1, p.month_end_date)
    UNION ALL
    SELECT e.device_id, 'MOVEMENT', e.movement, e.prev_state, e.state, e.prev_location, e.location,
           e.customer_move_type, e.is_swap, e.device_type,
           CASE COALESCE(e.unusable_bucket,'') WHEN '' THEN 'no flag' WHEN 'ops_written_off' THEN 'legacy_ops_written_off' WHEN 'ops_written_off_system' THEN 'new_system_ops_written_off' ELSE e.unusable_bucket END
    FROM movements_enriched e
)

-- ============================== KPI layer ==============================
, agg AS (
    SELECT record_type AS rt, COALESCE(movement,'') AS mv, COALESCE(prev_state,'') AS ps, COALESCE(state,'') AS st,
           COALESCE(prev_location,'') AS pl, COALESCE(location,'') AS loc, COALESCE(customer_move_type,'') AS cmt,
           is_swap AS sw, IFF(device_type IN ('ONT','PNM'),'ONT','Router') AS g, usable_flag AS fl, COUNT(*) AS n
    FROM raw
    GROUP BY ALL
),
kpi AS (
    SELECT   0 AS ord, '#41' AS kpi_id, 'device_location_movement: total state movements' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps<>st, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps<>st) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps<>st) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   1 AS ord, '#41a' AS kpi_id, '  of which customer_to_customer (account changed, device stays at customer)' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND mv='customer_to_customer', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND mv='customer_to_customer') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND mv='customer_to_customer') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   2 AS ord, '#42' AS kpi_id, 'device_pickup_from_customer (customer_to_other)' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   3 AS ord, '#42a' AS kpi_id, '  pickup swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   4 AS ord, '#42b' AS kpi_id, '  pickup non-swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   5 AS ord, '#43' AS kpi_id, 'device_return_in_warehouse (received at wiom from any other state)' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND st='wiom' AND ps<>'wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='wiom' AND ps<>'wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='wiom' AND ps<>'wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   6 AS ord, '#43a' AS kpi_id, '  from partner' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   7 AS ord, '#43b' AS kpi_id, '  from active' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   8 AS ord, '#43c' AS kpi_id, '  from inactive' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   9 AS ord, '#43d' AS kpi_id, '  from unusable' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  10 AS ord, 'M1' AS kpi_id, 'Closing balance: Partner' AS kpi_name, SUM(IFF(rt='CLOSING' AND loc='partner' AND st<>'unusable', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND loc='partner' AND st<>'unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND loc='partner' AND st<>'unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  11 AS ord, 'M2' AS kpi_id, 'Closing balance: Wiom' AS kpi_name, SUM(IFF(rt='CLOSING' AND loc='wiom' AND st<>'unusable', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND loc='wiom' AND st<>'unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND loc='wiom' AND st<>'unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  12 AS ord, 'M3' AS kpi_id, 'Closing balance: Active customers' AS kpi_name, SUM(IFF(rt='CLOSING' AND loc='customer' AND st='active', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND loc='customer' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND loc='customer' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  13 AS ord, 'M4' AS kpi_id, 'Closing balance: Churned customers' AS kpi_name, SUM(IFF(rt='CLOSING' AND loc='customer' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND loc='customer' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND loc='customer' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  14 AS ord, 'M5' AS kpi_id, 'Closing balance: Unusable (fwo + RMA duplicate)' AS kpi_name, SUM(IFF(rt='CLOSING' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  15 AS ord, 'M6' AS kpi_id, 'Opening balance: partner' AS kpi_name, SUM(IFF(rt='OPENING' AND st='partner', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  16 AS ord, 'M6' AS kpi_id, 'Opening balance: wiom' AS kpi_name, SUM(IFF(rt='OPENING' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  17 AS ord, 'M6' AS kpi_id, 'Opening balance: active' AS kpi_name, SUM(IFF(rt='OPENING' AND st='active', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  18 AS ord, 'M6' AS kpi_id, 'Opening balance: inactive' AS kpi_name, SUM(IFF(rt='OPENING' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  19 AS ord, 'M6' AS kpi_id, 'Opening balance: unusable' AS kpi_name, SUM(IFF(rt='OPENING' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  20 AS ord, 'M7' AS kpi_id, 'Total received: partner' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND st='partner' AND ps<>'partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='partner' AND ps<>'partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='partner' AND ps<>'partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  21 AS ord, 'M7' AS kpi_id, 'Total received: wiom' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND st='wiom' AND ps<>'wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='wiom' AND ps<>'wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='wiom' AND ps<>'wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  22 AS ord, 'M7' AS kpi_id, 'Total received: active' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND st='active' AND ps<>'active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='active' AND ps<>'active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='active' AND ps<>'active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  23 AS ord, 'M7' AS kpi_id, 'Total received: inactive' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND st='inactive' AND ps<>'inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='inactive' AND ps<>'inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='inactive' AND ps<>'inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  24 AS ord, 'M7' AS kpi_id, 'Total received: unusable' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND st='unusable' AND ps<>'unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='unusable' AND ps<>'unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='unusable' AND ps<>'unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  25 AS ord, 'M8' AS kpi_id, 'Total sent out: partner' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st<>'partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st<>'partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st<>'partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  26 AS ord, 'M8' AS kpi_id, 'Total sent out: wiom' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st<>'wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st<>'wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st<>'wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  27 AS ord, 'M8' AS kpi_id, 'Total sent out: active' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st<>'active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st<>'active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st<>'active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  28 AS ord, 'M8' AS kpi_id, 'Total sent out: inactive' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st<>'inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st<>'inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st<>'inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  29 AS ord, 'M8' AS kpi_id, 'Total sent out: unusable' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st<>'unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st<>'unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st<>'unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  30 AS ord, 'M10' AS kpi_id, 'Pickups from customer: swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  31 AS ord, 'M10' AS kpi_id, 'Pickups from customer: non-swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  32 AS ord, 'M11' AS kpi_id, 'Pickup to partner | swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  33 AS ord, 'M11' AS kpi_id, 'Pickup to partner | non-swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  34 AS ord, 'M11' AS kpi_id, 'Pickup to wiom | swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  35 AS ord, 'M11' AS kpi_id, 'Pickup to wiom | non-swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  36 AS ord, 'M12' AS kpi_id, 'Deliveries to customer: swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  37 AS ord, 'M12' AS kpi_id, 'Deliveries to customer: non-swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  38 AS ord, 'M13' AS kpi_id, 'Delivery from partner | swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  39 AS ord, 'M13' AS kpi_id, 'Delivery from partner | non-swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  40 AS ord, 'M13' AS kpi_id, 'Delivery from wiom | swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  41 AS ord, 'M13' AS kpi_id, 'Delivery from wiom | non-swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  42 AS ord, 'M13' AS kpi_id, 'Delivery from blank source | swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  43 AS ord, 'M13' AS kpi_id, 'Delivery from blank source | non-swap' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  44 AS ord, 'M14' AS kpi_id, 'customer_to_customer (redeployed)' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND mv='customer_to_customer', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND mv='customer_to_customer') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND mv='customer_to_customer') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  45 AS ord, 'M15' AS kpi_id, 'active_to_inactive' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND mv='active_to_inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND mv='active_to_inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND mv='active_to_inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  46 AS ord, 'M15' AS kpi_id, 'inactive_to_active' AS kpi_name, SUM(IFF(rt='MOVEMENT' AND mv='inactive_to_active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND mv='inactive_to_active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND mv='inactive_to_active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  47 AS ord, 'M16' AS kpi_id, 'CSP Picked (excl. swap)' AS kpi_name, SUM(IFF((rt='MOVEMENT' AND ((ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive'))))), n, 0)) AS total, SUM(IFF(((rt='MOVEMENT' AND ((ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive')))))) AND g='ONT', n, 0)) AS ont, SUM(IFF(((rt='MOVEMENT' AND ((ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive')))))) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  48 AS ord, 'M16' AS kpi_id, 'RA Picked (excl. swap)' AS kpi_name, SUM(IFF((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)), n, 0)) AS total, SUM(IFF(((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE))) AND g='ONT', n, 0)) AS ont, SUM(IFF(((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE))) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  49 AS ord, 'M16' AS kpi_id, 'Total pickup (excl. swap)' AS kpi_name, SUM(IFF((rt='MOVEMENT' AND ((ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive'))))) OR (rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)), n, 0)) AS total, SUM(IFF(((rt='MOVEMENT' AND ((ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive'))))) OR (rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE))) AND g='ONT', n, 0)) AS ont, SUM(IFF(((rt='MOVEMENT' AND ((ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive'))))) OR (rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE))) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  50 AS ord, 'M17h1' AS kpi_id, 'helper: Active device opening' AS kpi_name, SUM(IFF(rt='OPENING' AND st='active', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  51 AS ord, 'M17h2' AS kpi_id, 'helper: Active device closing' AS kpi_name, SUM(IFF(rt='CLOSING' AND st='active', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  52 AS ord, 'M17h3' AS kpi_id, 'helper: Non-swap receipts into active' AS kpi_name, SUM(IFF((rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer'))), n, 0)) AS total, SUM(IFF(((rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer')))) AND g='ONT', n, 0)) AS ont, SUM(IFF(((rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer')))) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 53, 'M17', 'Gross churn device excl. swap = opening active - closing active + non-swap receipts into active',
           SUM(IFF(rt='OPENING' AND st='active', n, 0)) - SUM(IFF(rt='CLOSING' AND st='active', n, 0)) + SUM(IFF((rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer'))), n, 0)),
           SUM(IFF(g='ONT' AND rt='OPENING' AND st='active', n, 0)) - SUM(IFF(g='ONT' AND rt='CLOSING' AND st='active', n, 0)) + SUM(IFF(g='ONT' AND (rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer'))), n, 0)),
           SUM(IFF(g='Router' AND rt='OPENING' AND st='active', n, 0)) - SUM(IFF(g='Router' AND rt='CLOSING' AND st='active', n, 0)) + SUM(IFF(g='Router' AND (rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer'))), n, 0))
    FROM agg
    UNION ALL
    SELECT 1000, 'M9', 'Matrix ' || ps || ' -> ' || st, SUM(n), SUM(IFF(g='ONT',n,0)), SUM(IFF(g='Router',n,0))
    FROM agg WHERE rt='MOVEMENT' AND ps<>st GROUP BY ps, st
    UNION ALL
    SELECT 2000, 'M18', 'Closing by usable_flag: ' || st || ' - ' || fl, SUM(n), SUM(IFF(g='ONT',n,0)), SUM(IFF(g='Router',n,0))
    FROM agg WHERE rt='CLOSING' GROUP BY st, fl
    UNION ALL
    SELECT 3000, 'M19', 'Movement bucket: ' || mv, SUM(n), SUM(IFF(g='ONT',n,0)), SUM(IFF(g='Router',n,0))
    FROM agg WHERE rt='MOVEMENT' GROUP BY mv
)
SELECT kpi_id, kpi_name, total, ont, router FROM kpi ORDER BY ord, kpi_name;
