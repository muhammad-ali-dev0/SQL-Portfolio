# 📊 Advanced SQL Portfolio — Enterprise Analytics

> Production-grade SQL for business intelligence, financial reporting, and operations.
> Demonstrates query optimization, index strategy, and real-world business problem-solving.

---

## 🗂️ Project Structure

```
sql-portfolio/
├── schema/
│   └── schema.sql              # Full database schema + sample data
├── queries/
│   ├── customer_lifetime_value.sql   # CLV, RFM segmentation, churn prediction
│   ├── cohort_analysis.sql           # Retention rates, cohort pivot tables
│   ├── revenue_growth.sql            # MoM/YoY growth, anomaly detection
│   └── inventory_optimization.sql    # EOQ, reorder points, shrinkage analysis
└── docs/
    └── index_strategy.sql      # Index design, EXPLAIN guide, optimization patterns
```

---

## 📁 Business Case Files

### 1. `customer_lifetime_value.sql`
**Business Problem:** Marketing teams need to know which customers are worth acquiring and retaining.

**What It Does:**
- Calculates predicted 12-month CLV per customer using purchase frequency × AOV
- RFM scoring (Recency, Frequency, Monetary) using `NTILE()` window functions
- Segments customers into: Champions → Loyal → Potential Loyalists → At Risk → Churned
- Outputs recommended CRM actions per segment
- Supporting view for channel-level CLV comparisons

**Key Techniques:**
- 5 chained CTEs for step-by-step data transformation
- `NTILE()`, `SUM() OVER()` window functions
- Margin-adjusted CLV formula

---

### 2. `cohort_analysis.sql`
**Business Problem:** Product teams need to measure whether users stick around after their first purchase.

**What It Does:**
- Groups customers into acquisition cohorts (by first purchase month)
- Calculates month-over-month retention rate for each cohort
- Outputs both long-format (for Looker/Tableau) and pivot-format (for Excel/Google Sheets)
- Churn risk alerts using variance from benchmark

**Key Techniques:**
- `PERIOD_DIFF()` for cohort period offsets
- Conditional aggregation for pivot table output
- `LAG()` and benchmark comparison for anomaly flagging

---

### 3. `revenue_growth.sql`
**Business Problem:** Finance and executives need multi-dimensional revenue visibility.

**What It Does:**
- Month-over-Month and Year-over-Year growth using `LAG()`
- 3-month rolling averages to smooth seasonality
- YTD cumulative revenue per year
- Z-score statistical anomaly detection for revenue spikes/drops
- `ROLLUP` for hierarchical category subtotals
- Regional market share breakdowns

**Key Techniques:**
- `LAG(n)` for same-month-last-year comparison
- `ROLLUP` operator for subtotals
- Z-score normalization using `STDDEV()` window function

---

### 4. `inventory_optimization.sql`
**Business Problem:** Operations teams waste capital on overstock and lose sales to stockouts.

**What It Does:**
- ABC analysis (Pareto/80-20 rule on revenue contribution)
- Calculates Economic Order Quantity (EOQ) per SKU
- Dynamic safety stock using statistical demand variability
- Reorder point calculation with supplier lead times
- Shrinkage analysis (expected vs. actual inventory variance)
- Stock health classification: Healthy / Low / Reorder Now / Overstock / Dead Stock

**Key Techniques:**
- EOQ formula implementation in SQL
- `SQRT()`, `STDDEV()` for statistical safety stock
- Multi-output queries (health report + shrinkage report)

---

## ⚡ Query Optimization Highlights

| Pattern | Example |
|---|---|
| Composite indexes (ESR rule) | `(customer_id, order_date)` |
| Covering indexes | `(customer_id, order_date, order_value)` |
| Partial indexes | `WHERE status = 'completed'` |
| Avoid functions on indexed cols | `BETWEEN` vs `YEAR()` |
| Pre-filter with CTEs | Filter before JOINs |
| NULLIF over CASE | Division safety |

See `docs/index_strategy.sql` for the full optimization guide including how to capture EXPLAIN plans.

---

## 🗄️ How to Run

```bash
# 1. Set up schema
mysql -u root -p your_database < schema/schema.sql

# 2. Run any query
mysql -u root -p your_database < queries/customer_lifetime_value.sql

# 3. Check execution plan (MySQL)
mysql -u root -p your_database -e "EXPLAIN FORMAT=JSON $(cat queries/cohort_analysis.sql)"
```

---

## 📸 Execution Plans

To generate EXPLAIN screenshots for your own data:

1. Load the schema and seed with 100K+ rows (use [Faker](https://fakerjs.dev/) or [Mockaroo](https://mockaroo.com/))
2. Open **MySQL Workbench** → Run query → Click **"Explain"** tab → Screenshot the visual plan
3. Confirm indexes are being used: look for `type: ref` (not `ALL`) and your index name in `key:`

---

## 🛠️ Tech Stack

- **SQL Dialect:** MySQL 8.0+ / MariaDB 10.5+ (minor adjustments for PostgreSQL noted inline)
- **Compatible BI Tools:** Tableau, Looker, Power BI, Metabase, Google Data Studio
- **Schema Design:** 3NF normalized, production-ready

---

## 👋 About

This portfolio demonstrates enterprise-level SQL for analytics engineering and data consulting engagements. Each query solves a real business problem with documented optimization strategies and index design.

**Available for:** Data analytics consulting, SQL optimization audits, BI implementation, data warehouse projects.

📬 Connect on [LinkedIn](https://linkedin.com) | 💼 Hire on [Upwork](https://upwork.com)
