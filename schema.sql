-- ============================================================
-- PORTFOLIO DEMO SCHEMA
-- Run this first to create all tables used across the portfolio queries.
-- Compatible with: MySQL 8.0+, MariaDB 10.5+, PostgreSQL 13+
-- ============================================================

-- ── Customers ──────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS customers (
    customer_id         INT           PRIMARY KEY AUTO_INCREMENT,
    email               VARCHAR(255)  NOT NULL UNIQUE,
    full_name           VARCHAR(255),
    acquisition_channel VARCHAR(100),   -- 'organic', 'paid_search', 'referral', 'social'
    signup_date         DATE          NOT NULL,
    region_id           INT,
    created_at          TIMESTAMP     DEFAULT CURRENT_TIMESTAMP
);

-- ── Regions ────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS regions (
    region_id    INT          PRIMARY KEY AUTO_INCREMENT,
    region_name  VARCHAR(100) NOT NULL,
    country      VARCHAR(100),
    timezone     VARCHAR(60)
);

-- ── Products ───────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS products (
    product_id              INT             PRIMARY KEY AUTO_INCREMENT,
    product_name            VARCHAR(255)    NOT NULL,
    sku                     VARCHAR(100)    NOT NULL UNIQUE,
    category_name           VARCHAR(100),
    unit_cost               DECIMAL(12, 4)  NOT NULL,
    unit_price              DECIMAL(12, 4)  NOT NULL,
    reorder_lead_time_days  INT             DEFAULT 7,
    min_order_quantity      INT             DEFAULT 1,
    holding_cost_pct        DECIMAL(5, 4)   DEFAULT 0.25,  -- 25% annually
    ordering_cost           DECIMAL(10, 2)  DEFAULT 50.00,
    is_active               TINYINT(1)      DEFAULT 1,
    created_at              TIMESTAMP       DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_products_category (category_name, is_active)
);

-- ── Orders ─────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS orders (
    order_id      INT             PRIMARY KEY AUTO_INCREMENT,
    customer_id   INT             NOT NULL,
    region_id     INT,
    order_date    DATETIME        NOT NULL,
    status        ENUM('pending','completed','cancelled','refunded') DEFAULT 'pending',
    order_value   DECIMAL(12, 2)  NOT NULL,
    created_at    TIMESTAMP       DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (customer_id) REFERENCES customers(customer_id),
    FOREIGN KEY (region_id)   REFERENCES regions(region_id),

    -- Critical indexes for portfolio query performance
    INDEX idx_orders_customer_date  (customer_id, order_date),
    INDEX idx_orders_status         (status),
    INDEX idx_orders_date_status    (order_date, status)
);

-- ── Order Items ────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS order_items (
    item_id      INT             PRIMARY KEY AUTO_INCREMENT,
    order_id     INT             NOT NULL,
    product_id   INT             NOT NULL,
    quantity     INT             NOT NULL,
    unit_price   DECIMAL(12, 4)  NOT NULL,
    unit_cost    DECIMAL(12, 4)  NOT NULL,
    discount_pct DECIMAL(5, 4)   DEFAULT 0.0000,
    FOREIGN KEY (order_id)   REFERENCES orders(order_id),
    FOREIGN KEY (product_id) REFERENCES products(product_id),

    INDEX idx_order_items_product (product_id, order_id),
    INDEX idx_order_items_order   (order_id)
);

-- ── Inventory (Current) ────────────────────────────────────
CREATE TABLE IF NOT EXISTS inventory_current (
    inventory_id      INT     PRIMARY KEY AUTO_INCREMENT,
    product_id        INT     NOT NULL UNIQUE,
    quantity_on_hand  INT     DEFAULT 0,
    quantity_on_order INT     DEFAULT 0,
    warehouse_location VARCHAR(50),
    last_updated      TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (product_id) REFERENCES products(product_id)
);

-- ── Inventory Transactions ─────────────────────────────────
CREATE TABLE IF NOT EXISTS inventory_transactions (
    transaction_id   INT             PRIMARY KEY AUTO_INCREMENT,
    product_id       INT             NOT NULL,
    transaction_type ENUM('purchase','sale','return','adjustment') NOT NULL,
    quantity         INT             NOT NULL,
    unit_cost        DECIMAL(12, 4),
    reference_id     INT,
    transaction_date DATE            NOT NULL,
    notes            VARCHAR(500),
    created_at       TIMESTAMP       DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (product_id) REFERENCES products(product_id),

    INDEX idx_inventory_product (product_id, transaction_date)
);

-- ============================================================
-- SAMPLE DATA — enough rows to validate all queries
-- ============================================================

INSERT INTO regions (region_name, country, timezone) VALUES
    ('North America', 'US', 'America/New_York'),
    ('Europe',        'UK', 'Europe/London'),
    ('Asia Pacific',  'SG', 'Asia/Singapore'),
    ('Latin America', 'BR', 'America/Sao_Paulo');

INSERT INTO customers (email, full_name, acquisition_channel, signup_date, region_id) VALUES
    ('alice@example.com',   'Alice Johnson',  'organic',     '2022-01-15', 1),
    ('bob@example.com',     'Bob Martinez',   'paid_search', '2022-03-10', 2),
    ('carol@example.com',   'Carol Smith',    'referral',    '2022-05-22', 1),
    ('david@example.com',   'David Brown',    'social',      '2023-01-08', 3),
    ('eve@example.com',     'Eve Wilson',     'organic',     '2023-07-14', 4),
    ('frank@example.com',   'Frank Lee',      'paid_search', '2023-09-01', 2);

INSERT INTO products (product_name, sku, category_name, unit_cost, unit_price, reorder_lead_time_days, ordering_cost, holding_cost_pct) VALUES
    ('Wireless Headphones', 'ELEC-001', 'Electronics', 45.00, 99.99,  10, 75.00, 0.25),
    ('Running Shoes',       'FTWR-001', 'Footwear',    30.00, 79.99,   7, 50.00, 0.22),
    ('Yoga Mat',            'SPRT-001', 'Sports',      12.00, 34.99,   5, 30.00, 0.20),
    ('Coffee Maker',        'HOME-001', 'Home',        55.00, 119.99, 14, 90.00, 0.28),
    ('Protein Powder',      'NUTR-001', 'Nutrition',   18.00, 49.99,   7, 40.00, 0.30);

-- (Extend with generated data using your preferred seeding tool or Faker library)
-- See README.md for instructions on generating 100K+ rows for realistic EXPLAIN output.
