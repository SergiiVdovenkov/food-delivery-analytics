/* ============================================================
   Final project «YizhaPoruch» — food delivery analytics
   File:     03_key_questions.sql
   Dialect:  BigQuery (Google Cloud, sandbox)
   Dataset:  n8nintegration-490416.yizha_poruch (location: EU)
   Author:   Sergii Vdovenkov
   Conventions:
     - raw tables = CSV files as delivered (data/raw/), never changed
     - 01_load.sql           = load + row counts + column types (2.1); ER diagram: docs/er_diagram.png (2.2)
     - 02_quality_checks.sql = quality checks + cleaning, orders_clean (2.3–2.4)
     - 03_key_questions.sql  = answers to the key questions (2.5–2.20)   ← this file
     - every query starts with the CTE orders_clean from 2.4 (rule of the task)
     - every step: question → query → Result → Decision
     - Parts B–E = parts Б–Ґ of the task (B aggregations, C joins, D window functions, E answers);
       appendix: VIEW orders_clean / customers_clean as the data source for Tableau (checklist)
     - revenue metrics (GMV, AOV, platform revenue) = delivered orders only
   ============================================================ */


-- ============ Part B. Aggregations (GROUP BY, HAVING) ============

-- Task 2.5. KPI by year (2024 vs 2025) — how much did the business grow?
-- Question: orders, delivered, cancel rate, GMV, AOV, platform revenue, active customers per year + growth %
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
kpi AS (
  SELECT
    EXTRACT(YEAR FROM order_date)                                        AS year,
    COUNT(*)                                                             AS orders_all,
    COUNTIF(status = 'delivered')                                        AS orders_delivered,
    ROUND(AVG(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) * 100, 1) AS cancel_rate_pct,
    CAST(SUM(IF(status = 'delivered', total_uah, 0)) AS INT64)           AS gmv_uah,
    ROUND(SUM(IF(status = 'delivered', total_uah, 0))
          / COUNTIF(status = 'delivered'), 1)                            AS aov_uah,
    CAST(ROUND(SUM(platform_revenue)) AS INT64)                          AS platform_revenue_uah,
    COUNT(DISTINCT customer_id)                                          AS active_customers
  FROM orders_clean
  GROUP BY year
)
SELECT
  *,
  ROUND((orders_all       / LAG(orders_all)       OVER (ORDER BY year) - 1) * 100, 1) AS orders_growth_pct,
  ROUND((gmv_uah          / LAG(gmv_uah)          OVER (ORDER BY year) - 1) * 100, 1) AS gmv_growth_pct,
  ROUND((platform_revenue_uah / LAG(platform_revenue_uah) OVER (ORDER BY year) - 1) * 100, 1) AS revenue_growth_pct,
  ROUND((active_customers / LAG(active_customers) OVER (ORDER BY year) - 1) * 100, 1) AS customers_growth_pct
FROM kpi
ORDER BY year;
-- Result:   2024: 21 111 orders · 20 187 delivered · cancel rate 4.4 % · GMV 12 121 478 UAH · AOV 600.5 · platform revenue 2 564 600 UAH · 3 229 active customers.
--           2025: 33 827 · 32 507 · 3.9 % · GMV 19 493 195 · AOV 599.7 · revenue 4 127 731 · 4 538 customers.
--           Growth 2025 vs 2024: orders +60.2 % · GMV +60.8 % · platform revenue +61.0 % · active customers +40.5 %.
-- Decision: the business grew by about 60 % in a year; AOV is flat (600.5 → 599.7) and cancel rate fell (4.4 → 3.9 %),
--           so growth comes from volume, not from a higher check. Orders grow faster than customers (+60 % vs +40 %) → each customer orders more often.


-- Task 2.6. Dynamics by month (key question 1)
-- Question: same metrics as 2.5, by month; in which months are there the most and the fewest orders?
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
kpi_month AS (
  SELECT
    DATE_TRUNC(order_date, MONTH)                                        AS month,
    COUNT(*)                                                             AS orders_all,
    COUNTIF(status = 'delivered')                                        AS orders_delivered,
    ROUND(AVG(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) * 100, 1) AS cancel_rate_pct,
    CAST(SUM(IF(status = 'delivered', total_uah, 0)) AS INT64)           AS gmv_uah,
    ROUND(SUM(IF(status = 'delivered', total_uah, 0))
          / COUNTIF(status = 'delivered'), 1)                            AS aov_uah,
    CAST(ROUND(SUM(platform_revenue)) AS INT64)                          AS platform_revenue_uah,
    COUNT(DISTINCT customer_id)                                          AS active_customers
  FROM orders_clean
  GROUP BY month
)
SELECT *
FROM kpi_month
ORDER BY month;
-- Result:   24 months; monthly orders sum to the 2.5 totals (2024: 21 111, 2025: 33 827). Peak: Dec 2025 = 4 069 orders (GMV 2 340 315 UAH);
--           lowest: Jan 2024 = 1 292 (GMV 722 870). Each year peaks in December (Dec 2024 = 2 875; Dec 2025 = 4 069, +41.5 % vs Dec 2024).
--           2025 lowest: Jul = 2 285 (−19.0 % vs Jan 2025 = 2 822). AOV by month stays in 584–624 UAH; cancel rate 3.2–6.4 %.
-- Decision: strong seasonality — orders rise from September and peak in December, then fall in spring–summer 2025 (Jan → Jul).
--           Dec 2025 is 3.1× Jan 2024 (4 069 / 1 292). The check is stable, so monthly changes come from volume, not from price.


-- Task 2.7. Cities and cuisines (key question 2)
-- Question: GMV, platform revenue and average order value (a) by city, with orders per 1 000 residents;
--           (b) by cuisine, only cuisines with more than 1 000 delivered orders (HAVING)
-- Note: orders per 1 000 residents = delivered orders 2024–2025 / (population_k × 1000) × 1000

-- Step 1 (a). By city
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
city_kpi AS (
  SELECT
    city,
    COUNTIF(status = 'delivered')                                        AS orders_delivered,
    CAST(SUM(IF(status = 'delivered', total_uah, 0)) AS INT64)           AS gmv_uah,
    CAST(ROUND(SUM(platform_revenue)) AS INT64)                          AS platform_revenue_uah,
    ROUND(SUM(IF(status = 'delivered', total_uah, 0))
          / COUNTIF(status = 'delivered'), 1)                            AS aov_uah
  FROM orders_clean
  GROUP BY city
)
SELECT
  k.city,
  k.orders_delivered,
  k.gmv_uah,
  k.platform_revenue_uah,
  k.aov_uah,
  c.population_k,
  ROUND(k.orders_delivered / (c.population_k * 1000) * 1000, 1)          AS orders_per_1000_residents
FROM city_kpi AS k
JOIN `n8nintegration-490416.yizha_poruch.cities` AS c
  ON c.city = k.city
ORDER BY k.gmv_uah DESC;
-- Result:   5 cities; delivered 52 694 = 2.4, GMV 31 614 673 = 2.4, platform revenue 6 692 331 = 2.4. Kyiv: GMV 12 750 123 UAH (40.3 % of total), 21 670 orders, AOV 588.4.
--           Orders per 1 000 residents: Lviv 13.5 (9 730 / 720) · Odesa 7.9 · Kyiv 7.3 (21 670 / 2 950) · Dnipro 6.5 · Kharkiv 5.1 (7 104 / 1 400).
--           AOV: Dnipro 655.9 (highest) · Lviv 562.0 (lowest).
-- Decision: Kyiv is the biggest city by GMV, but Lviv is the most active relative to its size (13.5 vs 7.3 in Kyiv, 1.8×); Kharkiv is the lowest (5.1).

-- Step 2 (b). By cuisine (> 1 000 delivered orders)
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
cuisine_kpi AS (
  SELECT
    cuisine,
    COUNTIF(status = 'delivered')                                        AS orders_delivered,
    CAST(SUM(IF(status = 'delivered', total_uah, 0)) AS INT64)           AS gmv_uah,
    CAST(ROUND(SUM(platform_revenue)) AS INT64)                          AS platform_revenue_uah,
    ROUND(SUM(IF(status = 'delivered', total_uah, 0))
          / COUNTIF(status = 'delivered'), 1)                            AS aov_uah
  FROM orders_clean
  GROUP BY cuisine
  HAVING COUNTIF(status = 'delivered') > 1000
)
SELECT *
FROM cuisine_kpi
ORDER BY gmv_uah DESC;
-- Result:   all 9 cuisines have > 1 000 delivered orders (smallest: Coffee 1 476), so HAVING removed none; sums = 2.4 (52 694 orders · GMV 31 614 673 · revenue 6 692 331).
--           GMV: Sushi 7 683 889 (9 525 orders, AOV 806.7) · Pizza 7 264 610 (11 925 orders, AOV 609.2) · Asian 3 469 498 · Burgers 3 337 483 · Ukrainian 3 169 469 · Healthy 2 352 002 · Georgian 2 038 346 · Desserts 1 834 716 · Coffee 464 660 (AOV 314.8).
--           Platform revenue: Pizza 1 504 099 ≈ Sushi 1 503 428.
-- Decision: Sushi and Pizza bring 47.3 % of GMV ((7 683 889 + 7 264 610) / 31 614 673); Pizza has the most orders, Sushi the highest check; Coffee is the smallest and cheapest (1.5 % of GMV: 464 660 / 31 614 673).


