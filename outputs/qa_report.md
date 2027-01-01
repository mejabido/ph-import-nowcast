# Data-cleaning QA report

Prepared: 2026-12-28; updated 2027-01-01 after target reconciliation review fixes. Scope: clean and date the raw inputs for the Philippine import nowcast (Sprint 1 work item, 30 Dec – 2 Jan), then build and check `data/processed/panel.csv`.

## Locked decisions

- **Imports target:** PSA monthly merchandise import value in USD FOB. Insurance and freight retained separately, so CIF can be constructed if needed.
- **Fuel-excluded target:** PSCC chapter 27 only (Mineral fuels, lubricants and related materials), applied to every classification vintage.
- **Port activity:** all 26 Philippines ports in the IMF PortWatch combined file; primary series is the monthly sum of daily incoming shipment estimate (`import`, metric tons). No container-type split.
- **Price control:** FRED `MCOILBRENTEU` (Europe Brent Spot Price FOB, monthly average, USD/barrel) as primary; EIA annual series used as a cross-check only.
- **Raw source of record for ports:** the combined HDX PortWatch file. Per-port downloads are a cross-check.

## Processed outputs

| File | Contents |
|---|---|
| `data/processed/ph-import-data/imports_monthly.csv` | 94 months, 2019-01 to 2026-10: FOB, insurance, freight, CIF (USD) |
| `data/processed/ph-import-data/imports_fuel_monthly.csv` | 94 months: total FOB, fuel (chapter 27) FOB, nonfuel FOB, fuel share |
| `data/processed/port-activity/port_daily_clean.csv` | 75,634 port × day rows: port calls, incoming shipment tons, and import category components |
| `data/processed/port-activity/port_monthly.csv` | 96 months: all-port import tons, port calls, coverage flags |
| `data/processed/brent-crude-history/brent_monthly.csv` | 475 months, 1987-05 to 2026-11: Brent USD/barrel |
| `data/processed/ph-import-data/psa-monthly-releases/release_events.csv` | 97 PSA monthly trade release events, 2019-01-10 to 2026-12-29 |
| `data/processed/ph-import-data/psa-monthly-releases/release_dates_monthly.csv` | 94 reference months, 2019-01 to 2026-10: first release disclosing monthly total imports |
| `data/processed/ph-import-data/psa-monthly-releases/headline_imports_monthly.csv` | 94 months, 2019-01 to 2026-10: first-release headline total imports in USD |
| `data/processed/ph-import-data/psa-monthly-releases/headline_imports_latest_monthly.csv` | 94 months, 2019-01 to 2026-10: latest captured published total imports in USD (diagnostic reference) |
| `outputs/fuel_code_map.csv` | Chapter 27 codes seen in each PSCC vintage with row counts and FOB totals |
| `data/processed/panel.csv` | 82 target months, 2020-01 to 2026-10: keys, targets, lagged imports, Brent, port activity, and flags |

## 1. PSA imports (8 CSVs, 2019–Oct 2026)

Parsing handled BOM headers, embedded-newline headers, the two title rows and `YEAR = 26` in the 2026 file, comma-formatted numbers, and trailing blank rows. Only trade flow `M` was retained; all files already contain imports only.

| year|pscc     | data_rows| blank_rows| missing_months| duplicate_rows| negative_fob_rows|
|----:|:--------|---------:|----------:|--------------:|--------------:|-----------------:|
| 2019|PSCC2015 |    459894|     391569|              0|              0|                 0|
| 2020|PSCC2015 |    406886|          0|              0|              0|                 0|
| 2021|PSCC2019 |    506496|          0|              0|              0|                 0|
| 2022|PSCC2019 |    527737|          0|              0|              0|                 0|
| 2023|PSCC2019 |    520940|          0|              0|              0|                 0|
| 2024|PSCC2022 |    524036|          0|              0|              0|                 0|
| 2025|PSCC2022 |    510885|          0|              0|              0|                 0|
| 2026|PSCC2022 |    417340|      93167|              0|              0|                 0|

