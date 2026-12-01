# Optimized query: opening and closing balances — SQL 03

**Serves:** `M1`–`M6` and `M18` of `sources/slack/2026-11-19/03_movement_kpis.sql`, with the same output rows (`kpi_id`, exact `kpi_name`, `total`, `ont`, `router`) and the same values. Catalog: [../device-movement.md](../device-movement.md).
**Speed:** 21–25 s for a month instead of 95–128 s (October and November 2026), so it fits within the Metabase tool's 60 s limit.
**How to use:** call `get_kpi_query` with any of these KPI ids and the window dates. It returns this query (`optimized: true`) while the validation below still holds for the current file 03. The `params` default (month-to-date, IST) is the same as file 03's.

## Why it is faster
Balances are states on two days only: opening = the start of `month_start_date`, closing = the start of the day after `month_end_date`. File 03 builds a state for every device on every day of the month and every movement in between. This query builds the two days directly. One pass over `T_DEVICE_AUDIT` finds each device's latest row before each day; recharge expiry is read only for devices at a customer on those days.

## Logic (the same rules as file 03)
1. **Devices counted on a day:**
   - invoiced devices (`FINANCE_DEVICE_INVOICE_V1`) with audit history before the day, in the state of their latest audit row;
   - invoiced devices with no audit history yet, counted at wiom with no flag. These are GRN'd fresh stock (`PYROPS_INBOUND_DATA__INWARD`: Normal BAU ONT or Router, not a PNM duplicate) from the day after GRN, else invoice-only devices from the day after the invoice.
2. **Location and unusable:** the same rules as the customer-moves spec ([03-customer-moves.md](03-customer-moves.md), rules 3–4), evaluated on the balance day.
3. **State:** unusable (financial_written_off, rma_duplicate) > at a customer: active if the account's last recharge expiry + 15 days ≥ the day (`T_ROUTER_USER_MAPPING` × `T_WG_CUSTOMER`, OTP done, device limit 10), else churned (inactive) > partner / wiom.
4. **Rows:**
   - `M1` / `M2`: closing at partner / Wiom, unusable excluded.
   - `M3` / `M4`: closing at a customer, active / churned.
   - `M5`: closing unusable.
   - `M6`: opening by state.
   - `M18`: closing by state and usable flag. The flag is: no flag, legacy_ops_written_off (`ops_written_off`), new_system_ops_written_off (WRITTEN_OFF status), or the bucket name.
5. **ONT / Router:** by device id pattern (ONT = ONT + PNM ids; Router = numeric and invalid ids); for fresh stock, by the GRN item type.

## Tables and columns
| Table | Columns |
|---|---|
| `FINANCE_DEVICE_INVOICE_V1` | `DEVICE_ID`, `INVOICE_DATE` |
| `INVENTORY_MODEL` | `DEVICE_ID`, `MAC_ID` |
| `OLD_BUSINESS_DEVICES` | `DEVICE_ID` |
| `PYROPS_INBOUND_DATA__INWARD` | `DESCRIPTION2`, `GRNREGISTEREDDATE`, `NO2`, `SERIALNO` |
| `RETIRED_DEVICES` | `DEVICE_ID`, `IS_RETIRED` |
| `RMA_DUPLICATE_DEVICES` | `DATE`, `OLD_DEVICE_ID` |
| `T_DEVICE_AUDIT` | `DEVICE_ID`, `ID`, `LCO_ACCOUNT_ID`, `MAC`, `MODIFIED_TIME`, `SOURCE`, `STATUS`, `USER_ACCOUNT_ID` |
| `T_ROUTER_USER_MAPPING` | `CREATED_ON`, `DEVICE_LIMIT`, `OTP`, `OTP_EXPIRY_TIME`, `ROUTER_NAS_ID` |
| `T_WG_CUSTOMER` | `ACCOUNT_ID`, `NASID` |
| `UNUSABLE_DEVICE_DATE` | `BUCKET`, `DATE`, `DEVICE_ID` |

