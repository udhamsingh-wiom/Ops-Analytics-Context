# LG Daily KPIs (logistics)

**Answers:** logistics flows by zone: supplier receipt and GRN, order → dispatch, CSP acceptance and 3PL delivery, retrieval requests and pickups, returns received → QC / GRN, warehouse transfers, damage and RMA.
**Primary source:** SQL `04a` (`sql/04a_lg_main_log_kpis.sql`, updated 2026-12-01) or `04b` (`sources/slack/2026-11-19/04b_lg_v2_block_kpis.sql`), as named in each table. Output `kpi_id, kpi_name, all_zones, delhi, mumbai, bharat`. Parameters and how to run 04a when it is too large: [../sql/runbook.md](../sql/runbook.md).
**Default window:** 1st of the month → yesterday (IST, complete days). Data starts 2026-09-01.
**Breakdowns:** zones Delhi / Mumbai / Bharat, plus All. No ONT / Router split. Give `all_zones` unless the user asks for zones; when you show zones, name the mapping from the section header ([definitions/zones.md](../definitions/zones.md)).
**Fallback** if 04a cannot run: `L6` → `#28` and `L7` → `#32` from SQL 02 with the same window (All zones only; [inventory-requests.md](inventory-requests.md)). Both use the same order source rule (see the order section below). `#28` equals `L6`; `#32` counts each box once per window, so it can be a little below `L7` (1–30 Nov 2026: `#32` 5,795, `L7` 5,855, because some boxes were shipped for orders of more than one day): say so when you use it. For other KPIs there is no fallback: say so and give the dated value with its date. LG KPIs are not in analytics-mcp.
**Rules:** [Pyrops F5](../definitions/pyrops-rules.md) (both copies, Netbox = Normal BAU ONT/Router only) · [zones](../definitions/zones.md) · codes H01–H22 in the [glossary](../definitions/glossary.md).

**Always say, for every LG number:**
1. Any feed end that falls inside the window ([data-sources/tables.md](../data-sources/tables.md) "Feed ends"). Days after a feed end are blank, not zero.
2. For cohort KPIs (L2–L10, L19–L25, L29): the value is as of the run, and recent days will still change.

Values = 1–18 Nov 2026, as All (Delhi / Mumbai / Bharat). They are for checking magnitude only.

## Supplier receipt and fresh GRN — warehouse zone
| ID | File | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---|---:|
| `L1` | 04a | `Boxes received from supplier (physical, before GRN)` | Σ gate-pass qty on Normal BAU gate passes | 0 |
| `L2` | 04b | `New GRN from supplier (H01), gate-date cohort` | Distinct serials GRN'd for the day's first gate passes | 0 |
| `L3` | 04a | `Fresh GRN passed QC` · `Fresh GRN failed QC` | GRN lines with OK / reject qty > 0 | 0 · 0 |
| `L4` | 04b | `Fresh pending for QC (as of now)` | Gate qty − serials GRN'd so far (floor 0) | 0 |
| `L5` | 04b | `Supplier TAT D %` · `Supplier TAT D+1 %` · `Supplier TAT D+2 %` · `Supplier TAT D+3+ %` · `Supplier GRN done by D+1 %` | Days gate pass → GRN | n/a |
**Always say for L1–L5:** there has been no Normal BAU supplier gate pass since 30 Jul 2026, so this section is 0.

## Order → dispatch (creation-date cohort) — CSP-city zone of the ordering CSP
| ID | File | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---|---:|
| `L6` | 04a | `Orders due for dispatch (creation-date cohort)` | = `#28` | 372 (361 / 4 / 7) |
| `L7` | 04a | `Boxes dispatched (H03)` | Distinct boxes shipped for the day's orders, per day and zone, summed over the window. Same boxes as `#32`, but a box shipped for orders on two different days (or zones) counts twice, so `L7` ≥ `#32` | 3,640 (3,500 / 45 / 95) |
| `L8` | 04a | `Dispatched within dispatch TAT (1 d)` · `Dispatched within dispatch TAT % of H03` | Boxes of the day's orders shipped ≤ creation + 1 day; Pyrops-only boxes (no order record) are not counted | 3,460 · 95.1 |
| `L9` | 04a | `Orders dispatched in full` · `Order fulfilment rate % (in full / due)` | Boxes ≥ approved qty | 372 · 100.0 |
| `L10` | 04a | `Order-to-dispatch TAT D (orders)` · `… D+1 (orders)` · `… D+2 (orders)` · `… D+3 or later (orders)`; the same four as `… %`; `Dispatched by D+1 %` | Days creation → last box shipped, for in-full orders | 195 · 160 · 16 · 1; by D+1 95.4 |

