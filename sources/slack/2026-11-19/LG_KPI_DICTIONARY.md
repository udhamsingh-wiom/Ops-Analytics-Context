# LG Daily Dashboard — KPI dictionary (database-driven KPIs)

Source: Slack DM to Saumya Kumar, 18 Nov 2026 18:20 IST. It contained one message and five files:
- `LG_Dashboard_DB_KPIs.md`
- `lg_daily_log_all.sql`
- `lg_dashboard_v2_block.sql`
- `LG_DAILY_LOG_COLUMN_LOGIC.md`
- `COLUMN_STATUS.md`

The two SQL files are saved in this folder. The three .md files are summarised below; open the originals in the DM.

**Live run: cohort block (`lg_dashboard_v2_block.sql`), 1–18 Nov 2026** (18 Nov = last complete IST day). Snowflake PROD_DB via Metabase db 113: 54 day × zone rows, 19 s.
**Check:** 17 Nov All zones = return received 190 (RA 96 + Partner 94) and damage 92. This equals the 18 Nov refresh note in COLUMN_STATUS.md exactly.
**Live run: main log query (`lg_daily_log_all.sql`), 1–18 Nov 2026**: 54 rows, 79 s.
- The CTE logic is unchanged. Only the unused diagnostic, `_old` / `cmp` and always-NULL columns were dropped.
- The stock state columns (S01 / S02, unscanned, lost, damaged at warehouse) were not part of this run.
- **Check:** 16 Nov All = due 18, H03 210, in full 18, D+1 8; 17 Nov H10 = 238. All equal the 18 Nov refresh note in COLUMN_STATUS.md.

## How the dashboard is built

```
lg_daily_log_all.sql      ─► LG Daily Log  A:BV  (one row per IST day × zone)
lg_dashboard_v2_block.sql ─► LG Daily Log  BW:DG (cohort block, same rows)
outbound_3pl_from_tracker.py (Google Sheet) ─► LG Daily Log DH:DN   ← not database, excluded
LG Daily Dashboard = SUMIFS(Log column, Date = column date, Zone = selected zone or *)
                     % rows = numerator / denominator for that date; blank when the denominator is 0; "-" = 0
```

**Common rules**
- **Netbox only.** Pyrops lines must be `description2 = 'Normal BAU'` and `no2 IN ('ONT','Router')`. The new-copy columns are `description_2` / `no_2`, with `_fivetran_deleted = FALSE`.
- **Both Pyrops copies are read:** `PROD_DB.PUBLIC.PYROPS_*` (legacy) UNION `PROD_DB.PYROPS.PYROPS_*` (new).
- **Zone:**
  - Warehouse KPIs use the warehouse: 001-SAKET and WIOM-HQ-GGN = Delhi, 002-MUMBAI = Mumbai, other = Bharat.
  - CSP KPIs use the CSP city in `SUPPLY_MODEL`: Delhi / Mumbai / else Bharat. Return and damage KPIs use the box's last CSP in `T_DEVICE_AUDIT` before the event.
- **Cohort KPIs** ("… of boxes received") are counted on the gate-entry / receipt date, as of the run time. Recent days keep changing as GRNs arrive.
- **Params:** `start_date` 2026-09-01 and `end_date` = last complete IST day. Keep both files on the same dates.

---

## 1. Receive and GRN from supplier

