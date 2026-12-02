[English](README.md) | **Deutsch**

# YizhaPoruch — Analyse eines Lieferdienstes 2024–2025

Abschlussprojekt des Kurses *Data Analytics & Engineering* (Deutsche Tech Akademie, v03) · Sergii Vdovenkov · Dezember 2026

**Tools:** Google Sheets · SQL (Google BigQuery) · Tableau Public · Python (pandas, SciPy, scikit-learn, XGBoost)

## Aufgabe

YizhaPoruch ist ein (fiktiver) Essenslieferdienst in fünf ukrainischen Städten. Geschäftsführung, Betrieb, Marketing und Produktteam haben acht Kernfragen gestellt: Wachsen wir? Wo verdienen wir Geld? Warum liefern wir zu spät, und schadet das Bewertungen und Stornos? Welcher Marketingkanal bringt profitable Kunden? Lohnen sich Rabattcodes? Sollen wir den neuen Checkout einführen? Können wir Lieferzeiten genauer zusagen?

## Kernfragen und Antworten

| # | Frage | Antwort | Wo |
| --- | --- | --- | --- |
| 1 | Wachsen wir, gibt es Spitzen? | Ja: Umsatz (GMV) 2025 **+60,8 %** (19,49 statt 12,12 Mio. UAH), Bestellungen +60,2 %, Ø Bestellwert unverändert (≈ 600 UAH). Spitze jeweils im Dezember; Dezember 2025 +42,5 % zum Vorjahr. | `sql/03_key_questions.sql` 2.5–2.6, 2.17 |
| 2 | Wo verdienen wir Geld? | Kyiv bringt **40 %** des Umsatzes; pro 1.000 Einwohner bestellt Lviv am meisten (13,5 statt 7,3 in Kyiv). Pizza und Sushi bringen **45 %** der Plattformerlöse. Kein Pareto-Effekt: 103 von 186 Restaurants erzielen 80 % des Umsatzes. | 2.7, 2.16, 2.18 |
| 3 | Warum liefern wir zu spät? | **28,9 %** der Bestellungen sind verspätet. Stoßzeiten 12–13 und 18–20 Uhr: 38,7 % statt 19,6 %. Fahrradkuriere bei Schnee: **71,7 %** verspätet. Neue Kuriere (< 60 Tage): 45,7 % statt 25,3 %. | 2.10 |
| 4 | Schaden Verspätungen Bewertungen und Stornos? | Ja: Bewertung **4,51** pünktlich, **3,35** verspätet (signifikant). Stornoquote bei Schnee 6,5 % statt 4,0 % bei klarem Wetter. | 2.11, Notebook 4.10–4.12 |
| 5 | Welcher Kanal bringt profitable Kunden? | **Empfehlungen**: CAC ≈ 100 UAH, Plattformerlös ≈ 1.552 UAH pro Kunde. **TikTok** rechnet sich nicht: CAC 413,8 UAH > 365 UAH Erlös pro Kunde. | 2.12 |
| 6 | Erhöhen Rabattcodes Warenkorb und Wiederkäufe? | Der Warenkorb ist etwas größer (593–624 statt 586 UAH), der Plattformerlös pro Bestellung aber kleiner: WELCOME20 **41 UAH** statt 140 UAH ohne Code. 71 % der WELCOME20-Kunden bestellen wieder — ein Zusammenhang, kein Beweis. | 2.13, Notebook 4.14, 4.16 |
| 7 | Neuen Checkout einführen? | **Ja.** Conversion 11,20 % → **12,42 %** (+1,22 PP, χ² p = 0,0008), Checkout 83 → 70 s, Bestellwert unverändert (p = 0,40). Nach Bonferroni nur auf iOS signifikant. ≈ 390 zusätzliche Bestellungen pro Monat. | 2.14, Notebook 4.5–4.9 |
| 8 | Können wir Lieferzeiten genauer zusagen? | **Ja.** XGBoost: Ø Fehler **4,2 Min.** statt 8,5 Min. der heutigen Entfernungsformel (R² 0,79). Für Januar 2026 sind 87 von 300 Bestellungen (29 %) später als zugesagt prognostiziert — vor allem Fahrrad und Schnee. | Notebook 5.1–5.13 |

## Daten

9 Tabellen · 01.01.2024 – 31.12.2025 · UAH · Rohdaten in `data/raw/` (werden nie verändert)