-- ============ Part C. Joins (JOIN) ============

-- Task 2.8. Duplicate trap after JOIN
-- Question: row count of orders_clean, then after JOIN with raw customers; why did it grow? Same with customers_clean.
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
dedup_c AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY signup_date) AS rn
  FROM `n8nintegration-490416.yizha_poruch.customers`
),
customers_clean AS (
  SELECT
    c.* EXCEPT (rn, city, gender, age),
    CASE
      WHEN LOWER(TRIM(c.city)) IN ('kyiv', 'kiev')       THEN 'Kyiv'
      WHEN LOWER(TRIM(c.city)) IN ('lviv', 'lvov')       THEN 'Lviv'
      WHEN LOWER(TRIM(c.city)) IN ('odesa', 'odessa')    THEN 'Odesa'
      WHEN LOWER(TRIM(c.city)) IN ('kharkiv', 'kharkov') THEN 'Kharkiv'
      WHEN LOWER(TRIM(c.city)) IN ('dnipro', 'dnepr')    THEN 'Dnipro'
    END                                     AS city,     -- 18 spellings → 5 cities
    COALESCE(c.gender, 'unknown')           AS gender,   -- NULL → 'unknown'
    IF(c.age < 16 OR c.age > 90, NULL, c.age) AS age     -- impossible → NULL
  FROM dedup_c AS c
  WHERE c.rn = 1
)
SELECT '1. orders_clean'                          AS step, COUNT(*) AS rows_count
FROM orders_clean
UNION ALL
SELECT '2. orders_clean JOIN customers (raw)'          AS step, COUNT(*) AS rows_count
FROM orders_clean AS o
JOIN `n8nintegration-490416.yizha_poruch.customers` AS c
  ON c.customer_id = o.customer_id
UNION ALL
SELECT '3. orders_clean JOIN customers_clean'          AS step, COUNT(*) AS rows_count
FROM orders_clean AS o
JOIN customers_clean AS c
  ON c.customer_id = o.customer_id
ORDER BY step;
-- Result:   orders_clean 54 938 · JOIN raw customers 55 133 (+195 rows) · JOIN customers_clean 54 938 (unchanged).
-- Decision: raw customers has repeated customer_id (7 025 rows for 7 000 customers), so each order of such a customer is returned once per copy → +195 rows (+0.35 %: 195 / 54 938);
--           customers_clean has one row per customer → the count does not change. Always join to a table whose key is unique.


-- Task 2.9. INNER or LEFT JOIN with weather
-- Question: join weather_daily to orders_clean on city + order_date, first INNER then LEFT; how many orders did INNER lose; which one is right for GMV and why?
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT '1. orders_clean (base)' AS variant,
       COUNT(*)                                                    AS orders_rows,
       COUNTIF(o.status = 'delivered')                             AS orders_delivered,
       CAST(SUM(IF(o.status = 'delivered', o.total_uah, 0)) AS INT64) AS gmv_uah
FROM orders_clean AS o
UNION ALL
SELECT '2. INNER JOIN weather_daily' AS variant,
       COUNT(*)                                                    AS orders_rows,
       COUNTIF(o.status = 'delivered')                             AS orders_delivered,
       CAST(SUM(IF(o.status = 'delivered', o.total_uah, 0)) AS INT64) AS gmv_uah
FROM orders_clean AS o
INNER JOIN `n8nintegration-490416.yizha_poruch.weather_daily` AS w
  ON w.city = o.city
 AND w.date = o.order_date
UNION ALL
SELECT '3. LEFT JOIN weather_daily' AS variant,
       COUNT(*)                                                    AS orders_rows,
       COUNTIF(o.status = 'delivered')                             AS orders_delivered,
       CAST(SUM(IF(o.status = 'delivered', o.total_uah, 0)) AS INT64) AS gmv_uah
FROM orders_clean AS o
LEFT JOIN `n8nintegration-490416.yizha_poruch.weather_daily` AS w
  ON w.city = o.city
 AND w.date = o.order_date
ORDER BY variant;
-- Result:   base 54 938 orders · 52 694 delivered · GMV 31 614 673 UAH. INNER JOIN: 54 775 · 52 538 · 31 523 267 → lost 163 orders (156 delivered), GMV −91 406 UAH (−0.29 %).
--           LEFT JOIN: 54 938 · 52 694 · 31 614 673 = base (nothing lost).
-- Decision: use LEFT JOIN for GMV: it keeps every order (weather is only extra context; 163 orders have no weather row). INNER JOIN silently drops them and understates GMV by 91 406 UAH.


-- Task 2.10. What slows delivery down (key question 3)
-- Question: for delivered orders — average delivery time and share of late orders
--           (a) by weather (condition) × courier vehicle type (4 × 3 table); (b) by order hour;
--           (c) by distance group 0–2 / 2–4 / 4–6 / 6+ km (CASE WHEN); (d) by courier experience,
--           days from hire_date to order date: < 60 / 60–180 / > 180 (DATE_DIFF)
-- Note: late share = AVG(is_late) — is_late is 1/0 and NULL when the delivery time is unknown (19 delivered orders), so those are not counted.
--       Weather and courier are attached with LEFT JOIN (lesson of 2.9): nothing is lost, missing values get a label.
--       Group borders: the upper group owns the border (2.0 km → '2-4 km'; 60 days → '60-180 days').

-- Step 1 (a). Weather × vehicle type
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  COALESCE(w.condition, 'no data')      AS weather,
  COALESCE(cr.vehicle_type, 'unknown')  AS vehicle,
  COUNT(*)                              AS orders_delivered,
  ROUND(AVG(o.delivery_time_clean), 1)  AS avg_delivery_min,
  SUM(o.is_late)                        AS late_orders,
  ROUND(AVG(o.is_late) * 100, 1)        AS late_pct
FROM orders_clean AS o
LEFT JOIN `n8nintegration-490416.yizha_poruch.weather_daily` AS w
  ON w.city = o.city
 AND w.date = o.order_date
LEFT JOIN `n8nintegration-490416.yizha_poruch.couriers` AS cr
  ON cr.courier_id = o.courier_id
WHERE o.status = 'delivered'
GROUP BY weather, vehicle
ORDER BY weather, vehicle;
-- Result:   52 694 delivered orders (all rows sum to this), average delivery time 37.5 min, late 28.9 % (15 205 / 52 675).
--           Late share, clear / cloudy / rain / snow:  bike 34.9 / 34.1 / 56.0 / 71.7 % · scooter 16.3 / 17.1 / 22.1 / 30.5 % · car 21.2 / 21.5 / 24.8 / 35.0 %.
--           Average delivery time, min (same order):   bike 39.3 / 39.2 / 44.1 / 48.7 · scooter 34.1 / 34.2 / 35.8 / 38.3 · car 35.6 / 35.4 / 36.5 / 38.8.
--           Extra rows: vehicle_type NULL (4 couriers, 549 orders) → 'unknown'; no weather row (156 orders) → 'no data'.
-- Decision: the vehicle matters even in clear weather (bike 34.9 % vs scooter 16.3 %), and bad weather hits bikes hardest (snow 71.7 %, rain 56.0 %); scooters and cars change much less.

-- Step 2 (b). By order hour
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  EXTRACT(HOUR FROM o.order_datetime)   AS order_hour,
  COUNT(*)                              AS orders_delivered,
  ROUND(AVG(o.delivery_time_clean), 1)  AS avg_delivery_min,
  SUM(o.is_late)                        AS late_orders,
  ROUND(AVG(o.is_late) * 100, 1)        AS late_pct
FROM orders_clean AS o
WHERE o.status = 'delivered'
GROUP BY order_hour
ORDER BY order_hour;
-- Result:   24 hourly rows. Peak hours 12, 13, 18, 19, 20: late 39.3 / 38.8 / 38.3 / 38.2 / 39.1 %, average time 40.2–40.5 min, 25 578 orders (48.5 % of 52 694).
--           Other daytime and evening hours (7–11, 14–17, 21–23): late 18.0–20.8 %, average time 34.3–35.3 min. Night hours 3–6 have only 31–185 orders (late 10.3–25.9 %: small sample).
-- Decision: in the five peak hours about half of all orders are delivered and the late share is about twice as high (38.7 % = 9 904 / 25 568 vs ~19 % otherwise); these hours hold 65.1 % of all late orders (9 904 / 15 205).

-- Step 3 (c). By distance group
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  CASE
    WHEN o.distance_clean IS NULL THEN 'unknown'
    WHEN o.distance_clean < 2     THEN '0-2 km'
    WHEN o.distance_clean < 4     THEN '2-4 km'
    WHEN o.distance_clean < 6     THEN '4-6 km'
    ELSE '6+ km'
  END                                   AS distance_group,
  COUNT(*)                              AS orders_delivered,
  ROUND(AVG(o.delivery_time_clean), 1)  AS avg_delivery_min,
  SUM(o.is_late)                        AS late_orders,
  ROUND(AVG(o.is_late) * 100, 1)        AS late_pct
