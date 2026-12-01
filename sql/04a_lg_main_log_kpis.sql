-- ======================================================================================================
-- [04a] LG Daily Dashboard — 🆕 new KPIs L1, L3, L6–L18, L26–L28 (DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md §4.3; target dbt model fct_lg_daily_log)
-- Standalone, Snowflake PROD_DB. Part 1 = lg_dashboard/lg_daily_log_all.sql (Log A:BV) verbatim except params.end_date = yesterday IST (last complete day);
-- its final day x zone SELECT is kept as the CTE `log_final`. Part 2 rolls it up to month-to-date KPIs.
-- 2026-12-01 (sql/ copy): Part 1 updated to the Operating Sheet lg_daily_log_all.sql of 2026-12-01: orders created on/after params.do_cutover_date
-- (2026-11-22) come from CSP OS DEVICE_ORDERS (T_INVENTORY_REQUEST stalled 2026-11-23); DEVICE_ORDERS keyed on ORDER_ID (DISPATCH_REF NULL since
-- the 2026-11-23 re-sync). Part 2 (KPI layer) unchanged. Original: sources/slack/2026-11-19/04a_lg_main_log_kpis.sql.
-- KPI window: 1st of end_date's month .. end_date (edit `kp`). params.start_date (2026-09-01) is the event look-back start; keep it.
-- Output: kpi_id | kpi_name | all_zones | delhi | mumbai | bharat
--   sums over days for flows; "(latest day)" rows are end-of-day stocks on the last day that has a value; % rows = ratio of window sums.
-- ======================================================================================================
-- =====================================================================================================================
-- lg_daily_log_all.sql : X (Netbox Supply) Operating Sheet, tab 'LG Daily Log'  (74 columns, one row per IST day x zone; 6 QC columns added 2026-11-16)
-- Engine: Snowflake PROD_DB via Metabase database_id 113. READ-ONLY (SELECT only). ONE statement.
-- Output: Date (DATE), Zone ('Delhi' / 'Mumbai' / 'Bharat', all three on every day) + the 66 other Log headers,
--         exact header text and sheet order. Remarks is always NULL.
--
-- MERGED FROM (logic unchanged, same CTE code):
--   BLOCK 1  queries/pyrops_warehouse.sql  : H01, H10, Orders due, H03, within TAT, in full, Orders dispatched D..D+3, supplier receipt /
--                                            GRN buckets, return receipt / GRN buckets, STN sent / received / buckets, in transit
--   BLOCK 2  queries/csp_3pl.sql           : H04, within delivery TAT, Rejected, H07 requests, H09, Open / past s, H22, H14, 3PL delivered buckets
--   BLOCK 3  queries/stock_qc_loss.sql     : QC tested / passed (return-GRN line disposition), S02, S01, unscanned, H12, damaged / lost at warehouse
--   Join: spine (dates x zones) LEFT JOIN each block on (Date, Zone); every block already returns all 3 zones on every day.
--   Only structural edits vs the source files: ONE params block; zones / days / CSP-city map / warehouse map defined once and shared
--   (csp_zone == csp block zone_map; wh_zone == stock block wh_zone_map); csp block d_from / d_to renamed start_date / end_date;
--   CTE / output-column names that collide were renamed (pyrops_rows, csp_rows, stock_rows); the pyrops 'cmp:' columns and the stock
--   'diag_' columns (incl. diag_qc_putaway_*, the previous putaway-based QC proxy) are not in the output (see the commented SELECT at the bottom).
--   Zone mapping lives in csp_zone (CSP city) and wh_zone (warehouse). partner_zone (BLOCK 3) repeats the city CASE because it also needs
--   CITY IS NULL: if you change the city mapping, change it in BOTH places.
--
-- PARAMS (one block, top of file). Defaults that differ from the source files:
--   start_date 2026-09-01 (Log backfill start), end_date 2026-11-17 (last COMPLETE day; 2026-11-18 is a partial day).
--   tat_anchor_approved: NO LOG COLUMN USES IT ANY MORE (see ORDER FUNNEL below); it only drives the old dispatch-day diagnostic logic. Former meaning, default 0 (switched from 1 on 2026-11-11 by the user's session): clock starts at order creation, matching the Log headers 'ordered same day (D)'.
--   tat_anchor_approved = 1  : dispatch-TAT clock starts when Y approves the order (handshake: H03 is triggered by 'Allocation request from Y').
--                              With 0 the clock starts at order creation. Both anchors, window 2026-10-12..2026-11-11: within TAT 6,240 (approval)
--                              vs 5,745 (creation) of 6,240 H03 boxes. With 1, every order in that window was dispatched on its approval date
--                              (669 of 669 orders, per the previous dispatch-day buckets), so the metric is 100% by construction; see COLUMN_STATUS.md.
--   include_pyrops_only_dispatch = 1 : H03 = DEVICE_ORDERS dispatch UNION Pyrops dispatches not tied to a DEVICE_ORDERS order.
--   All other params as in the source files.
--
-- ORDER FUNNEL (creation-date cohort) columns: Orders due for dispatch, Dispatched (H03), Dispatched within dispatch TAT, Orders dispatched in full,
--   Orders dispatched: D / D+1 / D+2 / D+3 or later.
--   SOURCE SWITCH (2026-12-01): orders created on/after params.do_cutover_date (22 Nov; the IR feed already misses orders on 22-23 Nov) come from CSP OS DEVICE_ORDERS (do0: approved_at set,
--   quantity_approved > 0, zone = DO.CSP_ID city) instead of T_INVENTORY_REQUEST (stalled 23 Nov); Pyrops-only boxes stop at the cutover; the mask
--   uses DEVICE_ORDERS' last created date from the cutover on. Overlap check 15-21 Nov: DEVICE_ORDERS reproduced all 8 columns exactly.
--   Counted on the order CREATION date (IST), zone = order's CSP city. Due = approved orders created that day (no dispatch_tat_days shift, never the
--   approval time). In full = of those, dispatched in full as of run time; D..D+3+ = of those, last box shipped 0 / 1 / 2 / 3+ days after creation.
--   The four buckets sum to 'in full' and in full <= due on every row. tat_anchor_approved no longer affects any Log column.
--   COHORT CAVEAT: recent cohorts are incomplete (orders created in the last days have not had time to be dispatched), and orders approved after
--   the run are not in the cohort yet; the values of recent dates keep rising on later runs.
--   Dispatched (H03) = boxes of the orders created that day that have been dispatched as of run time (DEVICE_ORDERS boxes per order; Pyrops-only boxes: IR
--   creation date if the order has an IR record, else PYROPS_SALE_DETAIL.ORDERCREATIONDATE, else the ship date: 946 boxes in 1 Sep-10 Nov have no IR order and
--   take ORDERCREATIONDATE, which equals their ship date on every row; 0 boxes fall back). Dispatched within dispatch TAT = of those, IR-linked boxes shipped
--   within dispatch_tat_days of the creation date (boxes without an IR order are not counted), counted on the creation date.
--   The previous dispatch-day logic stays in the chain as c_h03_old / c_tat_old / c_due_old / c_full_old / c_ob_old (unused; commented SELECTs at the bottom).
--
-- QC columns (H02): Returns QC-tested = distinct serials on return-GRN lines (PYROPS_INBOUND_DATA__SALES_RETURN, legacy UNION new copy, deduped on
--   GRNNUMBER + serial, Normal BAU ONT/Router) with OKQUANTITY + REJECTQUANTITY + HOLDQUANTITY > 0, on the GRN date; Returns passed QC = OKQUANTITY > 0;
--   zone and feed-end masking exactly as Return GRN (H10), so tested = H10 per day x zone. Returns QC-tested within q = NULL: the disposition is
--   recorded at GRN registration, the GRN-to-QC lag is 0 and a within-q figure would be 100% by construction.
--
-- NULL (not 0) columns, by design (18): H17, First attempts within s, Returns QC-tested within q, Requests breached today, All pickup attempts, Failed attempts (H08),
--   Customer-address requests raised / attempts / attempts within sc, Damage reports validated within f, 3PL return pickups scheduled,
--   Returns reached warehouse x4, Boxes damaged / lost in 3PL transit, Remarks.   (Returns QC-tested within q: see above.) The Custody OS / Pyrops record nothing for these.
-- NULL after a feed's last row (mask_after_feed_end = 1, pyrops block only): H01 + supplier GRN buckets after 2026-10-29, Supplier boxes
--   received (gate pass) after its feed end, Return GRN (H10) + Return GRN done buckets + Returns QC-tested / passed after 2026-10-15, Boxes received from other warehouse
--   + Transfer received buckets after 2026-10-05, Boxes in transit after 2026-10-05, Boxes sent to other warehouse after 2026-11-02.
--   (the feed-end date is the table's last row of ANY item; the Netbox-filtered rows end earlier: vendor GRN 2026-07-30, STN receipt 2026-08-03.)
--
-- RUN NOTES (2026-11-11): this single statement succeeds in Snowflake (213 rows for the default window) but needs about 110-130 s
--   (compile ~36-40 s + execution ~72 s). The Metabase MCP execute_sql tool gives up after roughly 60-90 s ('The operation timed out.')
--   although the query keeps running and finishes: fetch the result with SELECT * FROM TABLE(RESULT_SCAN('<query_id>')) (24 h cache), or run
--   it in the Metabase UI / Snowflake worksheet. Runtime is almost independent of the window (31 and 71 days both ran ~2 min), so chunking by
--   month does not help; if a hard limit applies, run the three BLOCKs separately (each file in queries/ returns (Date, Zone) keyed rows).
-- Pre-October behaviour: see COLUMN_STATUS.md (bulk retrieval-request waves on 10, 11 and 14 Sep inflate H07; Custody OS audit history starts
--   mid-state before ~16 Sep; vendor GRN / STN receipt feeds are empty for Netbox items all window).
-- =====================================================================================================================
WITH params AS (
    SELECT
        DATE '2026-09-01' AS start_date,         -- first IST day of the Log backfill
        DATEADD('day', -1, CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE) AS end_date,           -- last COMPLETE IST day (2026-11-18 is a partial day)
        1   AS netbox_only,                      -- warehouse flows: 1 = Normal BAU ONT/Router only, 0 = every item
        1   AS dispatch_tat_days,                -- LG Targets T02 (placeholder)
        0   AS tat_anchor_approved,              -- NO LOG COLUMN USES IT ANY MORE (the whole order funnel is a creation-date cohort); it only drives the old dispatch-day diag logic (c_*_old, cmp). DEFAULT SWITCHED TO 0 (order creation) on 2026-11-11: the Log headers say 'ordered same day (D)', and with 1 the metric is 100% by construction. 1 = dispatch-TAT clock starts at Y's approval (handshake H03: 'Allocation request from Y'); 0 = at order creation
        1   AS include_pyrops_only_dispatch,     -- 1 = H03 = DEVICE_ORDERS dispatch UNION Pyrops dispatches not tied to a DEVICE_ORDERS order (only before do_cutover_date)
        DATE '2026-11-22' AS do_cutover_date,    -- order funnel: orders created on/after this IST date come from CSP OS DEVICE_ORDERS (approved_at set, qty approved > 0) instead of T_INVENTORY_REQUEST (feed stalled 23 Nov); no Pyrops-only boxes from this date
        3   AS delivery_tat_days,                -- LG Targets T03 (placeholder): dispatch -> CSP acceptance
        24  AS a_hours,                          -- CSP acceptance window; not used by any column
        5   AS s_days,                           -- retrieval TAT at CSP point
        5   AS sc_days,                          -- customer-address TAT (working doc 7, LG Targets 5)
        2   AS q_days,                           -- test TAT: return GRN (H10) -> QC result (H02)
        30  AS t_days,                           -- unscanned cutoff (days)
        7   AS f_days,                           -- fault validation window; not used by any column
        0   AS ir_ts_to_ist_min,                 -- minutes added to T_INVENTORY_REQUEST timestamps to get IST
        20  AS gate_entry_offset_min,            -- minutes added to PYROPS_WIOM_SALE_RETURN_REPORT.CREATED_ON (the tracker uses 20)
        1   AS mask_after_feed_end,              -- 1 = Pyrops-fed columns are NULL for dates after the feeding table's last row
        DATE '2026-10-16' AS sr_gap_start,       -- return-GRN feed gap (2026-11-13 check): no Pyrops sales-return rows for Mumbai after 15 Oct, Delhi only 23 Oct (GGN) until 6 Nov;
        DATE '2026-11-05' AS sr_gap_end,         --   the feed then resumed (GGN from 6 Nov, Saket 11 Nov), so sr_end moved to the window end. A 0 inside the gap is "no feed", not "no returns" -> NULL (non-zero values kept)
        'ORDER' AS delivery_basis                -- 'ORDER' = DEVICE_ORDERS + inventory audit (primary); 'DEVICE' = T_DEVICE_AUDIT version
),

-- ---------------------------------------------------------------------------------------------------------------
-- SHARED SPINE + ZONE MAPPINGS (the only structural change vs the three source files: their identical copies are
-- defined once). EDIT HERE: csp_zone (CSP city -> zone) and wh_zone (warehouse -> zone).
-- partner_zone further below (stock block) repeats the city CASE because it also needs CITY IS NULL; keep it in sync.
-- ---------------------------------------------------------------------------------------------------------------
zones AS (SELECT column1 AS zone FROM VALUES ('Delhi'), ('Mumbai'), ('Bharat')),
csp_zone AS (
    SELECT partner_account_id, csp_id,
           CASE UPPER(TRIM(city)) WHEN 'DELHI' THEN 'Delhi' WHEN 'MUMBAI' THEN 'Mumbai' ELSE 'Bharat' END AS zone
    FROM prod_db.public.supply_model
),
wh_zone AS (
    SELECT column1 AS warehouse_code, column2 AS zone
    FROM VALUES ('001-SAKET', 'Delhi'), ('WIOM-HQ-GGN', 'Delhi'), ('002-MUMBAI', 'Mumbai')
),
wh_zone_map AS (SELECT warehouse_code AS wh, zone FROM wh_zone),      -- name used by the stock block
zone_map AS (SELECT partner_account_id, csp_id, zone FROM csp_zone),   -- name used by the csp block
days AS (   -- d = IST day, d_end = first instant of the next day (exclusive end-of-day cut-off)
    SELECT DATEADD('day', g.i, p.start_date) AS d, DATEADD('day', g.i + 1, p.start_date) AS d_end
    FROM params p
    CROSS JOIN (SELECT ROW_NUMBER() OVER (ORDER BY SEQ4()) - 1 AS i FROM TABLE(GENERATOR(ROWCOUNT => 1000))) g
    WHERE DATEADD('day', g.i, p.start_date) <= p.end_date
),
dates AS (SELECT d AS log_date FROM days),

-- ==============================================================================================================
-- BLOCK 1 / 3 : WAREHOUSE FLOWS + FORWARD DISPATCH  (from queries/pyrops_warehouse.sql; logic unchanged)
-- ==============================================================================================================
-- ------------------------------ Pyrops event streams (legacy UNION newer) ------------------------------
inward_ev AS (   -- vendor GRN
    SELECT DISTINCT grn_ts, sn, loc, invoiceno, itemno, vehicle_ts
    FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc,
               x.invoiceno, x.itemno, TRY_TO_TIMESTAMP(x.vehiclearrivaldatetime) AS vehicle_ts,
               (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__inward x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), x.locationcode, x.invoiceno, x.itemno, x.vehiclearrivaldatetime,
               (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_inward x
        WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e, params p
    WHERE e.sn IS NOT NULL AND e.grn_ts IS NOT NULL AND (p.netbox_only = 0 OR e.is_nb)
),
sr_ev AS (       -- return GRN (sales return)
    SELECT DISTINCT grn_ts, sn, loc
    FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc,
               (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__sales_return x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), x.locationcode,
               (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_sales_return x
        WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e, params p
    WHERE e.sn IS NOT NULL AND e.grn_ts IS NOT NULL AND (p.netbox_only = 0 OR e.is_nb)
),
tr_ev AS (       -- STN receipt (transfer receipt)
    SELECT DISTINCT grn_ts, sn, loc
    FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc,
               (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__transfer_receipt x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), x.locationcode,
               (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_transfer_receipt x
        WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e, params p
    WHERE e.sn IS NOT NULL AND e.grn_ts IS NOT NULL AND (p.netbox_only = 0 OR e.is_nb)
),
sd_ev AS (       -- dispatch to partner (sale detail); CUSTOMERNO = partner account id
    SELECT DISTINCT ship_ts, sn, loc, orderid, customerno
    FROM (
        SELECT TRY_TO_TIMESTAMP(x.ship_date) AS ship_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc,
               x.orderid, x.customerno,
               (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_sale_detail x
        UNION ALL
        SELECT x.ship_date, UPPER(TRIM(x.serialno)), x.locationcode, x.orderid, x.customerno,
               (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_sale_detail x
        WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e, params p
    WHERE e.sn IS NOT NULL AND e.ship_ts IS NOT NULL AND (p.netbox_only = 0 OR e.is_nb)
),
stn_ev AS (      -- STN dispatch (sale detail transfer); CUSTOMERNO = destination warehouse
    SELECT DISTINCT ship_ts, sn, loc, dest, orderid
    FROM (
        SELECT TRY_TO_TIMESTAMP(x.ship_date) AS ship_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc,
               x.customerno AS dest, x.orderid,
               (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_sale_detail__transfer x
        UNION ALL
        SELECT x.ship_date, UPPER(TRIM(x.serialno)), x.locationcode, x.customerno, x.orderid,
               (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_sale_detail_transfer x
        WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e, params p
    WHERE e.sn IS NOT NULL AND e.ship_ts IS NOT NULL AND (p.netbox_only = 0 OR e.is_nb)
),
gate_pass AS (   -- supplier gate pass (physical arrival of a supplier shipment, before GRN)
    SELECT DISTINCT gp_no, creation_ts, loc, invoiceno, itemno, qty
    FROM (
        SELECT x.no AS gp_no, TRY_TO_TIMESTAMP(x.creationdate) AS creation_ts, x.locationcode AS loc, x.invoiceno, x.itemno,
               x.totalgatepassqty AS qty, (x.description2 = 'Normal BAU') AS is_bau
        FROM prod_db.public.pyrops_gate_pass_report x
        UNION ALL
        SELECT x.no, x.creationdate, x.locationcode, x.invoiceno, x.itemno, x.totalgatepassqty, (x.description_2 = 'Normal BAU')
        FROM prod_db.pyrops.pyrops_gate_pass_report x
        WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e, params p
    WHERE e.creation_ts IS NOT NULL
      AND (p.netbox_only = 0 OR (e.is_bau AND e.itemno IN (SELECT itemno FROM inward_ev)))   -- inward_ev is already Netbox-only
),
gate_entry AS (  -- physical return receipt at warehouse gate ('RETURNED_GATE_ENTRY' in the tracker)
    SELECT DISTINCT REGEXP_REPLACE(UPPER(TRIM(g.device_id)), '[.]0$', '') AS sn,
           DATEADD('minute', p.gate_entry_offset_min, TRY_TO_TIMESTAMP(g.created_on)) AS recv_ts,
           g.client AS loc
    FROM prod_db.public.pyrops_wiom_sale_return_report g, params p
    WHERE NULLIF(TRIM(g.device_id), '') IS NOT NULL AND TRY_TO_TIMESTAMP(g.created_on) IS NOT NULL
      AND (p.netbox_only = 0 OR (g.description2 = 'Normal BAU' AND g.no2 IN ('ONT','Router')))
),

-- last row held by each feeding table (any item, before the Netbox filter); used to NULL out later dates
fe AS (
    SELECT
        GREATEST((SELECT MAX(TRY_TO_TIMESTAMP(grnregistereddate))::DATE FROM prod_db.public.pyrops_inbound_data__inward),
                 (SELECT MAX(grnregistereddate)::DATE FROM prod_db.pyrops.pyrops_inbound_data_inward WHERE NOT COALESCE(_fivetran_deleted, FALSE))) AS inward_end,
        GREATEST((SELECT MAX(TRY_TO_TIMESTAMP(grnregistereddate))::DATE FROM prod_db.public.pyrops_inbound_data__sales_return),
                 (SELECT MAX(grnregistereddate)::DATE FROM prod_db.pyrops.pyrops_inbound_data_sales_return WHERE NOT COALESCE(_fivetran_deleted, FALSE))) AS sr_end,
        GREATEST((SELECT MAX(TRY_TO_TIMESTAMP(grnregistereddate))::DATE FROM prod_db.public.pyrops_inbound_data__transfer_receipt),
                 (SELECT MAX(grnregistereddate)::DATE FROM prod_db.pyrops.pyrops_inbound_data_transfer_receipt WHERE NOT COALESCE(_fivetran_deleted, FALSE))) AS tr_end,
        GREATEST((SELECT MAX(TRY_TO_TIMESTAMP(ship_date))::DATE FROM prod_db.public.pyrops_sale_detail),
                 (SELECT MAX(ship_date)::DATE FROM prod_db.pyrops.pyrops_sale_detail WHERE NOT COALESCE(_fivetran_deleted, FALSE))) AS sd_end,
        GREATEST((SELECT MAX(TRY_TO_TIMESTAMP(ship_date))::DATE FROM prod_db.public.pyrops_sale_detail__transfer),
                 (SELECT MAX(ship_date)::DATE FROM prod_db.pyrops.pyrops_sale_detail_transfer WHERE NOT COALESCE(_fivetran_deleted, FALSE))) AS stn_end,
        GREATEST((SELECT MAX(TRY_TO_TIMESTAMP(creationdate))::DATE FROM prod_db.public.pyrops_gate_pass_report),
                 (SELECT MAX(creationdate)::DATE FROM prod_db.pyrops.pyrops_gate_pass_report WHERE NOT COALESCE(_fivetran_deleted, FALSE))) AS gp_end,
        (SELECT MAX(TRY_TO_TIMESTAMP(created_on))::DATE FROM prod_db.public.pyrops_wiom_sale_return_report) AS ge_end,
        (SELECT MAX(added_time)::DATE FROM prod_db.public.t_inventory_request) AS ir_end,
        (SELECT MAX(CONVERT_TIMEZONE('Asia/Kolkata', dispatched_at)::DATE)
           FROM prod_db.csp_asset_custody_service_csp_asset_custody_service.device_orders WHERE _fivetran_active) AS do_end,
        (SELECT MAX(CONVERT_TIMEZONE('Asia/Kolkata', created_at)::DATE)
           FROM prod_db.csp_asset_custody_service_csp_asset_custody_service.device_orders WHERE _fivetran_active) AS do_created_end
),

-- ====================================================================================================
-- FORWARD FLOW (NEW): T_INVENTORY_REQUEST + DEVICE_ORDERS            (all warehouses, incl. WIOM-HQ-GGN)
-- ====================================================================================================
sd_ocd AS (   -- Pyrops order creation date per dispatched box (legacy PUBLIC text copy UNION new PYROPS timestamp copy); used for Pyrops-only dispatches with no IR order
    SELECT sn, ship_ts, orderid, MIN(ocd) AS ocd_ts
    FROM (
        SELECT UPPER(TRIM(x.serialno)) AS sn, TRY_TO_TIMESTAMP(x.ship_date) AS ship_ts, x.orderid, TRY_TO_TIMESTAMP(x.ordercreationdate) AS ocd
        FROM prod_db.public.pyrops_sale_detail x
        UNION ALL
        SELECT UPPER(TRIM(x.serialno)), x.ship_date, x.orderid, x.ordercreationdate
        FROM prod_db.pyrops.pyrops_sale_detail x
        WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    )
    WHERE sn IS NOT NULL AND ship_ts IS NOT NULL AND ocd IS NOT NULL
    GROUP BY 1, 2, 3
),
do_ord AS (   -- one row per dispatched ACS order. DO.ORDER_ID (was DISPATCH_REF until the 2026-11-23 re-sync) = IR.ORDER_ID (REQUEST_ID does not match). NETBOX_IDS size = QUANTITY_APPROVED.
    SELECT d.order_id AS order_id, d.csp_id, d.netbox_ids,
           CONVERT_TIMEZONE('Asia/Kolkata', d.approved_at)::TIMESTAMP_NTZ   AS approved_ts,
           CONVERT_TIMEZONE('Asia/Kolkata', d.dispatched_at)::TIMESTAMP_NTZ AS dispatched_ts
    FROM prod_db.csp_asset_custody_service_csp_asset_custody_service.device_orders d
    WHERE d._fivetran_active AND d.dispatched_at IS NOT NULL AND d.order_id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY d.order_id ORDER BY d.dispatched_at DESC) = 1
),
ir0 AS (      -- approved orders (STATUS >= 30; -10 = declined, 10 = new) with a positive approved quantity, created before do_cutover_date
    SELECT t.id::STRING AS ir_id, t.order_id, t.lco_account_id,
           DATEADD('minute', p.ir_ts_to_ist_min, t.added_time) AS created_ts,
           COALESCE(t.approved_router_quantity, 0) + COALESCE(t.onu_quantity, 0) AS req_qty
    FROM prod_db.public.t_inventory_request t CROSS JOIN params p
    WHERE NOT COALESCE(t._fivetran_deleted, FALSE) AND TRY_TO_NUMBER(t.status) >= 30
      AND COALESCE(t.approved_router_quantity, 0) + COALESCE(t.onu_quantity, 0) > 0
      AND DATEADD('minute', p.ir_ts_to_ist_min, t.added_time)::DATE < p.do_cutover_date
),
do0 AS (      -- CSP OS DEVICE_ORDERS created on/after do_cutover_date that passed the cap check (approved_at set: APPROVED / DISPATCHED / FULFILLED, or
              -- REJECTED by TIMEOUT after dispatch; asset-custody-prd-v1.4 device_order.status) with a positive approved quantity
    SELECT d.request_id AS ir_id, d.order_id, d.csp_id, d.quantity_approved AS req_qty,
           CONVERT_TIMEZONE('Asia/Kolkata', d.created_at)::TIMESTAMP_NTZ  AS created_ts,
           CONVERT_TIMEZONE('Asia/Kolkata', d.approved_at)::TIMESTAMP_NTZ AS approved_ts
    FROM prod_db.csp_asset_custody_service_csp_asset_custody_service.device_orders d CROSS JOIN params p
    WHERE d._fivetran_active AND d.approved_at IS NOT NULL AND COALESCE(d.quantity_approved, 0) > 0 AND d.order_id IS NOT NULL
      AND CONVERT_TIMEZONE('Asia/Kolkata', d.created_at)::DATE >= p.do_cutover_date
      AND NOT EXISTS (SELECT 1 FROM ir0 r WHERE r.order_id = d.order_id)
    QUALIFY ROW_NUMBER() OVER (PARTITION BY d.order_id ORDER BY d.updated_at DESC) = 1
),
ord_z AS (    -- order + zone (DO.CSP_ID -> supply_model.csp_id, else IR.LCO_ACCOUNT_ID -> partner_account_id, else Bharat) + TAT anchor
    SELECT r.ir_id, r.order_id, r.req_qty, r.created_ts,
           IFF(p.tat_anchor_approved = 1, COALESCE(d.approved_ts, r.created_ts), r.created_ts) AS anchor_ts,
           COALESCE(czc.zone, czp.zone, 'Bharat') AS zone
    FROM ir0 r CROSS JOIN params p
    LEFT JOIN do_ord d ON d.order_id = r.order_id
    LEFT JOIN csp_zone czc ON czc.csp_id = d.csp_id
    LEFT JOIN csp_zone czp ON czp.partner_account_id = r.lco_account_id
    UNION ALL
    SELECT o.ir_id, o.order_id, o.req_qty, o.created_ts,
           IFF(p.tat_anchor_approved = 1, o.approved_ts, o.created_ts) AS anchor_ts,
           COALESCE(cz.zone, 'Bharat') AS zone
    FROM do0 o CROSS JOIN params p
    LEFT JOIN csp_zone cz ON cz.csp_id = o.csp_id
),
disp_do AS (  -- one row per dispatched box of a DEVICE_ORDERS order
    SELECT 'DEVICE_ORDERS' AS src, UPPER(TRIM(f.value::STRING)) AS sn, x.dispatched_ts AS disp_ts, x.order_id, x.zone, x.anchor_ts,
           x.created_ts AS ir_ts, x.created_ts AS coh_ts, 'IR' AS coh_src   -- ir_ts = IR creation time; coh_ts = cohort (creation) time
    FROM (SELECT d.order_id, d.netbox_ids, d.dispatched_ts, o.zone, o.anchor_ts, o.created_ts
          FROM do_ord d JOIN ord_z o ON o.order_id = d.order_id) x,
         LATERAL FLATTEN(input => x.netbox_ids) f
),
disp_py AS (  -- Pyrops dispatches whose order is NOT a DEVICE_ORDERS order (Sales Pilot boxes, SYSTEM IR orders). Zone: IR order, else CUSTOMERNO, else Bharat.
    SELECT 'PYROPS_ONLY' AS src, s.sn, s.ship_ts AS disp_ts, s.orderid AS order_id,
           COALESCE(o.zone, cz.zone, 'Bharat') AS zone, o.anchor_ts,
           o.created_ts AS ir_ts, COALESCE(o.created_ts, oc.ocd_ts, s.ship_ts) AS coh_ts,
           IFF(o.created_ts IS NOT NULL, 'IR', IFF(oc.ocd_ts IS NOT NULL, 'PYROPS_ORDERCREATIONDATE', 'SHIP_DATE_FALLBACK')) AS coh_src
    FROM sd_ev s CROSS JOIN params p
    LEFT JOIN ord_z o ON o.order_id = s.orderid
    LEFT JOIN sd_ocd oc ON oc.sn = s.sn AND oc.ship_ts = s.ship_ts AND oc.orderid = s.orderid
    LEFT JOIN csp_zone cz ON cz.partner_account_id = TRY_TO_NUMBER(s.customerno)
    WHERE p.include_pyrops_only_dispatch = 1
      AND NOT EXISTS (SELECT 1 FROM do_ord d WHERE d.order_id = s.orderid)
      AND COALESCE(o.created_ts, oc.ocd_ts, s.ship_ts)::DATE < p.do_cutover_date
),
disp_ev AS (SELECT src, sn, disp_ts, order_id, zone, anchor_ts, ir_ts, coh_ts, coh_src FROM disp_do UNION ALL SELECT src, sn, disp_ts, order_id, zone, anchor_ts, ir_ts, coh_ts, coh_src FROM disp_py),
ord_disp AS (SELECT order_id, COUNT(DISTINCT sn) AS boxes, MAX(disp_ts)::DATE AS last_disp FROM disp_ev WHERE order_id IS NOT NULL GROUP BY 1),
ord AS (
    SELECT o.ir_id, o.zone, o.req_qty, o.created_ts::DATE AS created_date, o.anchor_ts::DATE AS anchor_date,
           DATEADD('day', p.dispatch_tat_days, o.anchor_ts::DATE) AS due_date, d.boxes, d.last_disp
    FROM ord_z o CROSS JOIN params p LEFT JOIN ord_disp d ON d.order_id = o.order_id
),

-- ====================================================================================================
-- COMPARISON BLOCK (OLD): forward flow from PYROPS SALE_DETAIL only (misses every WIOM-HQ-GGN dispatch). Output columns "cmp: ..."
-- ====================================================================================================
cmp_sd_z AS (
    SELECT s.ship_ts, s.sn, s.orderid, COALESCE(cz.zone, 'Bharat') AS zone
    FROM sd_ev s LEFT JOIN csp_zone cz ON cz.partner_account_id = TRY_TO_NUMBER(s.customerno)
),
cmp_h03 AS (SELECT ship_ts::DATE AS log_date, zone, COUNT(DISTINCT sn) AS v FROM cmp_sd_z GROUP BY 1, 2),
-- ------------------------------ Return flow: CSP the box came from -> zone ------------------------------
ret_ev AS (   -- return events in the window that need a CSP (GRN events and gate entries)
    SELECT 'grn' AS kind, sn, grn_ts AS ev_ts FROM sr_ev, params p WHERE grn_ts::DATE BETWEEN p.start_date AND p.end_date
    UNION ALL
    SELECT 'gate', sn, recv_ts FROM gate_entry, params p WHERE recv_ts::DATE <= p.end_date   -- all history: 'Return pending for QC, over 30 days' needs the zone of old gate entries
),
audit_lco AS (
    SELECT UPPER(TRIM(a.device_id)) AS sn, CONVERT_TIMEZONE('UTC', a.modified_time)::TIMESTAMP_NTZ AS ts_utc, a.lco_account_id
    FROM prod_db.public.t_device_audit a
    WHERE a.lco_account_id IS NOT NULL AND NOT COALESCE(a._fivetran_deleted, FALSE)
      AND UPPER(TRIM(a.device_id)) IN (SELECT sn FROM ret_ev)
),
ret_csp AS (  -- latest audit CSP on/before the return event (event is IST wall-clock -> UTC instant)
    SELECT e.kind, e.sn, e.ev_ts, MAX_BY(a.lco_account_id, a.ts_utc) AS csp_id
    FROM ret_ev e
    LEFT JOIN audit_lco a ON a.sn = e.sn AND a.ts_utc <= CONVERT_TIMEZONE('Asia/Kolkata', 'UTC', e.ev_ts)::TIMESTAMP_NTZ
    GROUP BY e.kind, e.sn, e.ev_ts
),
ret_z AS (
    SELECT r.kind, r.sn, r.ev_ts, r.csp_id, COALESCE(cz.zone, 'Bharat') AS zone
    FROM ret_csp r LEFT JOIN csp_zone cz ON cz.partner_account_id = r.csp_id
),

-- ------------------------------ Metric blocks, keyed (log_date, zone) ------------------------------

-- ===== "New GRN from supplier (H01)" =====
-- Boxes (distinct serials) on a vendor GRN (INWARD, GRNREGISTEREDDATE) per IST day. Zone = receiving WH.
c_h01 AS (
    SELECT i.grn_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone, COUNT(DISTINCT i.sn) AS v
    FROM inward_ev i LEFT JOIN wh_zone wz ON wz.warehouse_code = i.loc GROUP BY 1, 2
),

-- ===== "Return received (H10)"  (was "Return GRN (H10)", renamed 2026-11-16; logic unchanged) =====
-- Boxes received on a sales return (PYROPS_INBOUND_DATA__SALES_RETURN, both copies; GRNREGISTEREDDATE = the return date) per IST day.
-- Zone = CSP the box came from (latest T_DEVICE_AUDIT LCO before the return).
c_h10 AS (
    SELECT s.grn_ts::DATE AS log_date, z.zone, COUNT(DISTINCT s.sn) AS v
    FROM sr_ev s JOIN ret_z z ON z.kind = 'grn' AND z.sn = s.sn AND z.ev_ts = s.grn_ts GROUP BY 1, 2
),

-- ===== "Return pending for QC, up to 30 days (end of day)" / "Return pending for QC, over 30 days (end of day)"  (added 2026-11-16, split same day) =====
-- Boxes gate-entered as returns (PYROPS_WIOM_SALE_RETURN_REPORT, +gate_entry_offset_min) with no SALES_RETURN GRN (= QC result) yet at end of day.
-- A gate entry closes at the first return GRN of the same serial on/after its date, or at the serial's next gate entry. Split by gate-entry age at end
-- of day: up to t_days (30) / older. Over-30 is the stuck backlog (Aug-Sep 2026 drive at 001-SAKET never GRN'd in Pyrops, plus older entries since
-- Sep 2025); it grows as up-to-30 boxes age past 30 days, so the two together never drop unless a GRN arrives. Zone = CSP the box came from (audit).
ge_iv AS (
    SELECT g.sn, g.recv_ts, LEAD(g.recv_ts) OVER (PARTITION BY g.sn ORDER BY g.recv_ts) AS next_ge FROM gate_entry g
),
ge_close AS (
    SELECT i.sn, i.recv_ts, i.next_ge, MIN(s.grn_ts) AS first_grn
    FROM ge_iv i LEFT JOIN sr_ev s ON s.sn = i.sn AND s.grn_ts::DATE >= i.recv_ts::DATE
    GROUP BY 1, 2, 3
),
c_rpend AS (
    SELECT dy.d AS log_date, z.zone,
           COUNT(DISTINCT IFF(c.recv_ts >= DATEADD('day', -p.t_days, dy.d_end), c.sn, NULL)) AS v,
           COUNT(DISTINCT IFF(c.recv_ts <  DATEADD('day', -p.t_days, dy.d_end), c.sn, NULL)) AS v_old
    FROM days dy CROSS JOIN params p
    JOIN ge_close c ON c.recv_ts < dy.d_end
                   AND (c.first_grn IS NULL OR c.first_grn >= dy.d_end) AND (c.next_ge IS NULL OR c.next_ge >= dy.d_end)
    JOIN ret_z z ON z.kind = 'gate' AND z.sn = c.sn AND z.ev_ts = c.recv_ts
    GROUP BY 1, 2
),

-- ===== "Fresh GRN passed QC" / "Fresh GRN failed QC" / "Fresh pending for QC, end of day"  (added 2026-11-16) =====
-- Supplier GRN lines (PYROPS_INBOUND_DATA__INWARD, both copies, deduped on GRNNUMBER + serial): passed = OKQUANTITY > 0, failed = REJECTQUANTITY > 0,
-- dated by the gate entry = first PYROPS_GATE_PASS_REPORT (both copies) CREATIONDATE for the same INVOICENO + ITEMNO (no gate pass -> GRN date).
-- Pending = gate-pass quantity of the last t_days not yet GRN'd at end of day (gate qty - distinct GRN'd serials, per invoice + item, floor 0).
-- Zone = receiving warehouse. No Netbox supplier GRN / gate pass since 2026-07-30, so all three are 0 in the current window.
fresh_qc_lines AS (
    SELECT grn_ts, sn, loc, invoiceno, itemno, ok_q, rej_q
    FROM (
        SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, x.locationcode AS loc, x.invoiceno, x.itemno, x.grnnumber AS grn_no,
               x.okquantity AS ok_q, x.rejectquantity AS rej_q, (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_inbound_data__inward x
        UNION ALL
        SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), x.locationcode, x.invoiceno, x.itemno, x.grnnumber, x.okquantity, x.rejectquantity,
               (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_inbound_data_inward x
        WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) e, params p
    WHERE e.sn IS NOT NULL AND e.grn_ts IS NOT NULL AND (p.netbox_only = 0 OR e.is_nb)
    QUALIFY ROW_NUMBER() OVER (PARTITION BY e.grn_no, e.sn ORDER BY e.grn_ts) = 1
),
gp_first AS (SELECT invoiceno, itemno, MIN(creation_ts) AS first_gate_ts, SUM(qty) AS gp_qty, MIN(loc) AS loc FROM gate_pass GROUP BY 1, 2),
c_fqc AS (
    SELECT COALESCE(g.first_gate_ts, f.grn_ts)::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone,
           COUNT(DISTINCT IFF(COALESCE(f.ok_q, 0) > 0, f.sn, NULL)) AS passed,
           COUNT(DISTINCT IFF(COALESCE(f.rej_q, 0) > 0, f.sn, NULL)) AS failed
    FROM fresh_qc_lines f
    LEFT JOIN gp_first g ON g.invoiceno = f.invoiceno AND g.itemno = f.itemno
    LEFT JOIN wh_zone wz ON wz.warehouse_code = f.loc
    GROUP BY 1, 2
),
fpend_k AS (
    SELECT dy.d, g.invoiceno, g.itemno, g.loc, g.gp_qty, COUNT(DISTINCT i.sn) AS grn_n
    FROM days dy CROSS JOIN params p
    JOIN gp_first g ON g.first_gate_ts < dy.d_end AND g.first_gate_ts >= DATEADD('day', -p.t_days, dy.d_end)
    LEFT JOIN inward_ev i ON i.invoiceno = g.invoiceno AND i.itemno = g.itemno AND i.grn_ts < dy.d_end
    GROUP BY 1, 2, 3, 4, 5
),
c_fpend AS (
    SELECT k.d AS log_date, COALESCE(wz.zone, 'Bharat') AS zone, SUM(GREATEST(0, k.gp_qty - k.grn_n)) AS v
    FROM fpend_k k LEFT JOIN wh_zone wz ON wz.warehouse_code = k.loc GROUP BY 1, 2
),

-- ===== "Orders due for dispatch"   [FUNNEL: creation-date cohort] =====
-- Approved IR orders (status >= 30, approved qty > 0) counted on the order CREATION date (IR.ADDED_TIME = DO.CREATED_AT, IST). No
-- dispatch_tat_days shift and no approval anchor (tat_anchor_approved does NOT affect this column). Zone = order's CSP city.
-- Cohort view: recent cohorts are incomplete (orders created in the last days have not had time to be dispatched), and orders approved
-- after the run are not in the cohort yet.
c_due AS (
    SELECT created_date AS log_date, zone, COUNT(*) AS v FROM ord GROUP BY 1, 2
),
-- Previous definition (dispatch-day logic, DIAGNOSTIC ONLY, not output): orders counted on due date = anchor date + dispatch_tat_days.
c_due_old AS (
    SELECT due_date AS log_date, zone, COUNT(*) AS v FROM ord GROUP BY 1, 2
),

-- ===== "Dispatched (H03)"   [FUNNEL: creation-date cohort] =====
-- Boxes (distinct serials) of the orders created on the row's date (IR.ADDED_TIME = DO.CREATED_AT, IST) that have been dispatched as of run time,
-- counted on the order CREATION date: the DEVICE_ORDERS.NETBOX_IDS boxes of each order; plus, if include_pyrops_only_dispatch = 1, Pyrops dispatches
-- whose order is not a DEVICE_ORDERS order: boxes of an IR-linked order go to the IR creation date; boxes with no IR order (Sales Pilot / SYSTEM)
-- go to PYROPS_SALE_DETAIL.ORDERCREATIONDATE (legacy text / new timestamp copy; present on every row 1 Sep-10 Nov, and equal to the ship date on every row),
-- else to the ship date (fallback, coh_src = 'SHIP_DATE_FALLBACK'; 0 boxes in 1 Sep-10 Nov). Zone = order's CSP city. All warehouses.
-- Cohort view: recent days are incomplete (orders created in the last days may not be dispatched yet) and orders approved after the run are not in yet.
c_h03 AS (
    SELECT coh_ts::DATE AS log_date, zone, COUNT(DISTINCT sn) AS v FROM disp_ev GROUP BY 1, 2
),
-- Previous definition (dispatch-day logic, DIAGNOSTIC ONLY, not output): boxes counted on the dispatch date.
c_h03_old AS (
    SELECT disp_ts::DATE AS log_date, zone, COUNT(DISTINCT sn) AS v FROM disp_ev GROUP BY 1, 2
),

-- ===== "Dispatched within dispatch TAT"   [FUNNEL: creation-date cohort] =====
-- Of the H03 cohort boxes of the day: boxes of an IR-linked order dispatched no later than the IR creation date + dispatch_tat_days, counted on the
-- CREATION date. Boxes with no IR order (Sales Pilot / SYSTEM) are NOT counted here (they stay in H03). tat_anchor_approved does NOT apply to this column.
c_tat AS (
    SELECT ir_ts::DATE AS log_date, zone, COUNT(DISTINCT sn) AS v
    FROM disp_ev, params p
    WHERE ir_ts IS NOT NULL AND disp_ts::DATE <= DATEADD('day', p.dispatch_tat_days, ir_ts::DATE)
    GROUP BY 1, 2
),
-- Previous definition (dispatch-day logic with the tat_anchor_approved anchor, DIAGNOSTIC ONLY, not output): counted on the dispatch date.
c_tat_old AS (
    SELECT disp_ts::DATE AS log_date, zone, COUNT(DISTINCT sn) AS v
    FROM disp_ev, params p
    WHERE anchor_ts IS NOT NULL AND disp_ts::DATE <= DATEADD('day', p.dispatch_tat_days, anchor_ts::DATE)
    GROUP BY 1, 2
),

-- ===== "Orders dispatched in full"   [FUNNEL: creation-date cohort] =====
-- Of the orders created on the row's date (see "Orders due for dispatch"), the number dispatched in full as of run time: distinct dispatched
-- serials >= approved quantity (IR approved qty = DO.QUANTITY_APPROVED; every dispatched DEVICE_ORDERS order has NETBOX_IDS size =
-- QUANTITY_APPROVED, so "in full" equals "dispatched" for DO orders). Counted on the CREATION date, so in full <= orders due on every row.
c_full AS (
    SELECT created_date AS log_date, zone, COUNT_IF(boxes >= req_qty) AS v
    FROM ord WHERE last_disp IS NOT NULL GROUP BY 1, 2
),
-- Previous definition (dispatch-day logic, DIAGNOSTIC ONLY, not output): counted on the date of the last box dispatch.
c_full_old AS (
    SELECT last_disp AS log_date, zone, COUNT_IF(boxes >= req_qty) AS v
    FROM ord WHERE last_disp IS NOT NULL GROUP BY 1, 2
),

-- ===== "Orders dispatched: ordered same day (D)" / "Orders dispatched: D+1" / "Orders dispatched: D+2" / "Orders dispatched: D+3 or later"
--       [FUNNEL: creation-date cohort] =====
-- Of the orders dispatched in full (as of run time), bucketed by calendar days from the order CREATION date to the date of the last box
-- (DISPATCHED_AT, IST; 0 / 1 / 2 / 3+; a negative gap counts as 0), counted on the CREATION date. The four buckets sum to "Orders
-- dispatched in full" on every row. Zone = order's CSP city. Recent cohorts are incomplete (not yet dispatched orders are in no bucket).
c_ob AS (
    SELECT created_date AS log_date, zone,
           COUNT_IF(GREATEST(0, DATEDIFF('day', created_date, last_disp)) = 0) AS b0,
           COUNT_IF(DATEDIFF('day', created_date, last_disp) = 1) AS b1,
           COUNT_IF(DATEDIFF('day', created_date, last_disp) = 2) AS b2,
           COUNT_IF(DATEDIFF('day', created_date, last_disp) >= 3) AS b3
    FROM ord WHERE last_disp IS NOT NULL AND boxes >= req_qty GROUP BY 1, 2
),
-- Previous definition (dispatch-day logic, DIAGNOSTIC ONLY, not output): all orders with a dispatch, counted on the dispatch date,
-- bucketed from the (anchor-dependent) anchor date.
c_ob_old AS (
    SELECT last_disp AS log_date, zone,
           COUNT_IF(GREATEST(0, DATEDIFF('day', anchor_date, last_disp)) = 0) AS b0,
           COUNT_IF(DATEDIFF('day', anchor_date, last_disp) = 1) AS b1,
           COUNT_IF(DATEDIFF('day', anchor_date, last_disp) = 2) AS b2,
           COUNT_IF(DATEDIFF('day', anchor_date, last_disp) >= 3) AS b3
    FROM ord WHERE last_disp IS NOT NULL GROUP BY 1, 2
),

-- ===== "Supplier boxes received at warehouse (physical, before GRN)" =====
-- Supplier gate pass (PYROPS_GATE_PASS_REPORT, CREATIONDATE) quantity for Netbox device items, per IST day. Zone = receiving WH.
-- Proxy: gate-pass quantity (TOTALGATEPASSQTY), not scanned boxes.
c_srecv AS (
    SELECT g.creation_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone, SUM(g.qty) AS v
    FROM gate_pass g LEFT JOIN wh_zone wz ON wz.warehouse_code = g.loc GROUP BY 1, 2
),

-- ===== "Supplier GRN done: received same day (D)" / "Supplier GRN done: D+1" / "Supplier GRN done: D+2" / "Supplier GRN done: D+3 or later" =====
-- Each GRN'd box (by GRN day) bucketed by days from physical receipt to GRN. Receipt date = first gate pass for the same INVOICENO +
-- ITEMNO, else INWARD.VEHICLEARRIVALDATETIME. Boxes with neither are not bucketed (buckets sum <= H01). Zone = receiving WH.
grn_recv AS (
    SELECT i.sn, i.grn_ts, i.loc, MIN(COALESCE(g.first_gate_ts, i.vehicle_ts))::DATE AS recv_date
    FROM inward_ev i
    LEFT JOIN (SELECT invoiceno, itemno, MIN(creation_ts) AS first_gate_ts FROM gate_pass GROUP BY 1, 2) g
           ON g.invoiceno = i.invoiceno AND g.itemno = i.itemno
    GROUP BY i.sn, i.grn_ts, i.loc
),
c_sb AS (
    SELECT r.grn_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone,
           COUNT(DISTINCT IFF(GREATEST(0, DATEDIFF('day', r.recv_date, r.grn_ts::DATE)) = 0, r.sn, NULL)) AS b0,
           COUNT(DISTINCT IFF(DATEDIFF('day', r.recv_date, r.grn_ts::DATE) = 1, r.sn, NULL)) AS b1,
           COUNT(DISTINCT IFF(DATEDIFF('day', r.recv_date, r.grn_ts::DATE) = 2, r.sn, NULL)) AS b2,
           COUNT(DISTINCT IFF(DATEDIFF('day', r.recv_date, r.grn_ts::DATE) >= 3, r.sn, NULL)) AS b3
    FROM grn_recv r LEFT JOIN wh_zone wz ON wz.warehouse_code = r.loc
    WHERE r.recv_date IS NOT NULL GROUP BY 1, 2
),

-- ===== "Return boxes received at warehouse (physical, before GRN)" =====
-- Distinct boxes on PYROPS_WIOM_SALE_RETURN_REPORT (CREATED_ON + gate_entry_offset_min, IST) per day. All RETURN_TYPE values
-- ('Return by Partner', 'Return by RA') are included. Zone = CSP the box came from (audit, latest LCO_ACCOUNT_ID before the gate entry).
c_rrecv AS (
    SELECT g.recv_ts::DATE AS log_date, z.zone, COUNT(DISTINCT g.sn) AS v
    FROM gate_entry g JOIN ret_z z ON z.kind = 'gate' AND z.sn = g.sn AND z.ev_ts = g.recv_ts GROUP BY 1, 2
),

-- ===== "Return GRN done: received same day (D)" / "Return GRN done: D+1" / "Return GRN done: D+2" / "Return GRN done: D+3 or later" =====
-- Each return-GRN'd box (by GRN day) bucketed by days from its gate entry to the GRN. Gate entry = latest entry for the box that is
-- after the box's previous return GRN and on/before this GRN date. Unmatched boxes are not bucketed (buckets sum <= H10). Zone as H10.
sr_cycle AS (
    SELECT sn, grn_ts, loc, LAG(grn_ts) OVER (PARTITION BY sn ORDER BY grn_ts) AS prev_grn_ts FROM sr_ev
),
ret_recv AS (
    SELECT s.sn, s.grn_ts, s.loc, MAX(g.recv_ts)::DATE AS recv_date
    FROM sr_cycle s
    LEFT JOIN gate_entry g ON g.sn = s.sn AND g.recv_ts::DATE <= s.grn_ts::DATE AND (s.prev_grn_ts IS NULL OR g.recv_ts > s.prev_grn_ts)
    GROUP BY s.sn, s.grn_ts, s.loc
),
c_rb AS (
    SELECT r.grn_ts::DATE AS log_date, z.zone,
           COUNT(DISTINCT IFF(GREATEST(0, DATEDIFF('day', r.recv_date, r.grn_ts::DATE)) = 0, r.sn, NULL)) AS b0,
           COUNT(DISTINCT IFF(DATEDIFF('day', r.recv_date, r.grn_ts::DATE) = 1, r.sn, NULL)) AS b1,
           COUNT(DISTINCT IFF(DATEDIFF('day', r.recv_date, r.grn_ts::DATE) = 2, r.sn, NULL)) AS b2,
           COUNT(DISTINCT IFF(DATEDIFF('day', r.recv_date, r.grn_ts::DATE) >= 3, r.sn, NULL)) AS b3
    FROM ret_recv r JOIN ret_z z ON z.kind = 'grn' AND z.sn = r.sn AND z.ev_ts = r.grn_ts
    WHERE r.recv_date IS NOT NULL GROUP BY 1, 2
),

-- ===== "Boxes sent to other warehouse" =====
-- Boxes (distinct serials) on an STN dispatch (SALE_DETAIL__TRANSFER, SHIP_DATE) per IST day. Zone = SOURCE WH.
c_sent AS (
    SELECT s.ship_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone, COUNT(DISTINCT s.sn) AS v
    FROM stn_ev s LEFT JOIN wh_zone wz ON wz.warehouse_code = s.loc GROUP BY 1, 2
),

-- ===== "Boxes received from other warehouse" =====
-- Boxes (distinct serials) on an STN receipt (TRANSFER_RECEIPT, GRNREGISTEREDDATE) per IST day. Zone = RECEIVING WH.
c_recd AS (
    SELECT r.grn_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone, COUNT(DISTINCT r.sn) AS v
    FROM tr_ev r LEFT JOIN wh_zone wz ON wz.warehouse_code = r.loc GROUP BY 1, 2
),

-- ===== "Transfer received: dispatched D or D+1" / "Transfer received: D+2" / "Transfer received: D+3 or later" =====
-- Each received box (by receipt day, receiving WH) paired with its latest STN dispatch (same serial) that is after the box's previous
-- receipt and on/before the receipt date; bucket = days from dispatch to receipt. Unpaired receipts are not bucketed
-- (buckets sum <= 'Boxes received from other warehouse'). Zone = RECEIVING WH.
tr_cycle AS (
    SELECT sn, grn_ts, loc, LAG(grn_ts) OVER (PARTITION BY sn ORDER BY grn_ts) AS prev_tr_ts FROM tr_ev
),
tr_pair AS (
    SELECT r.sn, r.grn_ts, r.loc, MAX(d.ship_ts)::DATE AS ship_date
    FROM tr_cycle r
    LEFT JOIN stn_ev d ON d.sn = r.sn AND d.ship_ts::DATE <= r.grn_ts::DATE AND (r.prev_tr_ts IS NULL OR d.ship_ts > r.prev_tr_ts)
    GROUP BY r.sn, r.grn_ts, r.loc
),
c_tb AS (
    SELECT t.grn_ts::DATE AS log_date, COALESCE(wz.zone, 'Bharat') AS zone,
           COUNT(DISTINCT IFF(GREATEST(0, DATEDIFF('day', t.ship_date, t.grn_ts::DATE)) <= 1, t.sn, NULL)) AS b01,
           COUNT(DISTINCT IFF(DATEDIFF('day', t.ship_date, t.grn_ts::DATE) = 2, t.sn, NULL)) AS b2,
           COUNT(DISTINCT IFF(DATEDIFF('day', t.ship_date, t.grn_ts::DATE) >= 3, t.sn, NULL)) AS b3
    FROM tr_pair t LEFT JOIN wh_zone wz ON wz.warehouse_code = t.loc
    WHERE t.ship_date IS NOT NULL GROUP BY 1, 2
),

-- ===== "Boxes in transit between warehouses, end of day" =====
-- At end of day D: boxes whose latest STN dispatch on/before D has no STN receipt (same serial) on/before D. Zone = DESTINATION WH
-- (STN CUSTOMERNO). A dispatch is closed by the first receipt on/after its ship date and before the box's next dispatch.
stn_disp AS (
    SELECT sn, ship_ts, dest, LEAD(ship_ts) OVER (PARTITION BY sn ORDER BY ship_ts) AS next_ship_ts FROM stn_ev
),
stn_pair AS (
    SELECT d.sn, d.ship_ts, d.dest, d.next_ship_ts, MIN(r.grn_ts)::DATE AS recv_date
    FROM stn_disp d
    LEFT JOIN tr_ev r ON r.sn = d.sn AND r.grn_ts::DATE >= d.ship_ts::DATE AND (d.next_ship_ts IS NULL OR r.grn_ts < d.next_ship_ts)
    GROUP BY d.sn, d.ship_ts, d.dest, d.next_ship_ts
),
c_transit AS (
    SELECT dt.log_date, COALESCE(wz.zone, 'Bharat') AS zone, COUNT(DISTINCT p.sn) AS v
    FROM dates dt
    JOIN stn_pair p ON p.ship_ts::DATE <= dt.log_date
                   AND (p.next_ship_ts IS NULL OR p.next_ship_ts::DATE > dt.log_date)
                   AND (p.recv_date IS NULL OR p.recv_date > dt.log_date)
    LEFT JOIN wh_zone wz ON wz.warehouse_code = p.dest
    GROUP BY 1, 2
),
pyrops_rows AS (
    SELECT
        d.log_date AS "Date",
        z.zone AS "Zone",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.inward_end, NULL, COALESCE(h01.v, 0))   AS "New GRN from supplier (H01)",
        IFF(p.mask_after_feed_end = 1 AND (d.log_date > fe.sr_end OR (d.log_date BETWEEN p.sr_gap_start AND p.sr_gap_end AND COALESCE(h10.v, 0) = 0)), NULL, COALESCE(h10.v, 0))   AS "Return received (H10)",
        IFF(p.mask_after_feed_end = 1 AND (d.log_date > LEAST(fe.sr_end, fe.ge_end) OR d.log_date BETWEEN p.sr_gap_start AND p.sr_gap_end), NULL, COALESCE(rpd.v, 0)) AS "Return pending for QC, up to 30 days (end of day)",
        IFF(p.mask_after_feed_end = 1 AND (d.log_date > LEAST(fe.sr_end, fe.ge_end) OR d.log_date BETWEEN p.sr_gap_start AND p.sr_gap_end), NULL, COALESCE(rpd.v_old, 0)) AS "Return pending for QC, over 30 days (end of day)",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fqc.passed, 0)) AS "Fresh GRN passed QC",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fqc.failed, 0)) AS "Fresh GRN failed QC",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > LEAST(fe.inward_end, fe.gp_end), NULL, COALESCE(fpd.v, 0))      AS "Fresh pending for QC, end of day",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > IFF(d.log_date >= p.do_cutover_date, fe.do_created_end, fe.ir_end), NULL, COALESCE(due.v, 0))   AS "Orders due for dispatch",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > IFF(d.log_date >= p.do_cutover_date, fe.do_created_end, fe.ir_end), NULL, COALESCE(h03.v, 0))   AS "Dispatched (H03)",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > IFF(d.log_date >= p.do_cutover_date, fe.do_created_end, fe.ir_end), NULL, COALESCE(tat.v, 0))   AS "Dispatched within dispatch TAT",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > IFF(d.log_date >= p.do_cutover_date, fe.do_created_end, fe.ir_end), NULL, COALESCE(fl.v, 0))    AS "Orders dispatched in full",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > IFF(d.log_date >= p.do_cutover_date, fe.do_created_end, fe.ir_end), NULL, COALESCE(ob.b0, 0))   AS "Orders dispatched: ordered same day (D)",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > IFF(d.log_date >= p.do_cutover_date, fe.do_created_end, fe.ir_end), NULL, COALESCE(ob.b1, 0))   AS "Orders dispatched: D+1",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > IFF(d.log_date >= p.do_cutover_date, fe.do_created_end, fe.ir_end), NULL, COALESCE(ob.b2, 0))   AS "Orders dispatched: D+2",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > IFF(d.log_date >= p.do_cutover_date, fe.do_created_end, fe.ir_end), NULL, COALESCE(ob.b3, 0))   AS "Orders dispatched: D+3 or later",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.gp_end,     NULL, COALESCE(sr.v, 0))    AS "Supplier boxes received at warehouse (physical, before GRN)",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.inward_end, NULL, COALESCE(sb.b0, 0))   AS "Supplier GRN done: received same day (D)",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.inward_end, NULL, COALESCE(sb.b1, 0))   AS "Supplier GRN done: D+1",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.inward_end, NULL, COALESCE(sb.b2, 0))   AS "Supplier GRN done: D+2",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.inward_end, NULL, COALESCE(sb.b3, 0))   AS "Supplier GRN done: D+3 or later",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.ge_end,     NULL, COALESCE(rr.v, 0))    AS "Return boxes received at warehouse (physical, before GRN)",
        IFF(p.mask_after_feed_end = 1 AND (d.log_date > fe.sr_end OR (d.log_date BETWEEN p.sr_gap_start AND p.sr_gap_end AND COALESCE(h10.v, 0) = 0)), NULL, COALESCE(rb.b0, 0))   AS "Return GRN done: received same day (D)",
        IFF(p.mask_after_feed_end = 1 AND (d.log_date > fe.sr_end OR (d.log_date BETWEEN p.sr_gap_start AND p.sr_gap_end AND COALESCE(h10.v, 0) = 0)), NULL, COALESCE(rb.b1, 0))   AS "Return GRN done: D+1",
        IFF(p.mask_after_feed_end = 1 AND (d.log_date > fe.sr_end OR (d.log_date BETWEEN p.sr_gap_start AND p.sr_gap_end AND COALESCE(h10.v, 0) = 0)), NULL, COALESCE(rb.b2, 0))   AS "Return GRN done: D+2",
        IFF(p.mask_after_feed_end = 1 AND (d.log_date > fe.sr_end OR (d.log_date BETWEEN p.sr_gap_start AND p.sr_gap_end AND COALESCE(h10.v, 0) = 0)), NULL, COALESCE(rb.b3, 0))   AS "Return GRN done: D+3 or later",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.stn_end,    NULL, COALESCE(sn.v, 0))    AS "Boxes sent to other warehouse",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.tr_end,     NULL, COALESCE(rc.v, 0))    AS "Boxes received from other warehouse",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.tr_end,     NULL, COALESCE(tb.b01, 0))  AS "Transfer received: dispatched D or D+1",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.tr_end,     NULL, COALESCE(tb.b2, 0))   AS "Transfer received: D+2",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > fe.tr_end,     NULL, COALESCE(tb.b3, 0))   AS "Transfer received: D+3 or later",
        IFF(p.mask_after_feed_end = 1 AND d.log_date > LEAST(fe.stn_end, fe.tr_end), NULL, COALESCE(tt.v, 0)) AS "Boxes in transit between warehouses, end of day"
    FROM dates d
    CROSS JOIN zones z
    CROSS JOIN params p
    CROSS JOIN fe
    LEFT JOIN c_h01 h01 ON h01.log_date = d.log_date AND h01.zone = z.zone
    LEFT JOIN c_h10 h10 ON h10.log_date = d.log_date AND h10.zone = z.zone
    LEFT JOIN c_rpend rpd ON rpd.log_date = d.log_date AND rpd.zone = z.zone
    LEFT JOIN c_fqc fqc ON fqc.log_date = d.log_date AND fqc.zone = z.zone
    LEFT JOIN c_fpend fpd ON fpd.log_date = d.log_date AND fpd.zone = z.zone
    LEFT JOIN c_due due ON due.log_date = d.log_date AND due.zone = z.zone
    LEFT JOIN c_h03 h03 ON h03.log_date = d.log_date AND h03.zone = z.zone
    LEFT JOIN c_tat tat ON tat.log_date = d.log_date AND tat.zone = z.zone
    LEFT JOIN c_full fl ON fl.log_date = d.log_date AND fl.zone = z.zone
    LEFT JOIN c_ob ob ON ob.log_date = d.log_date AND ob.zone = z.zone
    LEFT JOIN c_srecv sr ON sr.log_date = d.log_date AND sr.zone = z.zone
    LEFT JOIN c_sb sb ON sb.log_date = d.log_date AND sb.zone = z.zone
    LEFT JOIN c_rrecv rr ON rr.log_date = d.log_date AND rr.zone = z.zone
    LEFT JOIN c_rb rb ON rb.log_date = d.log_date AND rb.zone = z.zone
    LEFT JOIN c_sent sn ON sn.log_date = d.log_date AND sn.zone = z.zone
    LEFT JOIN c_recd rc ON rc.log_date = d.log_date AND rc.zone = z.zone
    LEFT JOIN c_tb tb ON tb.log_date = d.log_date AND tb.zone = z.zone
    LEFT JOIN c_transit tt ON tt.log_date = d.log_date AND tt.zone = z.zone
),

