-- ======================================================================================================
-- [02] fct_inventory_request — 🔴 changed metrics #28, #32, #36, #37 (DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md §2.2)
-- Standalone, Snowflake PROD_DB. Window = order creation date IST between start_date and end_date.
-- Output: kpi_id | kpi_name | value
--   #28  Orders due for dispatch  = approved (STATUS >= 30) AND (approved_router_quantity + onu_quantity) > 0
--   #32  Boxes dispatched (H03)   = distinct boxes actually shipped for the orders created in the window
--                                   (DEVICE_ORDERS.NETBOX_IDS, plus Pyrops-only dispatches with no DEVICE_ORDERS record)
--        kept alongside the old device_dispatch_to_partner (SUM approved_router_quantity, STATUS >= 50) for comparison
--   #36  Dispatch→confirm TAT median hours, AUDIT status 50 → 100   (replaces 50 → 90; status 90 is never written)
--   #37  Dispatch→confirm TAT median hours, DEVICE_ORDERS.DISPATCHED_AT → AUDIT status 100 (box-level source of truth)
-- 2026-12-01 ORDER SOURCE SWITCH (same rule as the LG Daily Log, params.do_cutover_date):
--   T_INVENTORY_REQUEST stopped syncing on 2026-11-23. Orders created on/after do_cutover_date (IST) come from CSP OS DEVICE_ORDERS
--   (approved_at set = passed the cap check, quantity_approved > 0, one row per ORDER_ID, latest updated_at; orders already in IR skipped);
--   #28 counts them as due, #32 counts their NETBOX_IDS. Orders before the cutover still come from T_INVENTORY_REQUEST.
--   Pyrops-only boxes count only for orders before the cutover. DEVICE_ORDERS is keyed on ORDER_ID (DISPATCH_REF is NULL since the
--   2026-11-23 re-sync). #28-old, #32-old, #36 and #37 need T_INVENTORY_REQUEST (status, AUDIT), so they cover pre-cutover orders only.
-- Original: sources/slack/2026-11-19/02_inventory_request_kpis.sql (sql/ copy updated 2026-12-01).
-- ======================================================================================================
WITH params AS (
    SELECT DATE '2026-11-01' AS start_date,
           CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE AS end_date,
           DATE '2026-11-22' AS do_cutover_date   -- orders created on/after this IST date come from DEVICE_ORDERS
),
ir AS (       -- T_INVENTORY_REQUEST orders created in the window and before the cutover
    SELECT t.id, t.order_id, TRY_TO_NUMBER(t.status) AS status_code, t.added_time::DATE AS created_date,
           COALESCE(t.approved_router_quantity, 0) AS approved_router_qty, COALESCE(t.onu_quantity, 0) AS onu_qty, t.audit
    FROM prod_db.public.t_inventory_request t, params p
    WHERE NOT COALESCE(t._fivetran_deleted, FALSE)
      AND t.added_time::DATE BETWEEN p.start_date AND p.end_date     -- added_time is already IST in this table (ir_ts_to_ist_min = 0)
      AND t.added_time::DATE < p.do_cutover_date
),
ir_pre AS (   -- every approved IR order before the cutover (= the log's ir0 set); DEVICE_ORDERS rows for these are skipped
    SELECT DISTINCT t.order_id
    FROM prod_db.public.t_inventory_request t, params p
    WHERE NOT COALESCE(t._fivetran_deleted, FALSE) AND t.added_time::DATE < p.do_cutover_date
      AND TRY_TO_NUMBER(t.status) >= 30 AND COALESCE(t.approved_router_quantity, 0) + COALESCE(t.onu_quantity, 0) > 0
),
dor AS (      -- DEVICE_ORDERS orders created in the window on/after the cutover that passed the cap check
    SELECT d.order_id
    FROM prod_db.csp_asset_custody_service_csp_asset_custody_service.device_orders d
    CROSS JOIN params p
    LEFT JOIN ir_pre r ON r.order_id = d.order_id
    WHERE d._fivetran_active AND d.approved_at IS NOT NULL AND COALESCE(d.quantity_approved, 0) > 0 AND d.order_id IS NOT NULL
      AND CONVERT_TIMEZONE('Asia/Kolkata', d.created_at)::DATE >= p.do_cutover_date
      AND CONVERT_TIMEZONE('Asia/Kolkata', d.created_at)::DATE BETWEEN p.start_date AND p.end_date
      AND r.order_id IS NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY d.order_id ORDER BY d.updated_at DESC) = 1
),
do_ord AS (   -- one row per DEVICE_ORDERS order (latest dispatch); key ORDER_ID (DISPATCH_REF is NULL since the 2026-11-23 re-sync)
    SELECT d.order_id AS order_id, d.netbox_ids,
           CONVERT_TIMEZONE('Asia/Kolkata', d.dispatched_at)::TIMESTAMP_NTZ AS dispatched_ts
    FROM prod_db.csp_asset_custody_service_csp_asset_custody_service.device_orders d
    WHERE d._fivetran_active AND d.dispatched_at IS NOT NULL AND d.order_id IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY d.order_id ORDER BY d.dispatched_at DESC) = 1
),
sd_ev AS (    -- Pyrops dispatches (both copies), Normal BAU
    SELECT DISTINCT sn, ship_ts, orderid FROM (
        SELECT UPPER(TRIM(x.serialno)) AS sn, TRY_TO_TIMESTAMP(x.ship_date) AS ship_ts, x.orderid,
               (x.description2 = 'Normal BAU' AND x.no2 IN ('ONT','Router')) AS is_nb
        FROM prod_db.public.pyrops_sale_detail x
        UNION ALL
        SELECT UPPER(TRIM(x.serialno)), x.ship_date, x.orderid, (x.description_2 = 'Normal BAU' AND x.no_2 IN ('ONT','Router'))
        FROM prod_db.pyrops.pyrops_sale_detail x WHERE NOT COALESCE(x._fivetran_deleted, FALSE)
    ) WHERE sn IS NOT NULL AND ship_ts IS NOT NULL AND is_nb
),
boxes AS (    -- H03 boxes of the window's orders
    SELECT i.order_id, UPPER(TRIM(f.value::STRING)) AS sn
    FROM ir i JOIN do_ord d ON d.order_id = i.order_id, LATERAL FLATTEN(input => d.netbox_ids) f
    WHERE i.status_code >= 30
    UNION
    SELECT i.order_id, s.sn                      -- Pyrops-only boxes: IR orders with no DEVICE_ORDERS dispatch (pre-cutover only)
    FROM ir i JOIN sd_ev s ON s.orderid = i.order_id
    LEFT JOIN do_ord d ON d.order_id = i.order_id
    WHERE i.status_code >= 30 AND d.order_id IS NULL
    UNION
    SELECT o.order_id, UPPER(TRIM(f.value::STRING))
    FROM dor o JOIN do_ord d ON d.order_id = o.order_id, LATERAL FLATTEN(input => d.netbox_ids) f
),
audit_ts AS (
    SELECT i.id, i.order_id,
           MAX(IFF(f.value:status::STRING = '50',  TRY_TO_TIMESTAMP(f.value:actionTime::STRING), NULL)) AS dispatched_audit_ts,
           MIN(IFF(f.value:status::STRING = '100', TRY_TO_TIMESTAMP(f.value:actionTime::STRING), NULL)) AS confirmed_ts
    FROM ir i, LATERAL FLATTEN(input => i.audit) f
    GROUP BY 1, 2
),
ir_agg AS (
    SELECT COUNT_IF(status_code >= 30 AND approved_router_qty + onu_qty > 0) AS due_ir,
           COUNT_IF(status_code >= 30) AS due_old,
           SUM(IFF(status_code >= 50, approved_router_qty, 0)) AS disp_old
    FROM ir
),
dor_agg   AS (SELECT COUNT(*) AS due_do FROM dor),
box_agg   AS (SELECT COUNT(DISTINCT sn) AS h03 FROM boxes),
tat_agg   AS (SELECT MEDIAN(DATEDIFF('hour', dispatched_audit_ts, confirmed_ts)) AS t36 FROM audit_ts),
tat37_agg AS (SELECT MEDIAN(DATEDIFF('hour', CONVERT_TIMEZONE('Asia/Kolkata', 'UTC', d.dispatched_ts)::TIMESTAMP_NTZ, a.confirmed_ts)) AS t37
              FROM audit_ts a JOIN do_ord d ON d.order_id = a.order_id),
k AS (SELECT * FROM ir_agg, dor_agg, box_agg, tat_agg, tat37_agg)   -- every aggregate computed once
SELECT '#28' AS kpi_id, 'Orders due for dispatch (STATUS>=30 and router+ONU qty>0)' AS kpi_name, due_ir + due_do AS value FROM k
UNION ALL SELECT '#28-old', 'warehouse_approved_orders (dbt today: STATUS>=30)', due_old FROM k
UNION ALL SELECT '#32', 'Boxes dispatched H03 (distinct boxes shipped)', h03 FROM k
UNION ALL SELECT '#32-old', 'device_dispatch_to_partner (dbt today: SUM approved_router_quantity, STATUS>=50)', disp_old FROM k
UNION ALL SELECT '#36', 'Dispatch->confirm TAT median hours (AUDIT 50 -> 100)', t36 FROM k
UNION ALL SELECT '#37', 'Dispatch->confirm TAT median hours (DEVICE_ORDERS.DISPATCHED_AT -> AUDIT 100)', t37 FROM k
ORDER BY 1