FROM orders_clean AS o
WHERE o.status = 'delivered'
GROUP BY distance_group
ORDER BY MIN(o.distance_clean) NULLS LAST;
-- Result:   0-2 km: 10 913 orders, 31.0 min, late 28.9 % · 2-4 km: 26 910, 35.7 min, 27.3 % · 4-6 km: 10 449, 42.3 min, 29.7 % · 6+ km: 4 402, 53.8 min, 36.1 %
--           · unknown (distance set to NULL in 2.4): 20 orders, 37.3 min, 30.0 %. Orders sum to 52 694.
-- Decision: delivery time grows steadily with distance (31.0 → 53.8 min), but the late share changes little up to 6 km (27.3–29.7 %) and jumps only above 6 km (36.1 %).

-- Step 4 (d). By courier experience
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  CASE
    WHEN cr.hire_date IS NULL                                  THEN 'unknown'
    WHEN DATE_DIFF(o.order_date, cr.hire_date, DAY) < 60       THEN '< 60 days'
    WHEN DATE_DIFF(o.order_date, cr.hire_date, DAY) <= 180     THEN '60-180 days'
    ELSE '> 180 days'
  END                                   AS experience_group,
  COUNT(*)                              AS orders_delivered,
  ROUND(AVG(o.delivery_time_clean), 1)  AS avg_delivery_min,
  SUM(o.is_late)                        AS late_orders,
  ROUND(AVG(o.is_late) * 100, 1)        AS late_pct
FROM orders_clean AS o
LEFT JOIN `n8nintegration-490416.yizha_poruch.couriers` AS cr
  ON cr.courier_id = o.courier_id
WHERE o.status = 'delivered'
GROUP BY experience_group
ORDER BY MIN(DATE_DIFF(o.order_date, cr.hire_date, DAY)) NULLS LAST;
-- Result:   < 60 days: 5 369 orders, 41.6 min, late 45.7 % · 60-180 days: 11 421, 38.5 min, 32.2 % · > 180 days: 35 904, 36.6 min, 25.3 %.
--           Sum = 52 694; no orders before the hire date, no empty hire_date.
-- Decision: less experience → slower and more often late: 45.7 % for couriers under 60 days vs 25.3 % over 180 days (1.8 times: 45.7 / 25.3).

-- Task 2.11. Late deliveries, ratings and cancellations (key question 4)
-- Question: (a) average rating for on-time vs late orders; (b) average rating by lateness size: on time / up to 10 / 10–20 / over 20 min;
--           (c) cancellation rate by weather and the top cancellation reasons
-- Note: customer_rating exists for only ~55 % of delivered orders; AVG ignores empty ratings, rated_orders shows how many were used.
--       Lateness size = delivery_time_clean − promised_time_min (minutes); borders belong to the lower group (10 min → 'up to 10').
--       Cancellation rate = cancelled / all orders (not only delivered); weather attached with LEFT JOIN (lesson of 2.9).

-- Step 1 (a). Rating: on time vs late
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  IF(o.is_late = 1, 'late', 'on time')  AS delivery_status,
  COUNT(*)                              AS orders_delivered,
  COUNT(o.customer_rating)              AS rated_orders,
  ROUND(AVG(o.customer_rating), 2)      AS avg_rating
FROM orders_clean AS o
WHERE o.status = 'delivered'
  AND o.is_late IS NOT NULL
GROUP BY delivery_status
ORDER BY delivery_status DESC;
-- Result:   52 675 delivered orders with a known delivery time: on time 37 470 (rated 16 811, avg rating 4.51) · late 15 205 (rated 6 736, avg rating 3.35).
--           Share of orders with a rating is similar: 44.9 % (16 811 / 37 470) vs 44.3 % (6 736 / 15 205).
-- Decision: late orders are rated 1.16 points lower (4.51 − 3.35).

-- Step 2 (b). Rating by lateness size
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  CASE
    WHEN o.delivery_time_clean - o.promised_time_min <= 0  THEN '0. on time'
    WHEN o.delivery_time_clean - o.promised_time_min <= 10 THEN '1. up to 10 min late'
    WHEN o.delivery_time_clean - o.promised_time_min <= 20 THEN '2. 10-20 min late'
    ELSE '3. over 20 min late'
  END                                   AS lateness_group,
  COUNT(*)                              AS orders_delivered,
  COUNT(o.customer_rating)              AS rated_orders,
  ROUND(AVG(o.customer_rating), 2)      AS avg_rating
FROM orders_clean AS o
WHERE o.status = 'delivered'
  AND o.is_late IS NOT NULL
GROUP BY lateness_group
ORDER BY lateness_group;
-- Result:   on time 37 470 orders (rated 16 811), avg rating 4.51 · up to 10 min late 11 918 (5 316), 3.45 · 10-20 min late 2 766 (1 208), 3.07 · over 20 min late 521 (212), 2.56. Orders sum to 52 675 = 2.11 (a).
-- Decision: the later the delivery, the lower the rating: 4.51 → 3.45 → 3.07 → 2.56 (over 20 min: 1.95 points below on time, 4.51 − 2.56); most late orders are up to 10 min late (78.4 % = 11 918 / 15 205).

-- Step 3 (c1). Cancellation rate by weather
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  COALESCE(w.condition, 'no data')      AS weather,
  COUNT(*)                              AS orders_all,
  COUNTIF(o.status = 'cancelled')       AS cancelled_orders,
  ROUND(AVG(CASE WHEN o.status = 'cancelled' THEN 1 ELSE 0 END) * 100, 1) AS cancel_rate_pct
FROM orders_clean AS o
LEFT JOIN `n8nintegration-490416.yizha_poruch.weather_daily` AS w
  ON w.city = o.city
 AND w.date = o.order_date
GROUP BY weather
ORDER BY cancel_rate_pct DESC;
-- Result:   all 54 938 orders, 2 244 cancelled (4.1 %). Cancellation rate: snow 6.5 % (309 / 4 760) · clear 4.0 % (1 036 / 26 155) · rain 4.0 % (379 / 9 384) · cloudy 3.5 % (513 / 14 476) · no weather data 4.3 % (7 / 163).
-- Decision: only snow clearly raises cancellations (6.5 % vs 4.0 % in clear weather, +2.5 points); rain and clear are equal (4.0 %), cloudy is the lowest (3.5 %).

-- Step 4 (c2). Top cancellation reasons
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  COALESCE(o.cancel_reason, 'unknown')  AS reason,
  COUNT(*)                              AS cancelled_orders,
  ROUND(COUNT(*) / SUM(COUNT(*)) OVER () * 100, 1) AS share_pct
FROM orders_clean AS o
WHERE o.status = 'cancelled'
GROUP BY reason
ORDER BY cancelled_orders DESC;
-- Result:   2 244 cancelled orders by reason: customer_changed_mind 918 (40.9 %) · long_wait 653 (29.1 %) · courier_not_found 344 (15.3 %) · restaurant_closed 329 (14.7 %). Sum = 2 244 = (c1).
-- Decision: the top reason is the customer changing their mind (40.9 %); two reasons tied to delivery — long_wait and courier_not_found — together give 44.4 % (997 / 2 244).