**Checks:** no duplicate `year × month × commodity code × country code` rows; no negative FOB values; 94 expected months present with no gaps; 2026 covers January–October only (preliminary). Blank rows are trailing CSV padding, not data.

**Units:** file title for 2026 reads `(VALUE IN US DOLLARS)`; values match published magnitudes in single US dollars. Units noted in `data/MANIFEST.md` for all years.

### Fuel mapping (chapter 27 only)

PSCC classification changes across files (2015, 2019, 2022), but chapter 27 is the same top-level category in all three. Fuel is flagged by commodity code prefix `27`, so no cross-vintage numeric crosswalk is needed. Every chapter 27 code actually present, its description, row count and FOB total is recorded in `outputs/fuel_code_map.csv`.

|pscc_version |years            | fuel_codes_max_annual| fuel_detail_rows|
|:------------|:----------------|---------------------:|----------------:|
|PSCC2015     |2019; 2020       |                    74|             3800|
|PSCC2019     |2021; 2022; 2023 |                    74|             6102|
|PSCC2022     |2024; 2025; 2026 |                    70|             6243|

### Annual import totals and fuel share

| year| months| fob_billions| fuel_billions| nonfuel_billions| fuel_share_pct|
|----:|------:|------------:|-------------:|----------------:|--------------:|
| 2019|     12|       111.59|         13.42|            98.17|           12.0|
| 2020|     12|        89.81|          7.67|            82.15|            8.5|
| 2021|     12|       116.89|         13.67|           103.21|           11.7|
| 2022|     12|       137.22|         23.86|           113.36|           17.4|
| 2023|     12|       126.21|         20.16|           106.05|           16.0|
| 2024|     12|       127.60|         19.11|           108.48|           15.0|
| 2025|     12|       134.20|         16.76|           117.44|           12.5|
| 2026|     10|       139.09|         19.26|           119.83|           13.8|

Fuel share moves plausibly with oil prices: dip in 2020, rise in 2022–2024, easing in 2025. Classification switch years (2020→2021, 2023→2024) do not show an implausible discrete jump.

## 2. IMF PortWatch port activity

### Combined file checks

|metric                             |value      |
|:----------------------------------|:----------|
|combined_rows                      |75634      |
|n_ports                            |26         |
|n_dates                            |2909       |
|min_date                           |2019-01-01 |
|max_date                           |2026-12-18 |
|duplicate_port_date_rows           |0          |
|duplicate_port_date_ge1            |0          |
|unbalanced_port_dates              |0          |
|negative_value_cells               |0          |
|na_value_cells                     |0          |
|import_component_mismatch_rows     |6723       |
|import_component_max_abs_diff_tons |4          |

The combined file is balanced: 26 ports × 2,909 days from 2019-01-01 to 2026-12-18, no missing dates, no duplicates, no negative or NA values. `import` differs from the sum of its category components by at most 4 tons on some days, consistent with independent rounding; the clean total uses `import`.

### Per-port file cross-check

|direction | files_checked| exact_matching_files| mismatched_files|
|:---------|-------------:|--------------------:|----------------:|
|arrivals  |            26|                   25|                1|
|incoming  |            26|                   25|                1|

**Issue found:** the two Balayan per-port files (`arrivals-of-ships/balayan-arrivals-of-ships.csv` and `incoming-shipment/balayan-incoming-shipment.csv`) are byte-identical to the Masao files (same MD5) and contain Masao's values, not Balayan's. Details:

|file                                            |md5                              |
|:-----------------------------------------------|:--------------------------------|
|arrivals-of-ships/balayan-arrivals-of-ships.csv |2544766624f499858f2fa9209dc7ff4c |
|arrivals-of-ships/masao-arrivals-of-ships.csv   |2544766624f499858f2fa9209dc7ff4c |
|incoming-shipment/balayan-incoming-shipment.csv |6e26931b0f5ef2762f2a4639dd978b36 |
|incoming-shipment/masao-incoming-shipment.csv   |6e26931b0f5ef2762f2a4639dd978b36 |

