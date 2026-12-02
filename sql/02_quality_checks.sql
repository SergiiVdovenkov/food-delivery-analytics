/* ============================================================
   Final project «YizhaPoruch» — food delivery analytics
   File:     02_quality_checks.sql
   Dialect:  BigQuery (Google Cloud, sandbox)
   Dataset:  n8nintegration-490416.yizha_poruch (location: EU)
   Author:   Sergii Vdovenkov
   Conventions:
     - raw tables = CSV files as delivered (data/raw/), never changed
     - 01_load.sql           = load + row counts + column types (2.1); ER diagram: docs/er_diagram.png (2.2)
     - 02_quality_checks.sql = quality checks + cleaning, orders_clean (2.3–2.4)   ← this file
     - 03_key_questions.sql  = key questions + window functions + answers (2.5–2.20), VIEW for Tableau
     - every step: question → query → Result → Decision
     - Parts A–E = parts А–Ґ of the task (A data, B aggregations, C joins, D window functions, E answers)
   Cleaning rules = the same as in Google Sheets (block 1) and Python (4.1).
   Control after cleaning (must match Sheets): 54 938 orders · 7 000 customers ·
     52 694 delivered · GMV 31 614 673 UAH · AOV 600.0 · platform revenue 6 692 331 UAH ·
     cancel rate 4.1 % · GMV Dec 2025 vs Dec 2024 +42.5 %
   ============================================================ */


-- ============ Part A. Database and data quality ============

-- Task 2.3. Data quality checks (6 checks from the task)
-- All checks run on the RAW tables (duplicates included).


-- ---------- Check 1. NULLs in every column of orders and customers ----------

-- Step 1a. NULLs per column in orders
-- Question: which columns have empty values — error or expected?
SELECT
  COUNT(*)                            AS rows_total,
  COUNT(*) - COUNT(order_id)          AS order_id_nulls,
  COUNT(*) - COUNT(customer_id)       AS customer_id_nulls,
  COUNT(*) - COUNT(restaurant_id)     AS restaurant_id_nulls,
  COUNT(*) - COUNT(courier_id)        AS courier_id_nulls,
  COUNT(*) - COUNT(order_datetime)    AS order_datetime_nulls,
  COUNT(*) - COUNT(platform)          AS platform_nulls,
  COUNT(*) - COUNT(payment_method)    AS payment_method_nulls,
  COUNT(*) - COUNT(items_count)       AS items_count_nulls,
  COUNT(*) - COUNT(subtotal_uah)      AS subtotal_nulls,
  COUNT(*) - COUNT(discount_uah)      AS discount_nulls,
  COUNT(*) - COUNT(delivery_fee_uah)  AS delivery_fee_nulls,
  COUNT(*) - COUNT(total_uah)         AS total_nulls,
  COUNT(*) - COUNT(tip_uah)           AS tip_nulls,
  COUNT(*) - COUNT(promo_code)        AS promo_code_nulls,
  COUNT(*) - COUNT(distance_km)       AS distance_nulls,
  COUNT(*) - COUNT(status)            AS status_nulls,
  COUNT(*) - COUNT(cancel_reason)     AS cancel_reason_nulls,
  COUNT(*) - COUNT(prep_time_min)     AS prep_time_nulls,
  COUNT(*) - COUNT(promised_time_min) AS promised_time_nulls,
  COUNT(*) - COUNT(delivery_time_min) AS delivery_time_nulls,
  COUNT(*) - COUNT(customer_rating)   AS rating_nulls
FROM `n8nintegration-490416.yizha_poruch.orders`;
-- Result:   rows 55 078 (raw, incl. duplicates). NULLs only in 6 of 21 columns:
--           courier_id 344 · promo_code 44 091 · cancel_reason 52 829 ·
--           prep_time_min 2 249 · delivery_time_min 2 249 · customer_rating 31 447; all others 0.
-- Decision: all NULLs are expected, no fix needed:
--           2 249 = cancelled orders (no prep / delivery time); 52 829 = delivered (no cancel reason);
--           2 249 + 52 829 = 55 078 ✓; 344 = cancelled before a courier was assigned;
--           promo_code NULL = order without a code (empty CSV cells loaded as NULL, not '') → COALESCE in 2.13;
--           rating NULL = customer did not rate → excluded from averages, not replaced.

