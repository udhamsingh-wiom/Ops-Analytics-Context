# Movement Overview V1 — KPI dictionary (live, updated rules)

Source tab: `Movement Overview V1` (gid 382224694) of spreadsheet `1ccDspIQmH-ovY-tNJ3HPqDxzQ1H7RX7JzyhAP-kWe_I`. The sheet was read only; nothing was written to it.
**Live run: month-to-date, 1–19 Nov 2026** (closing = state at the start of 20 Nov, IST). Snowflake PROD_DB via Metabase db 113.

## Rules changed from the sheet (same as Summary_v2)

| | Sheet / original script | This version |
|---|---|---|
| Unusable state | Any unusable bucket (fwo, traded, e_waste, rma_duplicate, ops write-offs, retired, obd, defective) | **financial_written_off + rma_duplicate only** |
| Other buckets | Unusable | **Usable**, kept in their location/state and carried as `usable_flag` |
| Active customer | last expiry + 25 days ≥ as-of date | last expiry + **15 days** ≥ as-of date |

Because of these changes the numbers no longer match the sheet's columns. With the sheet's original rules the same SQL reproduced the Oct 2026 column exactly (active/churned within ±3).

## How the tab is built

```
Python loop per month ─► movement query (v10) ─► one row per device per record ─► groupby + count ─► `raw` tab
                                                  OPENING  (state at month start)
                                                  MOVEMENT (each state change during the month)
                                                  CLOSING  (state at month end + 1 day)
Movement Overview V1 = SUMIFS over raw (month, record_type, movement, prev_state, state, prev_location,
                                         location, customer_move_type, is_swap)
```

**State of a device.** The base universe is `FINANCE_DEVICE_INVOICE_V1` (invoiced devices only).

| state | rule |
|---|---|
| `unusable` | The device's top bucket is financial_written_off or rma_duplicate. A latest audit status of WRITTEN_OFF turns an rma_duplicate into new_system_ops_written_off, which is usable — the same as Summary_v2. |
| `active` | At a customer, and last recharge expiry + 15 days ≥ as-of date. |
| `inactive` | At a customer, and last recharge expiry + 15 days < as-of date. The sheet calls this "Churned customers". |
| `partner` / `wiom` | Location from the latest T_DEVICE_AUDIT row (SSOT rules). This now includes flagged devices. |
| `new` / `removed` | The device enters or leaves the invoiced universe during the month. |

**`usable_flag`** (`fl`) is one of: no flag, new_system_ops_written_off, legacy_ops_written_off, obd, defective, e_waste, retired, traded. For unusable rows it holds financial_written_off or rma_duplicate. A flag change on a usable device is **not** a movement, because the state is unchanged.

**Movement types:**
- `customer_to_customer`: the device moves to a different customer account (redeployment).
- `customer_move_type`: `customer_to_other` is a pickup, `other_to_customer` is a delivery.
- `is_swap`: TRUE when the move matches a COMMITTED CSP DEVICE_SWAP, a legacy DEVICE_SWAP_AUDIT row, or an inferred same-account replacement within 24 h.

**Files:**
- [movement_base.sql](movement_base.sql): the full movement query with live params and the new rules, ending in the `raw` CTE (it includes `usable_flag`).
- [movement_kpi_live.sql](movement_kpi_live.sql): append to the base. Returns `(section, kpi, total, ont, router)` for every KPI below, plus closing balances by flag.

**Columns of the `agg` CTE:**
- `rt` = record_type, `mv` = movement
- `ps` / `st` = prev_state / state
- `pl` / `loc` = prev_location / location
- `cmt` = customer_move_type, `sw` = is_swap
- `fl` = usable_flag
- `g` = device group (ONT = ONT + PNM, Router = Router + Invalid)

## Checks

- **Roll-forwards reconcile.** For every state, opening + received − sent equals the source closing:

| State | Closing |
|---|---:|
| Partner | 51,459 |
| Wiom | 93,011 |
| Active | 88,061 |
| Churned | 77,919 |
| Unusable | 67,257 |

- **Ties to Summary_v2.** Usable (sum of the four usable states) = **310,450** and Unusable = **67,257**, both exactly equal to Summary_v2. The flag totals also match Summary_v2: obd 7,329, defective 1,472, e_waste 946, retired 283, traded 48, legacy ops 1,021, new-system ops 44,305 against 44,315.
- **Location split differs from Summary_v2 by ≤ 136 devices.** Summary_v2 is a point-in-time snapshot taken at query time, with its own CSP-account fixes. This closing is the state at the start of 20 Nov.

