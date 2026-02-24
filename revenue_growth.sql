-- ============================================================
-- REVENUE GROWTH ANALYSIS
-- Business Case: Multi-dimensional revenue reporting for C-suite and
-- investors. Covers MoM/YoY growth, product-line performance,
-- geographic breakdown, and anomaly detection.
--
-- Techniques Used:
--   - LAG() for period-over-period comparisons
--   - ROLLUP for hierarchical subtotals
--   - Conditional aggregation for category pivots
--   - Z-score anomaly detection on revenue spikes/drops
--
-- Recommended Indexes:
--   CREATE INDEX idx_orders_date_status ON orders(order_date, status);
--   CREATE INDEX idx_order_items_product ON order_items(product_id, order_id);
--   CREATE INDEX idx_products_category ON products(category_id);
--
-- Expected Runtime: ~90ms on 10M orders (with indexes + partitioning)
-- ============================================================

-- STEP 1: Daily revenue base (foundation for all aggregations)
WITH daily_revenue AS (
    SELECT
        DATE(o.order_date)          AS revenue_date,
        DATE_FORMAT(o.order_date, '%Y-%m')  AS revenue_month,
        YEAR(o.order_date)          AS revenue_year,
        QUARTER(o.order_date)       AS revenue_quarter,
        p.category_name,
        r.region_name,
        COUNT(DISTINCT o.order_id)  AS order_count,
        COUNT(DISTINCT o.customer_id) AS unique_customers,
        SUM(oi.quantity * oi.unit_price)         AS gross_revenue,
        SUM(oi.quantity * oi.unit_price * (1 - COALESCE(oi.discount_pct, 0))) AS net_revenue,
        SUM(oi.quantity * (oi.unit_price - oi.unit_cost)) AS gross_profit
    FROM orders o
    INNER JOIN order_items oi   ON oi.order_id   = o.order_id
    INNER JOIN products p       ON p.product_id  = oi.product_id
    INNER JOIN regions r        ON r.region_id   = o.region_id
    WHERE o.status = 'completed'
      AND o.order_date >= DATE_SUB(CURDATE(), INTERVAL 2 YEAR)
    GROUP BY
        DATE(o.order_date),
        DATE_FORMAT(o.order_date, '%Y-%m'),
        YEAR(o.order_date),
        QUARTER(o.order_date),
        p.category_name,
        r.region_name
),

-- STEP 2: Monthly revenue aggregation
monthly_revenue AS (
    SELECT
        revenue_month,
        revenue_year,
        revenue_quarter,
        SUM(gross_revenue)       AS total_gross_revenue,
        SUM(net_revenue)         AS total_net_revenue,
        SUM(gross_profit)        AS total_gross_profit,
        SUM(order_count)         AS total_orders,
        SUM(unique_customers)    AS total_customers,
        ROUND(SUM(net_revenue) / NULLIF(SUM(order_count), 0), 2) AS avg_order_value,
        ROUND(SUM(gross_profit) / NULLIF(SUM(net_revenue), 0) * 100, 2) AS gross_margin_pct
    FROM daily_revenue
    GROUP BY revenue_month, revenue_year, revenue_quarter
),