Affected rows from the per-port cross-check:

|direction |slug    |portid   |portname | file_rows| combined_rows| merged_rows| matched_rows| mismatched_rows|
|:---------|:-------|:--------|:--------|---------:|-------------:|-----------:|------------:|---------------:|
|arrivals  |balayan |port2210 |Balayan  |      2909|          2909|        2909|         2116|             793|
|incoming  |balayan |port2210 |Balayan  |      2909|          2909|        2909|         2478|             431|

The other 25 per-port file pairs match the combined file exactly for all 2,909 days. **Resolution:** use the combined HDX file for all 26 ports, including Balayan. Re-download Balayan's per-port files only if per-port detail is needed; the primary aggregate is unaffected because it comes from the combined file.

### Port list (all 26 ports included)

|portid   |portname                              | total_import_tons| total_portcalls| zero_import_days| zero_calls_days|
|:--------|:-------------------------------------|-----------------:|---------------:|----------------:|---------------:|
|port694  |Manila                                |         284012663|           65136|                0|               0|
|port125  |Batangas City                         |          54243304|           16056|              330|              43|
|port1366 |Villanueva                            |          39298862|            2021|             2136|            1413|
|port1232 |Subic Bay                             |          38185326|            7295|              757|             466|
|port281  |Davao                                 |          30331916|           15567|              378|              16|
|port224  |Cebu                                  |          22418447|           16842|              403|              18|
|port2209 |Calaca                                |          17897096|            2599|             1961|            1200|
|port202  |Cagayan de Oro                        |          12211973|            7572|             1523|             223|
|port2055 |Iloilo                                |          11129888|            3485|             1915|             888|
|port2384 |Pagbilao                              |          10926605|             221|             2729|            2689|
|port488  |Iligan                                |           9541414|            2029|             2210|            1470|
|port182  |Buco                                  |           8902410|            5952|             1418|             328|
|port2207 |Isabel                                |           7610841|            1255|             2238|            1936|
|port386  |General Santos                        |           6352814|            5975|             1546|             323|
|port2395 |Bacolod                               |           4391337|            3518|             2107|             907|
|port2208 |Amlan                                 |           1962375|             701|             2817|            2273|
|port716  |Masao                                 |           1675386|             728|             2581|            2280|
|fso152   |Philippines - Offshore Oil Terminal 1 |           1545422|              69|             2881|            2840|
|port2210 |Balayan                               |           1336328|             210|             2799|            2708|
|port1420 |Zamboanga                             |            585794|            1596|             2602|            1675|
|port1056 |Puerto Princesa                       |            500202|            1044|             2775|            2104|
|port520  |Jimenez, Ozamis                       |            191284|             636|             2812|            2310|
|port797  |Nasipit Port                          |            158484|            1125|             2679|            1938|
|port858  |Ormoc                                 |             87013|             804|             2817|            2191|
|port1238 |Surigao City                          |             54443|             185|             2859|            2727|
|port198  |Butuan City                           |                 0|             267|             2909|            2670|

### Monthly coverage

`port_monthly.csv` has 96 months (2019-01 to 2026-12). Only 2026-12 is partial: 18 of 31 days observed (data ends 2026-12-18). Mark or exclude this partial month when building the nowcast panel.

## 3. Brent price control

|metric                   |value   |
|:------------------------|:-------|
|fred_rows                |475     |
|fred_first_month         |1987-05 |
|fred_last_month          |2026-11 |
|fred_expected_months     |475     |
|fred_missing_months      |0       |
|fred_duplicate_months    |0       |
|fred_na_values           |0       |
|eia_annual_rows          |39      |
|eia_first_year           |1987    |
|eia_last_year            |2025    |
|overlap_years            |39      |
|max_abs_annual_diff_usd  |0.2792  |
|mean_abs_annual_diff_usd |0.0657  |

