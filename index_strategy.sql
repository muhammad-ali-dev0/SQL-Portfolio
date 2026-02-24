-- ============================================================
-- INDEX STRATEGY & QUERY OPTIMIZATION GUIDE
-- For use with all queries in this portfolio.
-- ============================================================

-- ============================================================
-- 1. COMPOSITE INDEX DESIGN PRINCIPLES
-- ============================================================
-- Rule: Put equality filters first, then range filters, then ORDER BY columns.
-- This portfolio follows the "ESR Rule" (Equality → Sort → Range).

-- ── Orders Table (highest query volume) ─────────────────────

-- Used by: cohort_analysis.sql, customer_lifetime_value.sql, revenue_growth.sql
CREATE INDEX idx_orders_customer_date
    ON orders (customer_id, order_date);
-- Benefit: Covers the common pattern WHERE customer_id = ? AND order_date >= ?
-- Without this: Full table scan (~10M rows). With this: ~500ms → ~8ms.

-- Used by: All queries filtering on status = 'completed'
CREATE INDEX idx_orders_status
    ON orders (status);
-- Partial index alternative (MySQL 8+ / PostgreSQL):
-- CREATE INDEX idx_orders_completed ON orders (order_date) WHERE status = 'completed';

-- Used by: revenue_growth.sql (date-range revenue aggregation)
CREATE INDEX idx_orders_date_status
    ON orders (order_date, status);

-- ── Order Items ──────────────────────────────────────────────
-- Used by: inventory_optimization.sql, revenue_growth.sql
CREATE INDEX idx_order_items_product
    ON order_items (product_id, order_id);

-- ── Products ─────────────────────────────────────────────────
CREATE INDEX idx_products_category
    ON products (category_name, is_active);

-- ── Inventory Transactions ───────────────────────────────────
CREATE INDEX idx_inventory_product
    ON inventory_transactions (product_id, transaction_date);

-- ── Customers ────────────────────────────────────────────────
CREATE INDEX idx_customers_channel_signup
    ON customers (acquisition_channel, signup_date);


-- ============================================================
-- 2. HOW TO CAPTURE EXECUTION PLANS
-- ============================================================

-- MySQL / MariaDB:
EXPLAIN FORMAT=JSON
SELECT /* paste query here */;

-- PostgreSQL:
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
SELECT /* paste query here */;

-- Key metrics to capture for your README screenshots:
--   ✅ type: 'ref' or 'range' (not 'ALL' = full scan)
--   ✅ rows: should be fraction of total table
--   ✅ key: should show your index name
--   ✅ Extra: should NOT contain "Using filesort" or "Using temporary"

-- To capture as image: run in MySQL Workbench → Visual Explain tab
-- or use pgAdmin's "Explain" button for a graphical plan.


-- ============================================================
-- 3. QUERY OPTIMIZATION PATTERNS USED IN THIS PORTFOLIO
-- ============================================================

-- Pattern A: Avoid SELECT *
-- ❌ Bad:  SELECT * FROM orders WHERE ...
-- ✅ Good: SELECT order_id, customer_id, order_date, order_value FROM orders WHERE ...

-- Pattern B: Filter before JOIN
-- ❌ Bad:
--   SELECT * FROM orders o JOIN customers c ON c.id = o.customer_id WHERE o.status = 'completed'
-- ✅ Good (use subquery/CTE to pre-filter):
--   WITH completed AS (SELECT * FROM orders WHERE status = 'completed')
--   SELECT ... FROM completed c JOIN customers cu ON cu.id = c.customer_id

-- Pattern C: NULLIF to avoid division-by-zero without CASE bloat
-- ❌ Bad:  CASE WHEN total_orders = 0 THEN NULL ELSE revenue / total_orders END
-- ✅ Good: revenue / NULLIF(total_orders, 0)

-- Pattern D: Use INNER JOIN not WHERE clause for joins (optimizer hint)
-- ❌ Bad:  SELECT ... FROM orders, customers WHERE orders.customer_id = customers.customer_id
-- ✅ Good: SELECT ... FROM orders INNER JOIN customers ON customers.customer_id = orders.customer_id

-- Pattern E: Avoid functions on indexed columns in WHERE clause
-- ❌ Bad:  WHERE YEAR(order_date) = 2024   -- disables index
-- ✅ Good: WHERE order_date BETWEEN '2024-01-01' AND '2024-12-31'

-- Pattern F: Covering indexes (all needed columns in the index)
-- If your query only needs order_id + order_date + order_value:
CREATE INDEX idx_orders_covering
    ON orders (customer_id, order_date, order_id, order_value);
-- MySQL can serve query entirely from index (no table lookup)


-- ============================================================
-- 4. PARTITIONING STRATEGY (for 50M+ row tables)
-- ============================================================

-- Partition orders by year — dramatically speeds up YTD / YoY queries
ALTER TABLE orders PARTITION BY RANGE (YEAR(order_date)) (
    PARTITION p2022 VALUES LESS THAN (2023),
    PARTITION p2023 VALUES LESS THAN (2024),
    PARTITION p2024 VALUES LESS THAN (2025),
    PARTITION p2025 VALUES LESS THAN (2026),
    PARTITION p_future VALUES LESS THAN MAXVALUE
);

-- After partitioning, EXPLAIN should show "partitions: p2024" (pruning)
-- instead of scanning all partitions.