-- ==============================================================================================================
-- BLOCK 2 / 3 : CSP / 3PL / RETRIEVAL  (from queries/csp_3pl.sql; logic unchanged, d_from/d_to -> start_date/end_date)
-- ==============================================================================================================
zone_by_csp AS (
    SELECT csp_id, zone
    FROM zone_map
    WHERE csp_id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY csp_id ORDER BY partner_account_id) = 1
),
zone_by_partner AS (
    SELECT partner_account_id, zone
    FROM zone_map
    WHERE partner_account_id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY partner_account_id ORDER BY csp_id) = 1
),
spine AS (
    SELECT dd.d, z.zone FROM days dd CROSS JOIN zones z
),

-- ---------------------------------------------------------------------------------------------------
-- DEVICE STATUS HISTORY (the NetBox Inventory Tracker's logic, restricted to SOURCE = 2 = Custody OS / ACS).
-- T_DEVICE_AUDIT repeats rows without any change, so only real status moves are kept (STATUS differs from the
-- previous row of the same device). prev_ts = start of the previous status run, next_ts = start of the next run.
-- Statuses used: PENDING_CSP_RECEIPT, CUSTODIED, IDLE, DEPLOYED, RETRIEVAL_PENDING, RETURNED
-- (S03 in transit -> S04 at CSP -> S07 idle -> S08 retrieval pending -> S11/S01 returned).
-- ---------------------------------------------------------------------------------------------------
s2 AS (
    SELECT
        t.ID                                   AS id,
        UPPER(TRIM(t.DEVICE_ID))               AS device_id,
        t.STATUS                               AS status,
        t.RETRIEVAL_REASON                     AS retrieval_reason,
        CAST(t.MODIFIED_TIME + INTERVAL '330 minutes' AS TIMESTAMP) AS ts_ist,
        -- the CSP the box came from: last non-null CSP / partner on the device's history up to this row
        LAST_VALUE(t.CSP_ID) IGNORE NULLS OVER (
            PARTITION BY UPPER(TRIM(t.DEVICE_ID)) ORDER BY t.ID
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)            AS csp_ctx,
        LAST_VALUE(t.LCO_ACCOUNT_ID) IGNORE NULLS OVER (
            PARTITION BY UPPER(TRIM(t.DEVICE_ID)) ORDER BY t.ID
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)            AS lco_ctx
    FROM PROD_DB.PUBLIC.T_DEVICE_AUDIT t
    WHERE t."SOURCE" = 2
      AND COALESCE(t._FIVETRAN_DELETED, FALSE) = FALSE
),
st AS (
    SELECT s2.*, LAG(status) OVER (PARTITION BY device_id ORDER BY id) AS prev_status
    FROM s2
),
moves AS (
    SELECT
        device_id, id, status, prev_status, retrieval_reason, ts_ist, csp_ctx, lco_ctx,
        LAG(ts_ist)    OVER (PARTITION BY device_id ORDER BY id) AS prev_ts,
        LEAD(ts_ist)   OVER (PARTITION BY device_id ORDER BY id) AS next_ts,
        LEAD(status)   OVER (PARTITION BY device_id ORDER BY id) AS next_status
    FROM st
    WHERE prev_status IS NULL OR status IS DISTINCT FROM prev_status      -- real moves only
),

-- =====================================================================================================
-- Accepted by CSP (H04)
-- -----------------------------------------------------------------------------------------------------
-- Source: T_DEVICE_AUDIT (SOURCE 2) status moves; cross-checked against CUSTODY_AUDIT_LOG (same counts).
-- H04 = the CSP confirms receipt in the partner app: PENDING_CSP_RECEIPT -> CUSTODIED (T_RECEIPT). Device-level count.
--   There is NO deemed acceptance after a=24h in production: a device stays PENDING_CSP_RECEIPT (a 7-day timeout
--   only freezes new provisioning), so this counts explicit receipts only.
--
-- Accepted within delivery TAT  -- ALTERNATIVE (previous version, delivery_basis = 'DEVICE'): column accepted_in_tat below.
--   Device-level. Dispatch = start of the box's PENDING_CSP_RECEIPT run (prev_ts); acceptance = the CUSTODIED move.
--   It equals the order-level primary version (g_deliv) to the second (checked on 7,595 boxes), so the switch changes nothing
--   today; it is kept as a cross-check and as a fallback if the inventory audit table is unavailable.
-- =====================================================================================================
g_h04 AS (
    SELECT
        m.ts_ist::DATE AS d,
        COALESCE(zc.zone, zp.zone, 'Bharat') AS zone,
        COUNT(*) AS accepted,
        COUNT_IF(DATEDIFF('second', m.prev_ts, m.ts_ist) <= p.delivery_tat_days * 86400) AS accepted_in_tat
    FROM moves m
    CROSS JOIN params p
    LEFT JOIN zone_by_csp     zc ON zc.csp_id = m.csp_ctx
    LEFT JOIN zone_by_partner zp ON zp.partner_account_id = m.lco_ctx
    WHERE m.status = 'CUSTODIED' AND m.prev_status = 'PENDING_CSP_RECEIPT'
      AND m.ts_ist >= p.start_date AND m.ts_ist < DATEADD('day', 1, p.end_date)
    GROUP BY 1, 2
),

-- =====================================================================================================
-- Rejected on delivery   [PROXY, unchanged after the order-level check]
-- -----------------------------------------------------------------------------------------------------
-- The Custody OS has no "reject on delivery" event. A box that goes PENDING_CSP_RECEIPT -> RETURNED (back at the warehouse
-- without CSP acceptance) is counted; it cannot separate a CSP rejection from a courier return-to-origin.
-- Order-level check (11 Nov): the 15 boxes returned on 11 Nov are ONE order dispatched 5 Nov whose DEVICE_ORDERS status is still
-- DISPATCHED and inventory status still 50, i.e. no order record says "rejected". A second order (15 boxes, dispatched 3 Nov) has
-- inventory status 110 set by an ops user on 7 Nov, DEVICE_ORDERS FULFILLED, and its boxes still PENDING_CSP_RECEIPT; what code 110
-- means is not documented, so it is NOT counted.
-- =====================================================================================================
g_rejected AS (
    SELECT
        m.ts_ist::DATE AS d,
        COALESCE(zc.zone, zp.zone, 'Bharat') AS zone,
        COUNT(*) AS rejected
    FROM moves m
    CROSS JOIN params p
    LEFT JOIN zone_by_csp     zc ON zc.csp_id = m.csp_ctx
    LEFT JOIN zone_by_partner zp ON zp.partner_account_id = m.lco_ctx
    WHERE m.status = 'RETURNED' AND m.prev_status = 'PENDING_CSP_RECEIPT'
      AND m.ts_ist >= p.start_date AND m.ts_ist < DATEADD('day', 1, p.end_date)
    GROUP BY 1, 2
),

-- =====================================================================================================
-- 3PL delivered to CSP: dispatched same day (D)
-- 3PL delivered: D+1
-- 3PL delivered: D+2
-- 3PL delivered: D+3 to D+5
-- 3PL delivered: after D+5
-- Accepted within delivery TAT   (PRIMARY version, delivery_basis = 'ORDER')
-- -----------------------------------------------------------------------------------------------------
-- GRAIN: one row per dispatched ORDER (DEVICE_ORDERS.ORDER_ID, formerly DISPATCH_REF, = T_INVENTORY_REQUEST.ORDER_ID), counted in BOXES
-- (ARRAY_SIZE(NETBOX_IDS), equal to QUANTITY_APPROVED on all 1,265 orders dispatched since 1 Sep). All boxes of an order share
-- one timestamp, so order grain loses nothing: the box-level T_DEVICE_AUDIT acceptance times equal the order time to the second.
-- Row date = IST date the order was confirmed; bucket = calendar-day gap from the IST date of DISPATCHED_AT (0 = same day).
-- The five buckets sum to the boxes in orders confirmed that day (= "3PL delivered" total); in the window that is 5,925 boxes,
-- 40 more than "Accepted by CSP (H04)" (5,885) because two old orders (dispatched Jul and Sep) have no matching box-level move.
-- DISPATCH time = DEVICE_ORDERS.DISPATCHED_AT (equals inventory audit status 50 to the second on 1,261 of 1,265 orders).
-- DELIVERED time = inventory audit status 100 actionTime (IST), i.e. the CSP confirming receipt in the partner app (actor
--   PARTNER_APP on 1,211 of 1,213 orders; one SYSTEM, one manual-fix). Options compared on the window:
--   (a) T_INVENTORY_REQUEST.AUDIT status 100  5,925 boxes  PRIMARY: explicit event time with the actor recorded.
--   (b) DEVICE_ORDERS.UPDATED_AT of the active FULFILLED row  5,940 boxes: same instant (within 2 s on 1,211 of 1,213 orders) but it is
--       a last-update time, and it also counts the 15-box order whose inventory status is 110 (never confirmed).
--   (c) T_DEVICE_AUDIT PENDING_CSP_RECEIPT -> CUSTODIED  5,885 boxes: same instant per box, device-level; misses 40 boxes.
--   _FIVETRAN_START of the FULFILLED version is also within 2 s of (a) (median 0 s), so it is event time, not just sync time.
-- WHAT IT MEANS: this is the CSP's confirmation, which can lag the physical drop: it is an UPPER BOUND on 3PL delivery time. Only
--   about 1% of orders carry a carrier status (inventory audit 70/80/90, SHIPROCKET or a manual "Delivered"), too few to use.
--   Example: dispatched 2 Nov 15:38, confirmed 4 Nov 07:42.
-- Within delivery TAT: confirmed - DISPATCHED_AT <= params.delivery_tat_days x 24 h (elapsed time, not calendar days).
-- Zone: DEVICE_ORDERS.CSP_ID -> SUPPLY_MODEL city (all 1,572 orders match).
-- Only FULFILLED orders with a status-100 event count; DISPATCHED orders (still awaiting confirmation) are not delivered yet.
-- =====================================================================================================
dord AS (
    SELECT
        o.ORDER_ID AS order_ref,         -- column renamed from DISPATCH_REF in the 2026-11-23 re-sync
        o.CSP_ID       AS csp_id,
        ARRAY_SIZE(o.NETBOX_IDS) AS boxes,
        CONVERT_TIMEZONE('Asia/Kolkata', o.DISPATCHED_AT)::TIMESTAMP_NTZ AS dispatched_ts
    FROM PROD_DB.CSP_ASSET_CUSTODY_SERVICE_CSP_ASSET_CUSTODY_SERVICE.DEVICE_ORDERS o
    WHERE o._FIVETRAN_ACTIVE = TRUE
      AND o.STATUS = 'FULFILLED'
      AND o.DISPATCHED_AT IS NOT NULL
      AND o.ORDER_ID IS NOT NULL
),
ir_confirm AS (
    SELECT
        ir.ORDER_ID AS order_ref,
        MIN(TRY_TO_TIMESTAMP(f.value:actionTime::TEXT)) AS confirmed_ts       -- IST wall time
    FROM PROD_DB.POSTGRES_RDS_INVENTORY_INVENTORY.T_INVENTORY_REQUEST ir,
         LATERAL FLATTEN(input => ir.AUDIT) f
    WHERE COALESCE(ir._FIVETRAN_DELETED, FALSE) = FALSE
      AND f.value:status::TEXT = '100'                                         -- 10 created, 30 approved, 50 dispatched, 100 CSP confirmed
      AND ir.ORDER_ID IN (SELECT order_ref FROM dord)
    GROUP BY 1
),
g_deliv AS (
    SELECT
        c.confirmed_ts::DATE AS d,
        COALESCE(zc.zone, 'Bharat') AS zone,
        SUM(IFF(DATEDIFF('day', o.dispatched_ts::DATE, c.confirmed_ts::DATE) = 0, o.boxes, 0))              AS b_d0,
        SUM(IFF(DATEDIFF('day', o.dispatched_ts::DATE, c.confirmed_ts::DATE) = 1, o.boxes, 0))              AS b_d1,
        SUM(IFF(DATEDIFF('day', o.dispatched_ts::DATE, c.confirmed_ts::DATE) = 2, o.boxes, 0))              AS b_d2,
        SUM(IFF(DATEDIFF('day', o.dispatched_ts::DATE, c.confirmed_ts::DATE) BETWEEN 3 AND 5, o.boxes, 0))  AS b_d3_5,
        SUM(IFF(DATEDIFF('day', o.dispatched_ts::DATE, c.confirmed_ts::DATE) > 5, o.boxes, 0))              AS b_d6p,
        SUM(IFF(DATEDIFF('second', o.dispatched_ts, c.confirmed_ts) <= p.delivery_tat_days * 86400, o.boxes, 0)) AS boxes_in_tat
    FROM dord o
    JOIN ir_confirm c ON c.order_ref = o.order_ref
    CROSS JOIN params p
    LEFT JOIN zone_by_csp zc ON zc.csp_id = o.csp_id
    WHERE c.confirmed_ts::DATE BETWEEN p.start_date AND p.end_date
    GROUP BY 1, 2
),

-- =====================================================================================================
-- RETRIEVAL REQUEST RUNS (shared by the next four blocks)
-- A retrieval request at the CSP point = a run of status RETRIEVAL_PENDING (S08) for a box held by the CSP: entered from
-- CUSTODIED or IDLE (CSP-initiated return, system recall of excess/idle boxes), or from LOST (about 1,950 boxes are in a
-- run that restarted from LOST before the window; NETBOX_CUSTODY.PRE_RETRIEVAL_STATUS says IDLE/CUSTODIED for them), plus damage
-- swaps (DEPLOYED -> RETRIEVAL_PENDING with RETRIEVAL_REASON = 'DEVICE_SWAP'; none in the window).
-- Runs entered from DEPLOYED or CUSTOMER_RECOVERY_PENDING are customer-held boxes (about 830 in the window have no
-- Custody OS audit event and a NULL PRE_RETRIEVAL_STATUS) and are NOT CSP-point requests; they are left out of every column.
-- Test used on 11 Nov: the open CSP-point runs here (about 6,570) reproduce NETBOX_CUSTODY's current RETRIEVAL_PENDING stock for
-- IDLE/CUSTODIED/LOST-origin boxes (about 6,590). A cancel by the CSP and a new request later count as two requests.
-- start_ts = request time, end_ts = start of the next status (NULL = still open), next_status = how it ended.
-- =====================================================================================================
rp AS (
    SELECT
        m.device_id,
        m.ts_ist     AS start_ts,
        m.next_ts    AS end_ts,
        m.next_status,
        COALESCE(zc.zone, zp.zone, 'Bharat') AS zone
    FROM moves m
    CROSS JOIN params p
    LEFT JOIN zone_by_csp     zc ON zc.csp_id = m.csp_ctx
    LEFT JOIN zone_by_partner zp ON zp.partner_account_id = m.lco_ctx
    WHERE m.status = 'RETRIEVAL_PENDING'
      AND (m.prev_status IN ('CUSTODIED', 'IDLE', 'LOST')
           OR (m.prev_status = 'DEPLOYED' AND m.retrieval_reason = 'DEVICE_SWAP'))
      AND m.ts_ist < DATEADD('day', 1, p.end_date)
      AND COALESCE(m.next_ts, TIMESTAMP '9999-12-31 00:00:00') >= p.start_date
),

-- =====================================================================================================
-- Retrieval requests raised, CSP point (H07, incl. damage)
-- -----------------------------------------------------------------------------------------------------
-- Count of retrieval-request runs (rp above) whose request time falls on the day.
-- =====================================================================================================
g_req AS (
    SELECT r.start_ts::DATE AS d, r.zone, COUNT(*) AS requests
    FROM rp r CROSS JOIN params p
    WHERE r.start_ts >= p.start_date
    GROUP BY 1, 2
),

-- =====================================================================================================
-- Successful pickups (H09)   [PARTIAL: date is the handover/warehouse-return confirmation, not the pickup visit]
-- -----------------------------------------------------------------------------------------------------
-- A CSP-point request that ends RETRIEVAL_PENDING -> RETURNED ("Wiom-authorized handover confirmed", ACS v1.12 Patch 6).
-- In production this transition is written when the warehouse return is confirmed (warehouse-return trigger) or by the
-- ops team (HANDOVER_CONFIRMED), so the day is the confirmation day; the carrier pickup visit itself is not stored.
-- =====================================================================================================
g_ok AS (
    SELECT r.end_ts::DATE AS d, r.zone, COUNT(*) AS pickups
    FROM rp r CROSS JOIN params p
    WHERE r.next_status = 'RETURNED'
      AND r.end_ts >= p.start_date AND r.end_ts < DATEADD('day', 1, p.end_date)
    GROUP BY 1, 2
),

-- =====================================================================================================
-- Open retrieval requests, end of day
-- Open requests past s, end of day
-- -----------------------------------------------------------------------------------------------------
-- Point-in-time state rebuilt from the status history: a request is open at the end of day D when it started before
-- D+1 00:00 IST and had not ended by then (end_ts NULL or >= D+1 00:00). T_DEVICE_AUDIT carries every state change, so
-- history IS available (the ACS CUSTODY_AUDIT_LOG gives the same transitions). The last day (today) is "as of now".
-- Past s: request time + params.s_days has already elapsed at the end of the day. There are no pickup-attempt records, so
-- this is "no handover by request + s" (it does not know whether an attempt was made).
-- =====================================================================================================
g_open AS (
    SELECT
        dd.d,
        r.zone,
        COUNT(*) AS open_eod,
        COUNT_IF(DATEADD('day', p.s_days, r.start_ts) <= DATEADD('day', 1, dd.d)) AS open_past_s
    FROM rp r
    CROSS JOIN params p
    JOIN days dd
      ON r.start_ts < DATEADD('day', 1, dd.d)
     AND COALESCE(r.end_ts, TIMESTAMP '9999-12-31 00:00:00') >= DATEADD('day', 1, dd.d)
    GROUP BY 1, 2
),

-- =====================================================================================================
-- Customer-address collections (H22), non-RA   [PARTIAL: date is the warehouse-return day]
-- -----------------------------------------------------------------------------------------------------
-- Source: ACS RETURN_EVENT. 3PL channel = RETURNED_BY_TYPE = '3PL' on a box that came from a customer-held state
-- (CUSTOMER_RECOVERY_PENDING or DEPLOYED), i.e. the churned customer's box collected by the 3PL and received at the
-- warehouse. Boxes with an RA pickup on or before the return (RA_APP_PICKUP_DONE_BY_RA) are excluded (RA channel).
-- Evidence date = RETURNED_AT (warehouse return); the collection scan at the customer address is not stored.
-- Zone = the box's last CSP before churn (RETURN_EVENT.CSP_ID).
-- =====================================================================================================
ra_dev AS (
    SELECT UPPER(TRIM(DEVICE_ID)) AS device_id, MIN(ACTION_AT) AS first_ra_at
    FROM PROD_DB.PUBLIC.RA_APP_PICKUP_DONE_BY_RA
    GROUP BY 1
),
g_collect AS (
    SELECT
        CONVERT_TIMEZONE('Asia/Kolkata', r.RETURNED_AT)::DATE AS d,
        COALESCE(zc.zone, 'Bharat') AS zone,
        COUNT(*) AS collections
    FROM PROD_DB.CSP_ASSET_CUSTODY_SERVICE_CSP_ASSET_CUSTODY_SERVICE.RETURN_EVENT r
    CROSS JOIN params p
    LEFT JOIN zone_by_csp zc ON zc.csp_id = r.CSP_ID
    LEFT JOIN ra_dev ra ON ra.device_id = UPPER(TRIM(r.DEVICE_ID)) AND ra.first_ra_at <= r.RETURNED_AT
    WHERE r._FIVETRAN_ACTIVE = TRUE
      AND r.RETURNED_BY_TYPE = '3PL'
      AND r.RETURNED_FROM_STATE IN ('CUSTOMER_RECOVERY_PENDING', 'DEPLOYED')
      AND ra.device_id IS NULL
      AND CONVERT_TIMEZONE('Asia/Kolkata', r.RETURNED_AT)::DATE BETWEEN p.start_date AND p.end_date
    GROUP BY 1, 2
),

-- =====================================================================================================
-- Damage reports received (H14)   [PARTIAL: Custody OS device swaps]
-- -----------------------------------------------------------------------------------------------------
-- Source: ACS DEVICE_SWAP (a CSP reports a faulty box on a complaint and swaps in a replacement). One row per swap,
-- dated by STARTED_AT, all states (COMMITTED, PROVISIONAL, FAILED). There is no damage symptom/photo or warranty flag.
-- =====================================================================================================
g_damage AS (
    SELECT
        CONVERT_TIMEZONE('Asia/Kolkata', COALESCE(s.STARTED_AT, s.CREATED_AT))::DATE AS d,
        COALESCE(zc.zone, 'Bharat') AS zone,
        COUNT(*) AS reports
    FROM PROD_DB.CSP_ASSET_CUSTODY_SERVICE_CSP_ASSET_CUSTODY_SERVICE.DEVICE_SWAP s
    CROSS JOIN params p
    LEFT JOIN zone_by_csp zc ON zc.csp_id = s.CSP_ID
    WHERE s._FIVETRAN_ACTIVE = TRUE
      AND CONVERT_TIMEZONE('Asia/Kolkata', COALESCE(s.STARTED_AT, s.CREATED_AT))::DATE BETWEEN p.start_date AND p.end_date
    GROUP BY 1, 2
),
csp_rows AS (
    SELECT
        sp.d                                                     AS "Date",
        sp.zone                                                  AS "Zone",
        COALESCE(h.accepted, 0)                                  AS "Accepted by CSP (H04)",
        -- primary: order-level boxes (g_deliv); alternative 'DEVICE': previous device-level version (g_h04)
        IFF(p.delivery_basis = 'ORDER', COALESCE(dl.boxes_in_tat, 0), COALESCE(h.accepted_in_tat, 0))
                                                                 AS "Accepted within delivery TAT",
        COALESCE(rj.rejected, 0)                                 AS "Rejected on delivery",
        COALESCE(rq.requests, 0)                                 AS "Retrieval requests raised, CSP point (H07, incl. damage)",
        -- NOT DERIVABLE: the Custody OS has no pickup-attempt (H17) record; geo-tagged check-ins are not in Snowflake.
        CAST(NULL AS NUMBER)                                     AS "First pickup attempts, CSP point (H17)",
        -- NOT DERIVABLE: needs the first attempt time per request.
        CAST(NULL AS NUMBER)                                     AS "First attempts within s",
        -- NOT DERIVABLE: "no attempt by request + s" needs attempt records (open past s is the age-based column below).
        CAST(NULL AS NUMBER)                                     AS "Requests breached today (no attempt by request + s)",
        -- NOT DERIVABLE: see H17.
        CAST(NULL AS NUMBER)                                     AS "All pickup attempts, CSP point",
        COALESCE(ok.pickups, 0)                                  AS "Successful pickups (H09)",
        -- NOT DERIVABLE: a failed attempt (H08) is not recorded; RETRIEVAL_PENDING -> IDLE/CUSTODIED in production is the
        -- CSP cancelling its own return (CSP_RETURN_CANCELLED), a different event.
        CAST(NULL AS NUMBER)                                     AS "Failed attempts (H08)",
        -- NOT DERIVABLE: no 3PL pickup scheduling record (LOGISTIC_LOG.is_return is 0 on every row; it tracks outbound orders).
        CAST(NULL AS NUMBER)                                     AS "3PL return pickups scheduled",
        -- NOT DERIVABLE: the pickup date is not stored, so "picked up same day / D+1 / D+2 / D+3+" cannot be bucketed.
        CAST(NULL AS NUMBER)                                     AS "Returns reached warehouse: picked up same day (D)",
        CAST(NULL AS NUMBER)                                     AS "Returns reached warehouse: D+1",
        CAST(NULL AS NUMBER)                                     AS "Returns reached warehouse: D+2",
        CAST(NULL AS NUMBER)                                     AS "Returns reached warehouse: D+3 or later",
        COALESCE(op.open_eod, 0)                                 AS "Open retrieval requests, end of day",
        COALESCE(op.open_past_s, 0)                              AS "Open requests past s, end of day",
        -- NOT DERIVABLE: no customer-address request record with a channel (RA vs 3PL vs other); PUT tickets
        -- (CSP_TAS NBREC_EXECUTION_CANDIDATES) are all assigned to the CSP side (ASSIGNEE_TYPE SELF / TEAM_MEMBER).
        CAST(NULL AS NUMBER)                                     AS "Customer-address requests raised, non-RA channels",
        CAST(NULL AS NUMBER)                                     AS "Customer-address attempts, non-RA",
        CAST(NULL AS NUMBER)                                     AS "Customer-address attempts within sc, non-RA",
        COALESCE(cl.collections, 0)                              AS "Customer-address collections (H22), non-RA",
        COALESCE(dm.reports, 0)                                  AS "Damage reports received (H14)",
        -- NOT DERIVABLE: no X-side validation event or warranty flag (DEVICE_SWAP commit reasons are system / CSP attestations).
        CAST(NULL AS NUMBER)                                     AS "Damage reports validated within f",
        -- Order-level boxes, dated by the CSP's receipt confirmation (upper bound on the carrier's delivery); see block g_deliv.
        -- The carrier's own delivery time is not stored (LOGISTIC_WEBHOOK_LOG empty, DEVICE_ORDERS.LOGISTIC_TRACKING_STATUS NULL,
        -- PYROPS_SALE_DETAIL.DELIVEREDDATETIME blank for Oct-Nov, about 1% of orders with a carrier status).
        COALESCE(dl.b_d0, 0)                                     AS "3PL delivered to CSP: dispatched same day (D)",
        COALESCE(dl.b_d1, 0)                                     AS "3PL delivered: D+1",
        COALESCE(dl.b_d2, 0)                                     AS "3PL delivered: D+2",
        COALESCE(dl.b_d3_5, 0)                                   AS "3PL delivered: D+3 to D+5",
        COALESCE(dl.b_d6p, 0)                                    AS "3PL delivered: after D+5",
        -- NOT DERIVABLE: no transit-damage or transit-loss attribution. NETBOX_CUSTODY.CONDITION_CLASSIFICATION is empty;
        -- LOST_REASON is only NOT_RECOVERED_FROM_CUSTOMER or CSP_CUSTODY_LOST; Pyrops REJECTQUANTITY is damage at receipt.
        CAST(NULL AS NUMBER)                                     AS "Boxes damaged in 3PL transit",
        CAST(NULL AS NUMBER)                                     AS "Boxes lost in 3PL transit"
    FROM spine sp
    CROSS JOIN params p
    LEFT JOIN g_h04      h  ON h.d  = sp.d AND h.zone  = sp.zone
    LEFT JOIN g_deliv    dl ON dl.d = sp.d AND dl.zone = sp.zone
    LEFT JOIN g_rejected rj ON rj.d = sp.d AND rj.zone = sp.zone
    LEFT JOIN g_req      rq ON rq.d = sp.d AND rq.zone = sp.zone
    LEFT JOIN g_ok       ok ON ok.d = sp.d AND ok.zone = sp.zone
    LEFT JOIN g_open     op ON op.d = sp.d AND op.zone = sp.zone
    LEFT JOIN g_collect  cl ON cl.d = sp.d AND cl.zone = sp.zone
    LEFT JOIN g_damage   dm ON dm.d = sp.d AND dm.zone = sp.zone
),