| KPI | Logic | Source | Log col | Query | Live 1–18 Nov | 18 Nov |
|---|---|---|---|---|---:|---:|
| Boxes received from supplier (physical) | Sum of `TOTALGATEPASSQTY` on Normal BAU gate-pass lines created that day | PYROPS_GATE_PASS_REPORT (both) | AR | main | 0 (1–12 Nov; blank after) | blank |
| New GRN from supplier (H01) | Distinct serials GRN'd against the invoice + item of gate passes first created that day (gate-date cohort) | INWARD (both), GATE_PASS_REPORT | BW | v2 | 0 | blank (feed ends 12 Nov) |
| Fresh GRN passed QC | Distinct GRN'd serials with `OKQUANTITY > 0`, dated by the first gate pass of the invoice + item | INWARD (both) | K | main | 0 (1–12 Nov; blank after) | blank |
| Fresh GRN failed QC | Same, `REJECTQUANTITY > 0` | INWARD (both) | L | main | 0 (1–12 Nov; blank after) | blank |
| Fresh pending for QC | Gate-pass qty of the day − distinct serials GRN'd so far (per invoice + item, floor 0) | GATE_PASS, INWARD | BX | v2 | 0 | blank |
| Supplier TAT D / D+1 / D+2 / D+3+ (%) | Days from first gate pass to GRN, bucketed; each bucket ÷ sum of buckets | same | BY / BZ / CA / CB | v2 | 0 / 0 / 0 / 0 | blank |
| GRN done by D+1 (%) | (D + D+1) ÷ all buckets | same | BY+BZ | v2 | n/a (no GRN) | — |

No Normal BAU supplier gate entry exists since 30 Jul 2026, so this section is 0. The supplier inward / gate-pass feed ends on **12 Nov**, so 13–18 Nov are blank.

## 2. Order to dispatch (cohort on order creation date)

| KPI | Logic | Source | Log col | Query | Live 1–18 Nov (All) | Delhi / Mumbai / Bharat | 18 Nov |
|---|---|---|---|---|---:|---|---:|
| Orders due for dispatch | Approved inventory requests (`STATUS >= 30`, approved router + ONU qty > 0) on the order creation date (IST); zone = ordering CSP city | T_INVENTORY_REQUEST, SUPPLY_MODEL | N | main | **372** | 361 / 4 / 7 | 17 |
| Boxes dispatched (H03) | Boxes of orders created that day that are dispatched: DEVICE_ORDERS `NETBOX_IDS`, plus Pyrops-only dispatches (no DEVICE_ORDERS record) on their Pyrops order date | DEVICE_ORDERS (ACS), PYROPS_SALE_DETAIL (both) | O | main | **3,640** | 3,500 / 45 / 95 | 160 |
| Dispatched within dispatch TAT (boxes) | IR-linked boxes shipped ≤ creation date + 1 day | as above | P (old J) | main | 3,460 (95.1% of H03) | 3,325 / 40 / 95 | 160 |
| Orders dispatched in full | Orders with boxes ≥ approved qty | as above | AM | main | 372 | 361 / 4 / 7 | 17 |
| Order fulfilment rate (%) | In full ÷ due, same cohort | as above | AM / N | main | **100%** | | 100% |
| Order to dispatch TAT D / D+1 / D+2 / D+3+ | Of in-full orders, days from creation to the last box shipped | as above | AN / AO / AP / AQ | main | 195 / 160 / 16 / 1 | | 10 / 7 / 0 / 0 |
| &nbsp;&nbsp;as % of in-full | each ÷ sum | | | | 52.4% / 43.0% / 4.3% / 0.3% | | |
| Dispatched by D+1 (%) | (D + D+1) ÷ all buckets | as above | AN+AO | main | **95.4%** | | 100% |

Recent cohorts are incomplete. Orders created in the last days may not be dispatched yet, and orders approved after the run are not in the cohort, so recent dates rise on later runs. The order feed (T_INVENTORY_REQUEST) runs to 19 Nov.

## 3. Reverse from CSP point

| KPI | Logic | Source | Log col | Query | Live 1–18 Nov (All) | Delhi / Mumbai / Bharat | 18 Nov |
|---|---|---|---|---|---:|---|---:|
| Reverse boxes booked (H07) | Runs of T_DEVICE_AUDIT status `RETRIEVAL_PENDING` (SOURCE = 2) starting that day, from CUSTODIED / IDLE / LOST, or DEPLOYED with reason DEVICE_SWAP. Includes bulk system waves (10–14 Sep, 13 Nov) | T_DEVICE_AUDIT | T | main | **2,912** | 1,347 / 400 / 1,165 | 247 |
| Successful attempts (H09) | `RETRIEVAL_PENDING → RETURNED` moves, dated by the warehouse-return confirmation, not the pickup visit | T_DEVICE_AUDIT | Y | main | **484** | 306 / 129 / 49 | 89 |
| Open retrieval requests, end of day | Boxes in RETRIEVAL_PENDING at the end of the day | T_DEVICE_AUDIT | AG (old AA) | main | 4,603 on 18 Nov | 1,099 / 1,154 / 2,350 | |
| Open requests past s (5 days), end of day | Of those, raised more than 5 days ago | T_DEVICE_AUDIT | AH (old AB) | main | 3,056 on 18 Nov | 193 / 1,014 / 1,849 | |

