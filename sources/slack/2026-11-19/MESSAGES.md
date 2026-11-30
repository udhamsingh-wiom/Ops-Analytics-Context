# Slack DM to Saumya Kumar — 19 Nov 2026 (dbt gap analysis thread)

Channel: DM `D0ALULRQRAP` · Parent ts 1795098311.130609 · From: Udham Singh · Read: 2026-11-30 (parent + 13 replies)

## 19:55:11 IST — parent message
> Hi Saumya, here's the gap analysis between the dbt models in `models/inventory_request` (commit `8a727ae`) and the new KPI logic from the Device Funnel (Summary_v2), Movement Overview V1 and LG Daily Dashboard. I reviewed the dbt code read-only. Every query below was run against Snowflake (PROD_DB) on 19 Nov. All files are in the thread below.
>
> *Summary (49 existing metrics)*
> • 🔴 Change required: 18 metrics, plus `location_summary_at_day_start` and 5 foundation items
> • 🟡 Impacted (same formula, but inherits the new Usable / location): 11
> • 🟢 No change: 20 (CT-2 recovery, order approve/reject, reuse, etc.)
> • 🆕 New KPIs to add: 68 (13 funnel, 23 movement, 32 LG logistics)
> • 🐞 Bugs in the current code: 8
>
> *Foundation changes (apply these first)*
> 1. *Universe:* use `FINANCE_DEVICE_INVOICE_V1` as the device universe (377,707). dbt has 375,528 and is missing 8,851 invoiced devices.
> 2. *Usable:* Unusable = financial_written_off + rma_duplicate only. Each device gets one exclusive bucket, taken from UNUSABLE_DEVICE_DATE / OLD_BUSINESS_DEVICES / RETIRED_DEVICES / RMA_DUPLICATE_DEVICES with a MAC fallback. Every other bucket stays usable and is kept as a `usable_flag`. Usable is 298,549 in dbt vs 310,450 new; fwo is 57,084 vs 65,880.
> 3. *Active:* Active = the account's last recharge expiry + 15 days (max expiry per customer account). The 15-day window is already the same as dbt's grace_active; only the inputs change: 88,352 in dbt vs 88,111 new.
> 4. *Location:* take the location from the audit status (RETRIEVAL_PENDING → partner, RETURNED → wiom, …), not from whether lco/user is null. This is why dbt shows 481 customer→partner moves where the new logic finds 1,759.
> 5. *Pyrops:* read both copies (`PUBLIC.PYROPS_*` + `PYROPS.PYROPS_*`), filter to Normal BAU, and map WIOM-HQ-GGN to Delhi.
>
> *Bugs:* `first_grn_date` uses invoice_date. `location_summary_at_day_start` compares MAC to 'Router'/'Invalid'. The IR-4 dispatch→deliver and deliver→confirm medians are NULL because status 90 never appears in AUDIT. Fresh GRN has no Normal BAU filter. The rest are B1–B8 in §3 of the doc.
>
> *Queries (in `kpi_queries/`)* — each output row is labelled with the KPI ID used in the doc; §7 of the doc indexes them. All files are standalone, read-only Snowflake SQL.
> • `01_inventory_model_funnel_kpis.sql`: #1–#22 + N1–N13. Checked live: total 377,707 · usable 310,450 · unusable 67,257 · fwo 65,880 · earning 75,853 · active 88,111 · utilization 28.4% · partner efficiency 45.4% · fresh GRN 204,124
> • `02_inventory_request_kpis.sql`: #28 / #32 / #36 / #37, with the current dbt logic alongside as #28-old and #32-old. 1–19 Nov: orders due 388 (old 388) · H03 boxes 3,750 vs 3,800 approved qty · dispatch→confirm median 19 h (AUDIT 50→100) / 23.5 h (DISPATCHED_AT→100)
> • `03_movement_kpis.sql`: #41–#43 + M1–M19 (new model `fct_device_state_movement`). 1–19 Nov: pickups from customer 3,688 (450 swap) · received at wiom 3,025 · closing Partner 51,459 / Wiom 93,011 / Active 88,061 / Churned 77,919 / Unusable 67,257 · gross churn excl. swap 3,613
> • `04a_lg_main_log_kpis.sql` + `04b_lg_v2_block_kpis.sql`: L1–L32 (new model `fct_lg_daily_log`), month-to-date by zone. 1–18 Nov, matching the LG dashboard exactly: orders due 372 · H03 3,640 · within TAT 95.1% · fulfilment 100% · accepted by CSP 3,495 · reverse booked 2,912 · pickups 484 · return receipts 2,738 · return GRN 1,686 · damage reports 515
>
> Four open decisions are listed in §6 of the doc (universe as a filter vs a switch, status-based location, keeping vs replacing the dispatch metric, paid-plan basis). Can you look at them and tell me which way you want to go on each?