-- ==============================================================================================================
-- BLOCK 3 / 3 : QC / STOCK / LOSS  (from queries/stock_qc_loss.sql; logic unchanged)
-- ==============================================================================================================
-- A) CSP city -> zone (return flow).  NULL city / unmatched partner -> 'Bharat'.
partner_zone AS (
  SELECT partner_account_id,
         CASE UPPER(TRIM(city)) WHEN 'DELHI' THEN 'Delhi' WHEN 'MUMBAI' THEN 'Mumbai' ELSE 'Bharat' END AS zone,
         city IS NULL AS city_is_null
  FROM PROD_DB.PUBLIC.SUPPLY_MODEL          -- plain dbt table, no _FIVETRAN_* columns (confirmed)
  WHERE partner_account_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (PARTITION BY partner_account_id ORDER BY (city IS NULL), city) = 1
),
-- CSP id -> partner id, for audit rows that carry CSP_ID but no LCO_ACCOUNT_ID (tracker 'cp' fallback; history rows kept on
-- purpose so deactivated CSP accounts, which have no active row, still resolve)
csp_partner AS (
  SELECT csp_id, MAX_BY(partner_id, updated_at) AS partner_id
  FROM PROD_DB.CSP_GATEWAY_SERVICE_CSP_GATEWAY_SERVICE.CSP_ACCOUNT
  GROUP BY csp_id
),
-- ---------------------------------------------------------------------------------------------
-- SOURCE 1: PyrOps events (warehouse).  Legacy PUBLIC copy (TEXT dates; DESCRIPTION2/NO2) UNION newer PYROPS copy.
-- ---------------------------------------------------------------------------------------------
py_all AS (
  SELECT DISTINCT created_at, action_name, serialno, locationcode, rejectquantity, okreject
  FROM (
    SELECT TRY_TO_TIMESTAMP(p.grnregistereddate) AS created_at, 'GRN' AS action_name, UPPER(TRIM(p.serialno)) AS serialno, UPPER(TRIM(p.locationcode)) AS locationcode, p.rejectquantity, NULL AS okreject
    FROM PROD_DB.PUBLIC.PYROPS_INBOUND_DATA__INWARD p WHERE p.description2 = 'Normal BAU' AND p.no2 IN ('ONT','Router')
    UNION ALL
    SELECT p.grnregistereddate, 'GRN', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), p.rejectquantity, NULL
    FROM PROD_DB.PYROPS.PYROPS_INBOUND_DATA_INWARD p WHERE p.description_2 = 'Normal BAU' AND p.no_2 IN ('ONT','Router') AND NOT COALESCE(p._fivetran_deleted, FALSE)
    UNION ALL
    SELECT TRY_TO_TIMESTAMP(p.grnregistereddate), 'STN_GRN', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), p.rejectquantity, NULL
    FROM PROD_DB.PUBLIC.PYROPS_INBOUND_DATA__TRANSFER_RECEIPT p WHERE p.description2 = 'Normal BAU' AND p.no2 IN ('ONT','Router')
    UNION ALL
    SELECT p.grnregistereddate, 'STN_GRN', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), p.rejectquantity, NULL
    FROM PROD_DB.PYROPS.PYROPS_INBOUND_DATA_TRANSFER_RECEIPT p WHERE p.description_2 = 'Normal BAU' AND p.no_2 IN ('ONT','Router') AND NOT COALESCE(p._fivetran_deleted, FALSE)
    UNION ALL
    SELECT TRY_TO_TIMESTAMP(p.grnregistereddate), 'RETURN_GRN', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), p.rejectquantity, NULL     -- H10 return GRN
    FROM PROD_DB.PUBLIC.PYROPS_INBOUND_DATA__SALES_RETURN p WHERE p.description2 = 'Normal BAU' AND p.no2 IN ('ONT','Router')
    UNION ALL
    SELECT p.grnregistereddate, 'RETURN_GRN', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), p.rejectquantity, NULL
    FROM PROD_DB.PYROPS.PYROPS_INBOUND_DATA_SALES_RETURN p WHERE p.description_2 = 'Normal BAU' AND p.no_2 IN ('ONT','Router') AND NOT COALESCE(p._fivetran_deleted, FALSE)
    UNION ALL
    SELECT TRY_TO_TIMESTAMP(p.ship_date), 'STN', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), NULL, NULL
    FROM PROD_DB.PUBLIC.PYROPS_SALE_DETAIL__TRANSFER p WHERE p.description2 = 'Normal BAU' AND p.no2 IN ('ONT','Router')
    UNION ALL
    SELECT p.ship_date, 'STN', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), NULL, NULL
    FROM PROD_DB.PYROPS.PYROPS_SALE_DETAIL_TRANSFER p WHERE p.description_2 = 'Normal BAU' AND p.no_2 IN ('ONT','Router') AND NOT COALESCE(p._fivetran_deleted, FALSE)
    UNION ALL
    SELECT TRY_TO_TIMESTAMP(p.ship_date), 'ORDER_DISPATCHED', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), NULL, NULL
    FROM PROD_DB.PUBLIC.PYROPS_SALE_DETAIL p WHERE p.description2 = 'Normal BAU' AND p.no2 IN ('ONT','Router')
    UNION ALL
    SELECT p.ship_date, 'ORDER_DISPATCHED', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), NULL, NULL
    FROM PROD_DB.PYROPS.PYROPS_SALE_DETAIL p WHERE p.description_2 = 'Normal BAU' AND p.no_2 IN ('ONT','Router') AND NOT COALESCE(p._fivetran_deleted, FALSE)
    UNION ALL
    SELECT TRY_TO_TIMESTAMP(p.ship_date), 'RTV', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), NULL, NULL
    FROM PROD_DB.PUBLIC.PYROPS_SALE_DETAIL__PURCHASE_RETURN p WHERE p.description2 = 'Normal BAU' AND p.no2 IN ('ONT','Router')
    UNION ALL
    SELECT p.ship_date, 'RTV', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), NULL, NULL
    FROM PROD_DB.PYROPS.PYROPS_SALE_DETAIL_PURCHASE_RETURN p WHERE p.description_2 = 'Normal BAU' AND p.no_2 IN ('ONT','Router') AND NOT COALESCE(p._fivetran_deleted, FALSE)
    UNION ALL   -- putaway disposition (Ok / Reject / Refurbish) = the only per-box test-like trace in Snowflake
    SELECT TRY_TO_TIMESTAMP(p.registereddatetime), 'PUTAWAY', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), NULL, p.okrejecttype
    FROM PROD_DB.PUBLIC.PYROPS_PUTAWAY_DETAIL p WHERE p.description2 = 'Normal BAU' AND p.no2 IN ('ONT','Router')
    UNION ALL
    SELECT p.registereddatetime, 'PUTAWAY', UPPER(TRIM(p.serialno)), UPPER(TRIM(p.locationcode)), NULL, p.okrejecttype
    FROM PROD_DB.PYROPS.PYROPS_PUTAWAY_DETAIL p WHERE p.description_2 = 'Normal BAU' AND p.no_2 IN ('ONT','Router') AND NOT COALESCE(p._fivetran_deleted, FALSE)
    UNION ALL   -- physical return at the gate (before RETURN_GRN), +20 min as in the tracker
    SELECT TRY_TO_TIMESTAMP(g.created_on) + INTERVAL '20 minutes', 'RETURNED_GATE_ENTRY', REGEXP_REPLACE(UPPER(TRIM(g.device_id)), '[.]0$', ''), UPPER(TRIM(g.client)), NULL, NULL
    FROM PROD_DB.PUBLIC.PYROPS_WIOM_SALE_RETURN_REPORT g WHERE NULLIF(TRIM(g.device_id), '') IS NOT NULL
  )
  WHERE NULLIF(serialno, '') IS NOT NULL AND created_at IS NOT NULL
),

