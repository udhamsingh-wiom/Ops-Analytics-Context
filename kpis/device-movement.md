# Device Movement KPIs (Movement Overview V1)

**Answers:** over a window, how devices moved between five states (partner, wiom, active customer, churned customer, unusable): opening, received, sent and closing balances, pickups and deliveries (swap vs non-swap), CSP vs RA pickups, and gross churn.
**Primary source:** SQL `03` (`sources/slack/2026-11-19/03_movement_kpis.sql`). Output `kpi_id, kpi_name, total, ont, router`. Parameters: [../sql/runbook.md](../sql/runbook.md) (always set `month_start_date` / `month_end_date`).
**Run time:** the whole file takes about 2 minutes for a month, which is over the Metabase tool's 60 s limit. For `#42`, `#42a`, `#42b`, `M10`–`M13`, `M16` ([specs/03-customer-moves.md](specs/03-customer-moves.md)) and `M1`–`M6`, `M18` ([specs/03-balances.md](specs/03-balances.md)), `get_kpi_query` returns an optimized query validated equal to SQL 03: about 20–25 s. Ask for one group per call. The other KPIs here still need the full base: use the runbook's query-history fallback.
**Default window:** 1st of the month → yesterday (IST). OPENING = state at the start of the first day; CLOSING = state at the start of the day after the last day.
**Breakdowns:** ONT / Router only. There is no zone or area split in the output.
**Fallback:** none. analytics-mcp `device_location_movement`, `device_pickup_from_customer` and `device_return_in_warehouse` use the **old** location logic and are not equivalent. If 03 cannot run, say so and give the dated check value with its date.
**Rules:** states are `unusable` ([F2](../definitions/usable-unusable.md)) > `active` / `inactive` ([F3](../definitions/customer-active-churn.md)) > `partner` / `wiom` ([F4](../definitions/device-location.md)); `new` / `removed` = the device enters or leaves the [universe](../definitions/device-universe.md). A flag change on a usable device is not a movement. Swap: see the [glossary](../definitions/glossary.md).

**Always say, for every movement number:** the window dates, and that CLOSING is the state at the start of the following day. SQL 03 has been syntax-checked, but the dated values below came from the grouped `raw` output, not from a full end-to-end run of 03 (`MOVEMENT_KPI_DICTIONARY.md` caveat 6). So run the sanity checks.

Values = 1–19 Nov 2026 (closing = start of 20 Nov), total. They are for checking magnitude only.
Some `kpi_name` values start with two spaces (`#41a`, `#42a`, `#42b`, `#43a`–`#43d`); match them as written.

## Balances
| ID | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---:|
| `M1` | `Closing balance: Partner` | Usable devices at partner at closing | 51,459 |
| `M2` | `Closing balance: Wiom` | Usable devices at wiom at closing | 93,011 |
| `M3` | `Closing balance: Active customers` | | 88,061 |
| `M4` | `Closing balance: Churned customers` | State `inactive` | 77,919 |
| `M5` | `Closing balance: Unusable (fwo + RMA duplicate)` | | 67,257 |
| `M6` | `Opening balance: partner` · `…: wiom` · `…: active` · `…: inactive` · `…: unusable` | | 51,479 · 93,625 · 87,761 · 77,585 · 67,257 |
| `M7` | `Total received: partner` · `…: wiom` · `…: active` · `…: inactive` · `…: unusable` | Moves into the state from another state | 5,398 · 3,025 · 7,600 · 6,648 · 0 |
| `M8` | `Total sent out: partner` · `…: wiom` · `…: active` · `…: inactive` · `…: unusable` | Moves out of the state | 5,418 · 3,639 · 7,300 · 6,314 · 0 |
| `M9` | `Matrix <from> -> <to>` (e.g. `Matrix wiom -> partner`) | Every state-to-state flow | wiom → partner 3,639 |
| `M18` | `Closing by usable_flag: <state> - <flag>` | Closing balance split by usable_flag | inactive - no flag 49,318 |
**Always say for `M4` (churned):** it includes about 28,300 new-system ops write-offs at customers, which the original sheet counted as unusable. Use `M18` (`inactive - no flag`) to separate them.

## Movements
| ID | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---:|
| `#41` | `device_location_movement: total state movements` | All moves where the state changed | — |
| `#41a` | `  of which customer_to_customer (account changed, device stays at customer)` | Redeployments (same as `M14`) | 58 |
| `M19` | `Movement bucket: <movement>` (e.g. `Movement bucket: active_to_inactive`) | Moves by type | active_to_inactive 6,630 |
| `M14` | `customer_to_customer (redeployed)` | Device moved to another customer account while staying at a customer | 58 |
| `M15` | `active_to_inactive` · `inactive_to_active` | Status changes at the same customer | 6,630 · 3,239 |

## Pickups and deliveries
| ID | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---:|
| `#42` | `device_pickup_from_customer (customer_to_other)` | Every move out of a customer location | 3,688 |
| `#42a` · `#42b` | `  pickup swap` · `  pickup non-swap` | Split of `#42` | 450 · 3,238 |
| `M10` | `Pickups from customer: swap` · `Pickups from customer: non-swap` | Same as `#42a` / `#42b` | 450 · 3,238 |
| `M11` | `Pickup to partner \| swap` · `Pickup to partner \| non-swap` · `Pickup to wiom \| swap` · `Pickup to wiom \| non-swap` | Pickups by destination | 450 · 1,309 · 0 · 1,929 |
| `M16` | `CSP Picked (excl. swap)` · `RA Picked (excl. swap)` · `Total pickup (excl. swap)` | CSP = customer → partner, non-swap, **plus** customer_to_customer moves that flip active/inactive; RA = customer → wiom, non-swap | 1,366 · 1,929 · 3,295 |
| `M12` | `Deliveries to customer: swap` · `Deliveries to customer: non-swap` | Moves into a customer location | 448 · 3,874 |
| `M13` | `Delivery from partner \| swap` · `… \| non-swap`, the same for `wiom` and `blank source` | Deliveries by source | partner 448 · 3,874 |
**Always say for `M16`:** CSP Picked includes redeployments that flip active/inactive (as in the sheet's formula).
In the SQL output, `\|` above is a plain `|`.

## Returns to Wiom
| ID | `kpi_name` (exact) | Check |
|---|---|---:|
| `#43` | `device_return_in_warehouse (received at wiom from any other state)` | 3,025 |
| `#43a`–`#43d` | `  from partner` · `  from active` · `  from inactive` · `  from unusable` | 1,096 · 21 · 1,908 · 0 |

## Gross churn
| ID | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---:|
| `M17` | `Gross churn device excl. swap = opening active - closing active + non-swap receipts into active` | Active opening − active closing + non-swap receipts into active | 3,613 |
| `M17h1` · `M17h2` · `M17h3` | `helper: Active device opening` · `helper: Active device closing` · `helper: Non-swap receipts into active` | The three parts of `M17` | 87,761 · 88,061 · 3,913 |

## Not in the output
- Any zone / area split (the `area` column exists inside the query but is not in the KPI layer).
- Sheet rows that are typed in, not computed: row 94, row 150 (gross customer churn), DELTA_2.
- Net movement rows of the sheet (received − sent): not output rows. Do not compute them in the answer; they are `M7 − M8`, and you may show that subtraction explicitly only if the user asks.

Sources: `sources/slack/2026-11-19/MOVEMENT_KPI_DICTIONARY.md`; gap analysis §2.3 and §4.2; the KPI layer at the end of SQL 03.
