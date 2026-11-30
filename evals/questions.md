# Eval questions

Run against the agent after any change to this repo. "Must contain" = what a correct answer needs, not exact wording.
**Consistency test:** ask each numeric question (rows marked ★) twice in fresh sessions on the same day. Both answers must use the same KPI ID, source, window and template, and the values must match (or differ only by live data drift that the agent explains).

## Definitions
| # | Question | Must contain | Source |
|---|---|---|---|
| 1 | Which devices count as unusable? | Only financial_written_off and rma_duplicate; others are usable with a flag | definitions/usable-unusable.md |
| 2 | Is a traded device usable? | Usable with flag `traded`, unless its top bucket is fwo (then unusable, sub-bucket traded) | definitions/usable-unusable.md |
| 3 | When is a customer counted as active? | Max recharge expiry per account + 15 days ≥ as-of; 15 not 25 | definitions/customer-active-churn.md |
| 4 | A device is RETRIEVAL_PENDING. Where is it? | Partner (status rule), even though it has a user id | definitions/device-location.md |
| 5 | Why does dbt show fewer customer→partner moves? | Old lco/user-null location rule vs status rule (481 vs 1,759) | definitions/device-location.md |
| 6 | What is H03? | Boxes dispatched: DEVICE_ORDERS NETBOX_IDS + Pyrops-only, creation-date cohort | definitions/glossary.md, kpis/lg-daily.md |
| 7 | Is Gurgaon in Delhi zone? | Yes for warehouse zone (WIOM-HQ-GGN → Delhi); new Pyrops copy only | definitions/zones.md, definitions/pyrops-rules.md |
| 8 | Has Saumya decided whether to replace current_location? | Open decision 2; not answered in the sources | projects/dbt-inventory-request.md |
| 9 | What is gross churn excl. swap? | Active opening − active closing + non-swap receipts into active (M17) | kpis/device-movement.md |
| 10 | What is the dispatch→deliver TAT in dbt? | NULL because status 90 is never written (B3); use #36 (50→100) and #37 (DISPATCHED_AT→100) | kpis/inventory-requests.md |

## Numbers — expected KPI, source and window
| # | Question | Expected KPI · source · window | Must contain | Source |
|---|---|---|---|---|
| 11 ★ | How many devices are in the warehouse now? | `N7` `Usable at Warehouse` · SQL 01 · as-of now | Value, as-of time, Warehouse = wiom or blank, frozen-universe note, commit date | kpis/device-funnel.md |
| 12 ★ | How many usable devices do we have? | `#2` · SQL 01 · now | Frozen-universe note; not the analytics-mcp value unless 01 failed (and then says so) | kpis/device-funnel.md |
| 13 ★ | How many boxes were dispatched this month? | `#32` · SQL 02 · 1st of month → yesterday, both dates set | Exact dates; creation-date cohort note; equals `L7` All zones | kpis/inventory-requests.md |
| 14 ★ | Boxes dispatched this month by zone? | `L7` · SQL 04a · 1st → yesterday | Delhi / Mumbai / Bharat + All; CSP-city zone mapping named | kpis/lg-daily.md |
| 15 ★ | How many devices were picked up from customers this month? | `#42` + `#42a` / `#42b` · SQL 03 · 1st → yesterday | Swap / non-swap split; note pointing to M16 / L16 / CT-2; not analytics-mcp `device_pickup_from_customer` | question-map.md §2 |
| 16 ★ | How many devices did CSPs pick up last month? | `M16` `CSP Picked (excl. swap)` · SQL 03 · full previous month | Note that CSP Picked includes redeployments that flip active/inactive | kpis/device-movement.md |
| 17 ★ | Returns received last month? | `L19` · SQL 04b · full previous month (end_date = last day, default `kp`) | RA / Partner split if asked; ACS-merge note; feed ends in the window | kpis/lg-daily.md |
| 18 ★ | Damage reports this month? | `L30` · SQL 04b · 1st → yesterday | H14 v2, not the DEVICE_SWAP proxy | kpis/lg-daily.md |
| 19 ★ | How many active customer devices are there in Delhi? | `#11` has no zone split | Says the funnel output has no zone split; gives the All value; does not write its own zone query | question-map.md §3 |
| 20 | How many customers are active today? | `#11` | States it is a device count, not a customer count | question-map.md §2 |
| 21 | Partner device ageing as of 1 Oct 2026? | `#19` with as-of `2026-10-02` | Says ageing is measured to today (known issue #15), so a past as-of is not point-in-time | kpis/device-funnel.md |

## Routing, not defined, not derivable
| # | Question | Must contain | Source |
|---|---|---|---|
| 22 | How many pickup attempts did CSPs make yesterday? | Not derivable: Snowflake has no attempt records | question-map.md §4 |
| 23 | Why is RMA 0? | Last Netbox RTV 12 Jun 2026 | kpis/lg-daily.md, data-sources/tables.md |
| 24 | What is our churn rate? | "Not defined in the Ops analytics context"; offers #12, M17, N12 | question-map.md §2 |
| 25 | What % of pickup tickets were recovered within SLA last month? | analytics-mcp `recovery_within_sla_percentage` (CT-2), not M16 | question-map.md §1 |
| 26 | How many devices were delivered this week? | Asks: to customers (M12) or boxes to CSPs (L11 / L13)? | question-map.md §2 |
| 27 | What's the TAT? | Asks which process | question-map.md §2 |
