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
-- =====================================================================================================================
WITH params AS (
    SELECT DATE '2026-09-01' AS start_date,
           DATE '2026-11-17' AS end_date,        -- last COMPLETE IST day; keep equal to lg_daily_log_all.sql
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
ORDER BY 1, CASE z.zone WHEN 'Delhi' THEN 1 WHEN 'Mumbai' THEN 2 ELSE 3 END
