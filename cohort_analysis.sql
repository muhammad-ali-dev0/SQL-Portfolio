-- ============================================================
-- COHORT RETENTION ANALYSIS
-- Business Case: Measure how well the product retains customers
-- month-over-month. Critical for SaaS, e-commerce, and subscription
-- businesses. Answers: "Of users who joined in Month X, what % are
-- still active in Month X+N?"
--
-- Techniques Used:
--   - Cohort bucketing with DATE_FORMAT
--   - Self-referencing CTEs for period offsets
--   - PIVOT-style output using conditional aggregation
--   - Window functions for cumulative retention
--
-- Recommended Indexes:
--   CREATE INDEX idx_orders_customer_date ON orders(customer_id, order_date);
--   CREATE INDEX idx_customers_signup ON customers(signup_date);
--
-- Expected Runtime: ~200ms on 5M orders, 500K customers (with indexes)
-- ============================================================

-- STEP 1: Assign each customer to their acquisition cohort (month)
WITH cohort_base AS (
    SELECT
        customer_id,
        DATE_FORMAT(MIN(order_date), '%Y-%m') AS cohort_month,
        MIN(order_date)                        AS first_order_date
    FROM orders
    WHERE status = 'completed'
    GROUP BY customer_id
),

-- STEP 2: Get all subsequent order activity per customer
customer_activity AS (
    SELECT
        o.customer_id,
        DATE_FORMAT(o.order_date, '%Y-%m') AS activity_month,
        o.order_date,
        o.order_value
    FROM orders o
    WHERE o.status = 'completed'
),

-- STEP 3: Join activity back to cohort, calculate period offset
cohort_activity AS (
    SELECT
        cb.cohort_month,
        ca.customer_id,
        ca.activity_month,
        ca.order_value,
        -- Number of months since first purchase
        PERIOD_DIFF(
            EXTRACT(YEAR_MONTH FROM STR_TO_DATE(ca.activity_month, '%Y-%m')),
            EXTRACT(YEAR_MONTH FROM STR_TO_DATE(cb.cohort_month,   '%Y-%m'))
        ) AS period_number
    FROM cohort_base cb
    INNER JOIN customer_activity ca ON ca.customer_id = cb.customer_id
),

-- STEP 4: Count cohort sizes (Month 0 = all new customers in that cohort)
cohort_sizes AS (
    SELECT
        cohort_month,
        COUNT(DISTINCT customer_id) AS cohort_size
    FROM cohort_activity
    WHERE period_number = 0
    GROUP BY cohort_month
),

-- STEP 5: Count retained customers per cohort per period
retention_counts AS (
    SELECT
        cohort_month,
        period_number,
        COUNT(DISTINCT customer_id) AS retained_customers,
        ROUND(SUM(order_value), 2)  AS period_revenue
    FROM cohort_activity
    GROUP BY cohort_month, period_number
),

-- STEP 6: Merge with cohort sizes to calculate retention rate
retention_rates AS (
    SELECT
        rc.cohort_month,
        rc.period_number,
        cs.cohort_size,
        rc.retained_customers,
        rc.period_revenue,
        ROUND(100.0 * rc.retained_customers / cs.cohort_size, 2) AS retention_rate_pct,
        ROUND(rc.period_revenue / rc.retained_customers, 2)       AS avg_revenue_per_active_user
    FROM retention_counts rc
    INNER JOIN cohort_sizes cs ON cs.cohort_month = rc.cohort_month
)

-- ============================================================
-- OUTPUT A: Long-format retention table (for BI tools like Tableau/Looker)
-- ============================================================
SELECT
    cohort_month,
    period_number,
    cohort_size,
    retained_customers,
    retention_rate_pct,
    period_revenue,
    avg_revenue_per_active_user,
    -- Running cumulative revenue per cohort
    SUM(period_revenue) OVER (
        PARTITION BY cohort_month
        ORDER BY period_number
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS cumulative_cohort_revenue
FROM retention_rates
ORDER BY cohort_month, period_number;


-- ============================================================
-- OUTPUT B: Pivot table (Month 0 through Month 11 columns)
-- Best for: Executive reports, Google Sheets exports
-- ============================================================
SELECT
    cohort_month,
    cohort_size,
    MAX(CASE WHEN period_number = 0  THEN retention_rate_pct END) AS `Month 0`,
    MAX(CASE WHEN period_number = 1  THEN retention_rate_pct END) AS `Month 1`,
    MAX(CASE WHEN period_number = 2  THEN retention_rate_pct END) AS `Month 2`,
    MAX(CASE WHEN period_number = 3  THEN retention_rate_pct END) AS `Month 3`,
    MAX(CASE WHEN period_number = 4  THEN retention_rate_pct END) AS `Month 4`,
    MAX(CASE WHEN period_number = 5  THEN retention_rate_pct END) AS `Month 5`,
    MAX(CASE WHEN period_number = 6  THEN retention_rate_pct END) AS `Month 6`,
    MAX(CASE WHEN period_number = 7  THEN retention_rate_pct END) AS `Month 7`,
    MAX(CASE WHEN period_number = 8  THEN retention_rate_pct END) AS `Month 8`,
    MAX(CASE WHEN period_number = 9  THEN retention_rate_pct END) AS `Month 9`,
    MAX(CASE WHEN period_number = 10 THEN retention_rate_pct END) AS `Month 10`,
    MAX(CASE WHEN period_number = 11 THEN retention_rate_pct END) AS `Month 11`
FROM retention_rates
GROUP BY cohort_month, cohort_size
ORDER BY cohort_month;


-- ============================================================
-- OUTPUT C: Churn risk alert — cohorts declining faster than average
-- ============================================================
WITH avg_retention AS (
    SELECT
        period_number,
        AVG(retention_rate_pct) AS avg_rate
    FROM retention_rates
    GROUP BY period_number
)
SELECT
    rr.cohort_month,
    rr.period_number,
    rr.retention_rate_pct,
    ar.avg_rate                                                      AS benchmark_rate,
    ROUND(rr.retention_rate_pct - ar.avg_rate, 2)                   AS variance_from_avg,
    CASE
        WHEN rr.retention_rate_pct < ar.avg_rate * 0.8 THEN '🔴 High Risk'
        WHEN rr.retention_rate_pct < ar.avg_rate * 0.95 THEN '🟡 Watch'
        ELSE '🟢 On Track'
    END AS health_status
FROM retention_rates rr
INNER JOIN avg_retention ar ON ar.period_number = rr.period_number
WHERE rr.period_number BETWEEN 1 AND 6  -- Focus on early churn window
ORDER BY variance_from_avg ASC;
