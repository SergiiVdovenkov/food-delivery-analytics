/* ============================================================
   Final project «YizhaPoruch» — food delivery analytics
   File:     01_load.sql
   Dialect:  BigQuery (Google Cloud, sandbox)
   Dataset:  n8nintegration-490416.yizha_poruch (location: EU)
   Author:   Sergii Vdovenkov
   Conventions:
     - raw tables = CSV files as delivered (data/raw/), never changed
     - 01_load.sql           = load + row counts + column types (2.1); ER diagram: docs/er_diagram.png (2.2)
     - 02_quality_checks.sql = quality checks + cleaning, orders_clean (2.3–2.4)
     - 03_key_questions.sql  = key questions + window functions + answers (2.5–2.20), VIEW for Tableau
     - every step: question → query → Result → Decision
     - Parts A–E = parts А–Ґ of the task (A data, B aggregations, C joins, D window functions, E answers)
   ============================================================ */


-- ============ Part A. Database and data quality ============

-- Task 2.1. Load all 9 CSV files and check rows and column types

/* How the data was loaded (BigQuery console, no code):
   dataset yizha_poruch → Create table → Upload → file from data/raw/
   File format: CSV · Schema: Auto detect · Header rows to skip: 1
   Table name = file name without .csv:
   orders, customers, restaurants, couriers, cities,
   weather_daily, marketing_spend, ab_test_sessions, new_orders */


-- Step 1. Row count per table vs. README of the dataset
-- Question: did all rows arrive?
SELECT 'orders' AS tbl, COUNT(*) AS rows_cnt, 55078 AS expected FROM `n8nintegration-490416.yizha_poruch.orders`
UNION ALL SELECT 'customers',        COUNT(*), 7025  FROM `n8nintegration-490416.yizha_poruch.customers`
UNION ALL SELECT 'restaurants',      COUNT(*), 186   FROM `n8nintegration-490416.yizha_poruch.restaurants`
UNION ALL SELECT 'couriers',         COUNT(*), 375   FROM `n8nintegration-490416.yizha_poruch.couriers`
UNION ALL SELECT 'cities',           COUNT(*), 5     FROM `n8nintegration-490416.yizha_poruch.cities`
UNION ALL SELECT 'weather_daily',    COUNT(*), 3798  FROM `n8nintegration-490416.yizha_poruch.weather_daily`
UNION ALL SELECT 'marketing_spend',  COUNT(*), 480   FROM `n8nintegration-490416.yizha_poruch.marketing_spend`
UNION ALL SELECT 'ab_test_sessions', COUNT(*), 32000 FROM `n8nintegration-490416.yizha_poruch.ab_test_sessions`
UNION ALL SELECT 'new_orders',       COUNT(*), 300   FROM `n8nintegration-490416.yizha_poruch.new_orders`;
-- Result:   all 9 tables match the README:
--           orders 55 078 · customers 7 025 · restaurants 186 · couriers 375 · cities 5 ·
--           weather_daily 3 798 · marketing_spend 480 · ab_test_sessions 32 000 · new_orders 300
-- Decision: load complete, no rows lost. Counts are raw (duplicates not yet removed — see 02).


-- Step 2. Column types per table
-- Question: are dates DATE/TIMESTAMP and amounts numeric?
SELECT table_name,
       STRING_AGG(CONCAT(column_name, ': ', data_type), ', ' ORDER BY ordinal_position) AS columns
FROM `n8nintegration-490416.yizha_poruch.INFORMATION_SCHEMA.COLUMNS`
GROUP BY table_name
ORDER BY table_name;
-- Result:   all types correct, no date or amount stored as STRING:
--           TIMESTAMP — orders.order_datetime, new_orders.order_datetime, ab_test_sessions.session_datetime
--           DATE      — customers.signup_date, couriers.hire_date, restaurants.partner_since,
--                       cities.launch_date, weather_daily.date, marketing_spend.month
--           FLOAT64   — all *_uah amounts (except tip_uah), distance_km, *_time_min,
--                       customer_rating, commission_rate, customers.age, spend_uah
--           INT64     — items_count, tip_uah, price_level, courier_age, population_k,
--                       loyalty_member, converted
--           STRING    — all IDs, statuses, names, categories
-- Decision: no manual schema needed; Auto detect result accepted.
--           Note: customers.age is FLOAT64 (values like 23.0) — fine for analysis.
