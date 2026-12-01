# Question map — user wording → KPI

Step 1 of the answer procedure ([CLAUDE.md](CLAUDE.md)). Find the user's wording, take the KPI ID, catalog and default, then read the KPI row in the catalog.
Catalogs: **F** = [kpis/device-funnel.md](kpis/device-funnel.md) · **M** = [kpis/device-movement.md](kpis/device-movement.md) · **O** = [kpis/inventory-requests.md](kpis/inventory-requests.md) · **L** = [kpis/lg-daily.md](kpis/lg-daily.md) · **A** = analytics-mcp ([data-sources/analytics-mcp.md](data-sources/analytics-mcp.md)).
Windows and as-of dates always follow [sql/runbook.md](sql/runbook.md) "Parameters".

## 1. Direct questions
| The user asks about | KPI ID | Catalog |
|---|---|---|
| total devices, device universe, how many devices we have | `#1` | F |
| finance devices vs system devices | `N1`, `N2` | F |
| usable / unusable devices | `#2` / `#3` | F |
| financial write-off (fwo) devices, and its sub-buckets | `#4/N3`, `N4` | F |
| RMA duplicate devices | `N5` | F |
| traded / e-waste / ops-written-off / obd / retired devices | `#5`–`#9`: give **both** rows ("usable flag" and "under fwo") where the KPI has both | F |
| usable devices by flag | `N6` | F |
| devices in warehouse / with CSPs / with active customers / with churned customers (now) | `N7` | F |
| location × flag matrix | `N8` | F |
| earning / paying devices | `#10` | F |
| active customer devices | `#11` | F |
| active vs churned devices (now) | `#12` | F |
| non-earning devices | `#13` | F |
| utilization rate | `#14` | F |
| earning % | `#15` | F |
| partner deployed / partner pool / partner efficiency | `#16` / `#17` / `#18` | F |
| device ageing at CSP (idle) / warehouse / customer | `#19` / `#20` / `#21` | F |
| fresh GRN devices (GRN'd from supplier, not dispatched before GRN) | `#22` | F |
| CSP devices by CSP type (migrated / old) | `N9` | F |
| carry fee | `N10` | F |
| active / churned customer devices by CSP type | `N11` | F |
| churn ageing (how long churned devices have been churned) | `N12` (`N13` for new-system ops write-offs) | F |
| device movements in a period, state-to-state flows | `#41`, `M6`–`M9`, `M19` | M |
| opening / closing balance per state | `M6` / `M1`–`M5` | M |
| redeployments (device moved to another customer) | `M14` | M |
| active → churned / churned → active status changes | `M15` | M |
| deliveries of devices to customers | `M12` (by source: `M13`) | M |
| devices returned to Wiom (state change) | `#43` (by source state `#43a`–`#43d`) | M |
| gross churn (devices) | `M17` | M |
| closing balance by flag | `M18` | M |
| CSP orders due for dispatch | `#28` (zone split → `L6`) | O / L |
| boxes dispatched (H03) | `#32` (zone split → `L7`) | O / L |
| dispatch → CSP confirmation time | `#36` (also give `#37`) | O |
| dispatched within TAT, orders in full, fulfilment, order-to-dispatch days | `L8`, `L9`, `L10` | L |
| supplier receipts, fresh GRN, supplier QC, supplier TAT | `L1`–`L5` | L |
| accepted by CSP (H04), delivery TAT, 3PL delivery days, rejected on delivery | `L11`–`L14` | L |
| retrieval requests booked (H07), successful retrievals (H09), open retrieval requests | `L15`, `L16`, `L17` | L |
| customer-address collections (H22) | `L18` | L |
| return boxes received, by RA / by partner | `L19`, `L20` | L |
| return QC / GRN done, return TAT, passed / failed QC, pending QC, QC within 3 days, pass rate | `L21`–`L25` | L |
| return GRN by GRN date (H10), return pending ≤ / > 30 days | `L26`, `L27` | L |
| stock transfers sent / received between warehouses | `L28` / `L29` | L |
| damage reports (H14), damage origin | `L30`, `L31` | L |
| RMA / RTV | `L32` | L |
| pickup **recovery SLA**, CT-2, pickup tickets, recovered within SLA, unrecovered | analytics-mcp `recovery_within_sla_percentage`, `total_pickup_tickets`, `device_recovered_within_sla`, `ct2_unrecovered` (#44–#49) | A |
| installs, recharges, tickets, CSP app, wallets, payments — any metric not above | analytics-mcp (`list_metrics` → …) | A |

## 2. Ambiguous words — fixed defaults
Use the default and add the note in one line, so the user can ask for the alternative. Ask first only where it says **ask**.
| Word | Default | Note to add |
|---|---|---|
| "pickups", "devices picked up" | `#42` total, with `#42a` swap / `#42b` non-swap (M) | Pickups = devices that left a customer location. Excluding swaps, by CSP vs RA: M16. Retrievals confirmed at the warehouse: L16 (H09). SLA recovery: CT-2 in analytics-mcp. |
| "CSP pickups" / "RA pickups" | `M16` CSP Picked / RA Picked, excl. swap (M) | CSP Picked includes redeployments that flip active/inactive. |
| "retrievals", "reverse pickups", "successful pickups" | `L16` (H09) (L) | Dated by the warehouse return confirmation, not the pickup visit. |
| "churn", "churned devices" | `#12` Churned (F, now) | Snapshot count. Devices that churned during a period: M17 gross churn. A churn *rate* is not defined here. |
| "churn rate", "churn %" | not defined | Say "not defined in the Ops analytics context"; offer `#12`, `M17`, `N12`. |
| "active", "active customers", "active devices" | `#11` (F) | Devices at customers whose account's last recharge expiry + 15 days ≥ as-of. A device count, not a customer count. |
| "devices in warehouse", "warehouse stock", "inventory" | `N7` Usable at Warehouse (F) | Usable devices at location wiom or blank. Ready / untested stock (S01 / S02) is not in the KPI output. |
| "dispatched", "devices sent to CSPs" | `#32` boxes dispatched H03 (O) | Boxes actually shipped for orders created in the window. analytics-mcp `device_dispatch_to_partner` is approved quantity, a different metric. |
| "orders" | `#28` orders due for dispatch (O) | Approved orders with router + ONU qty > 0, by creation date (from 22 Nov 2026: `DEVICE_ORDERS` with `approved_at` set and approved qty > 0; SQL 02 / 04a do not have this yet, see known issue 19). All orders placed (`partner_orders`) is in analytics-mcp. |
| "returns", "returns received" | `L19` (L) | Physical receipts (Pyrops gate + ACS, 7-day dedup), by receipt date. By GRN date: L26. Device state change to Wiom: #43. |
| "damage", "damaged devices" | `L30` (H14 v2) (L) | Never use the main log's DEVICE_SWAP proxy for damage. |
| "delivered", "deliveries" | **ask**: devices delivered to customers (`M12`) or boxes delivered to CSPs (`L11` / `L13`)? | — |
| "TAT" with no process named | **ask** which: order → dispatch (`L10`), dispatch → CSP confirmation (`#36`), return → GRN (`L22`), transfer (`L29`), supplier (`L5`) | — |
| "lost devices" | not in any KPI output | Say H12 (Lost on Netbox Supply) is not part of the 04a KPI rollup; analytics-mcp `inventory_is_lost_sum` is not aligned with the repo. |

## 3. Dimensions in the question
| User asks for | Do this |
|---|---|
| ONT vs Router | 01 and 03 rows have `ont` / `router` columns. 02, 04a and 04b have no device split: say so |
| Delhi / Mumbai / Bharat, "by zone", "by city" | Only LG KPIs (04a / 04b) have zones; name the zone mapping from the catalog. Funnel, movement and order KPIs (01, 02, 03) have **no zone split** in their output: say so and offer the LG equivalent where one exists (`#28` → `L6`, `#32` → `L7`). Do not write your own zone query |
| Gurgaon | Part of the Delhi warehouse zone (`WIOM-HQ-GGN`, new Pyrops copy only): [definitions/zones.md](definitions/zones.md) |
| by CSP / partner name, by customer, by device | Not in any KPI output. Say so. Build a device-level query only if the user explicitly asks for SQL work, and then follow `definitions/` exactly |
| a date, a day, a month, a range | [sql/runbook.md](sql/runbook.md) Step B |
| a trend, by day, by month | Run the same file once per period with the Step B window for each; never mix files or definitions across periods |

## 4. Not derivable (Snowflake has no record)
Pickup attempts (H17, H08), first-attempt rates, scheduling, pickup dates, customer-address requests / attempts, damage validation, 3PL transit damage / loss, Remarks, "within q", LG Targets, and the Outbound to CSP 3PL forward tracker (a Google Sheet, not in Snowflake). Say Snowflake has no such record.