-- Task 2.12. Acquisition channels and CAC (key question 5)
-- Question: for each acquisition_channel — customers, orders per customer, GMV per customer, platform revenue per customer;
--           CAC in a separate CTE (channel spend 2024–2025 / customers of the channel who signed up in 2024–2025);
--           join the two CTEs by channel, compare revenue per customer with CAC. Which channel is the least efficient?
-- Note: assumption — the per-customer metrics use the same customers as CAC (signed up 2024–2025, 5 901 of 7 000; the 1 099 earlier customers are excluded),
--       otherwise revenue and CAC would describe different groups. Orders are joined to customers_clean (1 row = 1 customer, lesson of 2.8).
--       Revenue metrics = delivered orders only. 'organic' has no marketing spend → CAC is NULL (LEFT JOIN keeps the row).
--       channel_cac uses two subqueries in FROM: spend per channel (s) and new customers per channel (n).
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
dedup_c AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY signup_date) AS rn
  FROM `n8nintegration-490416.yizha_poruch.customers`
),
customers_clean AS (
  SELECT
    c.* EXCEPT (rn, city, gender, age),
    CASE
      WHEN LOWER(TRIM(c.city)) IN ('kyiv', 'kiev')       THEN 'Kyiv'
      WHEN LOWER(TRIM(c.city)) IN ('lviv', 'lvov')       THEN 'Lviv'
      WHEN LOWER(TRIM(c.city)) IN ('odesa', 'odessa')    THEN 'Odesa'
      WHEN LOWER(TRIM(c.city)) IN ('kharkiv', 'kharkov') THEN 'Kharkiv'
      WHEN LOWER(TRIM(c.city)) IN ('dnipro', 'dnepr')    THEN 'Dnipro'
    END                                     AS city,     -- 18 spellings → 5 cities
    COALESCE(c.gender, 'unknown')           AS gender,   -- NULL → 'unknown'
    IF(c.age < 16 OR c.age > 90, NULL, c.age) AS age     -- impossible → NULL
  FROM dedup_c AS c
  WHERE c.rn = 1
),
channel_stats AS (
  SELECT
    c.acquisition_channel                                             AS channel,
    COUNT(DISTINCT c.customer_id)                                     AS customers,
    COUNTIF(o.status = 'delivered')                                   AS orders_delivered,
    ROUND(COUNTIF(o.status = 'delivered') / COUNT(DISTINCT c.customer_id), 2)           AS orders_per_customer,
    ROUND(SUM(IF(o.status = 'delivered', o.total_uah, 0)) / COUNT(DISTINCT c.customer_id), 1) AS gmv_per_customer_uah,
    ROUND(SUM(o.platform_revenue) / COUNT(DISTINCT c.customer_id), 1) AS revenue_per_customer_uah
  FROM customers_clean AS c
  LEFT JOIN orders_clean AS o
    ON o.customer_id = c.customer_id
  WHERE c.signup_date BETWEEN '2024-01-01' AND '2025-12-31'
  GROUP BY channel
),
channel_cac AS (
  SELECT
    s.channel,
    CAST(s.spend_uah AS INT64)                                        AS spend_uah,
    n.new_customers,
    ROUND(s.spend_uah / n.new_customers, 1)                           AS cac_uah
  FROM (
    SELECT channel, SUM(spend_uah) AS spend_uah
    FROM `n8nintegration-490416.yizha_poruch.marketing_spend`
    WHERE month BETWEEN '2024-01-01' AND '2025-12-31'         -- spend 2024–2025 (task 2.12)
    GROUP BY channel
  ) AS s
  JOIN (
    SELECT acquisition_channel AS channel, COUNT(*) AS new_customers
    FROM customers_clean
    WHERE signup_date BETWEEN '2024-01-01' AND '2025-12-31'
    GROUP BY channel
  ) AS n
    ON n.channel = s.channel
)
SELECT
  st.channel,
  st.customers,
  st.orders_per_customer,
  st.gmv_per_customer_uah,
  st.revenue_per_customer_uah,
  ca.spend_uah,
  ca.cac_uah,
  ROUND(st.revenue_per_customer_uah / ca.cac_uah, 2)                  AS revenue_to_cac
FROM channel_stats AS st
LEFT JOIN channel_cac AS ca
  ON ca.channel = st.channel
ORDER BY revenue_to_cac DESC NULLS LAST;
-- Result:   5 channels, 5 901 customers who signed up in 2024–2025 (733 + 1 306 + 1 271 + 810 + 1 781). Revenue per customer / CAC / revenue-to-CAC (UAH):
--           referral 1 552.0 / 100.0 / 15.52 · google_ads 975.5 / 402.9 / 2.42 · instagram 649.5 / 365.8 / 1.78 · tiktok 365.0 / 413.8 / 0.88 · organic 1 093.6 / no spend / n.a.
--           Orders per customer: referral 12.41 · organic 8.61 · google_ads 7.69 · instagram 5.25 · tiktok 3.10. GMV per customer: referral 7 427.1 · organic 5 123.1 · google_ads 4 619.7 · instagram 3 164.6 · tiktok 1 841.3.
-- Decision: tiktok is the least efficient channel: a customer brings 365.0 UAH of revenue but costs 413.8 UAH to acquire (0.88 < 1, 365.0 / 413.8). Referral is the most efficient (15.52 = 1 552.0 / 100.0); google_ads and instagram pay off (2.42 and 1.78). Organic has no marketing spend, so CAC does not apply.


-- Task 2.13. Promo codes (key question 6)
-- Question: for each promo code and for orders without one (COALESCE → 'no_promo'): orders, average subtotal, total discounts, platform revenue;
--           extra: what share of customers who used WELCOME20 placed at least one more order?
-- Note: orders and money = delivered orders only. "Another order" = a delivered order later than the customer's first WELCOME20 order.

-- Step 1 (a). By promo code
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  COALESCE(o.promo_code, 'no_promo')    AS promo,
  COUNT(*)                              AS orders_delivered,
  ROUND(AVG(o.subtotal_uah), 1)         AS avg_subtotal_uah,
  CAST(SUM(o.discount_clean) AS INT64)  AS discount_uah,
  CAST(ROUND(SUM(o.platform_revenue)) AS INT64) AS platform_revenue_uah
FROM orders_clean AS o
WHERE o.status = 'delivered'
GROUP BY promo
ORDER BY orders_delivered DESC;
-- Result:   52 694 delivered orders = 2.4 (42 205 + 3 476 + 3 303 + 2 352 + 1 358); platform revenue sums to 6 692 330 ≈ 6 692 331 (rounding).
--           no_promo 42 205 orders, avg subtotal 586.2, discount 0, revenue 5 920 588 · WELCOME20 3 476, 597.1, discount 356 173, revenue 143 456 · FREEDEL 3 303, 593.2, 0, 388 719
--           · FRIDAY15 2 352, 623.7, 220 039, 123 887 · SUMMER10 1 358, 614.9, 83 518, 115 680.
--           Revenue per order: no_promo 140.3 (5 920 588 / 42 205) · FREEDEL 117.7 · SUMMER10 85.2 · FRIDAY15 52.7 · WELCOME20 41.3 (143 456 / 3 476). Discount per order: WELCOME20 102.5 · FRIDAY15 93.6 · SUMMER10 61.5.
-- Decision: every promo code has a higher average subtotal than orders without one (586.2): FRIDAY15 +37.5, SUMMER10 +28.7, WELCOME20 +10.9, FREEDEL +7.0; but promo orders bring much less revenue per order than no_promo (WELCOME20 41.3 vs 140.3). FREEDEL gives no discount in the data (its free delivery is already in delivery_fee).

-- Step 2 (b). WELCOME20: share of customers with a later order
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
welcome_first AS (
  SELECT customer_id, MIN(order_datetime) AS first_welcome_at
  FROM orders_clean
  WHERE status = 'delivered'
    AND promo_code = 'WELCOME20'
  GROUP BY customer_id
),
welcome_later AS (
  SELECT
    w.customer_id,
    COUNT(o.order_id) AS later_orders
  FROM welcome_first AS w
  LEFT JOIN orders_clean AS o
    ON o.customer_id = w.customer_id
   AND o.status = 'delivered'
   AND o.order_datetime > w.first_welcome_at
  GROUP BY w.customer_id
)
SELECT
  COUNT(*)                                        AS welcome_customers,
  COUNTIF(later_orders > 0)                       AS with_later_order,
  ROUND(COUNTIF(later_orders > 0) / COUNT(*) * 100, 1) AS repeat_share_pct
FROM welcome_later;
-- Result:   3 476 customers used WELCOME20 (= 3 476 orders in step (a): one use per customer); 2 474 of them placed a later delivered order → 71.2 % (2 474 / 3 476). No later order: 1 002 (28.8 %).
-- Decision: about 7 of 10 WELCOME20 customers ordered again after the promo order (71.2 %).
-- Next steps (needs another query): compare with the repeat share of customers who started without a promo code.


-- Task 2.14. A/B test in SQL (key question 7)
-- Question: from ab_test_sessions, for each group — sessions, conversion, average order value, median checkout time;
--           then the same by device_os. Are the groups about the same size? (Significance is tested in Python.)
-- Note: ab_test_sessions has no quality problems (2.3), so no orders_clean is needed here. Average order value = average of order_value_uah
--       over converted sessions (empty for the others). Median = PERCENTILE_CONT(…, 0.5) OVER (PARTITION BY …), exact, not approximate.

-- Step 1 (a). By group
WITH sessions AS (
  SELECT
    *,
    PERCENTILE_CONT(checkout_time_sec, 0.5) OVER (PARTITION BY test_group) AS median_checkout_sec
  FROM `n8nintegration-490416.yizha_poruch.ab_test_sessions`
)
SELECT
  test_group,
  COUNT(*)                                          AS sessions,
  ROUND(COUNT(*) / SUM(COUNT(*)) OVER () * 100, 1)  AS share_pct,
  COUNTIF(converted = 1)                            AS converted_sessions,
  ROUND(AVG(converted) * 100, 2)                    AS conversion_pct,
  ROUND(AVG(order_value_uah), 1)                    AS avg_order_value_uah,
  MAX(median_checkout_sec)                          AS median_checkout_sec
FROM sessions
GROUP BY test_group
ORDER BY test_group;
-- Result:   32 000 sessions: control 15 802 (49.4 %), treatment 16 198 (50.6 %). Conversion: control 11.20 % (1 770 / 15 802), treatment 12.42 % (2 012 / 16 198). Average order value: control 576.8, treatment 569.3 UAH. Median checkout time: control 83.0, treatment 70.0 sec.
-- Decision: the groups are about the same size (49.4 % vs 50.6 %). Treatment converts better (+1.22 points: 12.42 − 11.20, relative +10.9 %), checkout is faster (−13 sec, 70.0 vs 83.0), average order value is slightly lower (−7.5 UAH, −1.3 %). Whether the differences are significant is tested in Python.

