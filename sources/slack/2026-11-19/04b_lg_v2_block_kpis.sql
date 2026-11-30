-- ======================================================================================================
-- [04b] LG Daily Dashboard — 🆕 new KPIs L2, L4, L5, L19–L25, L29–L32 (DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md §4.3; target dbt model fct_lg_daily_log)
-- Standalone, Snowflake PROD_DB. Part 1 = lg_dashboard/lg_dashboard_v2_block.sql (Log BW:DG) verbatim except params.end_date = yesterday IST (last complete day);
-- its final day x zone SELECT is kept as the CTE `v2_log`. Part 2 rolls it up to month-to-date KPIs.
-- KPI window: 1st of end_date's month .. end_date (edit `kp`). params.start_date (2026-09-01) is the event look-back start; keep it.
-- Output: kpi_id | kpi_name | all_zones | delhi | mumbai | bharat
--   sums over days for flows; "(latest day)" rows are end-of-day stocks on the last day that has a value; % rows = ratio of window sums.
-- ======================================================================================================
-- =====================================================================================================================
-- lg_dashboard_v2_block.sql : LG Daily Log, columns BW onwards (37 columns), added 2026-11-17 for the 'logics' column the
-- user wrote in the LG Daily Dashboard tab. Engine: Snowflake PROD_DB via Metabase database_id 113. READ-ONLY, ONE statement.
-- Output: Date, Zone (Delhi / Mumbai / Bharat on every day) + the 37 headers below, in sheet order. Run together with
-- lg_daily_log_all.sql (columns A:BV) on every refresh; both use the same params and the same day x zone spine.
--
-- DECISIONS (user, 2026-11-17)
--   * Cohort basis: every received / GRN / QC / pending / TAT figure is counted on the GATE-ENTRY (receipt) date of the boxes
--     ("of the boxes received that day"), as of run time. Recent days keep changing as their GRNs come in.
--   * Return receipt = Pyrops return gate entry (PYROPS_WIOM_SALE_RETURN_REPORT, +20 min) UNION Custody OS RETURN_EVENT (ACS),
--     incl. returns from LOST / WRITTEN_OFF. Same serial within recv_dedup_days (7) = one receipt, dated by the earliest scan.
--     (PYROPS_WIOM_SALE_RETURN_REPORT_DUMP not used: different columns, no CREATED_ON.)
--   * By RA = Pyrops RETURN_TYPE 'Return by RA'; boxes without a Pyrops row are RA if RA_APP_PICKUP_DONE_BY_RA has a pickup in the
--     30 days before the receipt; everything else is By Partner.
--   * Good = OKQUANTITY, bad = REJECTQUANTITY on the matched return GRN line (PYROPS_INBOUND_DATA__SALES_RETURN, both copies).
--   * Damage reports (H14) = return GRN lines with REJECTQUANTITY > 0, dated by the GRN date; RMA TAT counts from that date.
--   * RMA = Pyrops purchase return (RTV, PYROPS_SALE_DETAIL__PURCHASE_RETURN both copies); last Netbox RTV 2026-06-12 -> 0 now.
--   * Transfers shown as computed (0), not masked.
-- Zones: return / damage columns = city of the box's last CSP before the event (T_DEVICE_AUDIT + SUPPLY_MODEL); fresh, transfer
--   and RMA-done columns = warehouse (001-SAKET, WIOM-HQ-GGN = Delhi; 002-MUMBAI = Mumbai; other = Bharat).
-- (Copied from the Slack DM to Saumya Kumar, 2026-11-18. LIVE: set end_date to the last complete IST day.)
-- =====================================================================================================================
WITH params AS (
    SELECT DATE '2026-09-01' AS start_date,
           DATEADD('day', -1, CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE) AS end_date,        -- last COMPLETE IST day; keep equal to lg_daily_log_all.sql
           20 AS gate_entry_offset_min,
           7  AS recv_dedup_days,                -- same serial received again within N days = same receipt
           30 AS ra_lookback_days,               -- RA pickup within N days before the receipt -> By RA
           3  AS qc_within_days                  -- 'Returns QC-tested within 3 days'
),
zones AS (SELECT column1 AS zone FROM VALUES ('Delhi'), ('Mumbai'), ('Bharat')),
days AS (
    SELECT DATEADD('day', g.i, p.start_date) AS d
    FROM params p CROSS JOIN (SELECT ROW_NUMBER() OVER (ORDER BY SEQ4()) - 1 AS i FROM TABLE(GENERATOR(ROWCOUNT => 1000))) g
    WHERE DATEADD('day', g.i, p.start_date) <= p.end_date
),
csp_zone AS (
    SELECT partner_account_id, CASE UPPER(TRIM(city)) WHEN 'DELHI' THEN 'Delhi' WHEN 'MUMBAI' THEN 'Mumbai' ELSE 'Bharat' END AS zone
    FROM prod_db.public.supply_model
),
wh_zone AS (SELECT column1 AS warehouse_code, column2 AS zone FROM VALUES ('001-SAKET', 'Delhi'), ('WIOM-HQ-GGN', 'Delhi'), ('002-MUMBAI', 'Mumbai')),

