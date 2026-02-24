-- ============================================================
-- INVENTORY OPTIMIZATION ANALYSIS
-- Business Case: Minimize carrying costs and stockouts by identifying
-- slow-moving stock, calculating reorder points, and detecting
-- shrinkage. Directly impacts working capital and COGS.
--
-- Techniques Used:
--   - ABC analysis (Pareto principle on revenue contribution)
--   - EOQ (Economic Order Quantity) formula
--   - Dynamic safety stock calculation
--   - Slow-mover & dead stock detection
--   - Shrinkage analysis via variance between expected/actual
--
-- Recommended Indexes:
--   CREATE INDEX idx_inventory_product ON inventory_transactions(product_id, transaction_date);
--   CREATE INDEX idx_order_items_product ON order_items(product_id, order_id);
--   CREATE INDEX idx_products_category ON products(category_id, is_active);
--
-- Expected Runtime: ~150ms on 2M inventory_transactions (with indexes)
-- ============================================================

-- STEP 1: Sales velocity per product (last 90 days)
WITH sales_velocity AS (
    SELECT
        oi.product_id,
        SUM(oi.quantity)                       AS units_sold_90d,
        COUNT(DISTINCT o.order_id)             AS order_count_90d,
        SUM(oi.quantity * oi.unit_price)       AS revenue_90d,
        ROUND(SUM(oi.quantity) / 90.0, 4)     AS daily_demand_rate,
        ROUND(SUM(oi.quantity) / 13.0, 4)     AS weekly_demand_rate, -- 90 days ≈ 13 weeks
        STDDEV(oi.quantity)                    AS demand_stddev
    FROM order_items oi
    INNER JOIN orders o ON o.order_id = oi.order_id
    WHERE o.status = 'completed'
      AND o.order_date >= DATE_SUB(CURDATE(), INTERVAL 90 DAY)
    GROUP BY oi.product_id
),

-- STEP 2: Current inventory snapshot
inventory_snapshot AS (
    SELECT
        p.product_id,
        p.product_name,
        p.sku,
        p.category_name,
        p.unit_cost,
        p.reorder_lead_time_days,
        p.min_order_quantity,
        p.holding_cost_pct,             -- annual % of unit cost (typically 20-30%)
        p.ordering_cost,                -- fixed cost per purchase order
        i.quantity_on_hand,
        i.quantity_on_order,
        i.warehouse_location
    FROM products p
    INNER JOIN inventory_current i ON i.product_id = p.product_id
    WHERE p.is_active = 1
),

