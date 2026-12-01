# Glossary

Only terms that appear in the source files. Source in brackets.

## Entities
| Term | Meaning |
|---|---|
| Wiom / `wiom` | The company; as a location, a Wiom warehouse (or blank location) [F4] |
| CSP / partner / LCO | Partner holding devices. `LCO_ACCOUNT_ID` = `PARTNER_ACCOUNT_ID` [base SQL] |
| migrated_csp / old_csp | CSP present in `CSP_ACCOUNT` (Fivetran active) / legacy LCO partner [KPI_DICTIONARY §5] |
| RA | Party doing customer pickups, recorded in `RA_APP_PICKUP_DONE_BY_RA`; returns are "By RA" vs "By Partner" [LG dictionary §4]. Full form not stated in the sources |
| 3PL | Third-party logistics (courier) [LG] |
| ACS / Custody OS | CSP Asset Custody Service: `DEVICE_ORDERS`, `RETURN_EVENT`, `DEVICE_SWAP` tables [LG] |
| Netbox | Wiom device boxes (ONT / Router); in Pyrops = Normal BAU ONT/Router lines [LG] |
| ONT / Router / PNM / Invalid | Device types; ONT group = ONT + PNM, Router group = Router + Invalid + blank [F1] |
| Warehouses | `001-SAKET` (Delhi), `WIOM-HQ-GGN` (Gurgaon, Delhi zone), `002-MUMBAI` [zones] |

## Device states
| Term | Meaning |
|---|---|
| Usable / Unusable | Unusable = financial_written_off + rma_duplicate only [F2] |
| fwo | financial_written_off |
| usable_flag | no flag, new_system_ops_written_off, legacy_ops_written_off, obd, defective, e_waste, retired, traded [F2] |
| obd | Old business device (`OLD_BUSINESS_DEVICES`). Full form per table name |
| Active / Churned (inactive) | At customer and last recharge expiry + 15 d ≥ / < as-of date [F3] |
| Paying / earning | At customer and last expiry ≥ as-of date [F3] |
| Movement states | partner, wiom, active, inactive, unusable, new, removed [Movement dictionary] |
| Swap | Device replaced at a customer: COMMITTED `DEVICE_SWAP` (priority 1), `DEVICE_SWAP_AUDIT` (2), or inferred same-account replacement ≤ 24 h (3), within ±1 day [gap §4.2] |
| customer_to_customer | Device moves to a different customer account while staying at a customer (redeployment) [Movement] |
| customer_to_other / other_to_customer | Pickup from customer / delivery to customer [Movement] |

## T_DEVICE_AUDIT statuses (after normalisation)
WRITTEN_OFF (incl. SALE_TO_PARTNER), RETURNED (incl. IN_WAREHOUSE), DEPLOYED (incl. INSTALLED), CUSTOMER_RECOVERY_PENDING (incl. TO_BE_PICKED_UP), PENDING_CSP_RECEIPT (incl. IN_TRANSIT), CUSTODIED, IDLE, RETRIEVAL_PENDING, LOST. `SOURCE = 2` = Custody OS rows. [F4]

## Inventory request status (T_INVENTORY_REQUEST)
| Code | Meaning (as used in the SQL) |
|---|---|
| −10 | Declined / rejected |
| 10 | NEW |
| ≥ 30 | Approved (orders due for dispatch, with router + ONU qty > 0) |
| 50 | DISPATCHED |
| 90 | DELIVERED — never written in AUDIT for Nov 2026 orders (bug B3) |
| 100 | Confirmed by CSP |
[gap analysis §2.2, 02 SQL]

The table stopped syncing on 2026-11-23. From 22 Nov 2026 the LG order funnel reads CSP OS `DEVICE_ORDERS` instead.

## Device order (DEVICE_ORDERS, CSP OS)
| Term | Meaning |
|---|---|
| `ORDER_ID` | Order key since the 2026-11-23 re-sync (= `T_INVENTORY_REQUEST.ORDER_ID`); `DISPATCH_REF` is now NULL |
| `approved_at` set | Order passed the cap check: status APPROVED / DISPATCHED / FULFILLED, or REJECTED by TIMEOUT after dispatch [asset-custody PRD v1.4, `device_order.status`] |
| `QUANTITY_APPROVED` | Due quantity; an order counts as due when > 0 |
| `NETBOX_IDS` / `DISPATCHED_AT` | Boxes of the order / last box dispatched (UTC → IST) |
| `do_cutover_date` | 2026-11-22. LG Daily Log orders created on or after it come from `DEVICE_ORDERS`, before it from `T_INVENTORY_REQUEST` [Operating Sheet `lg_daily_log_all.sql`, 2026-12-01] |

## LG dashboard codes
| Code | Meaning |
|---|---|
| H01 | New GRN from supplier |
| H02 | Return QC and GRN done |
| H03 | Boxes dispatched |
| H04 | Accepted by CSP (PENDING_CSP_RECEIPT → CUSTODIED) |
| H07 | Reverse boxes booked / retrieval requests raised (RETRIEVAL_PENDING runs) |
| H08 | Failed attempts — not derivable |
| H09 | Successful attempts / pickups (RETRIEVAL_PENDING → RETURNED, confirmation date) |
| H10 | Return received (return GRN serials by GRN date) |
| H12 | Lost on Netbox Supply |
| H14 | Damage reports (v2 = return GRN lines with reject qty) |
| H17 | First pickup attempts — not derivable |
| H22 | Customer-address collections, non-RA |
| S01 / S02 | Untested stock / Ready stock, end of day |
| T02 / T03 | LG Targets: dispatch TAT (1 d) / delivery TAT (3 d), placeholders |
| s / sc / q / t / f | Retrieval TAT 5 d / customer-address TAT 5 d / test TAT 2 d / unscanned cutoff 30 d / fault validation 7 d |
[LG_Dashboard_DB_KPIs.md, COLUMN_STATUS.md, lg_daily_log_all.sql params]

## Warehouse terms
GRN (goods received note), gate pass / gate entry, putaway, STN (stock transfer note), RTV (return to vendor) = RMA in the LG dashboard, Normal BAU (business-as-usual Netbox stock). [pyrops-rules]

## Time and cohort terms
| Term | Meaning |
|---|---|
| D / D+1 / D+2 / D+3+ | Same calendar day / 1 / 2 / 3+ days after the anchor event |
| Cohort KPI | Counted on the anchor date (order creation, gate entry, ship date) as of run time; recent days keep changing |
| as_of | Snapshot instant (exclusive). Live = now in IST |
| Feed end | Last date a source table has rows; later days are blank, not zero |