-- ---------------------------------------------------------------------------------------------
-- SOURCE 2: SYSTEM (T_DEVICE_AUDIT).  Keep only real 'moves' (tracker rule): the table repeats unchanged rows.
-- ---------------------------------------------------------------------------------------------
sys_ta AS (
  SELECT td.id, UPPER(TRIM(td.device_id)) AS device_id, td.status, td."SOURCE" AS src_no, td.lco_account_id, td.user_account_id, td.csp_id,
         CAST(td.modified_time + INTERVAL '330 minutes' AS TIMESTAMP) AS ts_ist
  FROM PROD_DB.PUBLIC.T_DEVICE_AUDIT td
  WHERE COALESCE(td._fivetran_deleted, FALSE) = FALSE AND NULLIF(TRIM(td.device_id), '') IS NOT NULL
),
sys_moves AS (
  SELECT device_id, id, status, src_no, lco_account_id, user_account_id, csp_id, ts_ist,
    CASE WHEN LAG(id) OVER (PARTITION BY device_id ORDER BY id) IS NULL THEN TRUE
         WHEN src_no = 2 AND LAG(src_no) OVER (PARTITION BY device_id ORDER BY id) = 2
              THEN status IS DISTINCT FROM LAG(status) OVER (PARTITION BY device_id ORDER BY id)
         WHEN src_no = 1 AND LAG(status) OVER (PARTITION BY device_id ORDER BY id) IS NOT NULL
              AND status IS DISTINCT FROM LAG(status) OVER (PARTITION BY device_id ORDER BY id) THEN TRUE
         ELSE lco_account_id IS DISTINCT FROM LAG(lco_account_id) OVER (PARTITION BY device_id ORDER BY id)
           OR user_account_id IS DISTINCT FROM LAG(user_account_id) OVER (PARTITION BY device_id ORDER BY id) END AS is_move
  FROM sys_ta
),
sys_ev AS (   -- status aliases from the tracker: SALE_TO_PARTNER=WRITTEN_OFF, IN_WAREHOUSE=RETURNED, INSTALLED=DEPLOYED, TO_BE_PICKED_UP=CUSTOMER_RECOVERY_PENDING, IN_TRANSIT=PENDING_CSP_RECEIPT
  SELECT x.device_id, x.ts_ist AS ev_ts,
    CASE WHEN x.s1 IN ('RETURNED','PENDING_CSP_RECEIPT','LOST','WRITTEN_OFF') THEN x.s1
         WHEN x.lco_account_id IS NULL AND x.src_no <> 2 THEN 'WH_LEGACY'        -- legacy row with no partner = at Wiom, state unknown
         ELSE COALESCE(x.s1, 'AT_CSP_OR_CUSTOMER') END AS action,
    COALESCE(NULLIF(x.lco_account_id, 0), cp.partner_id) AS partner_id           -- CSP holding the box on this audit row (NULL on RETURNED rows)
  FROM (SELECT m.*, CASE status WHEN 'SALE_TO_PARTNER' THEN 'WRITTEN_OFF' WHEN 'IN_WAREHOUSE' THEN 'RETURNED' WHEN 'INSTALLED' THEN 'DEPLOYED'
                                WHEN 'TO_BE_PICKED_UP' THEN 'CUSTOMER_RECOVERY_PENDING' WHEN 'IN_TRANSIT' THEN 'PENDING_CSP_RECEIPT' ELSE status END AS s1
        FROM sys_moves m WHERE is_move) x
  LEFT JOIN csp_partner cp ON cp.csp_id = x.csp_id
),