**Order source — changed 2026-12-01 in the LG Daily Log** (Operating Sheet `queries/lg_daily_log_all.sql`, parameter `do_cutover_date = DATE '2026-11-22'`). Applies to L6–L10 (Orders due, H03, within TAT, in full, D / D+1 / D+2 / D+3+):
- Orders **created before 22 Nov 2026** (IST) come from `T_INVENTORY_REQUEST` as before (approved, `STATUS ≥ 30`, router + ONU qty > 0).
- Orders **created on or after 22 Nov 2026** come from CSP OS `DEVICE_ORDERS`: `_fivetran_active`, `approved_at` set, `quantity_approved` > 0, `order_id` set, one row per `order_id` (latest `updated_at`); orders already in the IR set are skipped. "`approved_at` set" = the order passed the cap check: status APPROVED / DISPATCHED / FULFILLED, or REJECTED by TIMEOUT after dispatch (asset-custody PRD v1.4, `device_order.status`).
- For those orders: cohort date = `CREATED_AT` converted to IST · zone = `CSP_ID` → `SUPPLY_MODEL.CITY` · boxes = `NETBOX_IDS` · last box = `DISPATCHED_AT` · due quantity = `QUANTITY_APPROVED`.
- Pyrops-only dispatches (no order record) count in H03 only **before** 22 Nov. From 22 Nov they are excluded: 3 boxes, one each on 26, 28 and 30 Nov.
- Feed-end mask: days from 22 Nov are blank only after the last `DEVICE_ORDERS` created date (before 22 Nov: after the IR feed end).
- Why: `T_INVENTORY_REQUEST` (both the `PUBLIC` and `POSTGRES_RDS_INVENTORY_INVENTORY` copies) stopped syncing on 2026-11-23 13:37 UTC; its newest order is 23 Nov 17:20 IST. Orders from 22–23 Nov were already missing and 24 Nov onward was blank.
- Validation (Operating Sheet change log, 2026-12-01): for 15–21 Nov the DEVICE_ORDERS funnel reproduced the IR-based values exactly on all 8 columns; for 22–30 Nov the Log equals a standalone DEVICE_ORDERS query in every cell; nothing before 22 Nov changed. Changed cells (Delhi only): 22 Nov due 19 → 20, H03 195 → 200, in full 19 → 20, D+2 0 → 1; 23 Nov due 14 → 21, H03 115 → 185, within TAT 115 → 185, in full 14 → 21, D+1 0 → 7.
- Dated check, 24–30 Nov 2026, all zones (one value per day): due 16 · 18 · 17 · 17 · 16 · 21 · 10; H03 165 · 160 · 150 · 150 · 200 · 210 · 95; every order dispatched in full as of the 1 Dec run.

SQL `04a` in `sql/` applies this rule (Part 1 = the Operating Sheet log of 2026-12-01; KPI layer unchanged). The 19 Nov original in `sources/slack/` does not: it undercounts 22–23 Nov and is blank from 24 Nov ([known issue 19](../known-issues.md)).
**Always say for L6–L10 when the window includes 22 Nov 2026 or later:** orders from 22 Nov come from CSP OS `DEVICE_ORDERS` (the IR feed stalled on 23 Nov).

## CSP acceptance and 3PL delivery — CSP-city zone
| ID | File | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---|---:|
| `L11` | 04a | `Accepted by CSP (H04)` | Audit moves PENDING_CSP_RECEIPT → CUSTODIED | 3,495 (3,365 / 20 / 110) |
| `L12` | 04a | `Accepted within delivery TAT (3 d)` | Confirmed ≤ 3 days after DISPATCHED_AT | 3,050 |
| `L13` | 04a | `3PL delivered D (boxes)` · `… D+1 (boxes)` · `… D+2 (boxes)` · `… D+3 to D+5 (boxes)` · `… after D+5 (boxes)`; the same five as `… %` | Boxes by CSP confirmation date, bucketed by days from dispatch | 1,455 · 1,125 · 365 · 370 · 200 |
| `L14` | 04a | `Rejected on delivery` | PENDING_CSP_RECEIPT → RETURNED (proxy) | 50 |

## Retrieval from CSP points — CSP-city zone
| ID | File | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---|---:|
| `L15` | 04a | `Reverse boxes booked (H07)` | RETRIEVAL_PENDING runs starting that day | 2,912 (1,347 / 400 / 1,165) |
| `L16` | 04a | `Successful attempts (H09)` | RETRIEVAL_PENDING → RETURNED, dated by warehouse confirmation | 484 (306 / 129 / 49) |
| `L17` | 04a | `Open retrieval requests, end of day (latest day)` · `Open requests past 5 days, end of day (latest day)` | Boxes in RETRIEVAL_PENDING at end of day | 4,603 · 3,056 (18 Nov) |
| `L18` | 04a | `Customer-address collections (H22), non-RA` | 3PL return events from customer states, RA excluded | 18 |
**Always say for L15:** it includes bulk system waves (10, 11 and 14 Sep; the 13 Nov reset). **For L16:** dated by warehouse confirmation, not the pickup visit.