FRED `MCOILBRENTEU` is complete from 1987-05 to 2026-11 with no gaps or duplicates. It ends in November 2026, so no partial-month observation enters the cleaned series. EIA annual values are within 0.28 USD of the annual mean of the FRED monthly series (mean absolute difference 0.07 USD across 39 overlapping years), confirming the series align. Macrotrends files remain raw provenance only; their partial 2026-12 value is not used.

## 4. PSA monthly trade release dates

Captured 10 listing pages and 97 detail pages from the PSA monthly export-import listing with a headful Chrome session. Listing and detail dates agree for every event; the detail page `<time datetime>` date part is used after cross-checking displayed date and weekday.

|metric                          |value   |
|:-------------------------------|:-------|
|events                          |97      |
|monthly_target_rows             |94      |
|monthly_target_first            |2019-01 |
|monthly_target_last             |2026-10 |
|unique_reference_months         |97      |
|weekday_mismatches              |0       |
|listing_detail_disagreements    |0       |
|releases_on_or_before_month_end |0       |
|duplicate_reference_months      |0       |
|min_lag_days                    |24      |
|median_lag_days                 |39      |
|max_lag_days                    |43      |

Release series:

|release_series | events|first_release_date |last_release_date |
|:--------------|------:|:------------------|:-----------------|
|Highlights     |     74|2019-01-10         |2025-01-24        |
|IMTS           |     23|2025-02-28         |2026-12-29        |

All 97 releases disclose monthly total imports, exports, and total external trade. Title variants are `Highlights of the Philippine Export and Import Statistics` (2019–2024) and `International Merchandise Trade Statistics of the Philippines` (2025–2026). Each reference month has exactly one combined release; `release_dates_monthly.csv` selects it as the earliest import-disclosing release. Every release falls after its reference month end; lag ranges from 24 to 43 days. The reference-date window also captures releases for November 2018–December 2018 and November 2026, which lie outside the 94-month target panel.

A separate seasonally adjusted IMTS release stream exists at `/statistics/seasonally-adjusted-export-and-import`. It publishes adjusted values, not the unadjusted monthly total imports target, and is not included in `release_events.csv`.

Rerun check on 2026-12-29: a second full capture to a temporary directory parsed to 97 events with 0 changed release dates, titles, reference numbers, flags, or monthly first-release dates. Accepted snapshot unchanged.

## 5. Monthly nowcast panel

`R/05_build_panel.R` builds `data/processed/panel.csv` from processed imports, fuel totals, the PSA monthly release calendar, port monthly activity, and Brent. One row per target month `m` covers `2020-01` to `2026-10` (82 rows). Keys are `target_month`, `release_date`, `nowcast_date = release_date(m) - 1 day`, and `release_lag_days`. Timing checks join on actual release dates and assert that the last month published by each nowcast date equals `m-1`; leakage and ordering violations are zero.

|metric                                           |value      |
|:------------------------------------------------|:----------|
|panel_rows                                       |82         |
|first_target_month                               |2020-01    |
|last_target_month                                |2026-10    |
|missing_months                                   |0          |
|duplicate_target_months                          |0          |
|duplicate_panel_rows                             |0          |
|min_release_date                                 |2020-03-10 |
|max_release_date                                 |2026-11-27 |
|min_nowcast_date                                 |2020-03-09 |
|max_nowcast_date                                 |2026-11-26 |
|release_date_order_violations                    |0          |
|timing_violations_nowcast_on_or_before_month_end |0          |
|timing_violations_nowcast_on_or_after_release    |0          |
|timing_violations_lagged_release_after_nowcast   |0          |
|last_published_month_violations                  |0          |
|test_window_months                               |24         |
|test_window_first                                |2024-11    |
|test_window_last                                 |2026-10    |
|complete_inputs_true                             |81         |
|complete_inputs_false                            |1          |
|incomplete_target_months                         |2020-01    |
|common_evaluation_months                         |24         |
|excluded_test_window_months                      |none       |
|min_port_coverage_ports                          |26         |
|incomplete_port_months_in_panel                  |0          |
|non_26_port_months_in_panel                      |0          |
|core_input_na_cells                              |0          |