-- Step 2 (b). By group and device
WITH sessions AS (
  SELECT
    *,
    PERCENTILE_CONT(checkout_time_sec, 0.5) OVER (PARTITION BY test_group, device_os) AS median_checkout_sec
  FROM `n8nintegration-490416.yizha_poruch.ab_test_sessions`
)
SELECT
  device_os,
  test_group,
  COUNT(*)                                          AS sessions,
  ROUND(COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY device_os) * 100, 1) AS share_in_device_pct,
  ROUND(AVG(converted) * 100, 2)                    AS conversion_pct,
  ROUND(AVG(order_value_uah), 1)                    AS avg_order_value_uah,
  MAX(median_checkout_sec)                          AS median_checkout_sec
FROM sessions
GROUP BY device_os, test_group
ORDER BY device_os, test_group;
-- Result:   sessions sum to 32 000 (7 042 + 7 267 + 2 138 + 2 195 + 6 622 + 6 736). Share of treatment inside a device: Android 50.8 % · Web 50.7 % · iOS 50.4 %.
--           Conversion control → treatment: Android 11.60 → 12.07 % · Web 9.12 → 10.39 % · iOS 11.45 → 13.46 %. Average order value control → treatment: Android 578.3 → 576.1 · Web 547.4 → 553.4 · iOS 582.7 → 566.8 UAH.
--           Median checkout time control → treatment: Android 83.0 → 70.0 · Web 83.5 → 70.0 · iOS 83.0 → 70.0 sec.
-- Decision: groups are balanced inside every device (49.2–50.8 %). Treatment converts better on all three: iOS +2.01 points (13.46 − 11.45), Web +1.27 (10.39 − 9.12), Android +0.47 (12.07 − 11.60); checkout is about 13 seconds faster everywhere. Web has the lowest conversion in both groups. Significance per device is tested in Python.

-- ============ Part D. Window functions (2.15–2.19) ============

-- Task 2.15. ROW_NUMBER: how the first order of a customer differs from the next ones
-- Question: average check and share of promo codes in the first order vs the next ones. Supports key question 6.
-- Assumption: order history = delivered orders of the customer (money and purchases are delivered-only everywhere in this file).
-- Note: ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_datetime, order_id) numbers the orders inside each customer;
--       order_id only makes the order deterministic when two orders share a timestamp.
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
,
numbered AS (
  SELECT o.*,
         ROW_NUMBER() OVER (PARTITION BY o.customer_id ORDER BY o.order_datetime, o.order_id) AS order_number
  FROM orders_clean AS o
  WHERE o.status = 'delivered'
)
SELECT
  CASE WHEN order_number = 1 THEN '1_first' ELSE '2_next' END AS order_type,
  COUNT(*)                                                    AS orders_delivered,
  COUNT(DISTINCT customer_id)                                 AS customers,
  ROUND(AVG(subtotal_uah), 1)                                 AS avg_subtotal_uah,
  ROUND(100 * AVG(IF(promo_code IS NOT NULL, 1, 0)), 1)       AS promo_share_pct
FROM numbered
GROUP BY order_type
ORDER BY order_type;
-- Result: 1_first — 6 219 orders, 6 219 customers, avg subtotal 592.0, promo in 61.8 % of orders · 2_next — 46 475 orders, 4 513 customers, 589.5, promo in 14.3 %. 6 219 + 46 475 = 52 694 delivered ✅.
-- Decision: the first order is mostly made with a promo code (61.8 % vs 14.3 % in later orders) while the average check is the same (592.0 vs 589.5, 2.5 UAH apart). 4 513 of 6 219 customers ordered again (72.6 % = 4 513 / 6 219; repeat = 2+ delivered orders).
--           Caveat: the 71.2 % for WELCOME20 (2.13) uses a slightly different definition → an orientation, not an exact comparison.

-- Task 2.16. RANK: top-3 restaurants by GMV in each city, 2025
-- Question: which restaurants carry the turnover of each city. Supports key question 2.
-- Note: GMV = SUM(total_uah) of delivered orders; grouped by restaurant_id (names repeat across cities).
--       RANK() OVER (PARTITION BY city ORDER BY gmv DESC); the filter rnk <= 3 needs one more CTE level (a window cannot be filtered in the same SELECT).
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
restaurant_gmv AS (
  SELECT o.city, o.restaurant_id,
         COUNT(*)           AS orders_delivered,
         SUM(o.total_uah)   AS gmv
  FROM orders_clean AS o
  WHERE o.status = 'delivered'
    AND EXTRACT(YEAR FROM o.order_date) = 2025
  GROUP BY o.city, o.restaurant_id
),
ranked AS (
  SELECT g.*,
         RANK() OVER (PARTITION BY g.city ORDER BY g.gmv DESC) AS rnk
  FROM restaurant_gmv AS g
)
SELECT
  rk.city, rk.rnk, rk.restaurant_id, r.restaurant_name, r.cuisine,
  rk.orders_delivered,
  CAST(ROUND(rk.gmv) AS INT64) AS gmv_uah
FROM ranked AS rk
JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
  ON r.restaurant_id = rk.restaurant_id
WHERE rk.rnk <= 3
ORDER BY rk.city, rk.rnk;
-- Result: 15 rows (5 cities × 3). Rank 1: Dnipro R0173 Little Maki (Sushi) 420 orders, 426 252 UAH · Kharkiv R0119 Happy Maki (Sushi) 330, 256 745 · Kyiv R0026 Big Patty (Burgers) 747, 424 583 · Lviv R0103 Fresh Patty (Burgers) 496, 277 945 · Odesa R0156 Lucky Pizzeria (Pizza) 334, 262 171.
-- Decision: the city leaders make 424–426 k UAH in Dnipro and Kyiv and 257–278 k elsewhere. Among the 15 places: Sushi 5, Pizza 4, Burgers 2; sushi has the highest check (Little Maki 1 015 UAH per order = 426 252 / 420; Royal Roll 1 044 = 349 580 / 335 vs Golden Pizza 509 = 241 816 / 475).
--           Limit: only the top 3 and 2025 GMV are shown; their share of the city turnover needs another query.

-- Task 2.17. LAG: GMV change vs previous month and vs the same month a year earlier
-- Question: ready numbers for the dashboard KPI tiles.
-- Note: LAG(gmv) = previous month, LAG(gmv, 12) = same month a year ago; no earlier row → NULL (expected). SAFE_DIVIDE avoids division errors.
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
monthly AS (
  SELECT DATE_TRUNC(o.order_date, MONTH) AS month_start,
         SUM(o.total_uah)                AS gmv
  FROM orders_clean AS o
  WHERE o.status = 'delivered'
  GROUP BY month_start
)
SELECT
  month_start,
  CAST(ROUND(gmv) AS INT64) AS gmv_uah,
  ROUND(100 * SAFE_DIVIDE(gmv - LAG(gmv)     OVER (ORDER BY month_start), LAG(gmv)     OVER (ORDER BY month_start)), 1) AS mom_pct,
  ROUND(100 * SAFE_DIVIDE(gmv - LAG(gmv, 12) OVER (ORDER BY month_start), LAG(gmv, 12) OVER (ORDER BY month_start)), 1) AS yoy_pct
FROM monthly
ORDER BY month_start;
-- Result: 24 months. GMV: Jan 2024 722 870 → Dec 2024 1 642 349 → Dec 2025 2 340 315. NULL: mom for Jan 2024, yoy for all of 2024 (no earlier data).
--           2025 yoy: Jan 124.5 · Feb 96.2 · Mar 91.7 · Apr 64.7 · May 58.6 · Jun 54.9 · Jul 55.9 · Aug 53.4 · Sep 51.4 · Oct 46.7 · Nov 42.5 · Dec 42.5 %. Dec 2025 mom +15.0 % (2 340 315 / 2 034 616 − 1).
-- Decision: growth continues but slows down: year-on-year +124.5 % in Jan 2025 → +42.5 % in Dec 2025 (part of it is a low starting base). Seasonality repeats in both years: June–July fall vs the previous month (Jun −5.2 / −7.4 %, Jul −4.8 / −4.3 %), August–December grow every month (Oct +22.4 / +18.6 %). Dashboard KPI: Dec 2025 = 2 340 315 UAH, +15.0 % vs Nov, +42.5 % vs Dec 2024.

-- Task 2.18. Cumulative sum: year-to-date GMV and the Pareto rule for restaurants
-- Question: (a) year-to-date GMV for the dashboard; (b) how many restaurants make 80 % of GMV. Supports key question 2.
-- Note (a): SUM(gmv) OVER (PARTITION BY year ORDER BY month_start) restarts every year.
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
monthly AS (
  SELECT DATE_TRUNC(o.order_date, MONTH) AS month_start,
         EXTRACT(YEAR FROM o.order_date)  AS year_num,
         SUM(o.total_uah)                 AS gmv
  FROM orders_clean AS o
  WHERE o.status = 'delivered'
  GROUP BY month_start, year_num
)
SELECT
  month_start,
  CAST(ROUND(gmv) AS INT64) AS gmv_uah,
  CAST(ROUND(SUM(gmv) OVER (PARTITION BY year_num ORDER BY month_start)) AS INT64) AS gmv_ytd_uah