## Returns → QC / GRN (receipt-date cohort) — zone of the box's last CSP before the event
| ID | File | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---|---:|
| `L19` | 04b | `Return boxes received (Pyrops gate + ACS, 7-day dedup)` | Pyrops gate entry (+20 min) ∪ ACS `RETURN_EVENT`; same serial within 7 days = one receipt | 2,738 (2,394 / 256 / 88) |
| `L20` | 04b | `Return received by RA` · `Return received by Partner` | RA = Pyrops type 'Return by RA', else an RA app pickup in the prior 30 days | 1,569 · 1,169 |
| `L21` | 04b | `Return QC and GRN done (H02), receipt cohort` | Receipts with a matched return GRN | 1,686 |
| `L22` | 04b | `Return TAT D (boxes)` · `… D+1 (boxes)` · `… D+2 (boxes)` · `… D+3+ (boxes)`; the same four as `… %`; `Return GRN done by D+1 %` | Days receipt → GRN | 15 · 144 · 83 · 1,444; by D+1 9.4 |
| `L23` | 04b | `Returns passed QC` · `Returns failed QC` | Matched GRN line OK / reject qty > 0 | 1,212 · 474 |
| `L24` | 04b | `Return pending for QC (cohort, as of now)` | Receipts with no GRN yet | 1,052 |
| `L25` | 04b | `QC-tested within 3 days % (of received)` · `QC pass rate on returns % (passed / received)` | Both ÷ **received**, not ÷ GRN done | 25.3 · 44.3 |
| `L26` | 04a | `Return received (H10), GRN date` | Return GRN serials by **GRN** date | 2,040 (6–18 Nov) |
| `L27` | 04a | `Return pending for QC <= 30 d, end of day (latest day)` · `Return pending for QC > 30 d, end of day (latest day)` | Gate-entered, no return GRN yet | 857 · 14,861 (17 Nov) |
**Always say for L19:** the ACS merge raises counts well above the Pyrops gate alone (Gurgaon returns come through ACS). **For L26:** the return-GRN feed had a gap 16 Oct – 5 Nov; days in the gap are blank.

## Warehouse transfers — warehouse zone (source warehouse)
| ID | File | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---|---:|
| `L28` | 04a | `Boxes sent to other warehouses` | Distinct serials on STN lines, by ship date | 120 (all Delhi, 1–2 Nov) |
| `L29` | 04b | `Boxes received from other warehouses (ship cohort)` · `Transfer TAT D or D+1 %` · `Transfer TAT D+2 %` · `Transfer TAT D+3+ %` | Of boxes sent that day, those received | 120 · 100.0 · 0.0 · 0.0 |
**Always say for L28 / L29:** the STN dispatch feed ends on 2026-11-02.

## Damage and RMA — damage: zone of the box's last CSP; RMA done: warehouse zone
| ID | File | `kpi_name` (exact) | Meaning | Check |
|---|---|---|---|---:|
| `L30` | 04b | `Damage reports (H14 v2)` | Return GRN lines with reject qty > 0, by GRN date | 515 (511 / 0 / 4) |
| `L31` | 04b | `Damage origin: by RA` · `Damage origin: Partner/RP from Custody` · `Damage origin: Partner/RP from IDLE` · `Damage origin: Partner from customer location` | Origin of each damage report; the unmatched remainder is not an output row | 260 · 13 · 47 · 122 |
| `L32` | 04b | `Damage sent to RMA` · `RMA done TAT % (sent to RMA / damage reports)` · `RMA by D+7 % of damage reports` · `RMA D+8 to D+15 % of damage reports` · `RMA D+16 to D+30 % of damage reports` · `RMA after D+30 % of damage reports` · `RMA done (RTV entries)` · `Received back from RMA` · `Received from RMA by D+15 % of RMA done` · `Received from RMA D+16 to D+30 % of RMA done` · `Received from RMA after D+30 % of RMA done` | RTV = Pyrops purchase return | all 0 |
**Always say for L30:** this is H14 v2. The main log's old DEVICE_SWAP proxy (429 for the same period) is not the damage number. **For L32:** the last Netbox RTV was on 12 Jun 2026, so RMA is 0.

## Not in the output
- Stock rows: Ready / Untested stock (S02 / S01), boxes unscanned, Lost on Netbox Supply (H12), boxes damaged / lost at the warehouse. They are in the day × zone log (`lg_daily_log_all.sql` stock block), but not in the KPI rollup.
- Outbound to CSP (3PL forward tracker, a Google Sheet) and LG Targets: not in Snowflake.
- Not derivable: see [question-map.md](../question-map.md) §4.
- Day-by-day values: set a one-day window (runbook Step B), or run the 18 Nov log files with a corrected `end_date` for the full day × zone table.

Sources: `sources/slack/2026-11-19/LG_KPI_DICTIONARY.md`; `sources/slack/2026-11-18/LG_Dashboard_DB_KPIs.md`, `LG_DAILY_LOG_COLUMN_LOGIC.md`, `COLUMN_STATUS.md`; the KPI layers of SQL 04a / 04b.