`complete_inputs` is true for 81 of 82 target months; incomplete month(s): 2020-01. The test window has 24 months; excluded test months under `is_test_window & complete_inputs`: none, leaving 24 common evaluation months.

The `2020-01` row has `complete_inputs = FALSE` because lagged log and simple YoY growth for `2019-12` require `2018-12`, outside imports and port coverage starting `2019-01`. Missing values are not imputed or zero-filled. The test window is unaffected.

## 6. Target reconciliation

`R/07_reconcile_target.R` compares latest-vintage summed monthly import detail (`imports_monthly.csv`) against two PSA total-import references. The locked gate uses first-release headline totals (`headline_imports_monthly.csv`) and a fixed 0.5% absolute relative tolerance with identical month coverage. The separate diagnostic uses the latest captured published total imports per month (`headline_imports_latest_monthly.csv`); it does not replace the locked gate.

**Locked first-release gate:** `fail_flagged` (22 of 94 overlapping months pass; gate reason: 72 of 94 overlapping months exceed 0.5% tolerance). `difference_usd = headline_fob_usd - summed_detail_fob_usd`, so a negative value means summed detail exceeds the published headline; `relative_diff_pct` divides by summed detail. At least one gate status other than `pass` exits non-zero after writing outputs.

|metric                          |value                                                                           |
|:-------------------------------|:-------------------------------------------------------------------------------|
|gate_status                     |fail_flagged                                                                    |
|gate_tolerance_pct              |0.5                                                                             |
|gate_reason                     |72 of 94 overlapping months exceed 0.5% tolerance                               |
|detail_file                     |data/processed/ph-import-data/imports_monthly.csv                               |
|reference_file                  |data/processed/ph-import-data/psa-monthly-releases/headline_imports_monthly.csv |
|detail_vintage                  |latest-vintage processed PSA detail (imports_monthly.csv)                       |
|reference_vintage               |first-release headline totals from captured release HTML                        |
|comparison_basis                |latest-vintage detail vs first-release headline; mixed vintage                  |
|detail_months                   |94                                                                              |
|reference_months                |94                                                                              |
|overlapping_months              |94                                                                              |
|detail_months_without_reference |0                                                                               |
|reference_months_without_detail |0                                                                               |
|passing_months                  |22                                                                              |
|failing_months                  |72                                                                              |
|max_abs_relative_diff_pct       |11.4669                                                                         |
|worst_month                     |2020-03                                                                         |
|median_relative_diff_pct        |-2.9659                                                                         |
|panel_overlapping_months        |82                                                                              |
|panel_failing_months            |61                                                                              |
|panel_max_abs_relative_diff_pct |11.4669                                                                         |

Month-level gate results by year:

|year | months| passing| failing| max_abs_relative_diff_pct| median_relative_diff_pct|
|:----|------:|-------:|-------:|-------------------------:|------------------------:|
|2019 |     12|       1|      11|                    6.9563|                  -4.0261|
|2020 |     12|       1|      11|                   11.4669|                  -4.6526|
|2021 |     12|       1|      11|                    6.1107|                  -3.6782|
|2022 |     12|       5|       7|                    4.9102|                  -0.3050|
|2023 |     12|       5|       7|                    3.2669|                  -0.8124|
|2024 |     12|       8|       4|                    2.8105|                  -0.3631|
|2025 |     12|       0|      12|                    5.0669|                  -3.9984|
|2026 |     10|       1|       9|                    4.9240|                  -3.4978|