-- ------------------------------------------------ FRESH (supplier) ------------------------------------------------
inward_ev AS (
    SELECT DISTINCT grn_ts, sn, loc, invoiceno, itemno FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc, x.invoiceno, x.itemno,
               (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__inward x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), x.locationcode, x.invoiceno, x.itemno, (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_inward x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) WHERE sn IS NOT NULL AND grn_ts IS NOT NULL AND is_nb
),
fresh_lines AS (   -- one row per GRN number + serial, with OK / reject
    SELECT grn_ts, sn, loc, invoiceno, itemno, ok_q, rej_q FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc, x.invoiceno, x.itemno, x.grnnumber AS grn_no,
               x.okquantity AS ok_q, x.rejectquantity AS rej_q, (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__inward x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), x.locationcode, x.invoiceno, x.itemno, x.grnnumber, x.okquantity, x.rejectquantity,
               (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_inward x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e WHERE e.sn IS NOT NULL AND e.grn_ts IS NOT NULL AND e.is_nb
    QUALIFY ROW_NUMBER() OVER (PARTITION BY e.grn_no, e.sn ORDER BY e.grn_ts) = 1
),
gate_pass AS (
    SELECT DISTINCT gp_no, creation_ts, loc, invoiceno, itemno, qty FROM (
        SELECT x.no AS gp_no, TRY_TO_TIMESTAMP(x.creationdate) AS creation_ts, x.locationcode AS loc, x.invoiceno, x.itemno, x.totalgatepassqty AS qty, (x.description2 = 'Normal BAU') AS is_bau
        FROM prod_db.public.pyrops_gate_pass_report x
        UNION ALL
        SELECT x.no, x.creationdate, x.locationcode, x.invoiceno, x.itemno, x.totalgatepassqty, (x.description_2 = 'Normal BAU')
        FROM prod_db.pyrops.pyrops_gate_pass_report x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e WHERE e.creation_ts IS NOT NULL AND e.is_bau AND e.itemno IN (SELECT itemno FROM inward_ev)
),
gp_first AS (SELECT invoiceno, itemno, MIN(creation_ts) AS first_gate_ts, SUM(qty) AS gp_qty, MIN(loc) AS loc FROM gate_pass GROUP BY 1, 2),
c_fresh AS (   -- GRN of the boxes gate-entered that day, by days from gate entry to GRN
    SELECT g.first_gate_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone,
           COUNT(DISTINCT f.sn) AS grn_n,
           COUNT(DISTINCT IFF(DATEDIFF('day', g.first_gate_ts::DATE, f.grn_ts::DATE) <= 0, f.sn, NULL)) AS b0,
           COUNT(DISTINCT IFF(DATEDIFF('day', g.first_gate_ts::DATE, f.grn_ts::DATE) = 1, f.sn, NULL)) AS b1,
           COUNT(DISTINCT IFF(DATEDIFF('day', g.first_gate_ts::DATE, f.grn_ts::DATE) = 2, f.sn, NULL)) AS b2,
           COUNT(DISTINCT IFF(DATEDIFF('day', g.first_gate_ts::DATE, f.grn_ts::DATE) >= 3, f.sn, NULL)) AS b3
    FROM fresh_lines f JOIN gp_first g ON g.invoiceno = f.invoiceno AND g.itemno = f.itemno
    LEFT JOIN wh_zone wz ON wz.warehouse_code = g.loc
    GROUP BY 1, 2
),
c_fresh_pend AS (  -- gate quantity of that day's gate passes still not GRN'd now
    SELECT g.first_gate_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone, SUM(GREATEST(0, g.gp_qty - COALESCE(i.n, 0))) AS v
    FROM gp_first g
    LEFT JOIN (SELECT invoiceno, itemno, COUNT(DISTINCT sn) AS n FROM inward_ev GROUP BY 1, 2) i ON i.invoiceno = g.invoiceno AND i.itemno = g.itemno
    LEFT JOIN wh_zone wz ON wz.warehouse_code = g.loc
    GROUP BY 1, 2
),

-- ------------------------------------------------ RETURNS ------------------------------------------------
sr_ev AS (   -- return GRN events (both copies)
    SELECT DISTINCT grn_ts, sn FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__sales_return x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_sales_return x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) WHERE sn IS NOT NULL AND grn_ts IS NOT NULL AND is_nb
),
qc_flag AS (   -- per return GRN event: any OK line / any reject line
    SELECT grn_ts, sn, MAX(IFF(COALESCE(ok_q, 0) > 0, 1, 0)) AS ok, MAX(IFF(COALESCE(rej_q, 0) > 0, 1, 0)) AS rej FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, x.okquantity AS ok_q, x.rejectquantity AS rej_q,
               (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__sales_return x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), x.okquantity, x.rejectquantity, (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_sales_return x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) WHERE sn IS NOT NULL AND grn_ts IS NOT NULL AND is_nb
    GROUP BY 1, 2
),
py_gate AS (   -- Pyrops return gate entry
    SELECT REGEXP_REPLACE(UPPER(TRIM(g.device_id)), '[.]0$', '') AS sn,
           DATEADD('minute', p.gate_entry_offset_min, TRY_TO_TIMESTAMP(g.created_on)) AS ts,
           MAX(g.return_type) AS return_type
    FROM prod_db.public.pyrops_wiom_sale_return_report g, params p
    WHERE NULLIF(TRIM(g.device_id), '') IS NOT NULL AND TRY_TO_TIMESTAMP(g.created_on) IS NOT NULL
      AND g.description2 = 'Normal BAU' AND g.no2 IN ('ONT','Router')
    GROUP BY 1, 2
),
acs_ret AS (   -- Custody OS return scan
    SELECT UPPER(TRIM(r.device_id)) AS sn, CONVERT_TIMEZONE('Asia/Kolkata', r.returned_at)::TIMESTAMP_NTZ AS ts, MAX(r.returned_from_state) AS from_state
    FROM prod_db.csp_asset_custody_service_csp_asset_custody_service.return_event r
    WHERE r._fivetran_active AND r.returned_at IS NOT NULL AND NULLIF(TRIM(r.device_id), '') IS NOT NULL
    GROUP BY 1, 2
),
rcpt_all AS (
    SELECT sn, ts, 'PY' AS src, return_type, CAST(NULL AS VARCHAR) AS from_state FROM py_gate
    UNION ALL
    SELECT sn, ts, 'ACS', CAST(NULL AS VARCHAR), from_state FROM acs_ret
),
rcpt_seq AS (SELECT r.*, LAG(r.ts) OVER (PARTITION BY r.sn ORDER BY r.ts, r.src) AS prev_ts FROM rcpt_all r),
rcpt_cyc AS (
    SELECT s.*, SUM(IFF(s.prev_ts IS NULL OR DATEDIFF('day', s.prev_ts, s.ts) > p.recv_dedup_days, 1, 0))
                OVER (PARTITION BY s.sn ORDER BY s.ts, s.src ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cyc
    FROM rcpt_seq s, params p
),
rcpt AS (   -- one row per box per return (receipt cycle)
    SELECT sn, cyc, MIN(ts) AS recv_ts, MAX(return_type) AS py_type, MAX(from_state) AS acs_state
    FROM rcpt_cyc GROUP BY 1, 2
),
rcpt_n AS (SELECT r.*, LEAD(r.recv_ts) OVER (PARTITION BY r.sn ORDER BY r.recv_ts) AS next_recv FROM rcpt r),
ra_ev AS (
    SELECT UPPER(TRIM(device_id)) AS sn, CONVERT_TIMEZONE('Asia/Kolkata', action_at)::TIMESTAMP_NTZ AS ts
    FROM prod_db.public.ra_app_pickup_done_by_ra WHERE NULLIF(TRIM(device_id), '') IS NOT NULL AND action_at IS NOT NULL
),
rcpt_x AS (   -- RA flag + first return GRN of the cycle + its QC result
    SELECT r.sn, r.recv_ts, r.next_recv, r.py_type, r.acs_state,
           IFF(r.py_type = 'Return by RA' OR (r.py_type IS NULL AND MAX(IFF(a.sn IS NOT NULL, 1, 0)) = 1), 1, 0) AS is_ra,
           MIN(s.grn_ts) AS grn_ts
    FROM rcpt_n r CROSS JOIN params p
    LEFT JOIN ra_ev a ON a.sn = r.sn AND a.ts <= r.recv_ts AND a.ts >= DATEADD('day', -p.ra_lookback_days, r.recv_ts)
    LEFT JOIN sr_ev s ON s.sn = r.sn AND s.grn_ts::DATE >= r.recv_ts::DATE AND (r.next_recv IS NULL OR s.grn_ts < r.next_recv)
    GROUP BY r.sn, r.recv_ts, r.next_recv, r.py_type, r.acs_state
),
rw AS (   -- receipts in the window
    SELECT x.*, q.ok, q.rej FROM rcpt_x x CROSS JOIN params p
    LEFT JOIN qc_flag q ON q.sn = x.sn AND q.grn_ts = x.grn_ts
    WHERE x.recv_ts::DATE BETWEEN p.start_date AND p.end_date
),
dmg AS (   -- damage = return GRN with reject, in the window (dated by GRN)
    SELECT q.sn, q.grn_ts FROM qc_flag q CROSS JOIN params p
    WHERE q.rej = 1 AND q.grn_ts::DATE BETWEEN p.start_date AND p.end_date
),
ev_need AS (SELECT sn, recv_ts AS ev_ts FROM rw UNION SELECT sn, grn_ts FROM dmg),
audit_lco AS (
    SELECT UPPER(TRIM(a.device_id)) AS sn, CAST(a.modified_time + INTERVAL '330 minutes' AS TIMESTAMP) AS ts_ist, a.lco_account_id
    FROM prod_db.public.t_device_audit a
    WHERE a.lco_account_id IS NOT NULL AND NOT COALESCE(a._fivetran_deleted, FALSE)
      AND UPPER(TRIM(a.device_id)) IN (SELECT sn FROM ev_need)
),
ev_zone AS (
    SELECT e.sn, e.ev_ts, COALESCE(MAX(cz.zone), 'Bharat') AS zone FROM (
        SELECT e.sn, e.ev_ts, MAX_BY(a.lco_account_id, a.ts_ist) AS csp_id
        FROM ev_need e LEFT JOIN audit_lco a ON a.sn = e.sn AND a.ts_ist <= e.ev_ts GROUP BY 1, 2
    ) e LEFT JOIN csp_zone cz ON cz.partner_account_id = e.csp_id GROUP BY 1, 2
),
c_ret AS (
    SELECT r.recv_ts::DATE AS log_date, z.zone,
           COUNT(*) AS recv, COUNT_IF(r.is_ra = 1) AS by_ra, COUNT_IF(r.is_ra = 0) AS by_partner,
           COUNT_IF(r.grn_ts IS NOT NULL) AS grn_n,
           COUNT_IF(r.grn_ts IS NOT NULL AND DATEDIFF('day', r.recv_ts::DATE, r.grn_ts::DATE) <= 0) AS b0,
           COUNT_IF(DATEDIFF('day', r.recv_ts::DATE, r.grn_ts::DATE) = 1) AS b1,
           COUNT_IF(DATEDIFF('day', r.recv_ts::DATE, r.grn_ts::DATE) = 2) AS b2,
           COUNT_IF(DATEDIFF('day', r.recv_ts::DATE, r.grn_ts::DATE) >= 3) AS b3,
           COUNT_IF(r.ok = 1) AS passed, COUNT_IF(r.rej = 1) AS failed,
           COUNT_IF(r.grn_ts IS NULL) AS pending,
           COUNT_IF(r.grn_ts IS NOT NULL AND DATEDIFF('day', r.recv_ts::DATE, r.grn_ts::DATE) <= (SELECT qc_within_days FROM params)) AS within_q
    FROM rw r JOIN ev_zone z ON z.sn = r.sn AND z.ev_ts = r.recv_ts
    GROUP BY 1, 2
),

-- ------------------------------------------------ DAMAGE + RMA ------------------------------------------------
dmg_cyc AS (   -- the receipt cycle each damaged box belongs to (latest receipt on/before the GRN)
    SELECT d.sn, d.grn_ts, MAX_BY(x.is_ra, x.recv_ts) AS is_ra, MAX_BY(x.acs_state, x.recv_ts) AS acs_state, MAX(x.recv_ts) AS recv_ts
    FROM dmg d LEFT JOIN rcpt_x x ON x.sn = d.sn AND x.recv_ts::DATE <= d.grn_ts::DATE
    GROUP BY 1, 2
),
rp_prev AS (   -- for returns from RETRIEVAL_PENDING: the status the box was in before the retrieval request (Custody OS)
    SELECT dc.sn, dc.grn_ts, MAX_BY(m.prev_status, m.id) AS prev_status
    FROM dmg_cyc dc
    JOIN (
        SELECT UPPER(TRIM(t.device_id)) AS sn, t.id, t.status, LAG(t.status) OVER (PARTITION BY UPPER(TRIM(t.device_id)) ORDER BY t.id) AS prev_status,
               CAST(t.modified_time + INTERVAL '330 minutes' AS TIMESTAMP) AS ts_ist
        FROM prod_db.public.t_device_audit t
        WHERE t."SOURCE" = 2 AND NOT COALESCE(t._fivetran_deleted, FALSE) AND UPPER(TRIM(t.device_id)) IN (SELECT sn FROM dmg)
    ) m ON m.sn = dc.sn AND m.status = 'RETRIEVAL_PENDING' AND m.prev_status IS DISTINCT FROM 'RETRIEVAL_PENDING'
       AND m.ts_ist <= COALESCE(dc.recv_ts, dc.grn_ts)
    WHERE dc.acs_state = 'RETRIEVAL_PENDING'
    GROUP BY 1, 2
),
rtv_ev AS (   -- purchase return to vendor (RMA), both copies
    SELECT DISTINCT ship_ts, sn, loc FROM (
        SELECT TRY_TO_TIMESTAMP(x.ship_date) AS ship_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc, (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_sale_detail__purchase_return x
        UNION ALL
        SELECT x.ship_date, UPPER(TRIM(x.serialno)), x.locationcode, (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_sale_detail_purchase_return x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) WHERE sn IS NOT NULL AND ship_ts IS NOT NULL AND is_nb
),
dmg_x AS (
    SELECT dc.sn, dc.grn_ts, dc.is_ra,
           CASE WHEN dc.is_ra = 1 THEN 'RA'
                WHEN dc.acs_state = 'CUSTODIED' OR (dc.acs_state = 'RETRIEVAL_PENDING' AND rp.prev_status = 'CUSTODIED') THEN 'CUSTODY'
                WHEN dc.acs_state = 'IDLE' OR (dc.acs_state = 'RETRIEVAL_PENDING' AND rp.prev_status = 'IDLE') THEN 'IDLE'
                WHEN dc.acs_state IN ('DEPLOYED','CUSTOMER_RECOVERY_PENDING')
                  OR (dc.acs_state = 'RETRIEVAL_PENDING' AND rp.prev_status IN ('DEPLOYED','CUSTOMER_RECOVERY_PENDING')) THEN 'CUSTOMER'
                ELSE 'OTHER' END AS origin,
           MIN(DATEDIFF('day', dc.grn_ts::DATE, v.ship_ts::DATE)) AS rma_days
    FROM dmg_cyc dc
    LEFT JOIN rp_prev rp ON rp.sn = dc.sn AND rp.grn_ts = dc.grn_ts
    LEFT JOIN rtv_ev v ON v.sn = dc.sn AND v.ship_ts >= dc.grn_ts
    GROUP BY 1, 2, 3, 4
),
c_dmg AS (
    SELECT d.grn_ts::DATE AS log_date, z.zone,
           COUNT(*) AS dmg_n,
           COUNT_IF(d.origin = 'RA') AS by_ra, COUNT_IF(d.origin = 'CUSTODY') AS by_custody, COUNT_IF(d.origin = 'IDLE') AS by_idle, COUNT_IF(d.origin = 'CUSTOMER') AS by_customer,
           COUNT_IF(d.rma_days IS NOT NULL) AS rma_n,
           COUNT_IF(d.rma_days <= 7) AS r7, COUNT_IF(d.rma_days BETWEEN 8 AND 15) AS r15, COUNT_IF(d.rma_days BETWEEN 16 AND 30) AS r30, COUNT_IF(d.rma_days > 30) AS r45
    FROM dmg_x d JOIN ev_zone z ON z.sn = d.sn AND z.ev_ts = d.grn_ts
    GROUP BY 1, 2
),
c_rma AS (   -- RMA done (RTV entries) on the date, and their receipt back from the vendor (Pyrops inward of the same serial)
    SELECT v.ship_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone,
           COUNT(DISTINCT v.sn) AS rma_done,
           COUNT(DISTINCT IFF(b.back_days IS NOT NULL, v.sn, NULL)) AS back_n,
           COUNT(DISTINCT IFF(b.back_days <= 15, v.sn, NULL)) AS k15,
           COUNT(DISTINCT IFF(b.back_days BETWEEN 16 AND 30, v.sn, NULL)) AS k30,
           COUNT(DISTINCT IFF(b.back_days > 30, v.sn, NULL)) AS k45
    FROM rtv_ev v
    LEFT JOIN (SELECT v2.sn, v2.ship_ts, MIN(DATEDIFF('day', v2.ship_ts::DATE, i.grn_ts::DATE)) AS back_days
               FROM rtv_ev v2 JOIN inward_ev i ON i.sn = v2.sn AND i.grn_ts > v2.ship_ts GROUP BY 1, 2) b ON b.sn = v.sn AND b.ship_ts = v.ship_ts
    LEFT JOIN wh_zone wz ON wz.warehouse_code = v.loc
    GROUP BY 1, 2
),

-- ------------------------------------------------ TRANSFERS (cohort by ship date) ------------------------------------------------
stn_ev AS (
    SELECT DISTINCT ship_ts, sn, loc FROM (
        SELECT TRY_TO_TIMESTAMP(x.ship_date) AS ship_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc, (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_sale_detail__transfer x
        UNION ALL
        SELECT x.ship_date, UPPER(TRIM(x.serialno)), x.locationcode, (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_sale_detail_transfer x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) WHERE sn IS NOT NULL AND ship_ts IS NOT NULL AND is_nb
),
tr_ev AS (
    SELECT DISTINCT grn_ts, sn FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__transfer_receipt x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_transfer_receipt x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) WHERE sn IS NOT NULL AND grn_ts IS NOT NULL AND is_nb
),
stn_pair AS (
    SELECT d.sn, d.ship_ts, d.loc, MIN(r.grn_ts) AS recv_ts FROM (
        SELECT s.*, LEAD(s.ship_ts) OVER (PARTITION BY s.sn ORDER BY s.ship_ts) AS next_ship FROM stn_ev s
    ) d LEFT JOIN tr_ev r ON r.sn = d.sn AND r.grn_ts::DATE >= d.ship_ts::DATE AND (d.next_ship IS NULL OR r.grn_ts < d.next_ship)
    GROUP BY 1, 2, 3
),
c_tr AS (
    SELECT p.ship_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone,
           COUNT(DISTINCT IFF(p.recv_ts IS NOT NULL, p.sn, NULL)) AS recd,
           COUNT(DISTINCT IFF(DATEDIFF('day', p.ship_ts::DATE, p.recv_ts::DATE) <= 1, p.sn, NULL)) AS t01,
           COUNT(DISTINCT IFF(DATEDIFF('day', p.ship_ts::DATE, p.recv_ts::DATE) = 2, p.sn, NULL)) AS t2,
           COUNT(DISTINCT IFF(DATEDIFF('day', p.ship_ts::DATE, p.recv_ts::DATE) >= 3, p.sn, NULL)) AS t3
    FROM stn_pair p LEFT JOIN wh_zone wz ON wz.warehouse_code = p.loc
    GROUP BY 1, 2
),

-- ------------------------------------------------ OUTPUT ------------------------------------------------
fe AS (
    SELECT GREATEST((SELECT MAX(TRY_TO_TIMESTAMP(grnregistereddate))::DATE FROM prod_db.public.pyrops_inbound_data__inward),
                    (SELECT MAX(grnregistereddate)::DATE FROM prod_db.pyrops.pyrops_inbound_data_inward WHERE NOT COALESCE(_fivetran_deleted, FALSE))) AS inward_end,
           GREATEST((SELECT MAX(TRY_TO_TIMESTAMP(creationdate))::DATE FROM prod_db.public.pyrops_gate_pass_report),
                    (SELECT MAX(creationdate)::DATE FROM prod_db.pyrops.pyrops_gate_pass_report WHERE NOT COALESCE(_fivetran_deleted, FALSE))) AS gp_end
)
, v2_log AS (
SELECT d.d AS "Date", z.zone AS "Zone",
    IFF(d.d > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fr.grn_n, 0)) AS "Fresh GRN of boxes received (gate-entry date)",
    IFF(d.d > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fp.v, 0))     AS "Fresh GRN pending of boxes received (as of now)",
    IFF(d.d > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fr.b0, 0))    AS "Fresh GRN of gate entry: D",
    IFF(d.d > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fr.b1, 0))    AS "Fresh GRN of gate entry: D+1",
    IFF(d.d > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fr.b2, 0))    AS "Fresh GRN of gate entry: D+2",
    IFF(d.d > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fr.b3, 0))    AS "Fresh GRN of gate entry: D+3 or later",
    COALESCE(rt.recv, 0)       AS "Return boxes received (Pyrops gate + ACS)",
    COALESCE(rt.by_ra, 0)      AS "Return received: by RA",
    COALESCE(rt.by_partner, 0) AS "Return received: by Partner",
    COALESCE(rt.grn_n, 0)      AS "Return GRN done of boxes received",
    COALESCE(rt.b0, 0)         AS "Return GRN of receipt: D",
    COALESCE(rt.b1, 0)         AS "Return GRN of receipt: D+1",
    COALESCE(rt.b2, 0)         AS "Return GRN of receipt: D+2",
    COALESCE(rt.b3, 0)         AS "Return GRN of receipt: D+3 or later",
    COALESCE(rt.passed, 0)     AS "Return passed QC of boxes received",
    COALESCE(rt.failed, 0)     AS "Return failed QC of boxes received",
    COALESCE(rt.pending, 0)    AS "Return GRN pending of boxes received (as of now)",
    COALESCE(rt.within_q, 0)   AS "Return GRN within 3 days of receipt",
    COALESCE(tr.recd, 0)       AS "Transfer received of boxes sent",
    COALESCE(tr.t01, 0)        AS "Transfer received of sent: D or D+1",
    COALESCE(tr.t2, 0)         AS "Transfer received of sent: D+2",
    COALESCE(tr.t3, 0)         AS "Transfer received of sent: D+3 or later",
    COALESCE(dm.dmg_n, 0)      AS "Damage reports (return GRN reject)",
    COALESCE(dm.by_ra, 0)      AS "Damage: by RA",
    COALESCE(dm.by_custody, 0) AS "Damage: Partner from Custody / RP from Custody",
    COALESCE(dm.by_idle, 0)    AS "Damage: Partner from IDLE / RP from IDLE",
    COALESCE(dm.by_customer, 0) AS "Damage: Partner from customer location",
    COALESCE(dm.rma_n, 0)      AS "Damage sent to RMA (any time)",
    COALESCE(dm.r7, 0)         AS "RMA of damage: by D+7",
    COALESCE(dm.r15, 0)        AS "RMA of damage: D+8 to D+15",
    COALESCE(dm.r30, 0)        AS "RMA of damage: D+16 to D+30",
    COALESCE(dm.r45, 0)        AS "RMA of damage: after D+30",
    COALESCE(rm.rma_done, 0)   AS "RMA done (RTV entries)",
    COALESCE(rm.back_n, 0)     AS "Received back from RMA of RMA done",
    COALESCE(rm.k15, 0)        AS "Received from RMA: by D+15",
    COALESCE(rm.k30, 0)        AS "Received from RMA: D+16 to D+30",
    COALESCE(rm.k45, 0)        AS "Received from RMA: after D+30"