## 4. Return to GRN (cohort on return receipt date)

**Receipt** = Pyrops return gate entry (`PYROPS_WIOM_SALE_RETURN_REPORT.CREATED_ON` + 20 min) UNION Custody OS `RETURN_EVENT.RETURNED_AT`, including returns from LOST / WRITTEN_OFF. Scans of the same serial within 7 days are one receipt, dated by the earliest scan.
**GRN of a receipt** = the first `PYROPS_INBOUND_DATA__SALES_RETURN` GRN (both copies) on or after the receipt date and before the next receipt.

| KPI | Logic | Log col | Live 1–18 Nov (All) | Delhi | Mumbai | Bharat | 18 Nov |
|---|---|---|---:|---:|---:|---:|---:|
| Return boxes received (physical) | Distinct receipts that day | CC | **2,738** | 2,394 | 256 | 88 | 151 |
| &nbsp;&nbsp;By RA | Pyrops `RETURN_TYPE = 'Return by RA'`; with no Pyrops type, RA if `RA_APP_PICKUP_DONE_BY_RA` has a pickup in the 30 days before | CD | 1,569 | 1,543 | 14 | 12 | 7 |
| &nbsp;&nbsp;By Partner | CC − CD | CE | 1,169 | 851 | 242 | 76 | 144 |
| Return QC and GRN done (H02) | Receipts with a matched return GRN | CF | 1,686 | 1,518 | 153 | 15 | 0 |
| Return TAT D / D+1 / D+2 / D+3+ | Days receipt → GRN | CG / CH / CI / CJ | 15 / 144 / 83 / 1,444 | | | | 0 |
| &nbsp;&nbsp;as % of GRN done | each ÷ CF | | 0.9% / 8.5% / 4.9% / 85.6% | | | | |
| Return GRN done by D+1 (%) | (CG + CH) ÷ CF | | **9.4%** | | | | |
| Returns passed QC | Matched GRN line `OKQUANTITY > 0` | CK | 1,212 | 1,048 | 153 | 11 | 0 |
| Returns failed QC | Matched GRN line `REJECTQUANTITY > 0` | CL | 474 | 470 | 0 | 4 | 0 |
| Return pending for QC | Receipts with no GRN yet (as of run) | CM | 1,052 | 876 | 103 | 73 | 151 |
| Returns QC-tested within 3 days (%) | Receipts with GRN ≤ 3 days after receipt ÷ received | CN / CC | 693 / 2,738 = **25.3%** | | | | |
| QC pass rate on returns (%) | Passed ÷ **received** (as specified, not ÷ GRN done) | CK / CC | 1,212 / 2,738 = **44.3%** | | | | |

Identity checks hold on the live run:
- received = By RA + By Partner (2,738 = 1,569 + 1,169)
- received = GRN done + pending (2,738 = 1,686 + 1,052)
- TAT buckets = GRN done (1,686)
- passed + failed = GRN done (1,212 + 474)

Note: "within 3 days" counts day 3 itself, so it is larger than D + D+1 + D+2 (242).

## 5. Stock transfer to other warehouses (cohort on ship date)