## Replies (19:56:39 – 19:56:53 IST), one file each
| # | Reply text | File | Slack ID |
|---|---|---|---|
| 1 | "Start here: the gap analysis. §2 is KPI-by-KPI (old → new logic, verdict, numbers), §3 bugs, §4 new KPIs, §5 implementation plan and acceptance tests, §6 open decisions, §7 query index." | [DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md](DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md) | F0CK7DFS7B8 |
| 2 | "KPI queries (standalone Snowflake SQL; each output row carries the KPI ID used in the doc):" | [01_inventory_model_funnel_kpis.sql](01_inventory_model_funnel_kpis.sql) | F0CL3PFE3DW |
| 3 | — | [02_inventory_request_kpis.sql](02_inventory_request_kpis.sql) | F0CK43VSQ6R |
| 4 | — | [03_movement_kpis.sql](03_movement_kpis.sql) | F0CKD3QQNVA |
| 5 | — | [04a_lg_main_log_kpis.sql](04a_lg_main_log_kpis.sql) | F0CKD3QTW5A |
| 6 | — | [04b_lg_v2_block_kpis.sql](04b_lg_v2_block_kpis.sql) | F0CL3PG6XCY |
| 7 | "Reference: dictionaries and base SQL (funnel, movement, LG)." | [KPI_DICTIONARY.md](KPI_DICTIONARY.md) | F0CK970H3UJ |
| 8 | — | [base_device_snapshot.sql](base_device_snapshot.sql) | F0CL3PGFU48 |
| 9 | — | [kpi_summary_v2_live.sql](kpi_summary_v2_live.sql) | F0CL3PGNHDE |
| 10 | — | [MOVEMENT_KPI_DICTIONARY.md](MOVEMENT_KPI_DICTIONARY.md) | F0CKD3RRD52 |
| 11 | — | [movement_base.sql](movement_base.sql) | F0CK35S1NE7 |
| 12 | — | [movement_kpi_live.sql](movement_kpi_live.sql) | F0CKD3S8MM2 |
| 13 | — | [LG_KPI_DICTIONARY.md](LG_KPI_DICTIONARY.md) | F0CK43XNQH3 |

## Embedded copies (checked 2026-11-30 with a line diff)
| Standalone file | Contains | Only differences |
|---|---|---|
| `03_movement_kpis.sql` | `movement_base.sql` | none (identical), plus the KPI layer |
| `01_inventory_model_funnel_kpis.sql` | `base_device_snapshot.sql` | adds column `status1` (3 lines), plus the KPI layer |
| `04a_lg_main_log_kpis.sql` | `../2026-11-18/lg_daily_log_all.sql` | `end_date` = yesterday IST instead of `2026-11-17`; final SELECT replaced by the KPI layer |
| `04b_lg_v2_block_kpis.sql` | `../2026-11-18/lg_dashboard_v2_block.sql` | same `end_date` change; final SELECT wrapped as `v2_log` + KPI layer |
