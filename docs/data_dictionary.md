# Data Dictionary — YizhaPoruch Food Delivery Analytics

Source: 9 CSV files in `data/raw/` (copies of the mentor's dataset, never modified).
Period: 2024-01-01 – 2025-12-31 (weather until 2026-01-31, `new_orders` — January 2026). Currency: UAH.
Column meanings follow the project brief; profiling (types, nulls, examples) was done on the raw CSV files with a Python script.

**Legend:** PK — primary key · FK — foreign key · *Raw issues* — what the raw data contains before cleaning (counted on `data/raw/`).

## Overview

| Table | Rows | One row = | Keys |
| --- | ---: | --- | --- |
| `orders` | 55,078 | one order | PK `order_id`; FK `customer_id`, `restaurant_id`, `courier_id` |
| `customers` | 7,025 | one customer | PK `customer_id` |
| `restaurants` | 186 | one partner restaurant | PK `restaurant_id`; FK `city` |
| `couriers` | 375 | one courier | PK `courier_id`; FK `city` |
| `cities` | 5 | one city | PK `city` |
| `weather_daily` | 3,798 | weather in one city on one day | PK (`city`, `date`) |
| `marketing_spend` | 480 | spend for one month × city × channel | key (`month`, `city`, `channel`) |
| `ab_test_sessions` | 32,000 | one session that reached checkout | PK `session_id`; FK `customer_id` |
| `new_orders` | 300 | one new order (Jan 2026) without actual delivery time | PK `order_id` |

**Joins to remember**
- `orders` has no city → city = `restaurants.city` (JOIN on `restaurant_id`).
- Weather → JOIN on two fields: `restaurants.city` + date of `orders.order_datetime` = `weather_daily.city` + `weather_daily.date`.

---

## orders

| Column | Type | Description | Example | Raw issues |
| --- | --- | --- | --- | --- |
| `order_id` | string | order ID (PK) | O000001 | 140 fully duplicated rows |
| `customer_id` | string | FK → customers | U00961 | |
| `restaurant_id` | string | FK → restaurants | R0018 | |
| `courier_id` | string | FK → couriers | C0029 | 344 nulls (all cancelled) |
| `order_datetime` | datetime | date and time of the order | 2024-01-01 10:22:54 | |
| `platform` | string | ios / android / web | ios | |
| `payment_method` | string | payment method | card | 16 spellings of 4 values (case, trailing spaces) |
| `items_count` | integer | number of items | 3 | |
| `subtotal_uah` | decimal | food value | 785 | |
| `discount_uah` | decimal | promo code discount | 150 | 6 negative values |
| `delivery_fee_uah` | decimal | delivery fee | 45 | |
| `total_uah` | decimal | paid by customer = subtotal − discount + delivery_fee | 541 | 6 rows break the formula |
| `tip_uah` | integer | tip for the courier | 25 | |
| `promo_code` | string | WELCOME20 (first order, −20 %), FRIDAY15 (Friday, −15 %), FREEDEL (free delivery), SUMMER10 (summer 2025, −10 %); empty = no promo | FRIDAY15 | 44,091 nulls = no promo (expected) |
| `distance_km` | decimal | distance restaurant → customer, km | 2.61 | 12 × 0 km; 8 × > 30 km (max 392) |
| `status` | string | delivered / cancelled | delivered | |
| `cancel_reason` | string | cancellation reason | long_wait | nulls for delivered (expected) |
| `prep_time_min` | decimal | actual preparation time, min | 21.7 | 2,249 nulls (all cancelled) |
| `promised_time_min` | decimal | delivery time promised by the app, min | 40 | |
| `delivery_time_min` | decimal | actual time from order to delivery, min; late if > promised | 36 | 2,249 nulls (all cancelled); 4 × ≤ 0; 15 × > 180 (max 890) |
| `customer_rating` | decimal | customer rating 1–5, optional | 4 | 31,447 nulls (expected — not everyone rates) |

## customers

| Column | Type | Description | Example | Raw issues |
| --- | --- | --- | --- | --- |
| `customer_id` | string | customer ID (PK) | U00001 | 25 fully duplicated rows |
| `signup_date` | date | registration date (from June 2023) | 2023-06-02 | |
| `city` | string | customer city | Kyiv | 18 spellings of 5 cities (Kiev, KYIV, Odessa, Lvov, Dnepr, spaces) |
| `age` | decimal | age | 28 | 382 nulls; 3 × < 14 (min 0); 3 × > 90 (max 150) |
| `gender` | string | F / M | F | 563 nulls |
| `acquisition_channel` | string | organic, google_ads, instagram, tiktok, referral | organic | |
| `device_os` | string | main device | iOS | |
| `loyalty_member` | flag 0/1 | 1 = loyalty programme (free delivery) | 1 | |

## restaurants

| Column | Type | Description | Example | Raw issues |
| --- | --- | --- | --- | --- |
| `restaurant_id` | string | restaurant ID (PK) | R0001 | |
| `restaurant_name` | string | name | Royal Slice | 153 names for 186 IDs — same name in several cities/branches → key is `restaurant_id`, not the name |
| `city` | string | FK → cities | Kyiv | |
| `cuisine` | string | cuisine (9 values) | Pizza | |
| `price_level` | integer | price level 1–3 | 2 | |
| `avg_prep_time_min` | decimal | declared average preparation time, min | 23.0 | |
| `commission_rate` | decimal | share of `subtotal_uah` paid to the service | 0.18 | |
| `partner_since` | date | start of partnership | 2023-12-22 | |

## couriers

| Column | Type | Description | Example | Raw issues |
| --- | --- | --- | --- | --- |
| `courier_id` | string | courier ID (PK) | C0001 | |
| `city` | string | FK → cities | Lviv | |
| `vehicle_type` | string | bike / scooter / car | scooter | 4 nulls |
| `employment_type` | string | full-time / part-time | full-time | |
| `hire_date` | date | hire date | 2024-03-12 | |
| `courier_age` | integer | courier age | 37 | |

## cities

| Column | Type | Description | Example | Raw issues |
| --- | --- | --- | --- | --- |
| `city` | string | city (PK) | Kyiv | |
| `region` | string | region | Lviv Oblast | |
| `latitude` | decimal | latitude (Tableau map) | 50.4501 | |
| `longitude` | decimal | longitude (Tableau map) | 30.5234 | |
| `population_k` | integer | population, thousands | 2950 | |
| `launch_date` | date | service launch in the city | 2022-03-01 | |

## weather_daily

| Column | Type | Description | Example | Raw issues |
| --- | --- | --- | --- | --- |
| `date` | date | day (PK part) | 2024-01-01 | 12 city-days missing in 2025 (762 days × 5 cities = 3,810 expected) |
| `city` | string | city (PK part) | Kharkiv | |
| `condition` | string | clear / cloudy / rain / snow | rain | |
| `temp_c` | decimal | average temperature, °C | −3.7 | |
| `precipitation_mm` | decimal | precipitation, mm | 1.8 | |

## marketing_spend

| Column | Type | Description | Example | Raw issues |
| --- | --- | --- | --- | --- |
| `month` | date | first day of the month | 2024-01-01 | |
| `city` | string | city | Odesa | |
| `channel` | string | google_ads, instagram, tiktok, referral (referral = invitation bonuses; organic has no spend) | tiktok | |
| `spend_uah` | decimal | marketing spend | 4910 | |

## ab_test_sessions

| Column | Type | Description | Example | Raw issues |
| --- | --- | --- | --- | --- |
| `session_id` | string | session ID (PK) | S000001 | |
| `customer_id` | string | FK → customers | U05179 | |
| `session_datetime` | datetime | session start *(not described in brief)* | 2025-10-15 00:06:04 | |
| `test_group` | string | control (old checkout) / treatment (new one-click checkout) | treatment | |
| `device_os` | string | device *(not described in brief)* | Android | |
| `city` | string | city *(not described in brief)* | Kyiv | |
| `checkout_time_sec` | decimal | seconds spent on the checkout screen | 75 | |
| `converted` | flag 0/1 | 1 = session ended with an order | 1 | |
| `order_value_uah` | decimal | order value (only for converted = 1) | 427 | 28,218 nulls = not converted (expected) |

## new_orders

Same meaning as in `orders`; contains only the fields known **before** delivery (no `delivery_time_min`) — input for the model in block 5.

| Column | Type | Description | Example |
| --- | --- | --- | --- |
| `order_id` | string | order ID (PK) | N00178 |
| `customer_id` | string | FK → customers | U02659 |
| `restaurant_id` | string | FK → restaurants | R0048 |
| `courier_id` | string | FK → couriers | C0080 |
| `order_datetime` | datetime | date and time of the order | 2026-01-05 10:16:00 |
| `platform` | string | ios / android / web | android |
| `items_count` | integer | number of items | 4 |
| `distance_km` | decimal | distance restaurant → customer, km | 2.38 |
| `promised_time_min` | decimal | delivery time promised by the app, min | 40 |