### 1. Balances

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| Partner (closing) | `rt='CLOSING' AND loc='partner' AND st<>'unusable'` | 44,558 | 6,901 | 51,459 |
| Wiom (closing) | `rt='CLOSING' AND loc='wiom' AND st<>'unusable'` | 51,499 | 41,512 | 93,011 |
| Active customers (closing) | `rt='CLOSING' AND loc='customer' AND st='active'` | 80,170 | 7,891 | 88,061 |
| Churned customers (closing) | `rt='CLOSING' AND loc='customer' AND st='inactive'` | 69,176 | 8,743 | 77,919 |
| Unusable (closing) | `rt='CLOSING' AND st='unusable'` | 17,158 | 50,099 | 67,257 |
| Total devices at month-end | `rt='CLOSING' AND ((loc IN ('partner','wiom') AND st<>'unusable') OR (loc='customer' AND st IN ('active','inactive')) OR st='unusable')` | 262,561 | 115,146 | 377,707 |
| Opening devices (all) | `rt='OPENING'` | 262,561 | 115,146 | 377,707 |
| customer_to_customer — redeployed | `rt='MOVEMENT' AND mv='customer_to_customer'` | 55 | 3 | 58 |

### 2. Partner

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| Opening device balance | `rt='OPENING' AND st='partner'` | 44,468 | 7,011 | 51,479 |
| Total received | `rt='MOVEMENT' AND st='partner' AND ps<>'partner'` | 5,260 | 138 | 5,398 |
| &nbsp;&nbsp;Received from wiom | `rt='MOVEMENT' AND ps='wiom' AND st='partner'` | 3,639 | 0 | 3,639 |
| &nbsp;&nbsp;Received from active | `rt='MOVEMENT' AND ps='active' AND st='partner'` | 587 | 62 | 649 |
| &nbsp;&nbsp;&nbsp;&nbsp;from active: swap pickup | `rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE` | 396 | 51 | 447 |
| &nbsp;&nbsp;&nbsp;&nbsp;from active: non-swap pickup | `rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE` | 191 | 11 | 202 |
| &nbsp;&nbsp;Received from inactive | `rt='MOVEMENT' AND ps='inactive' AND st='partner'` | 1,034 | 76 | 1,110 |
| &nbsp;&nbsp;&nbsp;&nbsp;from inactive: swap pickup | `rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE` | 3 | 0 | 3 |
| &nbsp;&nbsp;&nbsp;&nbsp;from inactive: non-swap pickup | `rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE` | 1,031 | 76 | 1,107 |
| &nbsp;&nbsp;Received from unusable | `rt='MOVEMENT' AND ps='unusable' AND st='partner'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from new | `rt='MOVEMENT' AND ps='new' AND st='partner'` | 0 | 0 | 0 |
| Total sent out | `rt='MOVEMENT' AND ps='partner' AND st<>'partner'` | 5,170 | 248 | 5,418 |
| &nbsp;&nbsp;Sent to wiom | `rt='MOVEMENT' AND ps='partner' AND st='wiom'` | 887 | 209 | 1,096 |
| &nbsp;&nbsp;Sent to active | `rt='MOVEMENT' AND ps='partner' AND st='active'` | 4,265 | 39 | 4,304 |
| &nbsp;&nbsp;Sent to inactive | `rt='MOVEMENT' AND ps='partner' AND st='inactive'` | 18 | 0 | 18 |
| &nbsp;&nbsp;Sent to unusable | `rt='MOVEMENT' AND ps='partner' AND st='unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to removed | `rt='MOVEMENT' AND ps='partner' AND st='removed'` | 0 | 0 | 0 |
| Closing balance (source) | `rt='CLOSING' AND st='partner'` | 44,558 | 6,901 | 51,459 |