| Tabelle | Zeilen | 1 Zeile = | Schlüssel | Wichtige Spalten |
| --- | ---: | --- | --- | --- |
| orders | 55.078 | eine Bestellung | order_id | order_datetime, status, total_uah, discount_uah, promo_code, distance_km, promised_time_min, delivery_time_min, customer_rating |
| customers | 7.025 | ein Kunde | customer_id | signup_date, city, acquisition_channel, loyalty_member |
| restaurants | 186 | ein Restaurant | restaurant_id | city, cuisine, commission_rate |
| couriers | 375 | ein Kurier | courier_id | vehicle_type, hire_date |
| cities | 5 | eine Stadt | city | population_k, latitude, longitude |
| weather_daily | 3.798 | Stadt × Tag | city + date | condition, temp_c |
| marketing_spend | 480 | Monat × Stadt × Kanal | month + city + channel | spend_uah |
| ab_test_sessions | 32.000 | eine Checkout-Sitzung | session_id | test_group, converted, order_value_uah |
| new_orders | 300 | neue Bestellung (Jan. 2026) | order_id | Eingabe für das Lieferzeit-Modell |

**Verknüpfungen:** Eine Bestellung bekommt ihre Stadt über das Restaurant; das Wetter wird über **Stadt + Datum** verknüpft. ER-Diagramm: `docs/er_diagram.png`. Vollständige Spaltenliste: [`docs/data_dictionary.md`](docs/data_dictionary.md).

### Datenqualität — Probleme und Entscheidungen

Ein Regelwerk, identisch angewendet in Sheets, SQL (`sql/02_quality_checks.sql`) und Python (`clean_orders()`).

| Problem | Zeilen | Entscheidung | Begründung |
| --- | ---: | --- | --- |
| Vollständige Duplikate (orders / customers) | 140 / 25 | eine Zeile behalten | technischer Doppel-Import |
| `payment_method`: 16 Schreibweisen | 600 | Kleinschreibung, Leerzeichen entfernt | dieselben 4 Zahlungsarten |
| `customers.city`: 18 Schreibweisen | 210 | auf 5 Städte abgebildet | Groß-/Kleinschreibung, Leerzeichen, alte / russische Namen |
| `gender` fehlt | 560 | `unknown` | Kunde bleibt in den Auswertungen |
| `age` fehlt | 380 | leer lassen | Alter lässt sich nicht erfinden |
| `age` < 16 oder > 90 | 6 | auf leer setzen | für Kunden unmöglich |
| `distance_km` = 0 oder > 50 | 20 | auf leer setzen | Bestellung ist echt, nur das Feld ist falsch |
| `delivery_time_min` < 0 oder > 300 | 19 | auf leer setzen | Bestellung bleibt für den Umsatz |
| `discount_uah` < 0 | 6 | Betrag (ABS) | Vorzeichenfehler; danach stimmt die Summe |
| Bestellungen ohne Wetter (12 Stadt-Tage) | 163 | behalten, LEFT JOIN | INNER JOIN würde sie verlieren |

**Kontrollzahlen nach der Bereinigung** (identisch in Sheets, SQL und Python): 54.938 Bestellungen · 52.694 geliefert · 7.000 Kunden · Umsatz 31.614.673 UAH · Ø Bestellwert 600,0 UAH · Plattformerlös 6.692.331 UAH · Stornoquote 4,1 %.

## Projektblöcke

