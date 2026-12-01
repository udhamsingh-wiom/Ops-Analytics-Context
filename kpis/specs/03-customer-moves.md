# Optimized query: customer moves (pickups, deliveries, CSP / RA pickups) — SQL 03

**Serves:** `#42`, `#42a`, `#42b`, `M10`, `M11`, `M12`, `M13`, `M16` of `sources/slack/2026-11-19/03_movement_kpis.sql`, with the same output rows (`kpi_id`, exact `kpi_name`, `total`, `ont`, `router`) and the same values. Catalog: [../device-movement.md](../device-movement.md).
**Speed:** 19–25 s for a month instead of 95–128 s (October and November 2026), so it fits within the Metabase tool's 60 s limit.
**How to use:** call `get_kpi_query` with any of these KPI ids and the window dates. It returns this query (`optimized: true`) while the validation below still holds for the current file 03. The `params` default (month-to-date, IST) is the same as file 03's.

## Why it is faster
File 03 builds a state for every device on every day of the month (about 12 million rows) and derives every movement type before its KPI layer picks these rows. A pickup or a delivery is a change of **location**, and a location changes only when the device audit log (`T_DEVICE_AUDIT`) gets a new row. So this query reads only the month's audit rows plus, for each device that had one, its last audit row before the month. It leaves out the daily snapshot, the CSP / zone lookup (18 % of file 03's run time), and the GRN fresh-stock rows (used only to label the source of a device's very first delivery). It reads recharge expiry only for the few customer-to-customer moves `M16` needs.

## Logic (the same rules as file 03)
1. **Universe:** devices in `FINANCE_DEVICE_INVOICE_V1` (`UPPER(TRIM(DEVICE_ID))`).
2. **Audit rows in sequence:** per device, by audit id. An in-month row is used only if its id is higher than every earlier id of the device (file 03's `audit_events` rule). Dates are IST; a row of day D gives the state from D+1.
3. **Location of a row:** no CSP and `SOURCE` ≠ 2 → wiom; status RETURNED, IN_WAREHOUSE, PENDING_CSP_RECEIPT or IN_TRANSIT → wiom; CUSTODIED, IDLE or RETRIEVAL_PENDING → partner; CUSTOMER_RECOVERY_PENDING, TO_BE_PICKED_UP, DEPLOYED or INSTALLED → customer; WRITTEN_OFF, LOST or SALE_TO_PARTNER → the location of the device's previous row that is not a source-2 write-off; otherwise customer if a user account is set, partner if a CSP is set.
4. **Unusable:** on a day, the device's bucket (by device id, else by MAC; ranked fwo > traded > e_waste > rma_duplicate > ops_written_off > retired > obd > defective) is financial_written_off or rma_duplicate. A WRITTEN_OFF status turns any other bucket into `ops_written_off_system`. The state before a move is taken on the previous day, or on the same day for a second move that day, as file 03's daily snapshot does.
5. **Move:** the state differs from the previous one, or both are unusable with different buckets.
6. **Pickup (`#42`):** a move whose previous location is customer and new location is not. `M11` splits pickups by the new location (partner, wiom).
7. **Delivery (`M12`):** a move into customer from anywhere else. `M13` splits by the previous location. A device's first-ever audit row counts as "from wiom" if it was invoiced or GRN'd before that day (file 03's invoice-only and fresh-GRN rows), else as "from blank source".
8. **Swap (`#42a`, `M10`, swap rows of `M11`–`M13`):** a pickup is a swap when a committed swap (`DEVICE_SWAP`, else `DEVICE_SWAP_AUDIT`) names the device as the old device within ±1 day, or when another device was delivered to the same customer account within 24 hours. A delivery is a swap the other way round (new device; a pickup from the same account).
9. **`M16`:** CSP Picked = non-swap pickups from an active or churned customer to a partner, plus customer-to-customer account changes that flip active ↔ churned (active = last recharge expiry + 15 days ≥ the day, by account). RA Picked = non-swap pickups from an active or churned customer to Wiom. Total = CSP + RA.

**Relied on, and checked by the validation:** file 03 never produces `customer_to_removed` moves (every device with audit history has a state on every day up to month end), so this query needs no "removed" branch.

## Tables and columns
| Table | Columns |
|---|---|
| `FINANCE_DEVICE_INVOICE_V1` | `DEVICE_ID`, `INVOICE_DATE` |
| `INVENTORY_MODEL` | `DEVICE_ID`, `MAC_ID` |
| `OLD_BUSINESS_DEVICES` | `DEVICE_ID` |
| `PROD_DB.CSP_ASSET_CUSTODY_SERVICE_CSP_ASSET_CUSTODY_SERVICE.DEVICE_SWAP` | `COMMITTED_AT`, `CREATED_AT`, `NEW_DEVICE_ID`, `OLD_DEVICE_ID`, `STATE`, `_FIVETRAN_ACTIVE` |
| `PROD_DB.POSTGRES_RDS_INVENTORY_INVENTORY.DEVICE_SWAP_AUDIT` | `FROM_DEVICE_ID`, `SWAPPED_AT`, `TO_DEVICE_ID`, `_FIVETRAN_DELETED` |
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
| 2026-10-01 to 2026-10-31 | 17 | 51 | 0 | 19.3 s | 95 s |
| 2026-11-01 to 2026-11-30 | 17 | 51 | 0 | 24.6 s | 127 s |

Every number matched the full file 03 run at the same time. Reference rows and query ids: the `json` block below. Not in the reference run, and why they match: `M10`: same formula as #42a / #42b in file 03 (not in the reference run); `M16 Total pickup (excl. swap)`: CSP Picked + RA Picked; their conditions never overlap (not in the reference run).

## Spec
```json
{
  "spec": "03-customer-moves",
  "source_file": "sources/slack/2026-11-19/03_movement_kpis.sql",
  "source_sha256": "58829d7620743ac136602fdbb60fcfcd61d0687b4be86cdcaae949ea95a59e5e",
  "source_commit": "57ef37c",
  "kpis": [
    "#42",
    "#42a",
    "#42b",
    "M10",
    "M11",
    "M12",
    "M13",
    "M16"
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
    "PROD_DB.CSP_ASSET_CUSTODY_SERVICE_CSP_ASSET_CUSTODY_SERVICE.DEVICE_SWAP": [
      "COMMITTED_AT",
      "CREATED_AT",
      "NEW_DEVICE_ID",
      "OLD_DEVICE_ID",
      "STATE",
      "_FIVETRAN_ACTIVE"
    ],
    "PROD_DB.POSTGRES_RDS_INVENTORY_INVENTORY.DEVICE_SWAP_AUDIT": [
      "FROM_DEVICE_ID",
      "SWAPPED_AT",
      "TO_DEVICE_ID",
      "_FIVETRAN_DELETED"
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
      "rows_compared": 17,
      "numbers_compared": 51,
      "mismatches": 0,
      "spec_seconds": 19.3,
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
      "rows_compared": 17,
      "numbers_compared": 51,
      "mismatches": 0,
      "spec_seconds": 24.6,
      "full_file_seconds": 127,
      "reference_query_id": "01c8c864-0003-2c41-0009-01fa3846086a",
      "reference": "kpis/specs/references/03_movement_kpis_2026-11.json",
      "checked_on": "2026-12-01"
    }
  ],
  "derived_rows": {
    "M10": "same formula as #42a / #42b in file 03 (not in the reference run)",
    "M16 Total pickup (excl. swap)": "CSP Picked + RA Picked; their conditions never overlap (not in the reference run)"
  }
}
```

## Query
```sql
WITH params AS (SELECT DATE_TRUNC('month', CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE) AS month_start_date, CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE AS month_end_date),
inv AS (SELECT UPPER(TRIM(DEVICE_ID)) AS device_id, DATEADD(DAY, 1, MIN(TRY_TO_DATE(INVOICE_DATE))) AS visible_from FROM FINANCE_DEVICE_INVOICE_V1 GROUP BY 1),
dev AS (
  SELECT DISTINCT UPPER(TRIM(td.DEVICE_ID)) AS device_id
  FROM T_DEVICE_AUDIT AS td CROSS JOIN params AS p
  WHERE CAST(CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME) AS DATE) BETWEEN p.month_start_date AND p.month_end_date
    AND UPPER(TRIM(td.DEVICE_ID)) IN (SELECT device_id FROM inv)
),
hist AS (
  SELECT UPPER(TRIM(td.DEVICE_ID)) AS device_id, td.id, td.STATUS AS status_raw, td."SOURCE" AS source,
         td.LCO_ACCOUNT_ID AS lco, td.USER_ACCOUNT_ID AS usr, td.MAC AS mac_id,
         CAST(CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME) AS DATE) AS ev_date,
         CAST(CONVERT_TIMEZONE('Asia/Kolkata', td.MODIFIED_TIME) AS TIMESTAMPNTZ) AS event_ts_ist,
         CASE td.STATUS WHEN 'SALE_TO_PARTNER' THEN 'WRITTEN_OFF' WHEN 'IN_WAREHOUSE' THEN 'RETURNED' WHEN 'INSTALLED' THEN 'DEPLOYED'
              WHEN 'TO_BE_PICKED_UP' THEN 'CUSTOMER_RECOVERY_PENDING' WHEN 'IN_TRANSIT' THEN 'PENDING_CSP_RECEIPT' ELSE td.STATUS END AS status1
  FROM T_DEVICE_AUDIT AS td JOIN dev AS d ON d.device_id = UPPER(TRIM(td.DEVICE_ID)) CROSS JOIN params AS p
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
        FROM hist) AS h
  JOIN hist AS pv ON pv.id = h.prev_ok_id
  WHERE h.status_raw IN ('WRITTEN_OFF', 'LOST', 'SALE_TO_PARTNER')
),
prior AS (
  SELECT h.device_id, MAX(h.id) AS prior_max_id FROM hist AS h CROSS JOIN params AS p
  WHERE h.ev_date < p.month_start_date GROUP BY 1
),
inm AS (
  SELECT h.*, MAX(h.id) OVER (PARTITION BY h.device_id ORDER BY h.ev_date, h.id ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS prev_max_in_month
  FROM hist AS h CROSS JOIN params AS p WHERE h.ev_date >= p.month_start_date
),
chain AS (
  SELECT i.device_id, i.id, i.ev_date, i.event_ts_ist, i.status1, i.source, i.lco, i.usr, i.mac_id, FALSE AS is_p0
  FROM inm AS i LEFT JOIN prior AS pr ON pr.device_id = i.device_id
  WHERE i.id > GREATEST(COALESCE(pr.prior_max_id, 0), COALESCE(i.prev_max_in_month, 0))
  UNION ALL
  SELECT h.device_id, h.id, h.ev_date, h.event_ts_ist, h.status1, h.source, h.lco, h.usr, h.mac_id, TRUE
  FROM hist AS h JOIN prior AS pr ON pr.prior_max_id = h.id AND pr.device_id = h.device_id
),
located AS (
  SELECT c.*,
         CASE WHEN c.lco IS NULL AND c.source <> 2 THEN 'wiom'
              WHEN c.status1 IN ('RETURNED', 'PENDING_CSP_RECEIPT') THEN 'wiom'
              WHEN c.status1 IN ('CUSTODIED', 'IDLE', 'RETRIEVAL_PENDING') THEN 'partner'
              WHEN c.status1 IN ('CUSTOMER_RECOVERY_PENDING', 'DEPLOYED') THEN 'customer'
              WHEN c.status1 IN ('WRITTEN_OFF', 'LOST') AND NOT wo.id IS NULL THEN wo.prev_ok_location
              WHEN c.status1 IN ('WRITTEN_OFF', 'LOST') AND NOT c.usr IS NULL THEN 'customer'
              WHEN c.status1 IN ('WRITTEN_OFF', 'LOST') AND c.usr IS NULL THEN 'partner'
              WHEN NOT c.usr IS NULL THEN 'customer'
              WHEN NOT c.lco IS NULL THEN 'partner' END AS location
  FROM chain AS c LEFT JOIN wo ON wo.id = c.id
),
paired AS (
  SELECT r.*, DATEADD(DAY, 1, r.ev_date) AS r_as_of,
         LAG(r.id) OVER (PARTITION BY r.device_id ORDER BY r.id) AS p_id,
         LAG(r.is_p0) OVER (PARTITION BY r.device_id ORDER BY r.id) AS p_is_p0,
         LAG(r.ev_date) OVER (PARTITION BY r.device_id ORDER BY r.id) AS p_ev_date,
         LAG(r.location) OVER (PARTITION BY r.device_id ORDER BY r.id) AS p_location,
         LAG(r.usr) OVER (PARTITION BY r.device_id ORDER BY r.id) AS p_usr,
         LAG(r.mac_id) OVER (PARTITION BY r.device_id ORDER BY r.id) AS p_mac,
         LAG(r.status1) OVER (PARTITION BY r.device_id ORDER BY r.id) AS p_status1
  FROM located AS r
),
ev AS (
  SELECT pr.*, IFF(pr.p_id IS NULL, NULL, IFF(NOT pr.p_is_p0 AND pr.p_ev_date = pr.ev_date, DATEADD(DAY, 1, pr.ev_date), pr.ev_date)) AS p_as_of
  FROM paired AS pr WHERE NOT pr.is_p0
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
st AS (
  SELECT e.*,
         CASE WHEN COALESCE(rd.unusable_bucket, rm.unusable_bucket) IN ('financial_written_off', 'traded', 'e_waste') THEN COALESCE(rd.unusable_bucket, rm.unusable_bucket)
              WHEN e.status1 = 'WRITTEN_OFF' THEN 'ops_written_off_system' ELSE COALESCE(rd.unusable_bucket, rm.unusable_bucket) END AS r_bucket,
         CASE WHEN COALESCE(pd.unusable_bucket, pm.unusable_bucket) IN ('financial_written_off', 'traded', 'e_waste') THEN COALESCE(pd.unusable_bucket, pm.unusable_bucket)
              WHEN e.p_status1 = 'WRITTEN_OFF' THEN 'ops_written_off_system' ELSE COALESCE(pd.unusable_bucket, pm.unusable_bucket) END AS p_bucket
  FROM ev AS e
  LEFT JOIN u AS rd ON rd.key_id = e.device_id AND e.r_as_of >= rd.visible_from AND (rd.visible_to IS NULL OR e.r_as_of < rd.visible_to)
  LEFT JOIN u AS rm ON rm.key_id = e.mac_id AND e.r_as_of >= rm.visible_from AND (rm.visible_to IS NULL OR e.r_as_of < rm.visible_to)
  LEFT JOIN u AS pd ON pd.key_id = e.device_id AND e.p_as_of >= pd.visible_from AND (pd.visible_to IS NULL OR e.p_as_of < pd.visible_to)
  LEFT JOIN u AS pm ON pm.key_id = e.p_mac AND e.p_as_of >= pm.visible_from AND (pm.visible_to IS NULL OR e.p_as_of < pm.visible_to)
),
mvt AS (
  SELECT s.*,
         IFF(s.r_bucket IN ('financial_written_off', 'rma_duplicate'), 'unusable', s.location) AS r_state,
         IFF(s.p_bucket IN ('financial_written_off', 'rma_duplicate'), 'unusable', s.p_location) AS p_state
  FROM st AS s
),
moves AS (
  SELECT m.*,
         IFF(m.p_id IS NULL, m.r_state IS NOT NULL,
             COALESCE(m.p_state <> m.r_state, FALSE) OR (m.r_state = 'unusable' AND m.p_bucket IS DISTINCT FROM m.r_bucket)) AS is_movement,
         IFF(CASE WHEN TRY_CAST(m.device_id AS INT) > 9999 THEN 'Router' WHEN NOT TRY_CAST(m.device_id AS INT) IS NULL THEN 'Invalid'
                  WHEN m.device_id ILIKE 'sy%' OR m.device_id ILIKE 'gx%' THEN 'ONT' WHEN m.device_id ILIKE 'pnm%' THEN 'PNM' ELSE 'Invalid' END
             IN ('ONT', 'PNM'), 'ONT', 'Router') AS g
  FROM mvt AS m
),
pickups AS (
  SELECT * FROM moves WHERE is_movement AND p_id IS NOT NULL AND p_location = 'customer' AND COALESCE(location, 'removed') <> 'customer'
),
pnm AS (SELECT im.DEVICE_ID FROM INVENTORY_MODEL AS im JOIN (SELECT mac_id, device_id FROM INVENTORY_MODEL WHERE DEVICE_ID LIKE 'PNM%') AS t1 ON t1.DEVICE_ID <> im.DEVICE_ID AND t1.mac_id = im.MAC_ID),
grn_first AS (
  SELECT UPPER(TRIM(pidi.SERIALNO)) AS device_id, MIN(DATEADD(DAY, 1, TO_DATE(pidi.GRNREGISTEREDDATE))) AS visible_from
  FROM PYROPS_INBOUND_DATA__INWARD AS pidi LEFT JOIN pnm ON UPPER(TRIM(pnm.DEVICE_ID)) = UPPER(TRIM(pidi.SERIALNO)) CROSS JOIN params AS p
  WHERE TO_DATE(pidi.GRNREGISTEREDDATE) <= p.month_end_date AND pidi.NO2 IN ('ONT', 'Router') AND pidi.DESCRIPTION2 = 'Normal BAU' AND pnm.DEVICE_ID IS NULL
  GROUP BY 1
),
deliveries AS (
  SELECT m.*,
         CASE WHEN NOT m.p_id IS NULL THEN COALESCE(m.p_location, '')
              WHEN (NOT gf.visible_from IS NULL AND gf.visible_from <= m.ev_date) OR (NOT i.visible_from IS NULL AND i.visible_from <= m.ev_date) THEN 'wiom'
              ELSE '' END AS pl
  FROM moves AS m
  LEFT JOIN grn_first AS gf ON gf.device_id = m.device_id
  LEFT JOIN inv AS i ON i.device_id = m.device_id
  WHERE m.is_movement AND IFF(m.p_id IS NULL, 'new', COALESCE(m.p_location, 'new')) <> 'customer' AND m.location = 'customer'
),
c2c AS (
  SELECT * FROM moves
  WHERE p_id IS NOT NULL AND p_state = 'customer' AND r_state = 'customer' AND NOT p_usr IS NULL AND NOT usr IS NULL AND p_usr <> usr
),
trum_vis AS (
  SELECT twc.ACCOUNT_ID, DATEADD(DAY, 1, CAST((trum.CREATED_ON + INTERVAL '330 MINUTES') AS DATE)) AS visible_from,
         MAX(trum.OTP_EXPIRY_TIME + INTERVAL '330 MINUTES') AS max_expiry
  FROM T_ROUTER_USER_MAPPING AS trum JOIN T_WG_CUSTOMER AS twc ON trum.ROUTER_NAS_ID = twc.NASID CROSS JOIN params AS p
  WHERE trum.OTP = 'DONE' AND trum.DEVICE_LIMIT = 10 AND CAST((trum.CREATED_ON + INTERVAL '330 MINUTES') AS DATE) <= p.month_end_date
    AND twc.ACCOUNT_ID IN (SELECT usr FROM c2c UNION SELECT p_usr FROM c2c)
  GROUP BY 1, 2
),
trum_int AS (
  SELECT tv.ACCOUNT_ID, tv.visible_from, LEAD(tv.visible_from) OVER (PARTITION BY tv.ACCOUNT_ID ORDER BY tv.visible_from) AS visible_to,
         MAX(tv.max_expiry) OVER (PARTITION BY tv.ACCOUNT_ID ORDER BY tv.visible_from ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS last_expiry
  FROM trum_vis AS tv CROSS JOIN params AS p
  QUALIFY COALESCE(visible_to, CAST('9999-12-31' AS DATE)) > p.month_start_date
),
c2c_flip AS (
  SELECT c.g
  FROM c2c AS c
  LEFT JOIN trum_int AS tp ON tp.ACCOUNT_ID = c.p_usr AND c.p_as_of >= tp.visible_from AND (tp.visible_to IS NULL OR c.p_as_of < tp.visible_to)
  LEFT JOIN trum_int AS tr ON tr.ACCOUNT_ID = c.usr AND c.r_as_of >= tr.visible_from AND (tr.visible_to IS NULL OR c.r_as_of < tr.visible_to)
  WHERE IFF(tp.last_expiry + INTERVAL '15 DAYS' >= c.p_as_of, 'active', 'inactive') <> IFF(tr.last_expiry + INTERVAL '15 DAYS' >= c.r_as_of, 'active', 'inactive')
),
swap_src AS (
  SELECT UPPER(TRIM(ds.OLD_DEVICE_ID)) AS old_device_id, UPPER(TRIM(ds.NEW_DEVICE_ID)) AS new_device_id,
         CAST(CONVERT_TIMEZONE('Asia/Kolkata', COALESCE(ds.COMMITTED_AT, ds.CREATED_AT)) AS TIMESTAMPNTZ) AS swap_ts_ist
  FROM PROD_DB.CSP_ASSET_CUSTODY_SERVICE_CSP_ASSET_CUSTODY_SERVICE.DEVICE_SWAP AS ds
  WHERE ds._FIVETRAN_ACTIVE = TRUE AND ds.STATE = 'COMMITTED'
  UNION ALL
  SELECT UPPER(TRIM(dsa.FROM_DEVICE_ID)), UPPER(TRIM(dsa.TO_DEVICE_ID)), dsa.SWAPPED_AT
  FROM PROD_DB.POSTGRES_RDS_INVENTORY_INVENTORY.DEVICE_SWAP_AUDIT AS dsa WHERE COALESCE(dsa._FIVETRAN_DELETED, FALSE) = FALSE
),
pk_swapped AS (
  SELECT pk.id FROM pickups AS pk JOIN swap_src AS s
    ON s.old_device_id = pk.device_id AND CAST(s.swap_ts_ist AS DATE) BETWEEN DATEADD(DAY, -1, pk.ev_date) AND DATEADD(DAY, 1, pk.ev_date)
  UNION
  SELECT pk.id FROM pickups AS pk JOIN deliveries AS n
    ON n.usr = pk.p_usr AND n.device_id <> pk.device_id AND ABS(DATEDIFF(MINUTE, n.event_ts_ist, pk.event_ts_ist)) <= 1440
),
dl_swapped AS (
  SELECT dl.id FROM deliveries AS dl JOIN swap_src AS s
    ON s.new_device_id = dl.device_id AND CAST(s.swap_ts_ist AS DATE) BETWEEN DATEADD(DAY, -1, dl.ev_date) AND DATEADD(DAY, 1, dl.ev_date)
  UNION
  SELECT dl.id FROM deliveries AS dl JOIN pickups AS o
    ON o.p_usr = dl.usr AND o.device_id <> dl.device_id AND ABS(DATEDIFF(MINUTE, o.event_ts_ist, dl.event_ts_ist)) <= 1440
),
pk AS (
  SELECT COALESCE(p.location, '') AS loc, p.p_state, p.r_state, NOT s.id IS NULL AS sw, p.g
  FROM pickups AS p LEFT JOIN pk_swapped AS s ON s.id = p.id
),
dl AS (
  SELECT d.pl, NOT s.id IS NULL AS sw, d.g
  FROM deliveries AS d LEFT JOIN dl_swapped AS s ON s.id = d.id
),
m16 AS (
  SELECT IFF(r_state = 'partner', 'csp', 'ra') AS who, g FROM pk
  WHERE p_state = 'customer' AND r_state IN ('partner', 'wiom') AND NOT sw
  UNION ALL
  SELECT 'csp', g FROM c2c_flip
),
kpi AS (
  SELECT 2 AS ord, '#42' AS kpi_id, 'device_pickup_from_customer (customer_to_other)' AS kpi_name, COUNT(*) AS total, COUNT_IF(g = 'ONT') AS ont, COUNT_IF(g = 'Router') AS router FROM pk
  UNION ALL SELECT 3, '#42a', '  pickup swap', COUNT_IF(sw), COUNT_IF(sw AND g = 'ONT'), COUNT_IF(sw AND g = 'Router') FROM pk
  UNION ALL SELECT 4, '#42b', '  pickup non-swap', COUNT_IF(NOT sw), COUNT_IF(NOT sw AND g = 'ONT'), COUNT_IF(NOT sw AND g = 'Router') FROM pk
  UNION ALL SELECT 30, 'M10', 'Pickups from customer: swap', COUNT_IF(sw), COUNT_IF(sw AND g = 'ONT'), COUNT_IF(sw AND g = 'Router') FROM pk
  UNION ALL SELECT 31, 'M10', 'Pickups from customer: non-swap', COUNT_IF(NOT sw), COUNT_IF(NOT sw AND g = 'ONT'), COUNT_IF(NOT sw AND g = 'Router') FROM pk
  UNION ALL SELECT 32, 'M11', 'Pickup to partner | swap', COUNT_IF(loc = 'partner' AND sw), COUNT_IF(loc = 'partner' AND sw AND g = 'ONT'), COUNT_IF(loc = 'partner' AND sw AND g = 'Router') FROM pk
  UNION ALL SELECT 33, 'M11', 'Pickup to partner | non-swap', COUNT_IF(loc = 'partner' AND NOT sw), COUNT_IF(loc = 'partner' AND NOT sw AND g = 'ONT'), COUNT_IF(loc = 'partner' AND NOT sw AND g = 'Router') FROM pk
  UNION ALL SELECT 34, 'M11', 'Pickup to wiom | swap', COUNT_IF(loc = 'wiom' AND sw), COUNT_IF(loc = 'wiom' AND sw AND g = 'ONT'), COUNT_IF(loc = 'wiom' AND sw AND g = 'Router') FROM pk
  UNION ALL SELECT 35, 'M11', 'Pickup to wiom | non-swap', COUNT_IF(loc = 'wiom' AND NOT sw), COUNT_IF(loc = 'wiom' AND NOT sw AND g = 'ONT'), COUNT_IF(loc = 'wiom' AND NOT sw AND g = 'Router') FROM pk
  UNION ALL SELECT 36, 'M12', 'Deliveries to customer: swap', COUNT_IF(sw), COUNT_IF(sw AND g = 'ONT'), COUNT_IF(sw AND g = 'Router') FROM dl
  UNION ALL SELECT 37, 'M12', 'Deliveries to customer: non-swap', COUNT_IF(NOT sw), COUNT_IF(NOT sw AND g = 'ONT'), COUNT_IF(NOT sw AND g = 'Router') FROM dl
  UNION ALL SELECT 38, 'M13', 'Delivery from partner | swap', COUNT_IF(pl = 'partner' AND sw), COUNT_IF(pl = 'partner' AND sw AND g = 'ONT'), COUNT_IF(pl = 'partner' AND sw AND g = 'Router') FROM dl
  UNION ALL SELECT 39, 'M13', 'Delivery from partner | non-swap', COUNT_IF(pl = 'partner' AND NOT sw), COUNT_IF(pl = 'partner' AND NOT sw AND g = 'ONT'), COUNT_IF(pl = 'partner' AND NOT sw AND g = 'Router') FROM dl
  UNION ALL SELECT 40, 'M13', 'Delivery from wiom | swap', COUNT_IF(pl = 'wiom' AND sw), COUNT_IF(pl = 'wiom' AND sw AND g = 'ONT'), COUNT_IF(pl = 'wiom' AND sw AND g = 'Router') FROM dl
  UNION ALL SELECT 41, 'M13', 'Delivery from wiom | non-swap', COUNT_IF(pl = 'wiom' AND NOT sw), COUNT_IF(pl = 'wiom' AND NOT sw AND g = 'ONT'), COUNT_IF(pl = 'wiom' AND NOT sw AND g = 'Router') FROM dl
  UNION ALL SELECT 42, 'M13', 'Delivery from blank source | swap', COUNT_IF(pl = '' AND sw), COUNT_IF(pl = '' AND sw AND g = 'ONT'), COUNT_IF(pl = '' AND sw AND g = 'Router') FROM dl
  UNION ALL SELECT 43, 'M13', 'Delivery from blank source | non-swap', COUNT_IF(pl = '' AND NOT sw), COUNT_IF(pl = '' AND NOT sw AND g = 'ONT'), COUNT_IF(pl = '' AND NOT sw AND g = 'Router') FROM dl
  UNION ALL SELECT 47, 'M16', 'CSP Picked (excl. swap)', COUNT_IF(who = 'csp'), COUNT_IF(who = 'csp' AND g = 'ONT'), COUNT_IF(who = 'csp' AND g = 'Router') FROM m16
  UNION ALL SELECT 48, 'M16', 'RA Picked (excl. swap)', COUNT_IF(who = 'ra'), COUNT_IF(who = 'ra' AND g = 'ONT'), COUNT_IF(who = 'ra' AND g = 'Router') FROM m16
  UNION ALL SELECT 49, 'M16', 'Total pickup (excl. swap)', COUNT(*), COUNT_IF(g = 'ONT'), COUNT_IF(g = 'Router') FROM m16
)
SELECT kpi_id, kpi_name, total, ont, router FROM kpi ORDER BY ord, kpi_name
```