## Validation
| Window | Rows compared | Numbers compared | Mismatches | This query | File 03 |
|---|---|---|---|---|---|
| 2026-10-01 to 2026-10-31 | 40 | 120 | 0 | 21.5 s | 95 s |
| 2026-11-01 to 2026-11-30 | 40 | 120 | 0 | 24.6 s | 127 s |

Every number matched the full file 03 run at the same time. Reference rows and query ids: the `json` block below.

## Spec
```json
{
  "spec": "03-balances",
  "source_file": "sources/slack/2026-11-19/03_movement_kpis.sql",
  "source_sha256": "58829d7620743ac136602fdbb60fcfcd61d0687b4be86cdcaae949ea95a59e5e",
  "source_commit": "57ef37c",
  "kpis": [
    "M1",
    "M2",
    "M3",
    "M4",
    "M5",
    "M6",
    "M18"
  ],
  "parameters": {
    "start_date": "month_start_date",
    "end_date": "month_end_date"
  },
  "tables": {
    "FINANCE_DEVICE_INVOICE_V1": [
      "DEVICE_ID",
      "INVOICE_DATE"
    ],
    "INVENTORY_MODEL": [
      "DEVICE_ID",
      "MAC_ID"
    ],
    "OLD_BUSINESS_DEVICES": [
      "DEVICE_ID"
    ],
    "PYROPS_INBOUND_DATA__INWARD": [
      "DESCRIPTION2",
      "GRNREGISTEREDDATE",
      "NO2",
      "SERIALNO"
    ],
    "RETIRED_DEVICES": [
      "DEVICE_ID",
      "IS_RETIRED"
    ],
    "RMA_DUPLICATE_DEVICES": [
      "DATE",
      "OLD_DEVICE_ID"
    ],
    "T_DEVICE_AUDIT": [
      "DEVICE_ID",
      "ID",
      "LCO_ACCOUNT_ID",
      "MAC",
      "MODIFIED_TIME",
      "SOURCE",
      "STATUS",
      "USER_ACCOUNT_ID"
    ],
    "T_ROUTER_USER_MAPPING": [
      "CREATED_ON",
      "DEVICE_LIMIT",
      "OTP",
      "OTP_EXPIRY_TIME",
      "ROUTER_NAS_ID"
    ],
    "T_WG_CUSTOMER": [
      "ACCOUNT_ID",
      "NASID"
    ],
    "UNUSABLE_DEVICE_DATE": [
      "BUCKET",
      "DATE",
      "DEVICE_ID"
    ]
  },
  "validated": [
    {
      "window": [
        "2026-10-01",
        "2026-10-31"
      ],
      "rows_compared": 40,
      "numbers_compared": 120,
      "mismatches": 0,
      "spec_seconds": 21.5,
      "full_file_seconds": 95,
      "reference_query_id": "01c8c866-0003-2c41-0009-01fa38460ea2",
      "reference": "kpis/specs/references/03_movement_kpis_2026-10.json",
      "checked_on": "2026-12-01"
    },
    {
      "window": [
        "2026-11-01",
        "2026-11-30"
      ],
      "rows_compared": 40,
      "numbers_compared": 120,
      "mismatches": 0,
      "spec_seconds": 24.6,
      "full_file_seconds": 127,
      "reference_query_id": "01c8c864-0003-2c41-0009-01fa3846086a",
      "reference": "kpis/specs/references/03_movement_kpis_2026-11.json",
      "checked_on": "2026-12-01"
    }
  ]
}
```