| KPI | Logic | Source | Log col | Query | Live 1–18 Nov |
|---|---|---|---|---|---:|
| Boxes sent to other warehouses | Distinct serials on transfer-dispatch (STN) lines by ship date; zone = source warehouse | PYROPS_SALE_DETAIL__TRANSFER (both) | BL | main | **120** (all Delhi, shipped 1–2 Nov; blank from 3 Nov, when the STN feed ends) |
| Boxes received from other warehouses | Of boxes sent that day, those with a transfer-receipt GRN on/after the ship date and before the box's next dispatch | PYROPS_INBOUND_DATA__TRANSFER_RECEIPT (both) | CO | v2 | **120** (all Delhi, all sent 1–2 Nov) |
| Transfer TAT D or D+1 / D+2 / D+3+ (%) | Days ship → receipt; each ÷ sum | same | CP / CQ / CR | v2 | 120 / 0 / 0 → 100% / 0% / 0% |
| Received by D+2 (%) | (CP + CQ) ÷ all buckets | same | CP+CQ | v2 | 100% |
| Boxes in transit | Left blank on purpose: receipts were missing for most of the period | — | BQ | — | — |

## 6. Damage and RMA

| KPI | Logic | Log col | Live 1–18 Nov | 18 Nov |
|---|---|---|---:|---:|
| Damage reports received (H14) | Return GRN lines with `REJECTQUANTITY > 0`, by GRN date | CS | **515** (Delhi 511, Bharat 4) | 0 |
| &nbsp;&nbsp;By RA | The receipt behind that GRN was by RA | CT | 260 | |
| &nbsp;&nbsp;By Partner from Custody / RP from Custody | ACS `RETURNED_FROM_STATE` = CUSTODIED, or RETRIEVAL_PENDING whose previous T_DEVICE_AUDIT status was CUSTODIED | CU | 13 | |
| &nbsp;&nbsp;By Partner from IDLE / RP from IDLE | Same with IDLE | CV | 47 | |
| &nbsp;&nbsp;By Partner from customer location | DEPLOYED / CUSTOMER_RECOVERY_PENDING, or RP whose previous status was one of those | CW | 122 | |
| &nbsp;&nbsp;Other (no origin matched; in H14 only) | CS − CT − CU − CV − CW | — | 73 | |
| RMA Done TAT (%) | Damaged serials with a later RTV line ÷ damage reports | CX / CS | 0 / 515 = 0% | |
| RMA D+7 / D+15 / D+30 / D+45+ (%) | Days damage GRN → RTV: 0–7 / 8–15 / 16–30 / > 30, each ÷ damage reports | CY–DB / CS | 0% | |
| RMA DONE | Distinct serials on RTV lines that day | DC | 0 | |
| Received From RMA TAT (%) | RTV serials back through supplier inward after the RTV ÷ RMA done | DD / DC | n/a (0 RMA) | |
| Received from RMA D+15 / D+30 / D+45+ (%) | 0–15 / 16–30 / > 30 days, each ÷ RMA done | DE–DG / DC | n/a | |

RTV source: PYROPS_SALE_DETAIL__PURCHASE_RETURN (both copies). The last Netbox RTV was on 12 Jun 2026, so the RMA rows are 0.

## 7. Other main-log columns (Log A:BV, live 1–18 Nov, All zones)

These are filled in the Log but are not dashboard rows in LG_Dashboard_DB_KPIs.md. Values are listed for completeness.