**Latest-total diagnostic:** `fail_flagged` (53 of 94 overlapping months pass; reason: 41 of 94 overlapping months exceed 0.5% tolerance). This mixed-vintage check is diagnostic only and does not close the locked gate.

|metric                          |value                                                                                          |
|:-------------------------------|:----------------------------------------------------------------------------------------------|
|diagnostic_status               |fail_flagged                                                                                   |
|diagnostic_tolerance_pct        |0.5                                                                                            |
|diagnostic_reason               |41 of 94 overlapping months exceed 0.5% tolerance                                              |
|detail_file                     |data/processed/ph-import-data/imports_monthly.csv                                              |
|reference_file                  |data/processed/ph-import-data/psa-monthly-releases/headline_imports_latest_monthly.csv         |
|detail_vintage                  |latest-vintage processed PSA detail (imports_monthly.csv)                                      |
|reference_vintage               |latest captured published total imports across release HTML                                    |
|comparison_basis                |latest-vintage detail vs latest captured published total; diagnostic only, not the locked gate |
|detail_months                   |94                                                                                             |
|reference_months                |94                                                                                             |
|overlapping_months              |94                                                                                             |
|detail_months_without_reference |0                                                                                              |
|reference_months_without_detail |0                                                                                              |
|passing_months                  |53                                                                                             |
|failing_months                  |41                                                                                             |
|max_abs_relative_diff_pct       |11.4669                                                                                        |
|worst_month                     |2020-03                                                                                        |
|median_relative_diff_pct        |-0.0314                                                                                        |
|panel_overlapping_months        |82                                                                                             |
|panel_failing_months            |30                                                                                             |
|panel_max_abs_relative_diff_pct |11.4669                                                                                        |

Month-level diagnostic results by year:

|year | months| passing| failing| max_abs_relative_diff_pct| median_relative_diff_pct|
|:----|------:|-------:|-------:|-------------------------:|------------------------:|
|2019 |     12|       1|      11|                    6.9563|                  -4.0261|
|2020 |     12|       1|      11|                   11.4669|                  -4.6526|
|2021 |     12|       1|      11|                    6.1107|                  -3.6782|
|2022 |     12|       9|       3|                    4.8669|                  -0.0039|
|2023 |     12|      12|       0|                    0.0438|                  -0.0022|
|2024 |     12|      12|       0|                    0.0430|                  -0.0019|
|2025 |     12|      11|       1|                    4.5309|                   0.0060|
|2026 |     10|       6|       4|                    4.2946|                  -0.0253|

The comparison basis is mixed vintage: detail comes from the latest downloaded OpenStat yearly files, while the gate reference comes from first-release release pages. Revision and scope differences can exceed 0.5%, so a `fail_flagged` gate result can reflect vintage mismatch rather than an invalid target series. The latest-total diagnostic partly isolates this by using revised total-import levels restated in later captured releases, but older releases do not restate prior-year levels and recent months are not fully re-published in captured pages.

## 7. Open caveats before the panel freeze

- **Target validation:** the locked first-release reconciliation gate is `fail_flagged`, so the summed-detail target remains unvalidated and the panel is not frozen. The latest-total diagnostic is `fail_flagged` (53 of 94 months pass) and is diagnostic only; it cannot by itself close the gate.
- **First panel month incomplete:** `2020-01` lacks lagged YoY growth inputs because source coverage starts `2019-01`; training rows start `2020-02` without imputation.
- **2026 is preliminary** through October; expect revisions.
- **2026-12 is partial in PortWatch** (18 days).
- **Balayan per-port files are mis-downloaded** (duplicate of Masao); combined file is canonical.
- **PortWatch revisions** remain a stated exception to the real-time information rule in the brief.
- **Fuel mapping** is chapter 27 only; broader definitions (for example fuel-related chemicals) are intentionally excluded.