### 2. Wiom

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| Opening device balance | `rt='OPENING' AND st='wiom'` | 52,364 | 41,261 | 93,625 |
| Total received | `rt='MOVEMENT' AND st='wiom' AND ps<>'wiom'` | 2,774 | 251 | 3,025 |
| &nbsp;&nbsp;Received from partner | `rt='MOVEMENT' AND ps='partner' AND st='wiom'` | 887 | 209 | 1,096 |
| &nbsp;&nbsp;Received from active | `rt='MOVEMENT' AND ps='active' AND st='wiom'` | 21 | 0 | 21 |
| &nbsp;&nbsp;&nbsp;&nbsp;from active: non-swap pickup | `rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE` | 21 | 0 | 21 |
| &nbsp;&nbsp;Received from inactive | `rt='MOVEMENT' AND ps='inactive' AND st='wiom'` | 1,866 | 42 | 1,908 |
| &nbsp;&nbsp;&nbsp;&nbsp;from inactive: non-swap pickup | `rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE` | 1,866 | 42 | 1,908 |
| &nbsp;&nbsp;Received from unusable | `rt='MOVEMENT' AND ps='unusable' AND st='wiom'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from new | `rt='MOVEMENT' AND ps='new' AND st='wiom'` | 0 | 0 | 0 |
| Total sent out | `rt='MOVEMENT' AND ps='wiom' AND st<>'wiom'` | 3,639 | 0 | 3,639 |
| &nbsp;&nbsp;Sent to partner | `rt='MOVEMENT' AND ps='wiom' AND st='partner'` | 3,639 | 0 | 3,639 |
| &nbsp;&nbsp;Sent to active | `rt='MOVEMENT' AND ps='wiom' AND st='active'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to inactive | `rt='MOVEMENT' AND ps='wiom' AND st='inactive'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to unusable | `rt='MOVEMENT' AND ps='wiom' AND st='unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to removed | `rt='MOVEMENT' AND ps='wiom' AND st='removed'` | 0 | 0 | 0 |
| Closing balance (source) | `rt='CLOSING' AND st='wiom'` | 51,499 | 41,512 | 93,011 |

