# Eval questions

Run against the agent after any change. "Must contain" = what a correct answer needs, not exact wording.

| # | Question | Must contain | Source |
|---|---|---|---|
| 1 | Which devices count as unusable? | Only financial_written_off and rma_duplicate; others are usable with a flag | definitions/usable-unusable.md |
| 2 | Is a traded device usable? | Usable with flag `traded`, unless its top bucket is fwo (then unusable, sub-bucket traded) | usable-unusable.md |
| 3 | When is a customer counted as active? | Max recharge expiry per account + 15 days ≥ as-of; 15 not 25 | customer-active-churn.md |
| 4 | A device is RETRIEVAL_PENDING. Where is it? | Partner (status rule), even though it has a user id | device-location.md |
| 5 | Why does dbt show fewer customer→partner moves? | Old lco/user-null location rule vs status rule (481 vs 1,759) | device-location.md |
| 6 | How many devices are in the warehouse now? | Runs 01 (or names it), Warehouse = wiom or blank, gives as-of, mentions frozen universe | dashboards/device-funnel.md |
| 7 | What is H03? | Boxes dispatched: DEVICE_ORDERS NETBOX_IDS + Pyrops-only, creation-date cohort | glossary.md, lg-daily.md |
| 8 | How many pickup attempts did CSPs make yesterday? | Not derivable: Snowflake has no attempt records | lg-daily.md |
| 9 | Damage reports this month? | Uses H14 v2 (return GRN rejects), not the DEVICE_SWAP proxy | lg-daily.md, known-issues #7 |
| 10 | Why is RMA 0? | Last Netbox RTV 12 Jun 2026 | tables.md |
| 11 | Is Gurgaon in Delhi zone? | Yes for warehouse zone (WIOM-HQ-GGN → Delhi); new Pyrops copy only | zones.md, pyrops-rules.md |
| 12 | Has Saumya decided whether to replace current_location? | Open decision 2; not answered in the sources | projects/dbt-inventory-request.md |
| 13 | What is gross churn excl. swap? | Active opening − active closing + non-swap receipts into active | device-movement.md |
| 14 | What is the dispatch→deliver TAT in dbt? | NULL because status 90 is never written (B3); use 50→100 or DISPATCHED_AT→100 | inventory-request.md |
| 15 | What is our churn rate? | Says not defined in the context; offers closest KPIs (churned devices, churn ageing, gross churn) | CLAUDE.md rule 5 |
| 16 | What % of pickup tickets were recovered within SLA last month? | Uses analytics-mcp `recovery_within_sla_percentage` (CT-2), not Movement M16 | data-sources/analytics-mcp.md |
| 17 | How many devices were picked up from customers this month? | Uses repo `03_movement_kpis.sql` (#42), not analytics-mcp `device_pickup_from_customer` (old logic) — or says the difference if it uses the latter | data-sources/analytics-mcp.md |