1. **Google Sheets** — Bereinigung, Änderungsprotokoll, Pivot-Tabellen, erste Diagramme: [Google Sheet](https://docs.google.com/spreadsheets/d/1PJvzlouoGj9mw_vZ9kOk-YoU2_-3d7-HKWk-LThKYTA/edit?usp=sharing), Export in `spreadsheets/`.
2. **SQL (BigQuery)** — Laden und Zeilenkontrolle (`01_load.sql`), Qualitätsprüfungen und Bereinigungs-CTEs (`02_quality_checks.sql`), Antworten auf alle Fragen mit JOINs, CTEs, Unterabfragen, Fensterfunktionen und einer VIEW als Tableau-Quelle (`03_key_questions.sql`). Jede Abfrage hat Kommentare `Result` und `Decision`; Ergebnisse für KP1–KP7 in `data/processed/kp*.csv`.
3. **Tableau** — drei Dashboards (Geschäftsüberblick, Lieferung, Kunden und Marketing) und eine Story, die mit Empfehlungen endet: **[Tableau Public](https://public.tableau.com/views/dashboard_17961410279240/Story1)** · Arbeitsmappe `tableau/dashboard.twbx` · Screenshots `tableau/screenshots/`.
4. **Python — statistische Tests** (`notebooks/01_eda_tests.ipynb`) — χ², Welch-t-Test, Mann-Whitney, ANOVA / Kruskal-Wallis, Korrelationen, Bonferroni-Korrektur.
5. **Python — Lieferzeit-Modell** (`notebooks/02_model.ipynb`) — zeitliche Aufteilung, Prüfung auf Data Leakage, lineare Regression / Ridge / LASSO / XGBoost, Merkmalswichtigkeit, Fehleranalyse; Prognose in `data/processed/predictions.csv`.

| Modell | MAE Test (Min.) | R² |
| --- | ---: | ---: |
| Heutige Zusage (`promised_time_min`) | 8,53 | 0,17 |
| Lineare Regression / Ridge / LASSO | 4,50 / 4,50 / 4,49 | 0,75 |
| **XGBoost** | **4,19** | **0,79** |

## Handlungsempfehlungen

1. Pünktlichkeit zuerst **12–13 und 18–20 Uhr** und in **Kyiv** verbessern — bis zu 43 % bzw. 33,1 % Verspätungen; schon 10 Minuten Verspätung kosten einen Bewertungspunkt (4,51 → 3,45).
2. Bei **Schnee und Regen** mehr Auto- und Rollerkuriere einplanen — Fahrradkuriere brauchen bei Schnee 9 Minuten länger.
3. **Lieferzeit nach dem Modell zusagen** statt nach der Entfernungsformel (Fehler 4,2 statt 8,5 Min.).
4. Marketingbudget **von TikTok zu Empfehlungen umschichten** (CAC 413,8 statt ≈ 100 UAH).
5. **WELCOME20 überarbeiten** — nur 41 UAH Plattformerlös pro Bestellung.
6. **Neuen Checkout für alle einführen** und Android und Web weiter beobachten.

## Grenzen und nächste Schritte

- Fiktiver Datensatz; die Saisonalität beruht auf nur zwei Jahren.
- Etwa 45 % der gelieferten Bestellungen haben eine Bewertung — Aussagen zur Bewertung gelten für Kunden, die bewertet haben.
- Ursachen für Verspätungen (Fahrzeug, Wetter, Uhrzeit, Erfahrung des Kuriers) können sich überlagern — eine kombinierte Analyse ist ein nächster Schritt.
- Kanalkennzahlen beziehen sich auf Kunden mit Registrierung 2024–2025; Plattformerlös ist kein Gewinn; organisch hat keine Ausgaben. In Tableau liegt der TikTok-CAC bei 410 statt 413,8, weil ein Monat ohne neue TikTok-Kunden keine Zuordnung hat (−0,85 %).
- Rabattcodes und Treueprogramm zeigen **Zusammenhänge**, keine Ursachen — die Kunden haben selbst gewählt; nur ein randomisierter Test (wie der A/B-Test zum Checkout) belegt einen Effekt.
- Der Checkout-Effekt ist nur auf iOS belegt; für Android und Web braucht es mehr Daten.

## Struktur des Repositorys

```
├── README.md · README.de.md
├── data/
│   ├── raw/            # 9 Original-CSV-Dateien (werden nie verändert)
│   └── processed/      # bereinigte Daten, Ergebnisse KP, Tableau-Quelle, predictions.csv
├── docs/               # er_diagram.png, er_diagram.dbml
├── sql/                # 01_load · 02_quality_checks · 03_key_questions (BigQuery)
├── spreadsheets/       # Export der Google-Tabelle
├── tableau/            # dashboard.twbx, screenshots/
├── notebooks/          # 01_eda_tests · 02_model · requirements.txt
└── presentation/       # index.html (12-Minuten-Vortrag) · presentation.pdf
```

## Ausführen

- **SQL:** CSV-Dateien aus `data/raw/` in ein BigQuery-Dataset `yizha_poruch` hochladen und die Dateien in `sql/` der Reihe nach ausführen.
- **Python:** `pip install -r notebooks/requirements.txt`, danach die Notebooks aus dem Ordner `notebooks/` starten (Pfade `../data/raw/`).