FROM monthly
ORDER BY month_start;
-- Result: year-to-date GMV at year end: 2024 — 12 121 478 · 2025 — 19 493 195 (restarts in January: 722 870 and 1 622 843). At end of June: 2024 — 4 955 615 · 2025 — 8 921 503. 19 493 195 = total 2025 GMV from 2.5 ✅.
-- Decision: by end of June 2025 the accumulated GMV is 80.0 % above last year (8 921 503 / 4 955 615 − 1), by year end 60.8 % (19 493 195 / 12 121 478 − 1): the gap narrows because the second half of 2024 was stronger relative to the first. Share of the first half in the year: 2024 — 40.9 %, 2025 — 45.8 %.

-- Note (b), Pareto: cum_share = cumulative GMV of restaurants (largest first) / total GMV;
--   a restaurant is needed for 80 % if the share accumulated BEFORE it is still < 0.8 (so the one crossing the line counts too).
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
restaurant_gmv AS (
  SELECT o.restaurant_id, SUM(o.total_uah) AS gmv
  FROM orders_clean AS o
  WHERE o.status = 'delivered'
  GROUP BY o.restaurant_id
),
shares AS (
  SELECT g.restaurant_id, g.gmv,
         g.gmv / SUM(g.gmv) OVER ()                                   AS own_share,
         SUM(g.gmv) OVER (ORDER BY g.gmv DESC, g.restaurant_id
                          ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) / SUM(g.gmv) OVER () AS cum_share
  FROM restaurant_gmv AS g
)
SELECT
  COUNT(*)                                            AS restaurants_total,
  COUNTIF(cum_share - own_share < 0.8)                AS restaurants_for_80pct,
  ROUND(100 * COUNTIF(cum_share - own_share < 0.8) / COUNT(*), 1) AS share_of_restaurants_pct,
  ROUND(100 * MAX(IF(cum_share - own_share < 0.8, cum_share, NULL)), 1) AS cum_share_at_that_point_pct
FROM shares;
-- Result: 186 restaurants in total · 103 are needed for 80 % of GMV (55.4 % = 103 / 186) · cumulative share at that point 80.1 %.
-- Decision: the Pareto rule does NOT hold here: 80 % of turnover needs 55.4 % of restaurants (not ~20 %) — the turnover is spread across the network, no dependence on a few stars. Limit: GMV of all 186 restaurants for the whole period; partner_since was not considered.

-- Task 2.19. LEAD: days between orders by acquisition channel and loyalty_member
-- Question: how often do customers come back. Supports key questions 5 and 6.
-- Assumption: delivered orders; the interval is between neighbouring delivered orders of one customer; the last order has no next → NULL (AVG skips it).
-- Note: LEAD(order_date) OVER (PARTITION BY customer_id ORDER BY order_datetime, order_id) = date of the NEXT order (LAG looks back, LEAD looks forward);
--       JOIN customers_clean is safe: one row per customer.
-- Step (a). By acquisition channel
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
dedup_c AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY signup_date) AS rn
  FROM `n8nintegration-490416.yizha_poruch.customers`
),
customers_clean AS (
  SELECT
    c.* EXCEPT (rn, city, gender, age),
    CASE
      WHEN LOWER(TRIM(c.city)) IN ('kyiv', 'kiev')       THEN 'Kyiv'
      WHEN LOWER(TRIM(c.city)) IN ('lviv', 'lvov')       THEN 'Lviv'
      WHEN LOWER(TRIM(c.city)) IN ('odesa', 'odessa')    THEN 'Odesa'
      WHEN LOWER(TRIM(c.city)) IN ('kharkiv', 'kharkov') THEN 'Kharkiv'
      WHEN LOWER(TRIM(c.city)) IN ('dnipro', 'dnepr')    THEN 'Dnipro'
    END                                     AS city,     -- 18 spellings → 5 cities
    COALESCE(c.gender, 'unknown')           AS gender,   -- NULL → 'unknown'
    IF(c.age < 16 OR c.age > 90, NULL, c.age) AS age     -- impossible → NULL
  FROM dedup_c AS c
  WHERE c.rn = 1
),
gaps AS (
  SELECT o.customer_id,
         DATE_DIFF(LEAD(o.order_date) OVER (PARTITION BY o.customer_id ORDER BY o.order_datetime, o.order_id),
                   o.order_date, DAY) AS days_to_next
  FROM orders_clean AS o
  WHERE o.status = 'delivered'
)
SELECT
  c.acquisition_channel,
  COUNT(g.days_to_next)             AS intervals,
  ROUND(AVG(g.days_to_next), 2)     AS avg_days_between_orders
FROM gaps AS g
JOIN customers_clean AS c
  ON c.customer_id = g.customer_id
GROUP BY c.acquisition_channel
ORDER BY avg_days_between_orders;
-- Result: 46 475 intervals (10 269 + 17 325 + 10 096 + 6 755 + 2 030 = next orders from 2.15 ✅). Average days between orders: referral 16.88 · organic 20.10 · google_ads 20.62 · instagram 23.77 · tiktok 27.83.
-- Decision: referral customers return most often (16.9 days), TikTok customers least often (27.8 days, 10.9 days longer = 27.83 − 16.88); TikTok is also the smallest channel here (2 030 intervals) and the only one below break-even in 2.12 (CAC 413.8 vs 365.0 revenue per customer).
--           Limit: only delivered orders; customers with one order have no interval.

-- Step (b). By loyalty_member
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
dedup_c AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY signup_date) AS rn
  FROM `n8nintegration-490416.yizha_poruch.customers`
),
customers_clean AS (
  SELECT
    c.* EXCEPT (rn, city, gender, age),
    CASE
      WHEN LOWER(TRIM(c.city)) IN ('kyiv', 'kiev')       THEN 'Kyiv'
      WHEN LOWER(TRIM(c.city)) IN ('lviv', 'lvov')       THEN 'Lviv'
      WHEN LOWER(TRIM(c.city)) IN ('odesa', 'odessa')    THEN 'Odesa'
      WHEN LOWER(TRIM(c.city)) IN ('kharkiv', 'kharkov') THEN 'Kharkiv'
      WHEN LOWER(TRIM(c.city)) IN ('dnipro', 'dnepr')    THEN 'Dnipro'
    END                                     AS city,     -- 18 spellings → 5 cities
    COALESCE(c.gender, 'unknown')           AS gender,   -- NULL → 'unknown'
    IF(c.age < 16 OR c.age > 90, NULL, c.age) AS age     -- impossible → NULL
  FROM dedup_c AS c
  WHERE c.rn = 1
),
gaps AS (
  SELECT o.customer_id,
         DATE_DIFF(LEAD(o.order_date) OVER (PARTITION BY o.customer_id ORDER BY o.order_datetime, o.order_id),
                   o.order_date, DAY) AS days_to_next
  FROM orders_clean AS o
  WHERE o.status = 'delivered'
)
SELECT
  c.loyalty_member,
  COUNT(g.days_to_next)             AS intervals,
  ROUND(AVG(g.days_to_next), 2)     AS avg_days_between_orders
FROM gaps AS g
JOIN customers_clean AS c
  ON c.customer_id = g.customer_id
GROUP BY c.loyalty_member
ORDER BY avg_days_between_orders;
-- Result: 46 475 intervals (13 249 + 33 226 ✅). loyalty_member = 1: 17.61 days · 0: 21.47.
-- Decision: loyalty members order more often: the interval is 3.86 days shorter (21.47 − 17.61). Limit: an association, not an effect of the programme — frequent customers may be the ones who join.


-- ============ Part E. Answers to the key questions (2.20) ============
-- One final query per key question 1–7: the question above, a one-sentence answer with a number below.
-- KQ1, KQ5, KQ6, KQ7 reuse the queries of 2.5, 2.12, 2.13 (a), 2.14 (a) (already checked); KQ2, KQ3, KQ4 are new summary queries.
-- CSV for the presentation: save results to data/processed/ (kp1_… kp7_…).

-- KQ1. How did orders, revenue and average check change: 2024 vs 2025?
-- Note: = query 2.5
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
kpi AS (
  SELECT
    EXTRACT(YEAR FROM order_date)                                        AS year,
    COUNT(*)                                                             AS orders_all,
    COUNTIF(status = 'delivered')                                        AS orders_delivered,
    ROUND(AVG(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) * 100, 1) AS cancel_rate_pct,
    CAST(SUM(IF(status = 'delivered', total_uah, 0)) AS INT64)           AS gmv_uah,
    ROUND(SUM(IF(status = 'delivered', total_uah, 0))
          / COUNTIF(status = 'delivered'), 1)                            AS aov_uah,
    CAST(ROUND(SUM(platform_revenue)) AS INT64)                          AS platform_revenue_uah,
    COUNT(DISTINCT customer_id)                                          AS active_customers
  FROM orders_clean
  GROUP BY year
)
SELECT
  *,
  ROUND((orders_all       / LAG(orders_all)       OVER (ORDER BY year) - 1) * 100, 1) AS orders_growth_pct,
  ROUND((gmv_uah          / LAG(gmv_uah)          OVER (ORDER BY year) - 1) * 100, 1) AS gmv_growth_pct,
  ROUND((platform_revenue_uah / LAG(platform_revenue_uah) OVER (ORDER BY year) - 1) * 100, 1) AS revenue_growth_pct,
  ROUND((active_customers / LAG(active_customers) OVER (ORDER BY year) - 1) * 100, 1) AS customers_growth_pct