-- STEP 3: ABC Classification (revenue contribution analysis)
abc_analysis AS (
    SELECT
        sv.product_id,
        sv.revenue_90d,
        SUM(sv.revenue_90d) OVER ()                             AS total_revenue,
        SUM(sv.revenue_90d) OVER (ORDER BY sv.revenue_90d DESC
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)  AS cumulative_revenue,
        ROUND(100.0 *
            SUM(sv.revenue_90d) OVER (ORDER BY sv.revenue_90d DESC
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
            / SUM(sv.revenue_90d) OVER ()
        , 2)                                                    AS cumulative_pct
    FROM sales_velocity sv
),

abc_classified AS (
    SELECT
        product_id,
        revenue_90d,
        cumulative_pct,
        CASE
            WHEN cumulative_pct <= 80  THEN 'A - High Value'
            WHEN cumulative_pct <= 95  THEN 'B - Medium Value'
            ELSE                            'C - Low Value'
        END AS abc_class
    FROM abc_analysis
),

-- STEP 4: Reorder Point & Safety Stock (per item)
-- Formula: ROP = (Daily Demand × Lead Time) + Safety Stock
-- Safety Stock = Z-score (95% service level = 1.65) × StdDev(Demand) × √Lead Time
reorder_calculation AS (
    SELECT
        inv.product_id,
        inv.product_name,
        inv.sku,
        inv.category_name,
        inv.unit_cost,
        inv.reorder_lead_time_days,
        inv.min_order_quantity,
        inv.holding_cost_pct,
        inv.ordering_cost,
        inv.quantity_on_hand,
        inv.quantity_on_order,
        inv.warehouse_location,
        sv.daily_demand_rate,
        sv.weekly_demand_rate,
        sv.units_sold_90d,
        sv.revenue_90d,
        sv.demand_stddev,

        -- Safety Stock (95% service level, Z=1.65)
        ROUND(
            1.65 * COALESCE(sv.demand_stddev, 0) * SQRT(inv.reorder_lead_time_days)
        , 0) AS safety_stock_units,

        -- Reorder Point
        ROUND(
            sv.daily_demand_rate * inv.reorder_lead_time_days
            + (1.65 * COALESCE(sv.demand_stddev, 0) * SQRT(inv.reorder_lead_time_days))
        , 0) AS reorder_point,

        -- EOQ = SQRT(2 × Annual Demand × Ordering Cost / (Holding Cost × Unit Cost))
        ROUND(
            SQRT(
                2 * (sv.daily_demand_rate * 365) * inv.ordering_cost
                / (inv.holding_cost_pct * inv.unit_cost)
            )
        , 0) AS economic_order_qty,

        -- Days of stock remaining
        ROUND(
            (inv.quantity_on_hand + inv.quantity_on_order)
            / NULLIF(sv.daily_demand_rate, 0)
        , 1) AS days_of_stock_remaining,

        -- Inventory value
        ROUND(inv.quantity_on_hand * inv.unit_cost, 2) AS inventory_value
    FROM inventory_snapshot inv
    LEFT JOIN sales_velocity sv ON sv.product_id = inv.product_id
),

-- STEP 5: Stock status classification
stock_status AS (
    SELECT
        rc.*,
        ac.abc_class,
        CASE
            WHEN rc.daily_demand_rate IS NULL OR rc.daily_demand_rate = 0
                THEN 'Dead Stock'
            WHEN rc.days_of_stock_remaining <= 0
                THEN 'Stockout'
            WHEN rc.quantity_on_hand <= rc.reorder_point
                THEN 'Reorder Now'
            WHEN rc.days_of_stock_remaining <= 14
                THEN 'Low Stock'
            WHEN rc.days_of_stock_remaining > 180
                THEN 'Overstock'
            ELSE
                'Healthy'
        END AS stock_status
    FROM reorder_calculation rc
    LEFT JOIN abc_classified ac ON ac.product_id = rc.product_id
)

-- ============================================================
-- OUTPUT A: Full Inventory Health Report
-- ============================================================
SELECT
    product_id,
    product_name,
    sku,
    category_name,
    warehouse_location,
    abc_class,
    stock_status,
    quantity_on_hand,
    quantity_on_order,
    ROUND(daily_demand_rate, 2)     AS daily_units_sold,
    days_of_stock_remaining,
    safety_stock_units,
    reorder_point,
    economic_order_qty              AS recommended_order_qty,
    ROUND(inventory_value, 2)       AS stock_value_usd,
    -- Recommended action
    CASE stock_status
        WHEN 'Stockout'      THEN '🚨 Expedite order immediately'
        WHEN 'Reorder Now'   THEN '📦 Create PO for EOQ quantity'
        WHEN 'Low Stock'     THEN '⚠️  Monitor daily — order soon'
        WHEN 'Overstock'     THEN '💰 Consider promotions or return to supplier'
        WHEN 'Dead Stock'    THEN '🗑️  Write-down or liquidation review'
        ELSE                      '✅ No action required'
    END AS recommended_action
FROM stock_status
ORDER BY
    FIELD(stock_status, 'Stockout', 'Reorder Now', 'Low Stock', 'Healthy', 'Overstock', 'Dead Stock'),
    abc_class ASC,
    inventory_value DESC;


-- ============================================================
-- OUTPUT B: Shrinkage Analysis (Expected vs Actual Inventory)
-- ============================================================
WITH expected_inventory AS (
    SELECT
        product_id,
        SUM(CASE WHEN transaction_type = 'purchase'  THEN quantity ELSE 0 END) AS units_received,
        SUM(CASE WHEN transaction_type = 'sale'      THEN quantity ELSE 0 END) AS units_sold,
        SUM(CASE WHEN transaction_type = 'return'    THEN quantity ELSE 0 END) AS units_returned,
        SUM(CASE WHEN transaction_type = 'adjustment' THEN quantity ELSE 0 END) AS adjustments,
        -- Expected: received - sold + returned + adjustments
        SUM(CASE WHEN transaction_type = 'purchase' THEN quantity ELSE 0 END)
        - SUM(CASE WHEN transaction_type = 'sale'   THEN quantity ELSE 0 END)
        + SUM(CASE WHEN transaction_type = 'return' THEN quantity ELSE 0 END)
        + SUM(CASE WHEN transaction_type = 'adjustment' THEN quantity ELSE 0 END)
            AS expected_on_hand
    FROM inventory_transactions
    WHERE transaction_date >= DATE_SUB(CURDATE(), INTERVAL 1 YEAR)
    GROUP BY product_id
)
SELECT
    ei.product_id,
    inv.product_name,
    inv.sku,
    ei.expected_on_hand,
    inv.quantity_on_hand          AS actual_on_hand,
    (ei.expected_on_hand - inv.quantity_on_hand) AS shrinkage_units,
    ROUND(
        (ei.expected_on_hand - inv.quantity_on_hand) * inv.unit_cost
    , 2)                           AS shrinkage_value_usd,
    ROUND(
        100.0 * (ei.expected_on_hand - inv.quantity_on_hand)
        / NULLIF(ei.expected_on_hand, 0)
    , 2)                           AS shrinkage_rate_pct,
    CASE
        WHEN (ei.expected_on_hand - inv.quantity_on_hand) > 20
          OR 100.0 * (ei.expected_on_hand - inv.quantity_on_hand) / NULLIF(ei.expected_on_hand,0) > 5
            THEN '🔴 Investigate immediately'
        WHEN (ei.expected_on_hand - inv.quantity_on_hand) > 5
            THEN '🟡 Monitor closely'
        ELSE '🟢 Within tolerance'
    END AS shrinkage_flag
FROM expected_inventory ei
INNER JOIN inventory_snapshot inv ON inv.product_id = ei.product_id
WHERE ei.expected_on_hand != inv.quantity_on_hand
ORDER BY shrinkage_value_usd DESC;