FROM days d CROSS JOIN zones z CROSS JOIN fe
LEFT JOIN c_fresh fr      ON fr.log_date = d.d AND fr.zone = z.zone
LEFT JOIN c_fresh_pend fp ON fp.log_date = d.d AND fp.zone = z.zone
LEFT JOIN c_ret rt        ON rt.log_date = d.d AND rt.zone = z.zone
LEFT JOIN c_tr tr         ON tr.log_date = d.d AND tr.zone = z.zone
LEFT JOIN c_dmg dm        ON dm.log_date = d.d AND dm.zone = z.zone
LEFT JOIN c_rma rm        ON rm.log_date = d.d AND rm.zone = z.zone
)
, kp AS (SELECT DATE_TRUNC('month', p.end_date) AS kpi_from, p.end_date AS kpi_to FROM params p)

-- ============================== KPI layer ==============================
, kw AS (SELECT s.*
    FROM v2_log s, kp k WHERE s."Date" BETWEEN k.kpi_from AND k.kpi_to)
, kagg AS (SELECT COALESCE("Zone", 'All') AS z, SUM("Fresh GRN of boxes received (gate-entry date)") AS c0, SUM("Fresh GRN pending of boxes received (as of now)") AS c1, SUM("Fresh GRN of gate entry: D") AS c2, SUM("Fresh GRN of gate entry: D+1") AS c3, SUM("Fresh GRN of gate entry: D+2") AS c4, SUM("Fresh GRN of gate entry: D+3 or later") AS c5, SUM("Return boxes received (Pyrops gate + ACS)") AS c6, SUM("Return received: by RA") AS c7, SUM("Return received: by Partner") AS c8, SUM("Return GRN done of boxes received") AS c9, SUM("Return GRN of receipt: D") AS c10, SUM("Return GRN of receipt: D+1") AS c11, SUM("Return GRN of receipt: D+2") AS c12, SUM("Return GRN of receipt: D+3 or later") AS c13, SUM("Return passed QC of boxes received") AS c14, SUM("Return failed QC of boxes received") AS c15, SUM("Return GRN pending of boxes received (as of now)") AS c16, SUM("Return GRN within 3 days of receipt") AS c17, SUM("Transfer received of boxes sent") AS c18, SUM("Transfer received of sent: D or D+1") AS c19, SUM("Transfer received of sent: D+2") AS c20, SUM("Transfer received of sent: D+3 or later") AS c21, SUM("Damage reports (return GRN reject)") AS c22, SUM("Damage: by RA") AS c23, SUM("Damage: Partner from Custody / RP from Custody") AS c24, SUM("Damage: Partner from IDLE / RP from IDLE") AS c25, SUM("Damage: Partner from customer location") AS c26, SUM("Damage sent to RMA (any time)") AS c27, SUM("RMA of damage: by D+7") AS c28, SUM("RMA of damage: D+8 to D+15") AS c29, SUM("RMA of damage: D+16 to D+30") AS c30, SUM("RMA of damage: after D+30") AS c31, SUM("RMA done (RTV entries)") AS c32, SUM("Received back from RMA of RMA done") AS c33, SUM("Received from RMA: by D+15") AS c34, SUM("Received from RMA: D+16 to D+30") AS c35, SUM("Received from RMA: after D+30") AS c36
    FROM kw GROUP BY ROLLUP("Zone"))