-- Step 1b. NULLs per column in customers
SELECT
  COUNT(*)                              AS rows_total,
  COUNT(*) - COUNT(customer_id)         AS customer_id_nulls,
  COUNT(*) - COUNT(signup_date)         AS signup_date_nulls,
  COUNT(*) - COUNT(city)                AS city_nulls,
  COUNT(*) - COUNT(age)                 AS age_nulls,
  COUNT(*) - COUNT(gender)              AS gender_nulls,
  COUNT(*) - COUNT(acquisition_channel) AS channel_nulls,
  COUNT(*) - COUNT(device_os)           AS device_os_nulls,
  COUNT(*) - COUNT(loyalty_member)      AS loyalty_nulls
FROM `n8nintegration-490416.yizha_poruch.customers`;
-- Result:   rows 7 025 (raw); NULLs: age 382 · gender 563; all others 0.
-- Decision: gender NULL → 'unknown' (keeps the customer in gender splits);
--           age NULL → keep NULL (an age cannot be invented; Python 5.3 may use the median).


-- ---------- Check 2. Duplicate keys ----------

-- Step 2a. Which keys occur more than once (task hint: GROUP BY … HAVING COUNT(*) > 1)
SELECT order_id, COUNT(*) AS cnt
FROM `n8nintegration-490416.yizha_poruch.orders`
GROUP BY order_id
HAVING COUNT(*) > 1
ORDER BY order_id;
-- Result:   140 order_ids, each exactly 2 times (first: O001179, O001895, O002820 …).
-- Decision: duplicates exist in both tables → check whether they are full copies (Step 2b).

SELECT customer_id, COUNT(*) AS cnt
FROM `n8nintegration-490416.yizha_poruch.customers`
GROUP BY customer_id
HAVING COUNT(*) > 1
ORDER BY customer_id;
-- Result:   25 customer_ids, each exactly 2 times.

-- Step 2b. Extra check: are the duplicates full copies of a row?
-- TO_JSON_STRING(o) = the whole row as one text → COUNT(DISTINCT …) counts unique rows.
SELECT 'orders' AS tbl,
       COUNT(*) - COUNT(DISTINCT order_id)          AS extra_rows_by_key,
       COUNT(*) - COUNT(DISTINCT TO_JSON_STRING(o)) AS extra_rows_full_copy
FROM `n8nintegration-490416.yizha_poruch.orders` AS o
UNION ALL
SELECT 'customers',
       COUNT(*) - COUNT(DISTINCT customer_id),
       COUNT(*) - COUNT(DISTINCT TO_JSON_STRING(c))
FROM `n8nintegration-490416.yizha_poruch.customers` AS c;
-- Result:   orders 140 = 140 · customers 25 = 25.
-- Decision: every duplicate is a full copy (technical double load), not a different order with the
--           same ID → keep one row per key (ROW_NUMBER() … = 1 in 2.4):
--           55 078 − 140 = 54 938 orders, 7 025 − 25 = 7 000 customers (= Sheets).


-- ---------- Check 3. Value ranges: MIN / MAX ----------

-- Step 3a. Orders: dates, amounts, distance, delivery time + count of impossible values
SELECT
  MIN(order_datetime)    AS first_order,  MAX(order_datetime)    AS last_order,
  MIN(subtotal_uah)      AS min_subtotal, MAX(subtotal_uah)      AS max_subtotal,
  MIN(discount_uah)      AS min_discount, MAX(discount_uah)      AS max_discount,
  MIN(total_uah)         AS min_total,    MAX(total_uah)         AS max_total,
  MIN(distance_km)       AS min_distance, MAX(distance_km)       AS max_distance,
  MIN(delivery_time_min) AS min_delivery, MAX(delivery_time_min) AS max_delivery,
  COUNTIF(discount_uah < 0)        AS discount_negative,
  COUNTIF(distance_km = 0)         AS distance_zero,
  COUNTIF(distance_km > 50)        AS distance_over_50,
  COUNTIF(delivery_time_min < 0)   AS delivery_negative,
  COUNTIF(delivery_time_min > 300) AS delivery_over_300
FROM `n8nintegration-490416.yizha_poruch.orders`;
-- Result:   period 2024-01-01 00:59 → 2025-12-31 23:59 (UTC) ✓ · subtotal 61–4 261 · total 71–4 261 ·
--           discount −150…381 (6 negative) · distance 0–392.24 km (12 = 0 km, 8 > 50 km) ·
--           delivery −30…890 min (4 negative, 15 > 300 min).
-- Decision: dates and amounts are plausible; impossible values (thresholds from task 1.6):
--           discount < 0 (6)                → ABS(): sign error (total was calculated with a positive discount);
--           distance = 0 or > 50 km (20)    → NULL: order is real, only the distance is wrong;
--           delivery < 0 or > 300 min (19)  → NULL: order stays for revenue, excluded from delivery metrics.
--           NULL, not a WHERE filter → row count stays 54 938.

