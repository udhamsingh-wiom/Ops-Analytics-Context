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
-- ======================================================================================================
WITH params AS (
    SELECT DATE '2026-11-01' AS start_date,
           CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE AS end_date
),
ir AS (
    SELECT t.id, t.order_id, TRY_TO_NUMBER(t.status) AS status_code, t.added_time::DATE AS created_date,
           COALESCE(t.approved_router_quantity, 0) AS approved_router_qty, COALESCE(t.onu_quantity, 0) AS onu_qty, t.audit
    FROM prod_db.public.t_inventory_request t, params p
    WHERE NOT COALESCE(t._fivetran_deleted, FALSE)
      AND t.added_time::DATE BETWEEN p.start_date AND p.end_date     -- added_time is already IST in this table (ir_ts_to_ist_min = 0)
),
do_ord AS (   -- one row per DEVICE_ORDERS order (latest dispatch)
    SELECT d.dispatch_ref AS order_id, d.netbox_ids,
           CONVERT_TIMEZONE('Asia/Kolkata', d.dispatched_at)::TIMESTAMP_NTZ AS dispatched_ts
    FROM prod_db.csp_asset_custody_service_csp_asset_custody_service.device_orders d
    WHERE d._fivetran_active AND d.dispatched_at IS NOT NULL AND d.dispatch_ref IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (PARTITION BY d.dispatch_ref ORDER BY d.dispatched_at DESC) = 1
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
    SELECT i.id, UPPER(TRIM(f.value::STRING)) AS sn
    FROM ir i JOIN do_ord d ON d.order_id = i.order_id, LATERAL FLATTEN(input => d.netbox_ids) f
    WHERE i.status_code >= 30
    UNION
    SELECT i.id, s.sn
    FROM ir i JOIN sd_ev s ON s.orderid = i.order_id
    WHERE i.status_code >= 30 AND NOT EXISTS (SELECT 1 FROM do_ord d WHERE d.order_id = i.order_id)
),
audit_ts AS (
    SELECT i.id, i.order_id,
           MAX(IFF(f.value:status::STRING = '50',  TRY_TO_TIMESTAMP(f.value:actionTime::STRING), NULL)) AS dispatched_audit_ts,
           MIN(IFF(f.value:status::STRING = '100', TRY_TO_TIMESTAMP(f.value:actionTime::STRING), NULL)) AS confirmed_ts
    FROM ir i, LATERAL FLATTEN(input => i.audit) f
    GROUP BY 1, 2
)
SELECT '#28' AS kpi_id, 'Orders due for dispatch (STATUS>=30 and router+ONU qty>0)' AS kpi_name,
       COUNT_IF(status_code >= 30 AND approved_router_qty + onu_qty > 0) AS value FROM ir
UNION ALL SELECT '#28-old', 'warehouse_approved_orders (dbt today: STATUS>=30)', COUNT_IF(status_code >= 30) FROM ir
UNION ALL SELECT '#32', 'Boxes dispatched H03 (distinct boxes shipped)', COUNT(DISTINCT sn) FROM boxes
UNION ALL SELECT '#32-old', 'device_dispatch_to_partner (dbt today: SUM approved_router_quantity, STATUS>=50)', SUM(IFF(status_code >= 50, approved_router_qty, 0)) FROM ir
UNION ALL SELECT '#36', 'Dispatch->confirm TAT median hours (AUDIT 50 -> 100)', MEDIAN(DATEDIFF('hour', dispatched_audit_ts, confirmed_ts)) FROM audit_ts
UNION ALL SELECT '#37', 'Dispatch->confirm TAT median hours (DEVICE_ORDERS.DISPATCHED_AT -> AUDIT 100)',
          MEDIAN(DATEDIFF('hour', CONVERT_TIMEZONE('Asia/Kolkata', 'UTC', d.dispatched_ts)::TIMESTAMP_NTZ, a.confirmed_ts))
          FROM audit_ts a JOIN do_ord d ON d.order_id = a.order_id
ORDER BY 1