FROM kpi
ORDER BY year;
-- Answer: the business grew by about 60 % (orders 21 111 → 33 827, GMV 12 121 478 → 19 493 195 UAH) while the average check stayed the same (600.5 → 599.7 UAH) — growth comes from volume; seasonality: the peak is in December of both years (2.6).
-- CSV:    data/processed/kp1_growth_2024_2025.csv (+ kp1_monthly.csv)
-- Check: result = 2.5 ✅

-- KQ2. Which cities bring the service the most money?
-- Note: new summary query: share of platform revenue vs share of restaurants
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
city_kpi AS (
  SELECT o.city,
         COUNT(*)                                       AS orders_delivered,
         CAST(ROUND(SUM(o.total_uah)) AS INT64)         AS gmv_uah,
         CAST(ROUND(SUM(o.platform_revenue)) AS INT64)  AS platform_revenue_uah
  FROM orders_clean AS o
  WHERE o.status = 'delivered'
  GROUP BY o.city
),
restaurants_by_city AS (
  SELECT city, COUNT(*) AS restaurants
  FROM `n8nintegration-490416.yizha_poruch.restaurants`
  GROUP BY city
)
SELECT
  k.city,
  k.orders_delivered,
  k.gmv_uah,
  k.platform_revenue_uah,
  ROUND(100 * k.gmv_uah / SUM(k.gmv_uah) OVER (), 1)                           AS share_gmv_pct,
  ROUND(100 * k.platform_revenue_uah / SUM(k.platform_revenue_uah) OVER (), 1) AS share_revenue_pct,
  r.restaurants,
  ROUND(100 * r.restaurants / SUM(r.restaurants) OVER (), 1)                   AS share_restaurants_pct
FROM city_kpi AS k
JOIN restaurants_by_city AS r
  ON r.city = k.city
ORDER BY k.platform_revenue_uah DESC;
-- Answer: Kyiv gives 40.9 % of the platform revenue (2 736 180 of 6 692 331 UAH) with 37.6 % of the restaurants (70 of 186); per 1 000 residents Lviv leads (13.5 orders, 2.7).
-- CSV:    data/processed/kp2_cities_revenue_share.csv
-- Check: ✅ 5 cities. Delivered 52 694, platform revenue 6 692 331, restaurants 186. Share of revenue / share of restaurants, %: Kyiv 40.9 / 37.6 · Lviv 17.4 / 18.3 · Odesa 15.7 / 16.1 · Kharkiv 13.3 / 14.0 · Dnipro 12.7 / 14.0. Only Kyiv earns more than its share of restaurants (+3.3 points).

-- KQ3. What is most related to late deliveries?
-- Note: new summary query by segment, share of late orders among delivered
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
base AS (
  SELECT o.is_late,
         EXTRACT(HOUR FROM o.order_datetime)        AS order_hour,
         cr.vehicle_type,
         w.condition                                AS weather,
         DATE_DIFF(o.order_date, cr.hire_date, DAY) AS experience_days
  FROM orders_clean AS o
  LEFT JOIN `n8nintegration-490416.yizha_poruch.weather_daily` AS w
    ON w.city = o.city AND w.date = o.order_date
  LEFT JOIN `n8nintegration-490416.yizha_poruch.couriers` AS cr
    ON cr.courier_id = o.courier_id
  WHERE o.status = 'delivered'
    AND o.is_late IS NOT NULL
)
SELECT segment, orders, late_pct
FROM (
  SELECT '1. all delivered'            AS segment, COUNT(*) AS orders, ROUND(AVG(is_late) * 100, 1) AS late_pct FROM base
  UNION ALL
  SELECT '2. bike + snow',             COUNT(*), ROUND(AVG(is_late) * 100, 1) FROM base WHERE vehicle_type = 'bike'    AND weather = 'snow'
  UNION ALL
  SELECT '3. scooter + snow',          COUNT(*), ROUND(AVG(is_late) * 100, 1) FROM base WHERE vehicle_type = 'scooter' AND weather = 'snow'
  UNION ALL
  SELECT '4. peak hours 12-13, 18-20', COUNT(*), ROUND(AVG(is_late) * 100, 1) FROM base WHERE order_hour IN (12, 13, 18, 19, 20)
  UNION ALL
  SELECT '5. other hours',             COUNT(*), ROUND(AVG(is_late) * 100, 1) FROM base WHERE order_hour NOT IN (12, 13, 18, 19, 20)
  UNION ALL
  SELECT '6. courier < 60 days',       COUNT(*), ROUND(AVG(is_late) * 100, 1) FROM base WHERE experience_days < 60
  UNION ALL
  SELECT '7. courier > 180 days',      COUNT(*), ROUND(AVG(is_late) * 100, 1) FROM base WHERE experience_days > 180
)
ORDER BY segment;
-- Answer: late deliveries are most common for bike couriers in snow (71.7 %), in the peak hours (38.7 % vs 19.6 % in other hours) and for couriers under 60 days (45.7 % vs 25.3 % over 180 days); on average 28.9 %.
-- CSV:    data/processed/kp3_late_segments.csv
-- Check: ✅ share of late orders / orders: all delivered 28.9 % (52 675) · bike + snow 71.7 % (1 748) · scooter + snow 30.5 % (1 716) · peak hours 38.7 % (25 568) · other hours 19.6 % (27 107) · courier < 60 days 45.7 % (5 367) · courier > 180 days 25.3 % (35 891). Only orders with a known is_late are counted.

-- KQ4. How do late deliveries affect ratings and cancellations?
-- Note: new summary query
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
base AS (
  SELECT o.status, o.is_late, o.customer_rating, w.condition AS weather
  FROM orders_clean AS o
  LEFT JOIN `n8nintegration-490416.yizha_poruch.weather_daily` AS w
    ON w.city = o.city AND w.date = o.order_date
)
SELECT segment, metric, orders, value
FROM (
  SELECT '1. delivered on time' AS segment, 'avg rating' AS metric, COUNT(*) AS orders, ROUND(AVG(customer_rating), 2) AS value
  FROM base WHERE status = 'delivered' AND is_late = 0
  UNION ALL
  SELECT '2. delivered late',  'avg rating',      COUNT(*), ROUND(AVG(customer_rating), 2)
  FROM base WHERE status = 'delivered' AND is_late = 1
  UNION ALL
  SELECT '3. weather = snow',  'cancel rate, %',  COUNT(*), ROUND(AVG(IF(status = 'cancelled', 1, 0)) * 100, 1)
  FROM base WHERE weather = 'snow'
  UNION ALL
  SELECT '4. weather = clear', 'cancel rate, %',  COUNT(*), ROUND(AVG(IF(status = 'cancelled', 1, 0)) * 100, 1)
  FROM base WHERE weather = 'clear'
)
ORDER BY segment;
-- Answer: late orders are rated 1.16 lower (3.35 vs 4.51); cancellations are clearly higher only in snow (6.5 % vs 4.0 % in clear weather).
-- CSV:    data/processed/kp4_rating_cancel.csv
-- Check: ✅ on time 37 470 orders, avg rating 4.51 · late 15 205, 3.35 (37 470 + 15 205 = 52 675) · snow: 4 760 orders, cancel rate 6.5 % · clear: 26 155, 4.0 %. Rating difference 1.16 (4.51 − 3.35); cancellations in snow are 2.5 points higher.

-- KQ5. Which acquisition channels pay off and which do not?
-- Note: = query 2.12
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
),
dedup_c AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY signup_date) AS rn
  FROM `n8nintegration-490416.yizha_poruch.customers`
),
customers_clean AS (
  SELECT
    c.* EXCEPT (rn, city, gender, age),
    CASE
      WHEN LOWER(TRIM(c.city)) IN ('kyiv', 'kiev')       THEN 'Kyiv'
      WHEN LOWER(TRIM(c.city)) IN ('lviv', 'lvov')       THEN 'Lviv'
      WHEN LOWER(TRIM(c.city)) IN ('odesa', 'odessa')    THEN 'Odesa'
      WHEN LOWER(TRIM(c.city)) IN ('kharkiv', 'kharkov') THEN 'Kharkiv'
      WHEN LOWER(TRIM(c.city)) IN ('dnipro', 'dnepr')    THEN 'Dnipro'
    END                                     AS city,     -- 18 spellings → 5 cities
    COALESCE(c.gender, 'unknown')           AS gender,   -- NULL → 'unknown'
    IF(c.age < 16 OR c.age > 90, NULL, c.age) AS age     -- impossible → NULL
  FROM dedup_c AS c
  WHERE c.rn = 1
),
channel_stats AS (
  SELECT
    c.acquisition_channel                                             AS channel,
    COUNT(DISTINCT c.customer_id)                                     AS customers,
    COUNTIF(o.status = 'delivered')                                   AS orders_delivered,
    ROUND(COUNTIF(o.status = 'delivered') / COUNT(DISTINCT c.customer_id), 2)           AS orders_per_customer,
    ROUND(SUM(IF(o.status = 'delivered', o.total_uah, 0)) / COUNT(DISTINCT c.customer_id), 1) AS gmv_per_customer_uah,
    ROUND(SUM(o.platform_revenue) / COUNT(DISTINCT c.customer_id), 1) AS revenue_per_customer_uah
  FROM customers_clean AS c
  LEFT JOIN orders_clean AS o
    ON o.customer_id = c.customer_id
  WHERE c.signup_date BETWEEN '2024-01-01' AND '2025-12-31'
  GROUP BY channel
),
channel_cac AS (
  SELECT
    s.channel,
    CAST(s.spend_uah AS INT64)                                        AS spend_uah,
    n.new_customers,
    ROUND(s.spend_uah / n.new_customers, 1)                           AS cac_uah
  FROM (
    SELECT channel, SUM(spend_uah) AS spend_uah
    FROM `n8nintegration-490416.yizha_poruch.marketing_spend`
    WHERE month BETWEEN '2024-01-01' AND '2025-12-31'         -- spend 2024–2025 (task 2.12)
    GROUP BY channel
  ) AS s
  JOIN (
    SELECT acquisition_channel AS channel, COUNT(*) AS new_customers
    FROM customers_clean
    WHERE signup_date BETWEEN '2024-01-01' AND '2025-12-31'
    GROUP BY channel
  ) AS n
    ON n.channel = s.channel
)
SELECT
  st.channel,
  st.customers,
  st.orders_per_customer,
  st.gmv_per_customer_uah,
  st.revenue_per_customer_uah,
  ca.spend_uah,
  ca.cac_uah,
  ROUND(st.revenue_per_customer_uah / ca.cac_uah, 2)                  AS revenue_to_cac