### 2. Active customers

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| Opening device balance | `rt='OPENING' AND st='active'` | 79,633 | 8,128 | 87,761 |
| Total received | `rt='MOVEMENT' AND st='active' AND ps<>'active'` | 7,321 | 279 | 7,600 |
| &nbsp;&nbsp;Received from partner | `rt='MOVEMENT' AND ps='partner' AND st='active'` | 4,265 | 39 | 4,304 |
| &nbsp;&nbsp;&nbsp;&nbsp;from partner: swap delivery | `rt='MOVEMENT' AND ps='partner' AND st='active' AND cmt='other_to_customer' AND sw=TRUE` | 435 | 13 | 448 |
| &nbsp;&nbsp;&nbsp;&nbsp;from partner: non-swap delivery | `rt='MOVEMENT' AND ps='partner' AND st='active' AND cmt='other_to_customer' AND sw=FALSE` | 3,830 | 26 | 3,856 |
| &nbsp;&nbsp;Received from wiom | `rt='MOVEMENT' AND ps='wiom' AND st='active'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from inactive | `rt='MOVEMENT' AND ps='inactive' AND st='active'` | 3,056 | 240 | 3,296 |
| &nbsp;&nbsp;&nbsp;&nbsp;of which customer_to_customer | `rt='MOVEMENT' AND ps='inactive' AND st='active' AND mv='customer_to_customer'` | 54 | 3 | 57 |
| &nbsp;&nbsp;&nbsp;&nbsp;of which inactive_to_active (status change) | `rt='MOVEMENT' AND ps='inactive' AND st='active' AND mv='inactive_to_active'` | 3,002 | 237 | 3,239 |
| &nbsp;&nbsp;Received from unusable | `rt='MOVEMENT' AND ps='unusable' AND st='active'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from new | `rt='MOVEMENT' AND ps='new' AND st='active'` | 0 | 0 | 0 |
| Total sent out | `rt='MOVEMENT' AND ps='active' AND st<>'active'` | 6,784 | 516 | 7,300 |
| &nbsp;&nbsp;Sent to partner | `rt='MOVEMENT' AND ps='active' AND st='partner'` | 587 | 62 | 649 |
| &nbsp;&nbsp;&nbsp;&nbsp;to partner: swap pickup | `rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE` | 396 | 51 | 447 |
| &nbsp;&nbsp;&nbsp;&nbsp;to partner: non-swap pickup | `rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE` | 191 | 11 | 202 |
| &nbsp;&nbsp;Sent to wiom | `rt='MOVEMENT' AND ps='active' AND st='wiom'` | 21 | 0 | 21 |
| &nbsp;&nbsp;&nbsp;&nbsp;to wiom: non-swap pickup | `rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE` | 21 | 0 | 21 |
| &nbsp;&nbsp;Sent to inactive | `rt='MOVEMENT' AND ps='active' AND st='inactive'` | 6,176 | 454 | 6,630 |
| &nbsp;&nbsp;Sent to unusable | `rt='MOVEMENT' AND ps='active' AND st='unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to removed | `rt='MOVEMENT' AND ps='active' AND st='removed'` | 0 | 0 | 0 |
| Closing balance (source) | `rt='CLOSING' AND st='active'` | 80,170 | 7,891 | 88,061 |

### 2. Churned customers

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| Opening device balance | `rt='OPENING' AND st='inactive'` | 68,938 | 8,647 | 77,585 |
| Total received | `rt='MOVEMENT' AND st='inactive' AND ps<>'inactive'` | 6,194 | 454 | 6,648 |
| &nbsp;&nbsp;Received from partner | `rt='MOVEMENT' AND ps='partner' AND st='inactive'` | 18 | 0 | 18 |
| &nbsp;&nbsp;&nbsp;&nbsp;from partner: non-swap delivery | `rt='MOVEMENT' AND ps='partner' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE` | 18 | 0 | 18 |
| &nbsp;&nbsp;Received from wiom | `rt='MOVEMENT' AND ps='wiom' AND st='inactive'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from active | `rt='MOVEMENT' AND ps='active' AND st='inactive'` | 6,176 | 454 | 6,630 |
| &nbsp;&nbsp;&nbsp;&nbsp;of which active_to_inactive (status change) | `rt='MOVEMENT' AND ps='active' AND st='inactive' AND mv='active_to_inactive'` | 6,176 | 454 | 6,630 |
| &nbsp;&nbsp;Received from unusable | `rt='MOVEMENT' AND ps='unusable' AND st='inactive'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from new | `rt='MOVEMENT' AND ps='new' AND st='inactive'` | 0 | 0 | 0 |
| Total sent out | `rt='MOVEMENT' AND ps='inactive' AND st<>'inactive'` | 5,956 | 358 | 6,314 |
| &nbsp;&nbsp;Sent to partner | `rt='MOVEMENT' AND ps='inactive' AND st='partner'` | 1,034 | 76 | 1,110 |
| &nbsp;&nbsp;&nbsp;&nbsp;to partner: swap pickup | `rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE` | 3 | 0 | 3 |
| &nbsp;&nbsp;&nbsp;&nbsp;to partner: non-swap pickup | `rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE` | 1,031 | 76 | 1,107 |
| &nbsp;&nbsp;Sent to wiom | `rt='MOVEMENT' AND ps='inactive' AND st='wiom'` | 1,866 | 42 | 1,908 |
| &nbsp;&nbsp;&nbsp;&nbsp;to wiom: non-swap pickup | `rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE` | 1,866 | 42 | 1,908 |
| &nbsp;&nbsp;Sent to active | `rt='MOVEMENT' AND ps='inactive' AND st='active'` | 3,056 | 240 | 3,296 |
| &nbsp;&nbsp;Sent to unusable | `rt='MOVEMENT' AND ps='inactive' AND st='unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to removed | `rt='MOVEMENT' AND ps='inactive' AND st='removed'` | 0 | 0 | 0 |
| Closing balance (source) | `rt='CLOSING' AND st='inactive'` | 69,176 | 8,743 | 77,919 |