-- Step 3b. Customers: signup dates and age
SELECT
  MIN(signup_date) AS first_signup, MAX(signup_date) AS last_signup,
  MIN(age)         AS min_age,      MAX(age)         AS max_age,
  COUNTIF(age < 16) AS age_under_16,
  COUNTIF(age > 90) AS age_over_90
FROM `n8nintegration-490416.yizha_poruch.customers`;
-- Result:   signup 2023-06-02 → 2025-12-19 · age 0–150 · under 16: 3 · over 90: 3.
-- Decision: signups before 2024 are plausible (registered before the analysed period);
--           age < 16 or > 90 (6) → NULL: impossible for a customer.


-- ---------- Check 4. Distinct spellings ----------

-- Step 4a. payment_method
SELECT payment_method, COUNT(*) AS cnt
FROM `n8nintegration-490416.yizha_poruch.orders`
GROUP BY payment_method
ORDER BY cnt DESC;
-- Result:   16 spellings of 4 methods (card, CARD, 'card ', Card …); 600 rows not in lower case / with spaces.
-- Decision: LOWER(TRIM(payment_method)) → 4 values: card, google_pay, apple_pay, cash.

-- Step 4b. customers.city
SELECT city, COUNT(*) AS cnt
FROM `n8nintegration-490416.yizha_poruch.customers`
GROUP BY city
ORDER BY cnt DESC;
-- Result:   18 spellings of 5 cities; 212 non-standard rows: case (KYIV, kyiv), spaces (' Kyiv', 'Lviv '),
--           old / Russian names (Kiev, Odessa, Lvov, Kharkov, Dnepr).
-- Decision: LOWER(TRIM(city)) + CASE mapping → Kyiv, Lviv, Odesa, Kharkiv, Dnipro
--           (LOWER/TRIM alone does not fix Kiev → Kyiv; same mapping as Sheets «city_map»).


-- ---------- Check 5. Orders without weather ----------

-- Step 5a. Count (task hint: LEFT JOIN weather_daily … WHERE w.date IS NULL)
-- orders has no city → city from restaurants; weather key = city + date
SELECT COUNT(*) AS orders_without_weather
FROM `n8nintegration-490416.yizha_poruch.orders`        AS o
JOIN `n8nintegration-490416.yizha_poruch.restaurants`   AS r USING (restaurant_id)
LEFT JOIN `n8nintegration-490416.yizha_poruch.weather_daily` AS w
       ON w.city = r.city
      AND w.date = DATE(o.order_datetime)
WHERE w.date IS NULL;
-- Result:   163 of 55 078 orders.
-- Decision: 163 orders have no weather row → find the missing city-days (Step 5b).

-- Step 5b. Which city-days are missing
SELECT r.city, DATE(o.order_datetime) AS order_date, COUNT(*) AS orders
FROM `n8nintegration-490416.yizha_poruch.orders`        AS o
JOIN `n8nintegration-490416.yizha_poruch.restaurants`   AS r USING (restaurant_id)
LEFT JOIN `n8nintegration-490416.yizha_poruch.weather_daily` AS w
       ON w.city = r.city
      AND w.date = DATE(o.order_datetime)
WHERE w.date IS NULL
GROUP BY r.city, order_date
ORDER BY order_date;
-- Result:   12 city-days in 2025 (Dnipro 3 · Kharkiv 4 · Lviv 4 · Odesa 1), 7–23 orders each.
-- Decision: keep these orders; in weather analysis use LEFT JOIN (INNER JOIN would silently drop 163 orders,
--           trap 2.9); weather = NULL / 'unknown' for them.


-- ---------- Check 6. Wrong order total ----------

-- Step 6. Orders where total ≠ subtotal − discount + delivery fee (all amounts are whole numbers)
SELECT order_id, subtotal_uah, discount_uah, delivery_fee_uah, total_uah
FROM `n8nintegration-490416.yizha_poruch.orders`
WHERE total_uah <> subtotal_uah - discount_uah + delivery_fee_uah
ORDER BY order_id;
-- Result:   6 orders (O004127, O007761, O014312, O033050, O038341, O041481) — all with a negative discount.
-- Decision: the same 6 rows as in Check 3 → one problem (sign error), not two:
--           after ABS(discount_uah) the total adds up for every order.