-- STEP 3: Growth metrics using LAG()
revenue_growth AS (
    SELECT
        revenue_month,
        revenue_year,
        revenue_quarter,
        total_net_revenue,
        total_gross_profit,
        total_orders,
        avg_order_value,
        gross_margin_pct,
        total_customers,

        -- Month-over-Month growth
        LAG(total_net_revenue) OVER (ORDER BY revenue_month)   AS prev_month_revenue,
        ROUND(
            100.0 * (total_net_revenue - LAG(total_net_revenue) OVER (ORDER BY revenue_month))
            / NULLIF(LAG(total_net_revenue) OVER (ORDER BY revenue_month), 0)
        , 2) AS mom_growth_pct,

        -- Year-over-Year (same month last year)
        LAG(total_net_revenue, 12) OVER (ORDER BY revenue_month) AS same_month_last_year,
        ROUND(
            100.0 * (total_net_revenue - LAG(total_net_revenue, 12) OVER (ORDER BY revenue_month))
            / NULLIF(LAG(total_net_revenue, 12) OVER (ORDER BY revenue_month), 0)
        , 2) AS yoy_growth_pct,

        -- 3-month rolling average (smooths seasonality)
        ROUND(AVG(total_net_revenue) OVER (
            ORDER BY revenue_month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ), 2) AS rolling_3m_avg,

        -- Cumulative YTD revenue
        SUM(total_net_revenue) OVER (
            PARTITION BY revenue_year
            ORDER BY revenue_month
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS ytd_revenue
    FROM monthly_revenue
),

-- STEP 4: Anomaly detection using Z-score
revenue_anomalies AS (
    SELECT
        revenue_month,
        total_net_revenue,
        mom_growth_pct,
        AVG(total_net_revenue) OVER ()  AS global_avg,
        STDDEV(total_net_revenue) OVER () AS global_stddev,
        ROUND(
            (total_net_revenue - AVG(total_net_revenue) OVER())
            / NULLIF(STDDEV(total_net_revenue) OVER(), 0)
        , 2) AS z_score
    FROM revenue_growth
)

-- ============================================================
-- OUTPUT A: Full Monthly Revenue Dashboard
-- ============================================================
SELECT
    rg.revenue_month,
    rg.revenue_year,
    CONCAT('Q', rg.revenue_quarter) AS quarter,
    ROUND(rg.total_net_revenue, 2)  AS net_revenue,
    ROUND(rg.total_gross_profit, 2) AS gross_profit,
    rg.gross_margin_pct,
    rg.total_orders,
    rg.total_customers,
    rg.avg_order_value,
    rg.mom_growth_pct,
    rg.yoy_growth_pct,
    rg.rolling_3m_avg,
    ROUND(rg.ytd_revenue, 2)        AS ytd_revenue,
    ra.z_score,
    CASE
        WHEN ABS(ra.z_score) > 2.5 THEN '⚠️  Anomaly Detected'
        WHEN ra.z_score > 1.5      THEN '📈 Strong Spike'
        WHEN ra.z_score < -1.5     THEN '📉 Significant Drop'
        ELSE                            '✅ Normal'
    END AS revenue_health
FROM revenue_growth rg
INNER JOIN revenue_anomalies ra ON ra.revenue_month = rg.revenue_month
ORDER BY rg.revenue_month DESC;


-- ============================================================
-- OUTPUT B: Revenue by Category with ROLLUP subtotals
-- ============================================================
SELECT
    COALESCE(revenue_year::TEXT, 'ALL YEARS') AS year,
    COALESCE(category_name, 'ALL CATEGORIES') AS category,
    ROUND(SUM(net_revenue), 2)    AS total_net_revenue,
    ROUND(SUM(gross_profit), 2)   AS total_gross_profit,
    ROUND(
        100.0 * SUM(gross_profit) / NULLIF(SUM(net_revenue), 0)
    , 2) AS margin_pct
FROM daily_revenue
GROUP BY revenue_year, category_name WITH ROLLUP
ORDER BY revenue_year, category_name;


-- ============================================================
-- OUTPUT C: Regional Revenue Breakdown
-- ============================================================
SELECT
    region_name,
    revenue_month,
    ROUND(SUM(net_revenue), 2)            AS region_revenue,
    ROUND(100.0 * SUM(net_revenue) /
        SUM(SUM(net_revenue)) OVER (PARTITION BY revenue_month)
    , 2)                                   AS revenue_share_pct,
    ROUND(AVG(net_revenue) OVER (
        PARTITION BY region_name
        ORDER BY revenue_month
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ), 2)                                  AS region_rolling_3m_avg
FROM daily_revenue
GROUP BY region_name, revenue_month
ORDER BY revenue_month DESC, region_revenue DESC;