### 2. Unusable (fwo + RMA duplicate)

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| Opening device balance | `rt='OPENING' AND st='unusable'` | 17,158 | 50,099 | 67,257 |
| Total received | `rt='MOVEMENT' AND st='unusable' AND ps<>'unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from partner | `rt='MOVEMENT' AND ps='partner' AND st='unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from wiom | `rt='MOVEMENT' AND ps='wiom' AND st='unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from active | `rt='MOVEMENT' AND ps='active' AND st='unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from inactive | `rt='MOVEMENT' AND ps='inactive' AND st='unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Received from new | `rt='MOVEMENT' AND ps='new' AND st='unusable'` | 0 | 0 | 0 |
| Total sent out | `rt='MOVEMENT' AND ps='unusable' AND st<>'unusable'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to partner | `rt='MOVEMENT' AND ps='unusable' AND st='partner'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to wiom | `rt='MOVEMENT' AND ps='unusable' AND st='wiom'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to active | `rt='MOVEMENT' AND ps='unusable' AND st='active'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to inactive | `rt='MOVEMENT' AND ps='unusable' AND st='inactive'` | 0 | 0 | 0 |
| &nbsp;&nbsp;Sent to removed | `rt='MOVEMENT' AND ps='unusable' AND st='removed'` | 0 | 0 | 0 |
| Closing balance (source) | `rt='CLOSING' AND st='unusable'` | 17,158 | 50,099 | 67,257 |

### 3. Customer flows

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| Total moved from customer (pickups) | `rt='MOVEMENT' AND cmt='customer_to_other'` | 3,508 | 180 | 3,688 |
| &nbsp;&nbsp;pickups: swap | `rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE` | 399 | 51 | 450 |
| &nbsp;&nbsp;pickups: non-swap | `rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE` | 3,109 | 129 | 3,238 |
| &nbsp;&nbsp;pickup to partner / non-swap | `rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=FALSE` | 1,222 | 87 | 1,309 |
| &nbsp;&nbsp;pickup to partner / swap | `rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=TRUE` | 399 | 51 | 450 |
| &nbsp;&nbsp;pickup to wiom / non-swap | `rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=FALSE` | 1,887 | 42 | 1,929 |
| &nbsp;&nbsp;pickup to wiom / swap | `rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=TRUE` | 0 | 0 | 0 |
| Total moved to customer (deliveries) | `rt='MOVEMENT' AND cmt='other_to_customer'` | 4,283 | 39 | 4,322 |
| &nbsp;&nbsp;deliveries: swap | `rt='MOVEMENT' AND cmt='other_to_customer' AND sw=TRUE` | 435 | 13 | 448 |
| &nbsp;&nbsp;deliveries: non-swap | `rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE` | 3,848 | 26 | 3,874 |
| &nbsp;&nbsp;delivery from partner / non-swap | `rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=FALSE` | 3,848 | 26 | 3,874 |
| &nbsp;&nbsp;delivery from partner / swap | `rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=TRUE` | 435 | 13 | 448 |
| &nbsp;&nbsp;delivery from wiom / non-swap | `rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=FALSE` | 0 | 0 | 0 |
| &nbsp;&nbsp;delivery from wiom / swap | `rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=TRUE` | 0 | 0 | 0 |
| &nbsp;&nbsp;delivery from blank source / non-swap | `rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=FALSE` | 0 | 0 | 0 |
| &nbsp;&nbsp;delivery from blank source / swap | `rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=TRUE` | 0 | 0 | 0 |

### 4. Pickup excl. swap

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| CSP Picked | `(rt='MOVEMENT' AND ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive')))` | 1,276 | 90 | 1,366 |
| RA Picked | `rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)` | 1,887 | 42 | 1,929 |
| Total Pickup | `(rt='MOVEMENT' AND ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive')))` | 3,163 | 132 | 3,295 |

### 5. Gross churn

| KPI | SQL filter on `agg` | ONT | Router | Total |
|---|---|---:|---:|---:|
| Active device opening | `rt='OPENING' AND st='active'` | 79,633 | 8,128 | 87,761 |
| Active device closing | `rt='CLOSING' AND st='active'` | 80,170 | 7,891 | 88,061 |
| Non-swap receipts into active (helper K93) | `rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer'))` | 3,884 | 29 | 3,913 |
| Non-swap receipts to all customer states | `rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE` | 3,848 | 26 | 3,874 |

### 6. Movement buckets

SQL: `rt='MOVEMENT' AND mv='<bucket>'`

| Bucket | ONT | Router | Total |
|---|---:|---:|---:|
| active_to_inactive | 6,176 | 454 | 6,630 |
| active_to_partner | 587 | 62 | 649 |
| active_to_wiom | 21 | 0 | 21 |
| customer_to_customer | 55 | 3 | 58 |
| inactive_to_active | 3,002 | 237 | 3,239 |
| inactive_to_partner | 1,034 | 76 | 1,110 |
| inactive_to_wiom | 1,866 | 42 | 1,908 |
| partner_to_active | 4,265 | 39 | 4,304 |
| partner_to_inactive | 18 | 0 | 18 |
| partner_to_partner | 5 | 0 | 5 |
| partner_to_wiom | 887 | 209 | 1,096 |
| wiom_to_partner | 3,639 | 0 | 3,639 |