| Log column | Logic | Live 1–18 Nov | Delhi / Mumbai / Bharat |
|---|---|---:|---|
| Return received (H10) | Distinct serials on return GRN lines (both copies), by GRN date; zone = last audit CSP. 1–5 Nov blank (return GRN feed gap mask) | 2,040 (6–18 Nov) | 1,841 / 175 / 24 |
| Return QC and GRN done (H02) | Return GRN lines with OK + reject + hold > 0; equals H10 | 2,040 | |
| Returns passed QC / Return failed QC | `OKQUANTITY > 0` / `REJECTQUANTITY > 0` | 1,525 / 515 | |
| Return pending for QC, ≤ 30 days (end of day) | Gate-entered in the last 30 days, no return GRN yet | 857 on 17 Nov | 712 / 130 / 15 |
| Return pending for QC, > 30 days (end of day) | Same, gate-entered over 30 days ago | 14,861 on 17 Nov | 13,274 / 46 / 1,541 |
| Return boxes received at warehouse (Pyrops gate only) | `PYROPS_WIOM_SALE_RETURN_REPORT`, +20 min | 1,245 (1–17 Nov) | 964 / 251 / 30 |
| Accepted by CSP (H04) | `PENDING_CSP_RECEIPT → CUSTODIED` moves | 3,495 | 3,365 / 20 / 110 |
| Accepted within delivery TAT | Order boxes confirmed ≤ 3 days after DISPATCHED_AT | 3,050 | |
| Rejected on delivery | `PENDING_CSP_RECEIPT → RETURNED` (proxy) | 50 | all Delhi |
| 3PL delivered to CSP: D / D+1 / D+2 / D+3–5 / after D+5 | Boxes by CSP confirmation date, bucketed by days from dispatch | 1,455 / 1,125 / 365 / 370 / 200 (41.4% / 32.0% / 10.4% / 10.5% / 5.7%) | |
| Customer-address collections (H22), non-RA | 3PL RETURN_EVENT from customer states, RA pickups excluded | 18 | |
| Damage reports received (H14, old proxy) | One row per DEVICE_SWAP. **The dashboard now uses the v2 definition (CS = 515), not this one** | 429 | 392 / 21 / 16 |
| New GRN from supplier (H01, old log column) | Vendor GRN serials by GRN date | 0 (blank after 12 Nov) | |

Not part of this run: Ready / Untested stock (S02 / S01), Boxes unscanned, Lost on Netbox Supply (H12), Boxes damaged / lost at warehouse. Their logic is in `lg_daily_log_all.sql` (stock block).

---

## Excluded (not database KPIs)
- **Outbound to CSP (3PL forward)**, Log DH:DN. It comes from the Google Sheet "Forward Inventory : Dispatch & Rejection Tracker_Delhi WH" (Orders tab).
- **Targets**, from the LG Targets tab.
- **Reverse rows with no source**: Tickets raised, Unique CSPs, Net tickets, attempt buckets, Pickup attempt / success rate, Retrieval TAT adherence, Pickup to warehouse TAT. Snowflake has no pickup-attempt, scheduling or pickup-date records.
- **Log columns that are always blank (18)**: H17, First attempts within s, Requests breached, All pickup attempts, Failed attempts (H08), Customer-address requests / attempts / within sc, Damage validated within f, 3PL return pickups scheduled, Returns reached warehouse D…D+3, damaged / lost in 3PL transit, Remarks, Returns QC-tested within q.
- **Masked columns (6)**: Boxes unscanned beyond t, Transfer received (old A:BV version) and buckets, Boxes in transit.

## Caveats
1. **The ACS RETURN_EVENT merge raises return-received counts** well above the Pyrops gate alone. That is why Delhi dominates (2,394 of 2,738): Gurgaon returns come through ACS.
2. **Cohort values are as of the run.** The 18 Nov receipts (151) have no GRN yet, so pending will fall and TAT will fill in on later runs.
3. **Return GRN feed gap 16 Oct – 5 Nov** inflates cohort pending for receipts in that window. It does not affect Nov 6 onwards.
4. **Return GRN is slow:** 85.6% of November return GRNs happen at D+3 or later, and only 9.4% by D+1.
5. **Successful attempts** is the warehouse-return confirmation date, not the pickup visit. **Reverse boxes booked** includes system bulk waves, for example 13 Nov.
6. **Feed ends at this run:**

   | Feed | Last data |
   |---|---|
   | Supplier inward / gate pass | 12 Nov |
   | Return gate entry | 17 Nov |
   | Return GRN | 18 Nov |
   | Inventory requests | 19 Nov |
   | STN dispatch | 2 Nov |
   | RTV | 12 Jun |

7. **Two different damage counts.** The main log's "Damage reports received (H14)" (429, DEVICE_SWAP proxy) is not the dashboard's damage row. The dashboard uses the v2 cohort definition: return GRN rejects, 515.
8. **November dispatch is strong; reverse is not.** Every order created this month is fully dispatched, and 95.4% within D+1. But only 484 retrievals were confirmed against 2,912 booked. The 13 Nov bulk reset inflates bookings, and 3,056 of the 4,603 open requests are older than 5 days.