-- SOURCE 3: RA pickup (reverse pickup from customer) - only matters when it is the latest event
ra AS (
  SELECT UPPER(TRIM(r.device_id)) AS device_id, CONVERT_TIMEZONE('Asia/Kolkata', r.action_at)::TIMESTAMP_NTZ AS ev_ts, 'RA_PICKUP' AS action
  FROM PROD_DB.PUBLIC.RA_APP_PICKUP_DONE_BY_RA r WHERE NULLIF(TRIM(r.device_id), '') IS NOT NULL AND r.action_at IS NOT NULL
),

-- ---------------------------------------------------------------------------------------------
-- Merged event stream per device; same-timestamp ties: gate < GRN < putaway < outbound(PyrOps) < RA < system
-- ---------------------------------------------------------------------------------------------
ev AS (
  SELECT serialno AS device_id, created_at AS ev_ts, 'PY' AS src, action_name AS action, locationcode AS wh, okreject,
         CASE action_name WHEN 'RETURNED_GATE_ENTRY' THEN 10 WHEN 'PUTAWAY' THEN 12 WHEN 'STN' THEN 13 WHEN 'ORDER_DISPATCHED' THEN 13 WHEN 'RTV' THEN 13 ELSE 11 END AS ord,
         NULL::NUMBER AS partner_id
  FROM py_all
  UNION ALL SELECT device_id, ev_ts, 'RA',  action, NULL, NULL, 20, NULL FROM ra
  UNION ALL SELECT device_id, ev_ts, 'SYS', action, NULL, NULL, 30, partner_id FROM sys_ev
),
ev1 AS (
  SELECT e.*,
    CASE WHEN src = 'PY' AND action IN ('GRN','STN_GRN','RETURN_GRN','RETURNED_GATE_ENTRY') THEN 'S01'    -- received, no putaway disposition yet
         WHEN src = 'PY' AND action = 'PUTAWAY' AND okreject = 'Ok' THEN 'S02'                           -- put away as Ok = ready
         WHEN src = 'PY' AND action = 'PUTAWAY' THEN 'WH_OTHER'                                          -- Refurbish / Reject zone: in X custody, neither S01 nor S02
         WHEN src = 'PY' THEN 'OUT'                                                                      -- STN, ORDER_DISPATCHED, RTV
         WHEN src = 'RA' THEN 'OUT'
         WHEN action = 'RETURNED' THEN 'SYS_RETURNED'
         WHEN action IN ('LOST','WRITTEN_OFF') THEN 'LOSS'
         WHEN action = 'WH_LEGACY' THEN 'LEGACY_WH'
         ELSE 'OUT' END AS st_raw,
    LAG(e.action)   OVER (PARTITION BY e.device_id ORDER BY e.ev_ts, e.ord) AS prev_action,
    LAG(e.okreject) OVER (PARTITION BY e.device_id ORDER BY e.ev_ts, e.ord) AS prev_okreject,
    LEAD(e.ev_ts)   OVER (PARTITION BY e.device_id ORDER BY e.ev_ts, e.ord) AS next_ts,
    LAST_VALUE(IFF(e.src = 'PY', e.wh, NULL)) IGNORE NULLS OVER (PARTITION BY e.device_id ORDER BY e.ev_ts, e.ord ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS last_py_wh,
    LAST_VALUE(e.partner_id) IGNORE NULLS OVER (PARTITION BY e.device_id ORDER BY e.ev_ts, e.ord ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS last_partner_id
  FROM ev e
),
ev2 AS (   -- system RETURNED does not override an in-warehouse PyrOps state that already exists (ACS confirmReturn lags PyrOps)
  SELECT *,
    LAG(st_raw) OVER (PARTITION BY device_id ORDER BY ev_ts, ord) AS prev_st_raw,
    LAG(wh)     OVER (PARTITION BY device_id ORDER BY ev_ts, ord) AS prev_wh
  FROM ev1
),
ev3 AS (
  SELECT *,
    IFF(st_raw = 'SYS_RETURNED', IFF(prev_st_raw IN ('S01','S02','WH_OTHER'), prev_st_raw, 'S01'), st_raw) AS st_eff,
    IFF(st_raw = 'SYS_RETURNED', IFF(prev_st_raw IN ('S01','S02','WH_OTHER'), prev_wh, NULL), wh) AS wh_eff,
    LAST_VALUE(IFF(st_raw = 'LOSS', NULL, st_raw))  IGNORE NULLS OVER (PARTITION BY device_id ORDER BY ev_ts, ord ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prior_state,
    LAST_VALUE(IFF(st_raw = 'LOSS', NULL, action))  IGNORE NULLS OVER (PARTITION BY device_id ORDER BY ev_ts, ord ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prior_action
  FROM ev2
),

-- =============================================================================================
-- [PREVIOUS DEFINITION, diagnostic only: output as diag_qc_putaway_* columns, NOT the Log QC columns]
--   PROXY.  No QC test log exists in Snowflake.  QC result := FIRST PyrOps putaway disposition (OKREJECTTYPE = Ok / Reject /
--   Refurbish) after a RETURN_GRN (H10) for the box, with no other GRN (vendor / STN) in between.
--   Day = putaway date (IST).  The box was tested/put away at the warehouse in qc_events.qc_wh (PyrOps LOCATIONCODE of the
--   putaway), but the ZONE of a QC row follows the return-flow rule (CSP city, below), as decided by the user.
--   within q  = putaway timestamp <= RETURN_GRN timestamp + q days.   passed = OKREJECTTYPE = 'Ok'.
--   Refurbish and Reject are NOT passed (diag_ columns below show them).  Open question: does 'Refurbish' count as pass?
-- =============================================================================================
py_seq AS (
  SELECT serialno AS device_id, created_at AS ev_ts, action_name AS action, locationcode AS wh, okreject,
         CASE action_name WHEN 'RETURNED_GATE_ENTRY' THEN 10 WHEN 'PUTAWAY' THEN 12 WHEN 'STN' THEN 13 WHEN 'ORDER_DISPATCHED' THEN 13 WHEN 'RTV' THEN 13 ELSE 11 END AS ord,
         SUM(IFF(action_name IN ('GRN','STN_GRN','RETURN_GRN'), 1, 0)) OVER (PARTITION BY serialno ORDER BY created_at,
             CASE action_name WHEN 'RETURNED_GATE_ENTRY' THEN 10 WHEN 'PUTAWAY' THEN 12 WHEN 'STN' THEN 13 WHEN 'ORDER_DISPATCHED' THEN 13 WHEN 'RTV' THEN 13 ELSE 11 END
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS grn_seq,
         LAST_VALUE(IFF(action_name IN ('GRN','STN_GRN','RETURN_GRN'), created_at, NULL)) IGNORE NULLS OVER (PARTITION BY serialno ORDER BY created_at,
             CASE action_name WHEN 'RETURNED_GATE_ENTRY' THEN 10 WHEN 'PUTAWAY' THEN 12 WHEN 'STN' THEN 13 WHEN 'ORDER_DISPATCHED' THEN 13 WHEN 'RTV' THEN 13 ELSE 11 END
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS last_grn_ts,
         LAST_VALUE(IFF(action_name IN ('GRN','STN_GRN','RETURN_GRN'), action_name, NULL)) IGNORE NULLS OVER (PARTITION BY serialno ORDER BY created_at,
             CASE action_name WHEN 'RETURNED_GATE_ENTRY' THEN 10 WHEN 'PUTAWAY' THEN 12 WHEN 'STN' THEN 13 WHEN 'ORDER_DISPATCHED' THEN 13 WHEN 'RTV' THEN 13 ELSE 11 END
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS last_grn_action
  FROM py_all
),
qc_events AS (
  SELECT device_id, ev_ts AS qc_ts, wh AS qc_wh, okreject, last_grn_ts
  FROM py_seq
  WHERE action = 'PUTAWAY' AND last_grn_action = 'RETURN_GRN'
  QUALIFY ROW_NUMBER() OVER (PARTITION BY device_id, grn_seq ORDER BY ev_ts, ord) = 1
),
--   ZONE (return flow) = city of the CSP the box came from: last T_DEVICE_AUDIT partner (LCO_ACCOUNT_ID, else CSP_ID -> CSP_ACCOUNT.PARTNER_ID)
--   before the RETURN_GRN, looked up in SUPPLY_MODEL (partner_zone CTE).  No partner / not in SUPPLY_MODEL / CITY NULL -> 'Bharat',
--   counted in diag_qc_zone_fallback.
ret_partner AS (
  SELECT device_id, ev_ts, MAX(last_partner_id) AS partner_id FROM ev3 WHERE src = 'PY' AND action = 'RETURN_GRN' GROUP BY 1, 2
),
qc_zoned AS (
  SELECT q.*, rp.partner_id,
         COALESCE(pz.zone, 'Bharat') AS zone,
         CASE WHEN rp.partner_id IS NULL THEN 'no_partner_in_audit'
              WHEN pz.partner_account_id IS NULL THEN 'partner_not_in_supply_model'
              WHEN pz.city_is_null THEN 'city_null' ELSE 'attributed' END AS attribution
  FROM qc_events q
  LEFT JOIN ret_partner rp ON rp.device_id = q.device_id AND rp.ev_ts = q.last_grn_ts
  LEFT JOIN partner_zone pz ON pz.partner_account_id = rp.partner_id
),
qc_daily AS (
  SELECT qc_ts::DATE AS d, zone,
         COUNT(*) AS qc_tested,
         COUNT_IF(qc_ts <= DATEADD('day', (SELECT q_days FROM params), last_grn_ts)) AS qc_within_q,
         COUNT_IF(okreject = 'Ok') AS qc_passed,
         COUNT_IF(okreject = 'Refurbish') AS qc_refurbish,
         COUNT_IF(okreject = 'Reject') AS qc_rejected,
         COUNT_IF(attribution <> 'attributed') AS qc_zone_fallback
  FROM qc_zoned GROUP BY 1, 2
),

-- =============================================================================================
-- Returns QC-tested (H02 result) / Returns QC-tested within q / Returns passed QC     [NEW DEFINITION: return-GRN line disposition]
--   QC result = the disposition recorded on each return-GRN line of PYROPS_INBOUND_DATA__SALES_RETURN (legacy PUBLIC copy UNION new
--   PYROPS copy): OKQUANTITY / REJECTQUANTITY / HOLDQUANTITY. Tested = distinct serial on a return-GRN line with OK + REJECT + HOLD > 0,
--   counted on the GRN registration date (IST, no shift). Passed = OKQUANTITY > 0. Lines are deduplicated on GRNNUMBER +
--   UPPER(TRIM(SERIALNO)) (the new copy holds every row twice); 'Normal BAU' ONT/Router; _FIVETRAN_DELETED excluded (as Return GRN H10).
--   Within q = NULL: the disposition is recorded at GRN registration, so the GRN-to-QC lag is 0 and a within-q figure would be 100% by
--   construction (q_days is still used by the diagnostic putaway columns).
--   Zone = the Return GRN (H10) rule: CSP of the box = latest T_DEVICE_AUDIT LCO_ACCOUNT_ID on/before the GRN event -> SUPPLY_MODEL city
--   (Delhi / Mumbai / anything else or not found = Bharat).  NULL after the return-GRN feed's last date (as H10, mask_after_feed_end).
--   The previous putaway-based proxy is kept below as the diag_qc_putaway_* columns (NOT Log columns).
-- =============================================================================================
qc_lines AS (
  SELECT grn_ts, sn, ok_q, rej_q, hold_q
  FROM (
    SELECT TRY_TO_TIMESTAMP(x.grnregistereddate) AS grn_ts, UPPER(TRIM(x.serialno)) AS sn, x.grnnumber AS grn_no,
           x.okquantity AS ok_q, x.rejectquantity AS rej_q, x.holdquantity AS hold_q,
           (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
    FROM PROD_DB.PUBLIC.PYROPS_INBOUND_DATA__SALES_RETURN x
    UNION ALL
    SELECT x.grnregistereddate, UPPER(TRIM(x.serialno)), x.grnnumber, x.okquantity, x.rejectquantity, x.holdquantity,
           (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
    FROM PROD_DB.PYROPS.PYROPS_INBOUND_DATA_SALES_RETURN x
    WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
  ) e
  WHERE e.sn IS NOT NULL AND e.grn_ts IS NOT NULL AND e.is_nb
  QUALIFY ROW_NUMBER() OVER (PARTITION BY e.grn_no, e.sn ORDER BY e.grn_ts) = 1
),
qc_new AS (
    SELECT q.grn_ts::DATE AS d, z.zone,
           COUNT(DISTINCT IFF(COALESCE(q.ok_q, 0) + COALESCE(q.rej_q, 0) + COALESCE(q.hold_q, 0) > 0, q.sn, NULL)) AS qc_tested,
           COUNT(DISTINCT IFF(COALESCE(q.ok_q, 0) > 0, q.sn, NULL)) AS qc_passed,
           COUNT(DISTINCT IFF(COALESCE(q.rej_q, 0) > 0, q.sn, NULL)) AS qc_failed
    FROM qc_lines q
    JOIN ret_z z ON z.kind = 'grn' AND z.sn = q.sn AND z.ev_ts = q.grn_ts
    GROUP BY 1, 2
),

-- =============================================================================================
-- Ready stock, end of day (S02) / Untested stock, end of day (S01) / Boxes unscanned beyond t
--   S02 = latest event (any source, tracker tie order) is a PyrOps putaway with OKREJECTTYPE = 'Ok'.
--   S01 = latest event puts the box in the warehouse (GRN / STN_GRN / RETURN_GRN / gate entry / system RETURNED) and no
--         putaway disposition has followed.  Refurbish / Reject putaways and legacy 'at Wiom, state unknown' rows are in X
--         custody but in neither S01 nor S02 (shown in diag_ columns).  Boxes dispatched / STN / RTV / at CSP are out.
--   Unscanned beyond t = PROXY: boxes in S01/S02/Refurbish-Reject whose last recorded event (any source) is older than t days
--         at end of day.  There is no cycle-count or scan log in Snowflake, so this is 'no movement/receipt event', not 'no scan'.
-- =============================================================================================
stock_iv AS (
  SELECT device_id, ev_ts, next_ts, st_eff, wh_eff FROM ev3 WHERE st_eff IN ('S01','S02','WH_OTHER','LEGACY_WH')
),
stock_daily AS (
  SELECT dy.d, COALESCE(s.wh_eff, '(unattributed)') AS wh,
         COUNT_IF(s.st_eff = 'S02')      AS stock_s02,
         COUNT_IF(s.st_eff = 'S01')      AS stock_s01,
         COUNT_IF(s.st_eff = 'WH_OTHER') AS stock_wh_other,
         COUNT_IF(s.st_eff = 'LEGACY_WH') AS stock_legacy_wh,
         COUNT_IF(s.st_eff IN ('S01','S02','WH_OTHER') AND s.ev_ts < DATEADD('day', -(SELECT t_days FROM params), dy.d_end)) AS unscanned_beyond_t
  FROM days dy
  JOIN stock_iv s ON s.ev_ts < dy.d_end AND (s.next_ts IS NULL OR s.next_ts >= dy.d_end)
  GROUP BY 1, 2
),

-- =============================================================================================
-- Lost on Netbox Supply (H12) / Boxes lost at warehouse
--   Audit-trail trace only: a T_DEVICE_AUDIT move to status LOST whose previous non-loss state was in X custody.
--   'Boxes lost at warehouse' : previous state = warehouse (PyrOps in-warehouse state, system RETURNED, legacy at-Wiom row).
--   'Lost on Netbox Supply (H12)' : the above + previous system status PENDING_CSP_RECEIPT (dispatched, CSP has not received).
--   Cannot prove the sheet's trigger (no scan for t days / failed cycle count / loss risk moved to X): none of that is recorded.
--   Day = audit move date (IST); warehouse = last PyrOps LOCATIONCODE seen for the box ('(unattributed)' if none).
-- =============================================================================================
loss_daily AS (
  SELECT ev_ts::DATE AS d, COALESCE(last_py_wh, '(unattributed)') AS wh,
         COUNT_IF(action = 'LOST' AND prior_state IN ('S01','S02','WH_OTHER','SYS_RETURNED','LEGACY_WH')) AS lost_at_wh,
         COUNT_IF(action = 'LOST' AND (prior_state IN ('S01','S02','WH_OTHER','SYS_RETURNED','LEGACY_WH') OR prior_action = 'PENDING_CSP_RECEIPT')) AS lost_on_x_h12,
         COUNT_IF(action = 'WRITTEN_OFF' AND prior_state IN ('S01','S02','WH_OTHER','SYS_RETURNED','LEGACY_WH')) AS written_off_from_wh
  FROM ev3 WHERE src = 'SYS' AND action IN ('LOST','WRITTEN_OFF') GROUP BY 1, 2
),

-- =============================================================================================
-- Boxes damaged at warehouse
--   Tracker flag 'warehouse_marked_damaged': REJECTQUANTITY > 0 on a GRN / STN_GRN / RETURN_GRN row = warehouse marked the box
--   damaged ON RECEIPT.  Day = GRN date, warehouse = receiving LOCATIONCODE.  This is damage found at receipt (includes CSP- or
--   transit-caused damage), not damage that happened while stored.  diag_putaway_downgrade = Ok -> Reject/Refurbish putaway
--   (ready stock re-graded in X custody, cause not recorded).
-- =============================================================================================
dmg_daily AS (
  SELECT created_at::DATE AS d, locationcode AS wh, COUNT(DISTINCT serialno) AS damaged_on_receipt
  FROM py_all WHERE action_name IN ('GRN','STN_GRN','RETURN_GRN') AND COALESCE(rejectquantity, 0) > 0 GROUP BY 1, 2
),
downgrade_daily AS (
  SELECT ev_ts::DATE AS d, wh, COUNT(DISTINCT device_id) AS putaway_downgrade
  FROM ev3 WHERE src = 'PY' AND action = 'PUTAWAY' AND okreject IN ('Reject','Refurbish') AND prev_action = 'PUTAWAY' AND prev_okreject = 'Ok' GROUP BY 1, 2
),

-- ---------------------------------------------------------------------------------------------
-- Roll the warehouse-grain CTEs up to zone with wh_zone_map (unlisted / unattributed warehouse -> 'Bharat')
-- ---------------------------------------------------------------------------------------------
stock_z AS (
  SELECT s.d, COALESCE(m.zone, 'Bharat') AS zone, SUM(s.stock_s02) AS stock_s02, SUM(s.stock_s01) AS stock_s01, SUM(s.stock_wh_other) AS stock_wh_other,
         SUM(s.stock_legacy_wh) AS stock_legacy_wh, SUM(s.unscanned_beyond_t) AS unscanned_beyond_t,
         SUM(IFF(s.wh = '(unattributed)', s.stock_s01, 0)) AS s01_wh_unattributed
  FROM stock_daily s LEFT JOIN wh_zone_map m ON m.wh = s.wh GROUP BY 1, 2
),
loss_z AS (
  SELECT l.d, COALESCE(m.zone, 'Bharat') AS zone, SUM(l.lost_at_wh) AS lost_at_wh, SUM(l.lost_on_x_h12) AS lost_on_x_h12, SUM(l.written_off_from_wh) AS written_off_from_wh
  FROM loss_daily l LEFT JOIN wh_zone_map m ON m.wh = l.wh GROUP BY 1, 2
),
dmg_z AS (
  SELECT x.d, COALESCE(m.zone, 'Bharat') AS zone, SUM(x.damaged_on_receipt) AS damaged_on_receipt
  FROM dmg_daily x LEFT JOIN wh_zone_map m ON m.wh = x.wh GROUP BY 1, 2
),
downgrade_z AS (
  SELECT x.d, COALESCE(m.zone, 'Bharat') AS zone, SUM(x.putaway_downgrade) AS putaway_downgrade
  FROM downgrade_daily x LEFT JOIN wh_zone_map m ON m.wh = x.wh GROUP BY 1, 2
),
stock_rows AS (
  SELECT dy.d AS "Date",
         z.zone AS "Zone",
         IFF(p.mask_after_feed_end = 1 AND (dy.d > fe.sr_end OR (dy.d BETWEEN p.sr_gap_start AND p.sr_gap_end AND COALESCE(qn.qc_tested, 0) = 0)), NULL, COALESCE(qn.qc_tested, 0)) AS "Return QC and GRN done (H02)",
         CAST(NULL AS NUMBER)          AS "Returns QC-tested within q",   -- NULL: disposition is recorded at GRN registration, lag 0 (see QC block)
         IFF(p.mask_after_feed_end = 1 AND (dy.d > fe.sr_end OR (dy.d BETWEEN p.sr_gap_start AND p.sr_gap_end AND COALESCE(qn.qc_tested, 0) = 0)), NULL, COALESCE(qn.qc_passed, 0)) AS "Returns passed QC",
         IFF(p.mask_after_feed_end = 1 AND (dy.d > fe.sr_end OR (dy.d BETWEEN p.sr_gap_start AND p.sr_gap_end AND COALESCE(qn.qc_tested, 0) = 0)), NULL, COALESCE(qn.qc_failed, 0)) AS "Return failed QC",
         COALESCE(s.stock_s02, 0)      AS "Ready stock, end of day (S02)",
         COALESCE(s.stock_s01, 0)      AS "Untested stock, end of day (S01)",
         COALESCE(s.unscanned_beyond_t, 0) AS "Boxes unscanned beyond t",
         COALESCE(l.lost_on_x_h12, 0)  AS "Lost on Netbox Supply (H12)",
         COALESCE(dm.damaged_on_receipt, 0) AS "Boxes damaged at warehouse",
         COALESCE(l.lost_at_wh, 0)     AS "Boxes lost at warehouse",
         -- diagnostics (not Log columns)
         COALESCE(q.qc_tested, 0)      AS diag_qc_putaway_tested,        -- previous putaway-based QC proxy
         COALESCE(q.qc_within_q, 0)    AS diag_qc_putaway_within_q,
         COALESCE(q.qc_passed, 0)      AS diag_qc_putaway_passed,
         COALESCE(q.qc_refurbish, 0)   AS diag_qc_refurbish,
         COALESCE(q.qc_rejected, 0)    AS diag_qc_rejected,
         COALESCE(q.qc_zone_fallback, 0) AS diag_qc_zone_fallback,          -- QC rows sent to Bharat because the CSP/city could not be resolved
         COALESCE(s.stock_wh_other, 0) AS diag_stock_refurbish_or_reject,
         COALESCE(s.stock_legacy_wh, 0) AS diag_stock_legacy_wh_state_unknown,
         COALESCE(s.s01_wh_unattributed, 0) AS diag_s01_warehouse_unknown,   -- S01 boxes with no PyrOps warehouse yet (system RETURNED only) -> Bharat
         COALESCE(dg.putaway_downgrade, 0) AS diag_putaway_downgrade,
         COALESCE(l.written_off_from_wh, 0) AS diag_written_off_from_wh
  FROM days dy
  CROSS JOIN zones z
  CROSS JOIN params p
  CROSS JOIN fe
  LEFT JOIN qc_new qn ON qn.d = dy.d AND qn.zone = z.zone
  LEFT JOIN qc_daily q ON q.d = dy.d AND q.zone = z.zone
  LEFT JOIN stock_z s ON s.d = dy.d AND s.zone = z.zone
  LEFT JOIN loss_z l ON l.d = dy.d AND l.zone = z.zone
  LEFT JOIN dmg_z dm ON dm.d = dy.d AND dm.zone = z.zone
  LEFT JOIN downgrade_z dg ON dg.d = dy.d AND dg.zone = z.zone
)

-- ==============================================================================================================
-- MERGE : one row per IST day x zone, the 74 'LG Daily Log' headers in sheet order
-- ==============================================================================================================
,
log_final AS (
    SELECT
        dt.log_date AS "Date",
        z.zone AS "Zone",
        pw."New GRN from supplier (H01)",
        pw."Return received (H10)",
        sq."Return QC and GRN done (H02)",
        sq."Returns QC-tested within q",
        sq."Returns passed QC",
        sq."Return failed QC",
        pw."Return pending for QC, up to 30 days (end of day)",
        pw."Return pending for QC, over 30 days (end of day)",
        pw."Fresh GRN passed QC",
        pw."Fresh GRN failed QC",
        pw."Fresh pending for QC, end of day",
        pw."Orders due for dispatch",
        pw."Dispatched (H03)",
        pw."Dispatched within dispatch TAT",
        cs."Accepted by CSP (H04)",
        cs."Accepted within delivery TAT",
        cs."Rejected on delivery",
        cs."Retrieval requests raised, CSP point (H07, incl. damage)",
        cs."First pickup attempts, CSP point (H17)",
        cs."First attempts within s",
        cs."Requests breached today (no attempt by request + s)",
        cs."All pickup attempts, CSP point",
        cs."Successful pickups (H09)",
        cs."Failed attempts (H08)",
        cs."Customer-address requests raised, non-RA channels",
        cs."Customer-address attempts, non-RA",
        cs."Customer-address attempts within sc, non-RA",
        cs."Customer-address collections (H22), non-RA",
        cs."Damage reports received (H14)",
        cs."Damage reports validated within f",
        cs."Open retrieval requests, end of day",
        cs."Open requests past s, end of day",
        sq."Ready stock, end of day (S02)",
        sq."Untested stock, end of day (S01)",
        sq."Boxes unscanned beyond t",
        sq."Lost on Netbox Supply (H12)",
        pw."Orders dispatched in full",
        pw."Orders dispatched: ordered same day (D)",
        pw."Orders dispatched: D+1",
        pw."Orders dispatched: D+2",
        pw."Orders dispatched: D+3 or later",
        pw."Supplier boxes received at warehouse (physical, before GRN)",
        pw."Supplier GRN done: received same day (D)",
        pw."Supplier GRN done: D+1",
        pw."Supplier GRN done: D+2",
        pw."Supplier GRN done: D+3 or later",
        cs."3PL delivered to CSP: dispatched same day (D)",
        cs."3PL delivered: D+1",
        cs."3PL delivered: D+2",
        cs."3PL delivered: D+3 to D+5",
        cs."3PL delivered: after D+5",
        cs."3PL return pickups scheduled",
        cs."Returns reached warehouse: picked up same day (D)",
        cs."Returns reached warehouse: D+1",
        cs."Returns reached warehouse: D+2",
        cs."Returns reached warehouse: D+3 or later",
        pw."Return boxes received at warehouse (physical, before GRN)",
        pw."Return GRN done: received same day (D)",
        pw."Return GRN done: D+1",
        pw."Return GRN done: D+2",
        pw."Return GRN done: D+3 or later",
        pw."Boxes sent to other warehouse",
        pw."Boxes received from other warehouse",
        pw."Transfer received: dispatched D or D+1",
        pw."Transfer received: D+2",
        pw."Transfer received: D+3 or later",
        pw."Boxes in transit between warehouses, end of day",
        sq."Boxes damaged at warehouse",
        sq."Boxes lost at warehouse",
        cs."Boxes damaged in 3PL transit",
        cs."Boxes lost in 3PL transit",
        CAST(NULL AS VARCHAR) AS "Remarks"
    FROM dates dt
    CROSS JOIN zones z
    LEFT JOIN pyrops_rows pw ON pw."Date" = dt.log_date AND pw."Zone" = z.zone
    LEFT JOIN csp_rows    cs ON cs."Date" = dt.log_date AND cs."Zone" = z.zone
    LEFT JOIN stock_rows  sq ON sq."Date" = dt.log_date AND sq."Zone" = z.zone
)
, kp AS (SELECT DATE_TRUNC('month', p.end_date) AS kpi_from, p.end_date AS kpi_to FROM params p)

-- ============================== KPI layer ==============================
, kw AS (SELECT s.*, MAX(IFF(s."Open retrieval requests, end of day" IS NOT NULL, s."Date", NULL)) OVER () AS ld0, MAX(IFF(s."Open requests past s, end of day" IS NOT NULL, s."Date", NULL)) OVER () AS ld1, MAX(IFF(s."Return pending for QC, up to 30 days (end of day)" IS NOT NULL, s."Date", NULL)) OVER () AS ld2, MAX(IFF(s."Return pending for QC, over 30 days (end of day)" IS NOT NULL, s."Date", NULL)) OVER () AS ld3
    FROM log_final s, kp k WHERE s."Date" BETWEEN k.kpi_from AND k.kpi_to)
, kagg AS (SELECT COALESCE("Zone", 'All') AS z, SUM("Supplier boxes received at warehouse (physical, before GRN)") AS c0, SUM("Fresh GRN passed QC") AS c1, SUM("Fresh GRN failed QC") AS c2, SUM("Orders due for dispatch") AS c3, SUM("Dispatched (H03)") AS c4, SUM("Dispatched within dispatch TAT") AS c5, SUM("Orders dispatched in full") AS c6, SUM("Orders dispatched: ordered same day (D)") AS c7, SUM("Orders dispatched: D+1") AS c8, SUM("Orders dispatched: D+2") AS c9, SUM("Orders dispatched: D+3 or later") AS c10, SUM("Accepted by CSP (H04)") AS c11, SUM("Accepted within delivery TAT") AS c12, SUM("3PL delivered to CSP: dispatched same day (D)") AS c13, SUM("3PL delivered: D+1") AS c14, SUM("3PL delivered: D+2") AS c15, SUM("3PL delivered: D+3 to D+5") AS c16, SUM("3PL delivered: after D+5") AS c17, SUM("Rejected on delivery") AS c18, SUM("Retrieval requests raised, CSP point (H07, incl. damage)") AS c19, SUM("Successful pickups (H09)") AS c20, SUM("Customer-address collections (H22), non-RA") AS c21, SUM("Return received (H10)") AS c22, SUM("Boxes sent to other warehouse") AS c23, SUM(IFF("Date" = ld0, "Open retrieval requests, end of day", NULL)) AS e0, SUM(IFF("Date" = ld1, "Open requests past s, end of day", NULL)) AS e1, SUM(IFF("Date" = ld2, "Return pending for QC, up to 30 days (end of day)", NULL)) AS e2, SUM(IFF("Date" = ld3, "Return pending for QC, over 30 days (end of day)", NULL)) AS e3
    FROM kw GROUP BY ROLLUP("Zone"))
, klong AS (
    SELECT z, 0 AS ord, 'L1' AS kpi_id, 'Boxes received from supplier (physical, before GRN)' AS kpi_name, c0 AS v FROM kagg
    UNION ALL
    SELECT z, 1 AS ord, 'L3' AS kpi_id, 'Fresh GRN passed QC' AS kpi_name, c1 AS v FROM kagg
    UNION ALL
    SELECT z, 2 AS ord, 'L3' AS kpi_id, 'Fresh GRN failed QC' AS kpi_name, c2 AS v FROM kagg
    UNION ALL
    SELECT z, 3 AS ord, 'L6' AS kpi_id, 'Orders due for dispatch (creation-date cohort)' AS kpi_name, c3 AS v FROM kagg
    UNION ALL
    SELECT z, 4 AS ord, 'L7' AS kpi_id, 'Boxes dispatched (H03)' AS kpi_name, c4 AS v FROM kagg
    UNION ALL
    SELECT z, 5 AS ord, 'L8' AS kpi_id, 'Dispatched within dispatch TAT (1 d)' AS kpi_name, c5 AS v FROM kagg
    UNION ALL
    SELECT z, 6 AS ord, 'L8' AS kpi_id, 'Dispatched within dispatch TAT % of H03' AS kpi_name, ROUND(100 * (COALESCE(c5, 0)) / NULLIF(COALESCE(c4, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 7 AS ord, 'L9' AS kpi_id, 'Orders dispatched in full' AS kpi_name, c6 AS v FROM kagg
    UNION ALL
    SELECT z, 8 AS ord, 'L9' AS kpi_id, 'Order fulfilment rate % (in full / due)' AS kpi_name, ROUND(100 * (COALESCE(c6, 0)) / NULLIF(COALESCE(c3, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 9 AS ord, 'L10' AS kpi_id, 'Order-to-dispatch TAT D (orders)' AS kpi_name, c7 AS v FROM kagg
    UNION ALL
    SELECT z, 10 AS ord, 'L10' AS kpi_id, 'Order-to-dispatch TAT D+1 (orders)' AS kpi_name, c8 AS v FROM kagg
    UNION ALL
    SELECT z, 11 AS ord, 'L10' AS kpi_id, 'Order-to-dispatch TAT D+2 (orders)' AS kpi_name, c9 AS v FROM kagg
    UNION ALL
    SELECT z, 12 AS ord, 'L10' AS kpi_id, 'Order-to-dispatch TAT D+3 or later (orders)' AS kpi_name, c10 AS v FROM kagg
    UNION ALL
    SELECT z, 13 AS ord, 'L10' AS kpi_id, 'Order-to-dispatch TAT D %' AS kpi_name, ROUND(100 * (COALESCE(c7, 0)) / NULLIF(COALESCE(c7, 0) + COALESCE(c8, 0) + COALESCE(c9, 0) + COALESCE(c10, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 14 AS ord, 'L10' AS kpi_id, 'Order-to-dispatch TAT D+1 %' AS kpi_name, ROUND(100 * (COALESCE(c8, 0)) / NULLIF(COALESCE(c7, 0) + COALESCE(c8, 0) + COALESCE(c9, 0) + COALESCE(c10, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 15 AS ord, 'L10' AS kpi_id, 'Order-to-dispatch TAT D+2 %' AS kpi_name, ROUND(100 * (COALESCE(c9, 0)) / NULLIF(COALESCE(c7, 0) + COALESCE(c8, 0) + COALESCE(c9, 0) + COALESCE(c10, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 16 AS ord, 'L10' AS kpi_id, 'Order-to-dispatch TAT D+3 or later %' AS kpi_name, ROUND(100 * (COALESCE(c10, 0)) / NULLIF(COALESCE(c7, 0) + COALESCE(c8, 0) + COALESCE(c9, 0) + COALESCE(c10, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 17 AS ord, 'L10' AS kpi_id, 'Dispatched by D+1 %' AS kpi_name, ROUND(100 * (COALESCE(c7, 0) + COALESCE(c8, 0)) / NULLIF(COALESCE(c7, 0) + COALESCE(c8, 0) + COALESCE(c9, 0) + COALESCE(c10, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 18 AS ord, 'L11' AS kpi_id, 'Accepted by CSP (H04)' AS kpi_name, c11 AS v FROM kagg
    UNION ALL
    SELECT z, 19 AS ord, 'L12' AS kpi_id, 'Accepted within delivery TAT (3 d)' AS kpi_name, c12 AS v FROM kagg
    UNION ALL
    SELECT z, 20 AS ord, 'L13' AS kpi_id, '3PL delivered D (boxes)' AS kpi_name, c13 AS v FROM kagg
    UNION ALL
    SELECT z, 21 AS ord, 'L13' AS kpi_id, '3PL delivered D+1 (boxes)' AS kpi_name, c14 AS v FROM kagg
    UNION ALL
    SELECT z, 22 AS ord, 'L13' AS kpi_id, '3PL delivered D+2 (boxes)' AS kpi_name, c15 AS v FROM kagg
    UNION ALL
    SELECT z, 23 AS ord, 'L13' AS kpi_id, '3PL delivered D+3 to D+5 (boxes)' AS kpi_name, c16 AS v FROM kagg
    UNION ALL
    SELECT z, 24 AS ord, 'L13' AS kpi_id, '3PL delivered after D+5 (boxes)' AS kpi_name, c17 AS v FROM kagg
    UNION ALL
    SELECT z, 25 AS ord, 'L13' AS kpi_id, '3PL delivered D %' AS kpi_name, ROUND(100 * (COALESCE(c13, 0)) / NULLIF(COALESCE(c13, 0) + COALESCE(c14, 0) + COALESCE(c15, 0) + COALESCE(c16, 0) + COALESCE(c17, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 26 AS ord, 'L13' AS kpi_id, '3PL delivered D+1 %' AS kpi_name, ROUND(100 * (COALESCE(c14, 0)) / NULLIF(COALESCE(c13, 0) + COALESCE(c14, 0) + COALESCE(c15, 0) + COALESCE(c16, 0) + COALESCE(c17, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 27 AS ord, 'L13' AS kpi_id, '3PL delivered D+2 %' AS kpi_name, ROUND(100 * (COALESCE(c15, 0)) / NULLIF(COALESCE(c13, 0) + COALESCE(c14, 0) + COALESCE(c15, 0) + COALESCE(c16, 0) + COALESCE(c17, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 28 AS ord, 'L13' AS kpi_id, '3PL delivered D+3 to D+5 %' AS kpi_name, ROUND(100 * (COALESCE(c16, 0)) / NULLIF(COALESCE(c13, 0) + COALESCE(c14, 0) + COALESCE(c15, 0) + COALESCE(c16, 0) + COALESCE(c17, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 29 AS ord, 'L13' AS kpi_id, '3PL delivered after D+5 %' AS kpi_name, ROUND(100 * (COALESCE(c17, 0)) / NULLIF(COALESCE(c13, 0) + COALESCE(c14, 0) + COALESCE(c15, 0) + COALESCE(c16, 0) + COALESCE(c17, 0), 0), 1) AS v FROM kagg
    UNION ALL
    SELECT z, 30 AS ord, 'L14' AS kpi_id, 'Rejected on delivery' AS kpi_name, c18 AS v FROM kagg
    UNION ALL
    SELECT z, 31 AS ord, 'L15' AS kpi_id, 'Reverse boxes booked (H07)' AS kpi_name, c19 AS v FROM kagg
    UNION ALL
    SELECT z, 32 AS ord, 'L16' AS kpi_id, 'Successful attempts (H09)' AS kpi_name, c20 AS v FROM kagg
    UNION ALL
    SELECT z, 33 AS ord, 'L17' AS kpi_id, 'Open retrieval requests, end of day (latest day)' AS kpi_name, e0 AS v FROM kagg
    UNION ALL
    SELECT z, 34 AS ord, 'L17' AS kpi_id, 'Open requests past 5 days, end of day (latest day)' AS kpi_name, e1 AS v FROM kagg
    UNION ALL
    SELECT z, 35 AS ord, 'L18' AS kpi_id, 'Customer-address collections (H22), non-RA' AS kpi_name, c21 AS v FROM kagg
    UNION ALL
    SELECT z, 36 AS ord, 'L26' AS kpi_id, 'Return received (H10), GRN date' AS kpi_name, c22 AS v FROM kagg
    UNION ALL
    SELECT z, 37 AS ord, 'L27' AS kpi_id, 'Return pending for QC <= 30 d, end of day (latest day)' AS kpi_name, e2 AS v FROM kagg
    UNION ALL
    SELECT z, 38 AS ord, 'L27' AS kpi_id, 'Return pending for QC > 30 d, end of day (latest day)' AS kpi_name, e3 AS v FROM kagg
    UNION ALL
    SELECT z, 39 AS ord, 'L28' AS kpi_id, 'Boxes sent to other warehouses' AS kpi_name, c23 AS v FROM kagg
)
SELECT kpi_id, kpi_name, MAX(IFF(z = 'All', v, NULL)) AS all_zones, MAX(IFF(z = 'Delhi', v, NULL)) AS delhi,
       MAX(IFF(z = 'Mumbai', v, NULL)) AS mumbai, MAX(IFF(z = 'Bharat', v, NULL)) AS bharat
FROM klong GROUP BY ord, kpi_id, kpi_name ORDER BY ord;
