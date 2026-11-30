-- Movement Overview V1 KPIs. Prepend movement_base.sql (it ends with the `raw` CTE).
-- Every KPI = number of device rows in `raw` matching the condition (the sheet's SUMIFS over raw!O).
-- rt=record_type, mv=movement, ps/st=prev_state/state, pl/loc=prev_location/location,
-- cmt=customer_move_type, sw=is_swap, fl=usable_flag, g=device group (ONT = ONT+PNM, Router = Router+Invalid).
, agg AS (
    SELECT record_type AS rt, COALESCE(movement,'') AS mv, COALESCE(prev_state,'') AS ps, COALESCE(state,'') AS st,
           COALESCE(prev_location,'') AS pl, COALESCE(location,'') AS loc, COALESCE(customer_move_type,'') AS cmt,
           is_swap AS sw, IFF(device_type IN ('ONT','PNM'),'ONT','Router') AS g, usable_flag AS fl, COUNT(*) AS n
    FROM raw
    GROUP BY ALL
),
kpi AS (
    SELECT   0 AS ord, '1 Balances' AS section, 'Partner (closing)' AS kpi, SUM(IFF(rt='CLOSING' AND loc='partner' AND st<>'unusable', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND loc='partner' AND st<>'unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND loc='partner' AND st<>'unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   1 AS ord, '1 Balances' AS section, 'Wiom (closing)' AS kpi, SUM(IFF(rt='CLOSING' AND loc='wiom' AND st<>'unusable', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND loc='wiom' AND st<>'unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND loc='wiom' AND st<>'unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   2 AS ord, '1 Balances' AS section, 'Active customers (closing)' AS kpi, SUM(IFF(rt='CLOSING' AND loc='customer' AND st='active', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND loc='customer' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND loc='customer' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   3 AS ord, '1 Balances' AS section, 'Churned customers (closing)' AS kpi, SUM(IFF(rt='CLOSING' AND loc='customer' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND loc='customer' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND loc='customer' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   4 AS ord, '1 Balances' AS section, 'Unusable (closing)' AS kpi, SUM(IFF(rt='CLOSING' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   5 AS ord, '1 Balances' AS section, 'Total devices at month-end' AS kpi, SUM(IFF(rt='CLOSING' AND ((loc IN ('partner','wiom') AND st<>'unusable') OR (loc='customer' AND st IN ('active','inactive')) OR st='unusable'), n, 0)) AS total, SUM(IFF((rt='CLOSING' AND ((loc IN ('partner','wiom') AND st<>'unusable') OR (loc='customer' AND st IN ('active','inactive')) OR st='unusable')) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND ((loc IN ('partner','wiom') AND st<>'unusable') OR (loc='customer' AND st IN ('active','inactive')) OR st='unusable')) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   6 AS ord, '1 Balances' AS section, 'Opening devices (all)' AS kpi, SUM(IFF(rt='OPENING', n, 0)) AS total, SUM(IFF((rt='OPENING') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   7 AS ord, '1 Balances' AS section, 'customer_to_customer — redeployed' AS kpi, SUM(IFF(rt='MOVEMENT' AND mv='customer_to_customer', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND mv='customer_to_customer') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND mv='customer_to_customer') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   8 AS ord, '2 Partner' AS section, 'Opening device balance' AS kpi, SUM(IFF(rt='OPENING' AND st='partner', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT   9 AS ord, '2 Partner' AS section, 'Total received' AS kpi, SUM(IFF(rt='MOVEMENT' AND st='partner' AND ps<>'partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='partner' AND ps<>'partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='partner' AND ps<>'partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  10 AS ord, '2 Partner' AS section, '  Received from wiom' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  11 AS ord, '2 Partner' AS section, '  Received from active' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  12 AS ord, '2 Partner' AS section, '    from active: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  13 AS ord, '2 Partner' AS section, '    from active: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  14 AS ord, '2 Partner' AS section, '  Received from inactive' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  15 AS ord, '2 Partner' AS section, '    from inactive: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  16 AS ord, '2 Partner' AS section, '    from inactive: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  17 AS ord, '2 Partner' AS section, '  Received from unusable' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  18 AS ord, '2 Partner' AS section, '  Received from new' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  19 AS ord, '2 Partner' AS section, 'Total sent out' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st<>'partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st<>'partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st<>'partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  20 AS ord, '2 Partner' AS section, '  Sent to wiom' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  21 AS ord, '2 Partner' AS section, '  Sent to active' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  22 AS ord, '2 Partner' AS section, '  Sent to inactive' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  23 AS ord, '2 Partner' AS section, '  Sent to unusable' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  24 AS ord, '2 Partner' AS section, '  Sent to removed' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='removed', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='removed') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='removed') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  25 AS ord, '2 Partner' AS section, 'Closing balance (source)' AS kpi, SUM(IFF(rt='CLOSING' AND st='partner', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  26 AS ord, '2 Wiom' AS section, 'Opening device balance' AS kpi, SUM(IFF(rt='OPENING' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  27 AS ord, '2 Wiom' AS section, 'Total received' AS kpi, SUM(IFF(rt='MOVEMENT' AND st='wiom' AND ps<>'wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='wiom' AND ps<>'wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='wiom' AND ps<>'wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  28 AS ord, '2 Wiom' AS section, '  Received from partner' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  29 AS ord, '2 Wiom' AS section, '  Received from active' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  30 AS ord, '2 Wiom' AS section, '    from active: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  31 AS ord, '2 Wiom' AS section, '    from active: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  32 AS ord, '2 Wiom' AS section, '  Received from inactive' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  33 AS ord, '2 Wiom' AS section, '    from inactive: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  34 AS ord, '2 Wiom' AS section, '    from inactive: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  35 AS ord, '2 Wiom' AS section, '  Received from unusable' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  36 AS ord, '2 Wiom' AS section, '  Received from new' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  37 AS ord, '2 Wiom' AS section, 'Total sent out' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st<>'wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st<>'wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st<>'wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  38 AS ord, '2 Wiom' AS section, '  Sent to partner' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  39 AS ord, '2 Wiom' AS section, '  Sent to active' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  40 AS ord, '2 Wiom' AS section, '  Sent to inactive' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  41 AS ord, '2 Wiom' AS section, '  Sent to unusable' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  42 AS ord, '2 Wiom' AS section, '  Sent to removed' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='removed', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='removed') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='removed') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  43 AS ord, '2 Wiom' AS section, 'Closing balance (source)' AS kpi, SUM(IFF(rt='CLOSING' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  44 AS ord, '2 Active customers' AS section, 'Opening device balance' AS kpi, SUM(IFF(rt='OPENING' AND st='active', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  45 AS ord, '2 Active customers' AS section, 'Total received' AS kpi, SUM(IFF(rt='MOVEMENT' AND st='active' AND ps<>'active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='active' AND ps<>'active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='active' AND ps<>'active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  46 AS ord, '2 Active customers' AS section, '  Received from partner' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  47 AS ord, '2 Active customers' AS section, '    from partner: swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='active' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  48 AS ord, '2 Active customers' AS section, '    from partner: non-swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='active' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  49 AS ord, '2 Active customers' AS section, '    from partner: no location change / unclassified' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  50 AS ord, '2 Active customers' AS section, '  Received from wiom' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  51 AS ord, '2 Active customers' AS section, '    from wiom: swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='active' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  52 AS ord, '2 Active customers' AS section, '    from wiom: non-swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='active' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  53 AS ord, '2 Active customers' AS section, '    from wiom: no location change / unclassified' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  54 AS ord, '2 Active customers' AS section, '  Received from inactive' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  55 AS ord, '2 Active customers' AS section, '    of which customer_to_customer' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='active' AND mv='customer_to_customer', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='active' AND mv='customer_to_customer') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='active' AND mv='customer_to_customer') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  56 AS ord, '2 Active customers' AS section, '    of which inactive_to_active (status change)' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='active' AND mv='inactive_to_active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='active' AND mv='inactive_to_active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='active' AND mv='inactive_to_active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  57 AS ord, '2 Active customers' AS section, '  Received from unusable' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  58 AS ord, '2 Active customers' AS section, '    from unusable: swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='active' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  59 AS ord, '2 Active customers' AS section, '    from unusable: non-swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='active' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  60 AS ord, '2 Active customers' AS section, '    from unusable: no location change / unclassified' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  61 AS ord, '2 Active customers' AS section, '  Received from new' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  62 AS ord, '2 Active customers' AS section, '    from new: swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='active' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='active' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='active' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  63 AS ord, '2 Active customers' AS section, '    from new: non-swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='active' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='active' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='active' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  64 AS ord, '2 Active customers' AS section, '    from new: no location change / unclassified' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='active' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  65 AS ord, '2 Active customers' AS section, 'Total sent out' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st<>'active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st<>'active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st<>'active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  66 AS ord, '2 Active customers' AS section, '  Sent to partner' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  67 AS ord, '2 Active customers' AS section, '    to partner: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  68 AS ord, '2 Active customers' AS section, '    to partner: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  69 AS ord, '2 Active customers' AS section, '  Sent to wiom' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  70 AS ord, '2 Active customers' AS section, '    to wiom: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  71 AS ord, '2 Active customers' AS section, '    to wiom: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  72 AS ord, '2 Active customers' AS section, '  Sent to inactive' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  73 AS ord, '2 Active customers' AS section, '  Sent to unusable' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  74 AS ord, '2 Active customers' AS section, '  Sent to removed' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='removed', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='removed') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='removed') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  75 AS ord, '2 Active customers' AS section, 'Closing balance (source)' AS kpi, SUM(IFF(rt='CLOSING' AND st='active', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  76 AS ord, '2 Churned customers' AS section, 'Opening device balance' AS kpi, SUM(IFF(rt='OPENING' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  77 AS ord, '2 Churned customers' AS section, 'Total received' AS kpi, SUM(IFF(rt='MOVEMENT' AND st='inactive' AND ps<>'inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='inactive' AND ps<>'inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='inactive' AND ps<>'inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  78 AS ord, '2 Churned customers' AS section, '  Received from partner' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  79 AS ord, '2 Churned customers' AS section, '    from partner: swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  80 AS ord, '2 Churned customers' AS section, '    from partner: non-swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  81 AS ord, '2 Churned customers' AS section, '    from partner: no location change / unclassified' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  82 AS ord, '2 Churned customers' AS section, '  Received from wiom' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  83 AS ord, '2 Churned customers' AS section, '    from wiom: swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  84 AS ord, '2 Churned customers' AS section, '    from wiom: non-swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  85 AS ord, '2 Churned customers' AS section, '    from wiom: no location change / unclassified' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  86 AS ord, '2 Churned customers' AS section, '  Received from active' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  87 AS ord, '2 Churned customers' AS section, '    of which customer_to_customer' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='inactive' AND mv='customer_to_customer', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='inactive' AND mv='customer_to_customer') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='inactive' AND mv='customer_to_customer') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  88 AS ord, '2 Churned customers' AS section, '    of which active_to_inactive (status change)' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='inactive' AND mv='active_to_inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='inactive' AND mv='active_to_inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='inactive' AND mv='active_to_inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  89 AS ord, '2 Churned customers' AS section, '  Received from unusable' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  90 AS ord, '2 Churned customers' AS section, '    from unusable: swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  91 AS ord, '2 Churned customers' AS section, '    from unusable: non-swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  92 AS ord, '2 Churned customers' AS section, '    from unusable: no location change / unclassified' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  93 AS ord, '2 Churned customers' AS section, '  Received from new' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  94 AS ord, '2 Churned customers' AS section, '    from new: swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='inactive' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  95 AS ord, '2 Churned customers' AS section, '    from new: non-swap delivery' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='inactive' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  96 AS ord, '2 Churned customers' AS section, '    from new: no location change / unclassified' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='inactive' AND NOT (cmt='other_to_customer' AND sw IS NOT NULL)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  97 AS ord, '2 Churned customers' AS section, 'Total sent out' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st<>'inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st<>'inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st<>'inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  98 AS ord, '2 Churned customers' AS section, '  Sent to partner' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT  99 AS ord, '2 Churned customers' AS section, '    to partner: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 100 AS ord, '2 Churned customers' AS section, '    to partner: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='partner' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 101 AS ord, '2 Churned customers' AS section, '  Sent to wiom' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 102 AS ord, '2 Churned customers' AS section, '    to wiom: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 103 AS ord, '2 Churned customers' AS section, '    to wiom: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='wiom' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 104 AS ord, '2 Churned customers' AS section, '  Sent to active' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 105 AS ord, '2 Churned customers' AS section, '  Sent to unusable' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 106 AS ord, '2 Churned customers' AS section, '  Sent to removed' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='removed', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='removed') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='removed') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 107 AS ord, '2 Churned customers' AS section, 'Closing balance (source)' AS kpi, SUM(IFF(rt='CLOSING' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 108 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, 'Opening device balance' AS kpi, SUM(IFF(rt='OPENING' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 109 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, 'Total received' AS kpi, SUM(IFF(rt='MOVEMENT' AND st='unusable' AND ps<>'unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='unusable' AND ps<>'unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='unusable' AND ps<>'unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 110 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Received from partner' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='partner' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='partner' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 111 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Received from wiom' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='wiom' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='wiom' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 112 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Received from active' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 113 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '    from active: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='unusable' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='unusable' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='unusable' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 114 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '    from active: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='active' AND st='unusable' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='unusable' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='active' AND st='unusable' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 115 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Received from inactive' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 116 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '    from inactive: swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='unusable' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='unusable' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='unusable' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 117 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '    from inactive: non-swap pickup' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='inactive' AND st='unusable' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='unusable' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='inactive' AND st='unusable' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 118 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Received from new' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='new' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='new' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 119 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, 'Total sent out' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st<>'unusable', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st<>'unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st<>'unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 120 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Sent to partner' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='partner', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='partner') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='partner') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 121 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Sent to wiom' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='wiom', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='wiom') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='wiom') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 122 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Sent to active' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='active', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 123 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Sent to inactive' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='inactive', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='inactive') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 124 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, '  Sent to removed' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps='unusable' AND st='removed', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='removed') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps='unusable' AND st='removed') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 125 AS ord, '2 Unusable (fwo + RMA duplicate)' AS section, 'Closing balance (source)' AS kpi, SUM(IFF(rt='CLOSING' AND st='unusable', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='unusable') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='unusable') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 126 AS ord, '3 Customer flows' AS section, 'Total moved from customer (pickups)' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 127 AS ord, '3 Customer flows' AS section, '  pickups: swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 128 AS ord, '3 Customer flows' AS section, '  pickups: non-swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 129 AS ord, '3 Customer flows' AS section, '  pickup to partner | non-swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 130 AS ord, '3 Customer flows' AS section, '  pickup to partner | swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='partner' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 131 AS ord, '3 Customer flows' AS section, '  pickup to wiom | non-swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 132 AS ord, '3 Customer flows' AS section, '  pickup to wiom | swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='customer_to_other' AND loc='wiom' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 133 AS ord, '3 Customer flows' AS section, 'Total moved to customer (deliveries)' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer', n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 134 AS ord, '3 Customer flows' AS section, '  deliveries: swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 135 AS ord, '3 Customer flows' AS section, '  deliveries: non-swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 136 AS ord, '3 Customer flows' AS section, '  delivery from partner | non-swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 137 AS ord, '3 Customer flows' AS section, '  delivery from partner | swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='partner' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 138 AS ord, '3 Customer flows' AS section, '  delivery from wiom | non-swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 139 AS ord, '3 Customer flows' AS section, '  delivery from wiom | swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='wiom' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 140 AS ord, '3 Customer flows' AS section, '  delivery from blank source | non-swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 141 AS ord, '3 Customer flows' AS section, '  delivery from blank source | swap' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=TRUE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=TRUE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND pl='' AND sw=TRUE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 142 AS ord, '4 Pickup excl. swap' AS section, 'CSP Picked' AS kpi, SUM(IFF((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive'))), n, 0)) AS total, SUM(IFF(((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive')))) AND g='ONT', n, 0)) AS ont, SUM(IFF(((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive')))) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 143 AS ord, '4 Pickup excl. swap' AS section, 'RA Picked' AS kpi, SUM(IFF(rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 144 AS ord, '4 Pickup excl. swap' AS section, 'Total Pickup' AS kpi, SUM(IFF((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive'))), n, 0)) AS total, SUM(IFF(((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive')))) AND g='ONT', n, 0)) AS ont, SUM(IFF(((rt='MOVEMENT' AND ps IN ('active','inactive') AND st='partner' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND ps IN ('active','inactive') AND st='wiom' AND NOT (cmt='customer_to_other' AND sw=TRUE)) OR (rt='MOVEMENT' AND mv='customer_to_customer' AND ((ps='inactive' AND st='active') OR (ps='active' AND st='inactive')))) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 145 AS ord, '5 Gross churn' AS section, 'Active device opening' AS kpi, SUM(IFF(rt='OPENING' AND st='active', n, 0)) AS total, SUM(IFF((rt='OPENING' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='OPENING' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 146 AS ord, '5 Gross churn' AS section, 'Active device closing' AS kpi, SUM(IFF(rt='CLOSING' AND st='active', n, 0)) AS total, SUM(IFF((rt='CLOSING' AND st='active') AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='CLOSING' AND st='active') AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 147 AS ord, '5 Gross churn' AS section, 'Non-swap receipts into active (helper K93)' AS kpi, SUM(IFF(rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer')), n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer'))) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND st='active' AND ((ps IN ('partner','wiom') AND cmt='other_to_customer' AND sw=FALSE) OR (ps='inactive' AND mv='customer_to_customer'))) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 148 AS ord, '5 Gross churn' AS section, 'Non-swap receipts to all customer states' AS kpi, SUM(IFF(rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE, n, 0)) AS total, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE) AND g='ONT', n, 0)) AS ont, SUM(IFF((rt='MOVEMENT' AND cmt='other_to_customer' AND sw=FALSE) AND g='Router', n, 0)) AS router FROM agg
    UNION ALL
    SELECT 900, '6 Movement buckets', mv, SUM(n), SUM(IFF(g='ONT',n,0)), SUM(IFF(g='Router',n,0))
    FROM agg WHERE rt='MOVEMENT' GROUP BY mv
    UNION ALL
    SELECT 950, '7 Closing balance by flag', st || ' - ' || fl, SUM(n), SUM(IFF(g='ONT',n,0)), SUM(IFF(g='Router',n,0))
    FROM agg WHERE rt='CLOSING' GROUP BY st, fl
)
SELECT section, kpi, total, ont, router FROM kpi ORDER BY ord, kpi;