### 7. Closing balance by flag

SQL: `rt='CLOSING' AND st='<state>' AND fl='<flag>'`

| Bucket | ONT | Router | Total |
|---|---:|---:|---:|
| active - defective | 203 | 15 | 218 |
| active - e_waste | 1 | 1 | 2 |
| active - new_system_ops_written_off | 58 | 9 | 67 |
| active - no flag | 79,880 | 7,838 | 87,718 |
| active - obd | 22 | 2 | 24 |
| active - retired | 6 | 26 | 32 |
| inactive - defective | 106 | 12 | 118 |
| inactive - e_waste | 1 | 4 | 5 |
| inactive - legacy_ops_written_off | 70 | 60 | 130 |
| inactive - new_system_ops_written_off | 25,513 | 2,787 | 28,300 |
| inactive - no flag | 43,465 | 5,853 | 49,318 |
| inactive - obd | 17 | 3 | 20 |
| inactive - retired | 4 | 24 | 28 |
| partner - defective | 786 | 286 | 1,072 |
| partner - e_waste | 0 | 1 | 1 |
| partner - legacy_ops_written_off | 794 | 94 | 888 |
| partner - new_system_ops_written_off | 13,827 | 2,104 | 15,931 |
| partner - no flag | 29,135 | 4,389 | 33,524 |
| partner - obd | 14 | 8 | 22 |
| partner - retired | 2 | 19 | 21 |
| unusable - financial_written_off | 16,615 | 49,265 | 65,880 |
| unusable - rma_duplicate | 543 | 834 | 1,377 |
| wiom - defective | 41 | 23 | 64 |
| wiom - e_waste | 53 | 885 | 938 |
| wiom - legacy_ops_written_off | 2 | 1 | 3 |
| wiom - new_system_ops_written_off | 4 | 3 | 7 |
| wiom - no flag | 51,337 | 33,149 | 84,486 |
| wiom - obd | 61 | 7,202 | 7,263 |
| wiom - retired | 1 | 201 | 202 |
| wiom - traded | 0 | 48 | 48 |

### Derived KPIs (sheet formulas)

| KPI | Formula | Live MTD |
|---|---|---:|
| Net change during the month | Total closing − Total opening | 0 |
| Net movement: Partner | Total received − Total sent out | −20 |
| Net movement: Wiom | Total received − Total sent out | −614 |
| Net movement: Active | Total received − Total sent out | +300 |
| Net movement: Churned | Total received − Total sent out | +334 |
| Net movement: Unusable | Total received − Total sent out | 0 |
| Gross churn device excl. swap (row 151) | Active opening − Active closing + non-swap receipts into active | 87,761 − 88,061 + 3,913 = **3,613** |
| Gross customer churn (row 150) / delta_2 / implied installs | Typed in (5,078) | not computable |

---

## Caveats

1. **No unusable movements so far in November.** No device entered or left financial_written_off or rma_duplicate between 1 and 19 Nov. Flagged devices (for example new-system ops write-offs) now move like any other device: 15,931 of them sit with partners and 28,300 at churned customers.
2. **Churned is much larger than on the sheet: 77,919 vs ~46k.** About 28,300 new-system ops write-offs at customers are now counted as churned, where the sheet counted them as unusable. Use `7. Closing balance by flag` to separate them (churned with no flag: 49,318).
3. **This tab's 15-day rule now matches Summary_v2.** The sheet's own Nov column still uses 25 days and a 30 Nov month end, so CLOSING is the state on 1 Dec. It is a forward projection, not today's position.
4. **Rows that are typed in, not calculated:** row 94 (4,558), row 150 (5,078), and the DELTA_2 bridge built on them.
5. **"CSP Picked" includes redeployments** that change active/inactive, as in the sheet's formula.
6. **The full KPI SQL file was not run end to end against live data.** Live values come from the grouped `raw` output, with each KPI's filter evaluated identically in Python. The KPI SQL itself was syntax-checked on sample rows.