, klong AS (
    SELECT z, 0 AS ord, 'L2' AS kpi_id, 'New GRN from supplier (H01), gate-date cohort' AS kpi_name, c0 AS v FROM kagg
    UNION ALL
    SELECT z, 1 AS ord, 'L4' AS kpi_id, 'Fresh pending for QC (as of now)' AS kpi_name, c1 AS v FROM kagg
    UNION ALL
    SELECT z, 2 AS ord, 'L5' AS kpi_id, 'Supplier TAT D %' AS kpi_name, ROUND(100 * (COALESCE(c2, 0)) / NULLIF(COALESCE(c2, 0) + COALESCE(c3, 0) + COALESCE(c4, 0) + COALESCE(c5, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 3 AS ord, 'L5' AS kpi_id, 'Supplier TAT D+1 %' AS kpi_name, ROUND(100 * (COALESCE(c3, 0)) / NULLIF(COALESCE(c2, 0) + COALESCE(c3, 0) + COALESCE(c4, 0) + COALESCE(c5, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 4 AS ord, 'L5' AS kpi_id, 'Supplier TAT D+2 %' AS kpi_name, ROUND(100 * (COALESCE(c4, 0)) / NULLIF(COALESCE(c2, 0) + COALESCE(c3, 0) + COALESCE(c4, 0) + COALESCE(c5, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 5 AS ord, 'L5' AS kpi_id, 'Supplier TAT D+3+ %' AS kpi_name, ROUND(100 * (COALESCE(c5, 0)) / NULLIF(COALESCE(c2, 0) + COALESCE(c3, 0) + COALESCE(c4, 0) + COALESCE(c5, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 6 AS ord, 'L5' AS kpi_id, 'Supplier GRN done by D+1 %' AS kpi_name, ROUND(100 * (COALESCE(c2, 0) + COALESCE(c3, 0)) / NULLIF(COALESCE(c2, 0) + COALESCE(c3, 0) + COALESCE(c4, 0) + COALESCE(c5, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 7 AS ord, 'L19' AS kpi_id, 'Return boxes received (Pyrops gate + ACS, 7-day dedup)' AS kpi_name, c6 AS v FROM kagg
    UNION ALL
    SELECT z, 8 AS ord, 'L20' AS kpi_id, 'Return received by RA' AS kpi_name, c7 AS v FROM kagg
    UNION ALL
    SELECT z, 9 AS ord, 'L20' AS kpi_id, 'Return received by Partner' AS kpi_name, c8 AS v FROM kagg
    UNION ALL
    SELECT z, 10 AS ord, 'L21' AS kpi_id, 'Return QC and GRN done (H02), receipt cohort' AS kpi_name, c9 AS v FROM kagg
    UNION ALL
    SELECT z, 11 AS ord, 'L22' AS kpi_id, 'Return TAT D (boxes)' AS kpi_name, c10 AS v FROM kagg
    UNION ALL
    SELECT z, 12 AS ord, 'L22' AS kpi_id, 'Return TAT D+1 (boxes)' AS kpi_name, c11 AS v FROM kagg
    UNION ALL
    SELECT z, 13 AS ord, 'L22' AS kpi_id, 'Return TAT D+2 (boxes)' AS kpi_name, c12 AS v FROM kagg
    UNION ALL
    SELECT z, 14 AS ord, 'L22' AS kpi_id, 'Return TAT D+3+ (boxes)' AS kpi_name, c13 AS v FROM kagg
    UNION ALL
    SELECT z, 15 AS ord, 'L22' AS kpi_id, 'Return TAT D %' AS kpi_name, ROUND(100 * (COALESCE(c10, 0)) / NULLIF(COALESCE(c9, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 16 AS ord, 'L22' AS kpi_id, 'Return TAT D+1 %' AS kpi_name, ROUND(100 * (COALESCE(c11, 0)) / NULLIF(COALESCE(c9, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 17 AS ord, 'L22' AS kpi_id, 'Return TAT D+2 %' AS kpi_name, ROUND(100 * (COALESCE(c12, 0)) / NULLIF(COALESCE(c9, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 18 AS ord, 'L22' AS kpi_id, 'Return TAT D+3+ %' AS kpi_name, ROUND(100 * (COALESCE(c13, 0)) / NULLIF(COALESCE(c9, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 19 AS ord, 'L22' AS kpi_id, 'Return GRN done by D+1 %' AS kpi_name, ROUND(100 * (COALESCE(c10, 0) + COALESCE(c11, 0)) / NULLIF(COALESCE(c9, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 20 AS ord, 'L23' AS kpi_id, 'Returns passed QC' AS kpi_name, c14 AS v FROM kagg
    UNION ALL
    SELECT z, 21 AS ord, 'L23' AS kpi_id, 'Returns failed QC' AS kpi_name, c15 AS v FROM kagg
    UNION ALL
    SELECT z, 22 AS ord, 'L24' AS kpi_id, 'Return pending for QC (cohort, as of now)' AS kpi_name, c16 AS v FROM kagg
    UNION ALL
    SELECT z, 23 AS ord, 'L25' AS kpi_id, 'QC-tested within 3 days % (of received)' AS kpi_name, ROUND(100 * (COALESCE(c17, 0)) / NULLIF(COALESCE(c6, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 24 AS ord, 'L25' AS kpi_id, 'QC pass rate on returns % (passed / received)' AS kpi_name, ROUND(100 * (COALESCE(c14, 0)) / NULLIF(COALESCE(c6, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 25 AS ord, 'L29' AS kpi_id, 'Boxes received from other warehouses (ship cohort)' AS kpi_name, c18 AS v FROM kagg
    UNION ALL
    SELECT z, 26 AS ord, 'L29' AS kpi_id, 'Transfer TAT D or D+1 %' AS kpi_name, ROUND(100 * (COALESCE(c19, 0)) / NULLIF(COALESCE(c19, 0) + COALESCE(c20, 0) + COALESCE(c21, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 27 AS ord, 'L29' AS kpi_id, 'Transfer TAT D+2 %' AS kpi_name, ROUND(100 * (COALESCE(c20, 0)) / NULLIF(COALESCE(c19, 0) + COALESCE(c20, 0) + COALESCE(c21, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 28 AS ord, 'L29' AS kpi_id, 'Transfer TAT D+3+ %' AS kpi_name, ROUND(100 * (COALESCE(c21, 0)) / NULLIF(COALESCE(c19, 0) + COALESCE(c20, 0) + COALESCE(c21, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 29 AS ord, 'L30' AS kpi_id, 'Damage reports (H14 v2)' AS kpi_name, c22 AS v FROM kagg
    UNION ALL
    SELECT z, 30 AS ord, 'L31' AS kpi_id, 'Damage origin: by RA' AS kpi_name, c23 AS v FROM kagg
    UNION ALL
    SELECT z, 31 AS ord, 'L31' AS kpi_id, 'Damage origin: Partner/RP from Custody' AS kpi_name, c24 AS v FROM kagg
    UNION ALL
    SELECT z, 32 AS ord, 'L31' AS kpi_id, 'Damage origin: Partner/RP from IDLE' AS kpi_name, c25 AS v FROM kagg
    UNION ALL
    SELECT z, 33 AS ord, 'L31' AS kpi_id, 'Damage origin: Partner from customer location' AS kpi_name, c26 AS v FROM kagg
    UNION ALL
    SELECT z, 34 AS ord, 'L32' AS kpi_id, 'Damage sent to RMA' AS kpi_name, c27 AS v FROM kagg
    UNION ALL
    SELECT z, 35 AS ord, 'L32' AS kpi_id, 'RMA done TAT % (sent to RMA / damage reports)' AS kpi_name, ROUND(100 * (COALESCE(c27, 0)) / NULLIF(COALESCE(c22, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 36 AS ord, 'L32' AS kpi_id, 'RMA by D+7 % of damage reports' AS kpi_name, ROUND(100 * (COALESCE(c28, 0)) / NULLIF(COALESCE(c22, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 37 AS ord, 'L32' AS kpi_id, 'RMA D+8 to D+15 % of damage reports' AS kpi_name, ROUND(100 * (COALESCE(c29, 0)) / NULLIF(COALESCE(c22, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 38 AS ord, 'L32' AS kpi_id, 'RMA D+16 to D+30 % of damage reports' AS kpi_name, ROUND(100 * (COALESCE(c30, 0)) / NULLIF(COALESCE(c22, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 39 AS ord, 'L32' AS kpi_id, 'RMA after D+30 % of damage reports' AS kpi_name, ROUND(100 * (COALESCE(c31, 0)) / NULLIF(COALESCE(c22, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 40 AS ord, 'L32' AS kpi_id, 'RMA done (RTV entries)' AS kpi_name, c32 AS v FROM kagg
    UNION ALL
    SELECT z, 41 AS ord, 'L32' AS kpi_id, 'Received back from RMA' AS kpi_name, c33 AS v FROM kagg
    UNION ALL
    SELECT z, 42 AS ord, 'L32' AS kpi_id, 'Received from RMA by D+15 % of RMA done' AS kpi_name, ROUND(100 * (COALESCE(c34, 0)) / NULLIF(COALESCE(c32, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 43 AS ord, 'L32' AS kpi_id, 'Received from RMA D+16 to D+30 % of RMA done' AS kpi_name, ROUND(100 * (COALESCE(c35, 0)) / NULLIF(COALESCE(c32, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 44 AS ord, 'L32' AS kpi_id, 'Received from RMA after D+30 % of RMA done' AS kpi_name, ROUND(100 * (COALESCE(c36, 0)) / NULLIF(COALESCE(c32, 0), 0), 1) AS v FROM kagg
)
SELECT kpi_id, kpi_name, MAX(IFF(z = 'All', v, NULL)) AS all_zones, MAX(IFF(z = 'Delhi', v, NULL)) AS delhi,
       MAX(IFF(z = 'Mumbai', v, NULL)) AS mumbai, MAX(IFF(z = 'Bharat', v, NULL)) AS bharat
FROM klong GROUP BY ord, kpi_id, kpi_name ORDER BY ord;
