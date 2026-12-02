**English** | [Deutsch](README.de.md)

# YizhaPoruch — Food Delivery Analytics 2024–2025

Final project of the *Data Analytics & Engineering* course (Deutsche Tech Akademie, v03) · Sergii Vdovenkov · December 2026

**Tools:** Google Sheets · SQL (Google BigQuery) · Tableau Public · Python (pandas, SciPy, scikit-learn, XGBoost)

## Task

YizhaPoruch is a (fictional) food delivery service in five Ukrainian cities. Management, operations, marketing and the product team asked eight key questions: Are we growing? Where do we earn money? Why are we late, and does it hurt ratings and cancellations? Which marketing channel brings profitable customers? Do promo codes pay off? Should we launch the new checkout? Can we promise delivery times more accurately?

## Key questions and answers

| # | Question | Answer | Where |
| --- | --- | --- | --- |
| 1 | Are we growing, are there peaks? | Yes: revenue (GMV) 2025 **+60.8 %** (19.49 vs 12.12 M UAH), orders +60.2 %, average order value flat (≈ 600 UAH). Peak every December; Dec 2025 +42.5 % year over year. | `sql/03_key_questions.sql` 2.5–2.6, 2.17 |
| 2 | Where do we earn money? | Kyiv brings **40 %** of GMV; per 1,000 residents Lviv orders most (13.5 vs 7.3 in Kyiv). Pizza and Sushi bring **45 %** of platform revenue. No Pareto effect: 103 of 186 restaurants make 80 % of GMV. | 2.7, 2.16, 2.18 |
| 3 | Why are we late? | **28.9 %** of orders are late. Peak hours 12–13 and 18–20: 38.7 % vs 19.6 %. Bike couriers in snow: **71.7 %** late. New couriers (< 60 days): 45.7 % vs 25.3 %. | 2.10 |
| 4 | Do delays hurt ratings and cancellations? | Yes: rating **4.51** on time vs **3.35** late (significant). Cancellations in snow 6.5 % vs 4.0 % in clear weather. | 2.11, notebook 4.10–4.12 |
| 5 | Which channel brings profitable customers? | **Referrals**: CAC ≈ 100 UAH, platform revenue ≈ 1,552 UAH per customer. **TikTok** does not pay off: CAC 413.8 UAH > 365 UAH revenue per customer. | 2.12 |
| 6 | Do promo codes raise basket and repeat orders? | The basket is slightly higher (593–624 vs 586 UAH), but platform revenue per order is lower: WELCOME20 **41 UAH** vs 140 UAH without a code. 71 % of WELCOME20 customers order again — association, not proof. | 2.13, notebook 4.14, 4.16 |
| 7 | Launch the new checkout? | **Yes.** Conversion 11.20 % → **12.42 %** (+1.22 pp, χ² p = 0.0008), checkout 83 → 70 s, order value unchanged (p = 0.40). After Bonferroni only iOS is significant. ≈ 390 extra orders per month. | 2.14, notebook 4.5–4.9 |
| 8 | Can we promise delivery times more accurately? | **Yes.** XGBoost: mean error **4.2 min** vs 8.5 min of today's distance formula (R² 0.79). For January 2026, 87 of 300 orders (29 %) are predicted later than promised — mostly bikes and snow. | notebook 5.1–5.13 |

## Data

9 tables · 01.01.2024 – 31.12.2025 · UAH · raw files in `data/raw/` (never modified)

| Table | Rows | 1 row = | Key | Main columns |
| --- | ---: | --- | --- | --- |
| orders | 55,078 | one order | order_id | order_datetime, status, total_uah, discount_uah, promo_code, distance_km, promised_time_min, delivery_time_min, customer_rating |
| customers | 7,025 | one customer | customer_id | signup_date, city, acquisition_channel, loyalty_member |
| restaurants | 186 | one restaurant | restaurant_id | city, cuisine, commission_rate |
| couriers | 375 | one courier | courier_id | vehicle_type, hire_date |
| cities | 5 | one city | city | population_k, latitude, longitude |
| weather_daily | 3,798 | city × day | city + date | condition, temp_c |
| marketing_spend | 480 | month × city × channel | month + city + channel | spend_uah |
| ab_test_sessions | 32,000 | one checkout session | session_id | test_group, converted, order_value_uah |
| new_orders | 300 | new order (Jan 2026) | order_id | input for the delivery-time model |

**Joins:** an order gets its city from the restaurant; weather is joined on **city + date**. ER diagram: `docs/er_diagram.png`. Full column list: [`docs/data_dictionary.md`](docs/data_dictionary.md).

### Data quality — problems and decisions

One set of rules, applied identically in Sheets, SQL (`sql/02_quality_checks.sql`) and Python (`clean_orders()`).