## Query
```sql
WITH params AS (SELECT DATE_TRUNC('month', CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE) AS month_start_date, CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE AS month_end_date),
snap_days AS (
  SELECT 'OPENING' AS rt, p.month_start_date AS as_of FROM params AS p
  UNION ALL SELECT 'CLOSING', DATEADD(DAY, 1, p.month_end_date) FROM params AS p
),
inv AS (SELECT UPPER(TRIM(DEVICE_ID)) AS device_id, DATEADD(DAY, 1, MIN(TRY_TO_DATE(INVOICE_DATE))) AS visible_from FROM FINANCE_DEVICE_INVOICE_V1 GROUP BY 1),
cur AS (
  SELECT UPPER(TRIM(td.DEVICE_ID)) AS device_id,
         MAX(IFF(CAST(CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME) AS DATE) < p.month_start_date, td.id, NULL)) AS open_id,
         MAX(td.id) AS close_id,
         DATEADD(DAY, 1, MIN(CAST(CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME) AS DATE))) AS first_visible_from
  FROM T_DEVICE_AUDIT AS td CROSS JOIN params AS p
  WHERE CAST(CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME) AS DATE) <= p.month_end_date
  GROUP BY 1
),
ss AS (
  SELECT 'OPENING' AS rt, p.month_start_date AS as_of, c.device_id, c.open_id AS cur_id FROM cur AS c CROSS JOIN params AS p WHERE NOT c.open_id IS NULL
  UNION ALL
  SELECT 'CLOSING', DATEADD(DAY, 1, p.month_end_date), c.device_id, c.close_id FROM cur AS c CROSS JOIN params AS p
),
ss_rows AS (
  SELECT s.rt, s.as_of, s.device_id, td.id, td.STATUS AS status_raw, td."SOURCE" AS source,
         td.LCO_ACCOUNT_ID AS lco, td.USER_ACCOUNT_ID AS usr, td.MAC AS mac_id,
         CASE td.STATUS WHEN 'SALE_TO_PARTNER' THEN 'WRITTEN_OFF' WHEN 'IN_WAREHOUSE' THEN 'RETURNED' WHEN 'INSTALLED' THEN 'DEPLOYED'
              WHEN 'TO_BE_PICKED_UP' THEN 'CUSTOMER_RECOVERY_PENDING' WHEN 'IN_TRANSIT' THEN 'PENDING_CSP_RECEIPT' ELSE td.STATUS END AS status1
  FROM ss AS s JOIN inv AS i ON i.device_id = s.device_id JOIN T_DEVICE_AUDIT AS td ON td.id = s.cur_id
),
wo_dev AS (SELECT DISTINCT device_id FROM ss_rows WHERE status_raw IN ('WRITTEN_OFF', 'LOST', 'SALE_TO_PARTNER')),
wo_hist AS (
  SELECT UPPER(TRIM(td.DEVICE_ID)) AS device_id, td.id, td.STATUS AS status_raw, td."SOURCE" AS source,
         td.LCO_ACCOUNT_ID AS lco, td.USER_ACCOUNT_ID AS usr
  FROM T_DEVICE_AUDIT AS td JOIN wo_dev AS w ON w.device_id = UPPER(TRIM(td.DEVICE_ID)) CROSS JOIN params AS p
  WHERE CAST(CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME) AS DATE) <= p.month_end_date
),
wo AS (
  SELECT h.id,
         CASE WHEN pv.lco IS NULL AND h.source <> 2 THEN 'wiom'
              WHEN pv.status_raw IN ('RETURNED', 'IN_WAREHOUSE', 'PENDING_CSP_RECEIPT', 'IN_TRANSIT') THEN 'wiom'
              WHEN pv.status_raw IN ('CUSTODIED', 'IDLE', 'RETRIEVAL_PENDING') THEN 'partner'
              WHEN pv.status_raw IN ('CUSTOMER_RECOVERY_PENDING', 'TO_BE_PICKED_UP', 'DEPLOYED', 'INSTALLED') THEN 'customer'
              WHEN NOT pv.usr IS NULL THEN 'customer'
              WHEN NOT pv.lco IS NULL THEN 'partner' END AS prev_ok_location
  FROM (SELECT id, status_raw, source,
               LAG(IFF(status_raw IN ('WRITTEN_OFF', 'LOST', 'SALE_TO_PARTNER') AND source = 2, NULL, id)) IGNORE NULLS
                 OVER (PARTITION BY device_id ORDER BY id) AS prev_ok_id
        FROM wo_hist) AS h
  JOIN wo_hist AS pv ON pv.id = h.prev_ok_id
  WHERE h.status_raw IN ('WRITTEN_OFF', 'LOST', 'SALE_TO_PARTNER')
),
located AS (
  SELECT r.*,
         CASE WHEN r.lco IS NULL AND r.source <> 2 THEN 'wiom'
              WHEN r.status1 IN ('RETURNED', 'PENDING_CSP_RECEIPT') THEN 'wiom'
              WHEN r.status1 IN ('CUSTODIED', 'IDLE', 'RETRIEVAL_PENDING') THEN 'partner'
              WHEN r.status1 IN ('CUSTOMER_RECOVERY_PENDING', 'DEPLOYED') THEN 'customer'
              WHEN r.status1 IN ('WRITTEN_OFF', 'LOST') AND NOT wo.id IS NULL THEN wo.prev_ok_location
              WHEN r.status1 IN ('WRITTEN_OFF', 'LOST') AND NOT r.usr IS NULL THEN 'customer'
              WHEN r.status1 IN ('WRITTEN_OFF', 'LOST') AND r.usr IS NULL THEN 'partner'
              WHEN NOT r.usr IS NULL THEN 'customer'
              WHEN NOT r.lco IS NULL THEN 'partner' END AS location
  FROM ss_rows AS r LEFT JOIN wo ON wo.id = r.id
),
u_src AS (
  SELECT UPPER(TRIM(DEVICE_ID)) AS key_id, BUCKET AS bucket, DATEADD(DAY, 1, "DATE") AS visible_from FROM UNUSABLE_DEVICE_DATE
  WHERE BUCKET IN ('e_waste', 'traded', 'financial_written_off', 'ops_written_off', 'defective')
  UNION ALL SELECT UPPER(TRIM(DEVICE_ID)), 'obd', CAST('2001-01-02' AS DATE) FROM OLD_BUSINESS_DEVICES
  UNION ALL SELECT UPPER(TRIM(DEVICE_ID)), 'retired', CAST('2001-01-02' AS DATE) FROM RETIRED_DEVICES WHERE IS_RETIRED = 1
  UNION ALL SELECT UPPER(TRIM(OLD_DEVICE_ID)), 'rma_duplicate', DATEADD(DAY, 1, TRY_TO_DATE("DATE")) FROM RMA_DUPLICATE_DEVICES
),
u_pts AS (
  SELECT key_id, visible_from, MIN(prio) AS day_rank
  FROM (SELECT us.key_id, us.visible_from,
               CASE us.bucket WHEN 'financial_written_off' THEN 1 WHEN 'traded' THEN 2 WHEN 'e_waste' THEN 3 WHEN 'rma_duplicate' THEN 4
                              WHEN 'ops_written_off' THEN 5 WHEN 'retired' THEN 6 WHEN 'obd' THEN 7 WHEN 'defective' THEN 8 END AS prio
        FROM u_src AS us CROSS JOIN params AS p WHERE us.visible_from <= DATEADD(DAY, 1, p.month_end_date))
  GROUP BY 1, 2
),
u AS (
  SELECT key_id, visible_from, visible_to,
         CASE bucket_rank WHEN 1 THEN 'financial_written_off' WHEN 2 THEN 'traded' WHEN 3 THEN 'e_waste' WHEN 4 THEN 'rma_duplicate'
                          WHEN 5 THEN 'ops_written_off' WHEN 6 THEN 'retired' WHEN 7 THEN 'obd' WHEN 8 THEN 'defective' END AS unusable_bucket
  FROM (SELECT up.key_id, up.visible_from,
               LEAD(up.visible_from) OVER (PARTITION BY up.key_id ORDER BY up.visible_from) AS visible_to,
               MIN(up.day_rank) OVER (PARTITION BY up.key_id ORDER BY up.visible_from ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS bucket_rank
        FROM u_pts AS up CROSS JOIN params AS p
        QUALIFY COALESCE(visible_to, CAST('9999-12-31' AS DATE)) > p.month_start_date)
),
trum_vis AS (
  SELECT twc.ACCOUNT_ID, DATEADD(DAY, 1, CAST((trum.CREATED_ON + INTERVAL '330 MINUTES') AS DATE)) AS visible_from,
         MAX(trum.OTP_EXPIRY_TIME + INTERVAL '330 MINUTES') AS max_expiry
  FROM T_ROUTER_USER_MAPPING AS trum JOIN T_WG_CUSTOMER AS twc ON trum.ROUTER_NAS_ID = twc.NASID CROSS JOIN params AS p
  WHERE trum.OTP = 'DONE' AND trum.DEVICE_LIMIT = 10 AND CAST((trum.CREATED_ON + INTERVAL '330 MINUTES') AS DATE) <= p.month_end_date
    AND twc.ACCOUNT_ID IN (SELECT usr FROM located WHERE location = 'customer')
  GROUP BY 1, 2
),
trum_int AS (
  SELECT tv.ACCOUNT_ID, tv.visible_from, LEAD(tv.visible_from) OVER (PARTITION BY tv.ACCOUNT_ID ORDER BY tv.visible_from) AS visible_to,
         MAX(tv.max_expiry) OVER (PARTITION BY tv.ACCOUNT_ID ORDER BY tv.visible_from ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS last_expiry
  FROM trum_vis AS tv CROSS JOIN params AS p
  QUALIFY COALESCE(visible_to, CAST('9999-12-31' AS DATE)) > p.month_start_date
),
ssot AS (
  SELECT l.rt, l.as_of, l.device_id, l.location, tr.last_expiry,
         CASE WHEN COALESCE(ud.unusable_bucket, um.unusable_bucket) IN ('financial_written_off', 'traded', 'e_waste') THEN COALESCE(ud.unusable_bucket, um.unusable_bucket)
              WHEN l.status1 = 'WRITTEN_OFF' THEN 'ops_written_off_system' ELSE COALESCE(ud.unusable_bucket, um.unusable_bucket) END AS unusable_bucket
  FROM located AS l
  LEFT JOIN u AS ud ON ud.key_id = l.device_id AND l.as_of >= ud.visible_from AND (ud.visible_to IS NULL OR l.as_of < ud.visible_to)
  LEFT JOIN u AS um ON um.key_id = l.mac_id AND l.as_of >= um.visible_from AND (um.visible_to IS NULL OR l.as_of < um.visible_to)
  LEFT JOIN trum_int AS tr ON tr.ACCOUNT_ID = l.usr AND l.as_of >= tr.visible_from AND (tr.visible_to IS NULL OR l.as_of < tr.visible_to)
),
pnm AS (SELECT im.DEVICE_ID FROM INVENTORY_MODEL AS im JOIN (SELECT mac_id, device_id FROM INVENTORY_MODEL WHERE DEVICE_ID LIKE 'PNM%') AS t1 ON t1.DEVICE_ID <> im.DEVICE_ID AND t1.mac_id = im.MAC_ID),
grn_rows AS (
  SELECT UPPER(TRIM(pidi.SERIALNO)) AS device_id, DATEADD(DAY, 1, TO_DATE(pidi.GRNREGISTEREDDATE)) AS visible_from, pidi.NO2
  FROM PYROPS_INBOUND_DATA__INWARD AS pidi LEFT JOIN pnm ON UPPER(TRIM(pnm.DEVICE_ID)) = UPPER(TRIM(pidi.SERIALNO)) CROSS JOIN params AS p
  WHERE TO_DATE(pidi.GRNREGISTEREDDATE) <= p.month_end_date AND pidi.NO2 IN ('ONT', 'Router') AND pidi.DESCRIPTION2 = 'Normal BAU' AND pnm.DEVICE_ID IS NULL
  QUALIFY ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(pidi.SERIALNO)), TO_DATE(pidi.GRNREGISTEREDDATE) ORDER BY pidi.GRNREGISTEREDDATE DESC) = 1
),
grn_int AS (SELECT device_id, visible_from, NO2, LEAD(visible_from) OVER (PARTITION BY device_id ORDER BY visible_from) AS visible_to FROM grn_rows),
grn_first AS (SELECT device_id, MIN(visible_from) AS visible_from FROM grn_rows GROUP BY 1),
fresh AS (
  SELECT sd.rt, IFF(gi.NO2 IN ('ONT', 'PNM'), 'ONT', 'Router') AS g
  FROM grn_first AS gf
  JOIN inv AS i ON i.device_id = gf.device_id
  LEFT JOIN cur AS c ON c.device_id = gf.device_id
  CROSS JOIN params AS p
  JOIN snap_days AS sd ON sd.as_of >= gf.visible_from AND (c.first_visible_from IS NULL OR sd.as_of < c.first_visible_from)
  JOIN grn_int AS gi ON gi.device_id = gf.device_id AND sd.as_of >= gi.visible_from AND (gi.visible_to IS NULL OR sd.as_of < gi.visible_to)
  WHERE COALESCE(c.first_visible_from, CAST('9999-12-31' AS DATE)) > p.month_start_date
),
invoice_only AS (
  SELECT sd.rt, i.device_id
  FROM inv AS i
  LEFT JOIN cur AS c ON c.device_id = i.device_id
  LEFT JOIN grn_first AS gf ON gf.device_id = i.device_id
  JOIN snap_days AS sd ON sd.as_of >= i.visible_from
   AND sd.as_of < LEAST(COALESCE(c.first_visible_from, CAST('9999-12-31' AS DATE)), COALESCE(gf.visible_from, CAST('9999-12-31' AS DATE)))
),
bal AS (
  SELECT s.rt,
         COALESCE(CASE WHEN s.unusable_bucket IN ('financial_written_off', 'rma_duplicate') THEN 'unusable'
                       WHEN s.location = 'customer' THEN IFF(s.last_expiry + INTERVAL '15 DAYS' >= s.as_of, 'active', 'inactive')
                       ELSE s.location END, '') AS st,
         COALESCE(s.location, '') AS loc,
         CASE COALESCE(s.unusable_bucket, '') WHEN '' THEN 'no flag' WHEN 'ops_written_off' THEN 'legacy_ops_written_off'
              WHEN 'ops_written_off_system' THEN 'new_system_ops_written_off' ELSE s.unusable_bucket END AS fl,
         IFF(CASE WHEN TRY_CAST(s.device_id AS INT) > 9999 THEN 'Router' WHEN NOT TRY_CAST(s.device_id AS INT) IS NULL THEN 'Invalid'
                  WHEN s.device_id ILIKE 'sy%' OR s.device_id ILIKE 'gx%' THEN 'ONT' WHEN s.device_id ILIKE 'pnm%' THEN 'PNM' ELSE 'Invalid' END
             IN ('ONT', 'PNM'), 'ONT', 'Router') AS g
  FROM ssot AS s
  UNION ALL
  SELECT f.rt, 'wiom', 'wiom', 'no flag', f.g FROM fresh AS f
  UNION ALL
  SELECT v.rt, 'wiom', 'wiom', 'no flag',
         IFF(CASE WHEN TRY_CAST(v.device_id AS INT) > 9999 THEN 'Router' WHEN NOT TRY_CAST(v.device_id AS INT) IS NULL THEN 'Invalid'
                  WHEN v.device_id ILIKE 'sy%' OR v.device_id ILIKE 'gx%' THEN 'ONT' WHEN v.device_id ILIKE 'pnm%' THEN 'PNM' ELSE 'Invalid' END
             IN ('ONT', 'PNM'), 'ONT', 'Router')
  FROM invoice_only AS v
),
kpi AS (
  SELECT 10 AS ord, 'M1' AS kpi_id, 'Closing balance: Partner' AS kpi_name, COUNT_IF(rt = 'CLOSING' AND loc = 'partner' AND st <> 'unusable') AS total, COUNT_IF(rt = 'CLOSING' AND loc = 'partner' AND st <> 'unusable' AND g = 'ONT') AS ont, COUNT_IF(rt = 'CLOSING' AND loc = 'partner' AND st <> 'unusable' AND g = 'Router') AS router FROM bal
  UNION ALL SELECT 11, 'M2', 'Closing balance: Wiom', COUNT_IF(rt = 'CLOSING' AND loc = 'wiom' AND st <> 'unusable'), COUNT_IF(rt = 'CLOSING' AND loc = 'wiom' AND st <> 'unusable' AND g = 'ONT'), COUNT_IF(rt = 'CLOSING' AND loc = 'wiom' AND st <> 'unusable' AND g = 'Router') FROM bal
  UNION ALL SELECT 12, 'M3', 'Closing balance: Active customers', COUNT_IF(rt = 'CLOSING' AND loc = 'customer' AND st = 'active'), COUNT_IF(rt = 'CLOSING' AND loc = 'customer' AND st = 'active' AND g = 'ONT'), COUNT_IF(rt = 'CLOSING' AND loc = 'customer' AND st = 'active' AND g = 'Router') FROM bal
  UNION ALL SELECT 13, 'M4', 'Closing balance: Churned customers', COUNT_IF(rt = 'CLOSING' AND loc = 'customer' AND st = 'inactive'), COUNT_IF(rt = 'CLOSING' AND loc = 'customer' AND st = 'inactive' AND g = 'ONT'), COUNT_IF(rt = 'CLOSING' AND loc = 'customer' AND st = 'inactive' AND g = 'Router') FROM bal
  UNION ALL SELECT 14, 'M5', 'Closing balance: Unusable (fwo + RMA duplicate)', COUNT_IF(rt = 'CLOSING' AND st = 'unusable'), COUNT_IF(rt = 'CLOSING' AND st = 'unusable' AND g = 'ONT'), COUNT_IF(rt = 'CLOSING' AND st = 'unusable' AND g = 'Router') FROM bal
  UNION ALL SELECT 15, 'M6', 'Opening balance: partner', COUNT_IF(rt = 'OPENING' AND st = 'partner'), COUNT_IF(rt = 'OPENING' AND st = 'partner' AND g = 'ONT'), COUNT_IF(rt = 'OPENING' AND st = 'partner' AND g = 'Router') FROM bal
  UNION ALL SELECT 16, 'M6', 'Opening balance: wiom', COUNT_IF(rt = 'OPENING' AND st = 'wiom'), COUNT_IF(rt = 'OPENING' AND st = 'wiom' AND g = 'ONT'), COUNT_IF(rt = 'OPENING' AND st = 'wiom' AND g = 'Router') FROM bal
  UNION ALL SELECT 17, 'M6', 'Opening balance: active', COUNT_IF(rt = 'OPENING' AND st = 'active'), COUNT_IF(rt = 'OPENING' AND st = 'active' AND g = 'ONT'), COUNT_IF(rt = 'OPENING' AND st = 'active' AND g = 'Router') FROM bal
  UNION ALL SELECT 18, 'M6', 'Opening balance: inactive', COUNT_IF(rt = 'OPENING' AND st = 'inactive'), COUNT_IF(rt = 'OPENING' AND st = 'inactive' AND g = 'ONT'), COUNT_IF(rt = 'OPENING' AND st = 'inactive' AND g = 'Router') FROM bal
  UNION ALL SELECT 19, 'M6', 'Opening balance: unusable', COUNT_IF(rt = 'OPENING' AND st = 'unusable'), COUNT_IF(rt = 'OPENING' AND st = 'unusable' AND g = 'ONT'), COUNT_IF(rt = 'OPENING' AND st = 'unusable' AND g = 'Router') FROM bal
  UNION ALL SELECT 2000, 'M18', 'Closing by usable_flag: ' || st || ' - ' || fl, COUNT(*), COUNT_IF(g = 'ONT'), COUNT_IF(g = 'Router') FROM bal WHERE rt = 'CLOSING' GROUP BY st, fl
)
SELECT kpi_id, kpi_name, total, ont, router FROM kpi ORDER BY ord, kpi_name
```