/* Summary for README — problem → rows → decision → why (raw counts; after deduplication in brackets)
   | Problem                                   | Rows        | Decision                         | Why                                      |
   |-------------------------------------------|-------------|----------------------------------|------------------------------------------|
   | Full duplicate rows: orders / customers   | 140 / 25    | keep 1 row per key               | technical double load                    |
   | payment_method: 16 spellings              | 600         | LOWER(TRIM())                    | same 4 payment methods                   |
   | customers.city: 18 spellings              | 212 (210)   | LOWER(TRIM()) + CASE → 5 cities  | case, spaces, old / Russian names        |
   | gender NULL                               | 563 (560)   | 'unknown'                        | keep customer in splits                  |
   | age NULL                                  | 382 (380)   | keep NULL                        | age cannot be invented                   |
   | age < 16 or > 90                          | 6           | NULL                             | impossible for a customer                |
   | distance_km = 0 or > 50                   | 20          | NULL                             | order is real, only the field is wrong   |
   | delivery_time_min < 0 or > 300            | 19          | NULL                             | order stays for revenue                  |
   | discount_uah < 0 (= 6 wrong totals)       | 6           | ABS()                            | sign error; total adds up afterwards     |
   | orders without weather (12 city-days)     | 163         | keep, LEFT JOIN                  | INNER JOIN would drop them               |
   | NULL courier / times / cancel_reason /    | —           | keep                             | expected: cancelled orders, no promo,    |
   |   promo_code / rating                     |             |                                  |   no rating                              |
*/


-- Task 2.4. Clean data through CTE: orders_clean and customers_clean
-- Applies every decision from the 2.3 summary table. Rule from the task: copy the CTE
-- to the top of every following query (03_key_questions.sql).
-- Rows: orders 55 078 → 54 938 · customers 7 025 → 7 000.


-- Step 1. orders_clean — one row per order + city, date and clean columns
-- Question: after cleaning, do the control numbers match Google Sheets?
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
  COUNT(*)                                                         AS orders_rows,
  COUNTIF(status = 'delivered')                                    AS delivered,
  CAST(SUM(IF(status = 'delivered', total_uah, 0)) AS INT64)       AS gmv_uah,
  ROUND(SUM(IF(status = 'delivered', total_uah, 0))
        / COUNTIF(status = 'delivered'), 1)                        AS aov_uah,
  CAST(ROUND(SUM(platform_revenue)) AS INT64)                      AS platform_revenue_uah,
  ROUND(COUNTIF(status = 'cancelled') / COUNT(*) * 100, 1)         AS cancel_rate_pct,
  COUNT(DISTINCT payment_clean)                                    AS payment_methods,
  COUNTIF(discount_clean <> discount_uah)                          AS discounts_fixed,
  COUNT(*) - COUNT(distance_clean)                                 AS distance_nulls,
  COUNTIF(status = 'delivered' AND delivery_time_clean IS NULL)    AS delivered_time_nulls,
  SUM(is_late)                                                     AS late_orders,
  COUNTIF(total_uah <> subtotal_uah - discount_clean + delivery_fee_uah) AS wrong_totals_after
FROM orders_clean;
-- Result:   54 938 orders · 52 694 delivered · GMV 31 614 673 UAH · AOV 600.0 · platform revenue 6 692 331 UAH ·
--           cancel rate 4.1 % · 4 payment methods · 6 discounts fixed · 20 distance NULL ·
--           19 delivered orders without valid time · 15 205 late · 0 wrong totals after ABS.
-- Decision: all control numbers match Google Sheets → cleaning in SQL = cleaning in Sheets.
--           orders_clean is the base for every query in 03_key_questions.sql.


-- Step 2. customers_clean — one row per customer, 5 city names, gender filled, impossible age → NULL
WITH dedup_c AS (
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
SELECT
  COUNT(*)                     AS customers_rows,
  COUNT(DISTINCT city)         AS cities,
  COUNTIF(city IS NULL)        AS city_not_mapped,
  COUNTIF(city = 'Kyiv')       AS kyiv,
  COUNTIF(city = 'Lviv')       AS lviv,
  COUNTIF(city = 'Odesa')      AS odesa,
  COUNTIF(city = 'Kharkiv')    AS kharkiv,
  COUNTIF(city = 'Dnipro')     AS dnipro,
  COUNTIF(gender = 'unknown')  AS gender_unknown,
  COUNT(*) - COUNT(age)        AS age_nulls
FROM customers_clean;
-- Result:   7 000 customers · 5 cities, 0 unmapped · Kyiv 2 863 · Lviv 1 260 · Odesa 1 084 · Kharkiv 917 ·
--           Dnipro 876 · gender unknown 560 · age NULL 386 (380 empty + 6 impossible).
-- Decision: matches Google Sheets → customers_clean is used for key question 5 (channels, CAC).