FROM channel_stats AS st
LEFT JOIN channel_cac AS ca
  ON ca.channel = st.channel
ORDER BY revenue_to_cac DESC NULLS LAST;
-- Answer: TikTok does not pay off (revenue per customer 365.0 UAH vs CAC 413.8 UAH → 0.88), the best channel is referral (15.52); google_ads 2.42 and instagram 1.78 pay off, organic has no spend.
-- CSV:    data/processed/kp5_channels_cac.csv
-- Check: result = 2.12 ✅

-- KQ6. How do promo codes affect the average check and the platform revenue?
-- Note: = query 2.13 a
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
),
orders_clean AS (
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
)
SELECT
  COALESCE(o.promo_code, 'no_promo')    AS promo,
  COUNT(*)                              AS orders_delivered,
  ROUND(AVG(o.subtotal_uah), 1)         AS avg_subtotal_uah,
  CAST(SUM(o.discount_clean) AS INT64)  AS discount_uah,
  CAST(ROUND(SUM(o.platform_revenue)) AS INT64) AS platform_revenue_uah
FROM orders_clean AS o
WHERE o.status = 'delivered'
GROUP BY promo
ORDER BY orders_delivered DESC;
-- Answer: promo codes slightly raise the check (FRIDAY15 +37.5 UAH: 623.7 vs 586.2) but lower the platform revenue per order (WELCOME20 41.3 UAH vs 140.3 without a code); 71.2 % of WELCOME20 customers order again (2.13 b; orientation for comparison: 72.6 % from 2.15).
-- CSV:    data/processed/kp6_promo.csv
-- Check: result = 2.13 ✅

-- KQ7. Should the new checkout be introduced?
-- Note: = query 2.14 a
WITH sessions AS (
  SELECT
    *,
    PERCENTILE_CONT(checkout_time_sec, 0.5) OVER (PARTITION BY test_group) AS median_checkout_sec
  FROM `n8nintegration-490416.yizha_poruch.ab_test_sessions`
)
SELECT
  test_group,
  COUNT(*)                                          AS sessions,
  ROUND(COUNT(*) / SUM(COUNT(*)) OVER () * 100, 1)  AS share_pct,
  COUNTIF(converted = 1)                            AS converted_sessions,
  ROUND(AVG(converted) * 100, 2)                    AS conversion_pct,
  ROUND(AVG(order_value_uah), 1)                    AS avg_order_value_uah,
  MAX(median_checkout_sec)                          AS median_checkout_sec
FROM sessions
GROUP BY test_group
ORDER BY test_group;
-- Answer: the new checkout converts better — 12.42 % vs 11.20 % (+1.22 points) — and is 13 seconds faster (median 70 vs 83); significance is tested in Python.
-- CSV:    data/processed/kp7_ab_test.csv
-- Check: result = 2.14 ✅


-- ============ Appendix. VIEW as the data source for Tableau (checklist) ============

-- Task VIEW (preparation for Tableau). VIEWs orders_clean and customers_clean = the cleaning from 2.4 saved once in the database
-- Question: save the cleaning as VIEWs, check them against the control numbers, export for Tableau Public (it cannot connect to BigQuery).
-- Note: the VIEWs have the same columns as the CTEs in every query above; the CTE copy in each query stays (task rule 2.4).
--       Export: data/processed/orders_clean_sql.csv and customers_clean_sql.csv (+ .xlsx copies for Tableau locale issues).

-- Step 1. VIEW orders_clean
CREATE OR REPLACE VIEW `n8nintegration-490416.yizha_poruch.orders_clean` AS
WITH dedup AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_datetime) AS rn
  FROM `n8nintegration-490416.yizha_poruch.orders`
)
  SELECT
    d.* EXCEPT (rn),
    r.city,                                                    -- orders has no city → from restaurants
    r.cuisine,                                                 -- added: needed for key question 2
    DATE(d.order_datetime)        AS order_date,
    LOWER(TRIM(d.payment_method)) AS payment_clean,            -- 16 spellings → 4
    ABS(d.discount_uah)           AS discount_clean,           -- sign error in 6 rows
    IF(d.distance_km = 0 OR d.distance_km > 50, NULL, d.distance_km)
                                  AS distance_clean,           -- impossible → NULL, row stays
    IF(d.delivery_time_min < 0 OR d.delivery_time_min > 300, NULL, d.delivery_time_min)
                                  AS delivery_time_clean,      -- impossible → NULL, row stays
    IF(d.status = 'delivered',
       d.subtotal_uah * r.commission_rate + d.delivery_fee_uah - ABS(d.discount_uah),
       NULL)                      AS platform_revenue,         -- task formula, delivered only
    CASE WHEN d.status = 'delivered' AND d.delivery_time_min BETWEEN 0 AND 300
         THEN IF(d.delivery_time_min > d.promised_time_min, 1, 0)
    END                           AS is_late                   -- NULL = not delivered / time unknown
  FROM dedup AS d
  JOIN `n8nintegration-490416.yizha_poruch.restaurants` AS r
    ON r.restaurant_id = d.restaurant_id
  WHERE d.rn = 1                                               -- keep 1 row per order_id
  -- impossible distance / delivery time: NULL instead of a WHERE filter
;

-- Step 2. VIEW customers_clean
CREATE OR REPLACE VIEW `n8nintegration-490416.yizha_poruch.customers_clean` AS
WITH dedup_c AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY signup_date) AS rn
  FROM `n8nintegration-490416.yizha_poruch.customers`
)
  SELECT
    c.* EXCEPT (rn, city, gender, age),
    CASE
      WHEN LOWER(TRIM(c.city)) IN ('kyiv', 'kiev')       THEN 'Kyiv'
      WHEN LOWER(TRIM(c.city)) IN ('lviv', 'lvov')       THEN 'Lviv'
      WHEN LOWER(TRIM(c.city)) IN ('odesa', 'odessa')    THEN 'Odesa'
      WHEN LOWER(TRIM(c.city)) IN ('kharkiv', 'kharkov') THEN 'Kharkiv'
      WHEN LOWER(TRIM(c.city)) IN ('dnipro', 'dnepr')    THEN 'Dnipro'
    END                                     AS city,     -- 18 spellings → 5 cities
    COALESCE(c.gender, 'unknown')           AS gender,   -- NULL → 'unknown'
    IF(c.age < 16 OR c.age > 90, NULL, c.age) AS age     -- impossible → NULL
  FROM dedup_c AS c
  WHERE c.rn = 1;

-- Step 3. Control check of the VIEWs
SELECT
  COUNT(*)                                                          AS orders_rows,
  COUNTIF(status = 'delivered')                                     AS orders_delivered,
  CAST(SUM(IF(status = 'delivered', total_uah, 0)) AS INT64)        AS gmv_uah,
  CAST(ROUND(SUM(platform_revenue)) AS INT64)                       AS platform_revenue_uah,
  ROUND(AVG(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) * 100, 1) AS cancel_rate_pct,
  (SELECT COUNT(*) FROM `n8nintegration-490416.yizha_poruch.customers_clean`)                        AS customers_rows
FROM `n8nintegration-490416.yizha_poruch.orders_clean`;
-- Result:   both VIEWs created. Control: orders_rows 54 938 · orders_delivered 52 694 · gmv_uah 31 614 673 · platform_revenue_uah 6 692 331 ·
--           cancel_rate_pct 4.1 · customers_rows 7 000 — all six numbers equal the control numbers of 2.4.
-- Decision: the VIEWs reproduce the cleaning of the CTEs → clean data source for Tableau (task 3.1);
--           exported to data/processed/orders_clean_sql.csv and customers_clean_sql.csv.
