"""Build one Excel workbook for Tableau Public (block 3.1). Reproducible: run from project root.
orders: cleaned SQL output WITHOUT dirty raw columns and without precomputed is_late / platform_revenue
(Tableau recalculates them: 3.3, 3.5). Other tables: raw reference tables, dates as real dates."""
import pandas as pd
P, R = "data/processed/", "data/raw/"
o = pd.read_excel(P + "orders_clean_sql.xlsx")
o = o.drop(columns=["payment_method", "discount_uah", "distance_km", "delivery_time_min", "is_late", "platform_revenue"])
sheets = {
    "orders": o,
    "customers": pd.read_excel(P + "customers_clean_sql.xlsx"),
    "restaurants": pd.read_csv(R + "restaurants.csv", parse_dates=["partner_since"]),
    "couriers": pd.read_csv(R + "couriers.csv", parse_dates=["hire_date"]),
    "cities": pd.read_csv(R + "cities.csv", parse_dates=["launch_date"]),
    "weather_daily": pd.read_csv(R + "weather_daily.csv", parse_dates=["date"]),
    "marketing_spend": pd.read_csv(R + "marketing_spend.csv", parse_dates=["month"]),
}
out = P + "yizha_tableau_source.xlsx"
with pd.ExcelWriter(out, engine="openpyxl", datetime_format="YYYY-MM-DD HH:MM:SS", date_format="YYYY-MM-DD") as w:
    for k, d in sheets.items():
        d.to_excel(w, sheet_name=k, index=False)
for k, d in sheets.items():
    print(k, d.shape)