| Problem | Rows | Decision | Why |
| --- | ---: | --- | --- |
| Full duplicate rows (orders / customers) | 140 / 25 | keep one row | technical double load |
| `payment_method`: 16 spellings | 600 | lower case, trimmed | same 4 payment methods |
| `customers.city`: 18 spellings | 210 | mapped to 5 cities | case, spaces, old / Russian names |
| `gender` missing | 560 | `unknown` | keep customer in splits |
| `age` missing | 380 | keep empty | age cannot be invented |
| `age` < 16 or > 90 | 6 | set empty | impossible for a customer |
| `distance_km` = 0 or > 50 | 20 | set empty | order is real, only the field is wrong |
| `delivery_time_min` < 0 or > 300 | 19 | set empty | order stays for revenue |
| `discount_uah` < 0 | 6 | absolute value | sign error; total adds up afterwards |
| orders without weather (12 city-days) | 163 | keep, LEFT JOIN | INNER JOIN would drop them |

**Control numbers after cleaning** (identical in Sheets, SQL and Python): 54,938 orders · 52,694 delivered · 7,000 customers · GMV 31,614,673 UAH · average order 600.0 UAH · platform revenue 6,692,331 UAH · cancellation rate 4.1 %.

## Project blocks

1. **Google Sheets** — cleaning, change log, pivot tables, first charts: [Google Sheet](https://docs.google.com/spreadsheets/d/1PJvzlouoGj9mw_vZ9kOk-YoU2_-3d7-HKWk-LThKYTA/edit?usp=sharing), export in `spreadsheets/`.
2. **SQL (BigQuery)** — load and row check (`01_load.sql`), quality checks and cleaning CTEs (`02_quality_checks.sql`), answers to all questions with joins, CTEs, subqueries, window functions and a VIEW as Tableau source (`03_key_questions.sql`). Every query has `Result` and `Decision` comments; results for KP1–KP7 in `data/processed/kp*.csv`.
3. **Tableau** — three dashboards (business overview, delivery, customers & marketing) and a story ending with recommendations: **[Tableau Public](https://public.tableau.com/views/dashboard_17961410279240/Story1)** · workbook `tableau/dashboard.twbx` · screenshots `tableau/screenshots/`.
4. **Python — statistical tests** (`notebooks/01_eda_tests.ipynb`) — χ², Welch t-test, Mann–Whitney, ANOVA / Kruskal–Wallis, correlations, Bonferroni correction.
5. **Python — delivery-time model** (`notebooks/02_model.ipynb`) — time-based split, leakage check, linear / Ridge / LASSO / XGBoost, feature importance, error analysis; forecast in `data/processed/predictions.csv`.

| Model | MAE test (min) | R² |
| --- | ---: | ---: |
| Today's promise (`promised_time_min`) | 8.53 | 0.17 |
| Linear regression / Ridge / LASSO | 4.50 / 4.50 / 4.49 | 0.75 |
| **XGBoost** | **4.19** | **0.79** |

## Recommendations

1. Improve punctuality first at **12–13 and 18–20** and in **Kyiv** — up to 43 % and 33.1 % late; even 10 minutes of delay cost a rating point (4.51 → 3.45).
2. In **snow and rain**, plan more car and scooter couriers — bike couriers need 9 minutes longer in snow.
3. **Promise delivery times from the model** instead of the distance formula (error 4.2 instead of 8.5 min).
4. Shift marketing budget **from TikTok to referrals** (CAC 413.8 vs ≈ 100 UAH).
5. **Rework WELCOME20** — only 41 UAH platform revenue per order.
6. **Launch the new checkout** for everyone and keep monitoring Android and Web.

## Limitations and next steps

- Fictional dataset; seasonality is based on two years only.
- About 45 % of delivered orders have a rating — rating results apply to customers who rated.
- Delay factors (vehicle, weather, hour, courier experience) can overlap — a combined analysis is a next step.
- Channel metrics use customers who signed up in 2024–2025; platform revenue is not profit; organic has no spend. In Tableau, TikTok CAC is 410 instead of 413.8 because one month without new TikTok customers has no match (−0.85 %).
- Promo codes and loyalty show **associations**, not causes — customers chose themselves; only a randomised test (like the checkout A/B test) proves an effect.
- The checkout effect is proven only on iOS; Android and Web need more data.

## Repository structure

```
├── README.md · README.de.md
├── data/
│   ├── raw/            # 9 original CSV files (never modified)
│   └── processed/      # cleaned data, KP results, Tableau source, predictions.csv
├── docs/               # er_diagram.png, er_diagram.dbml
├── sql/                # 01_load · 02_quality_checks · 03_key_questions (BigQuery)
├── spreadsheets/       # export of the Google Sheet
├── tableau/            # dashboard.twbx, screenshots/
├── notebooks/          # 01_eda_tests · 02_model · requirements.txt
└── presentation/       # index.html (12-minute talk) · presentation.pdf
```

## How to run

- **SQL:** upload the CSV files from `data/raw/` to a BigQuery dataset `yizha_poruch` and run the files in `sql/` in order.
- **Python:** `pip install -r notebooks/requirements.txt`, then run the notebooks from the `notebooks/` folder (paths `../data/raw/`).
