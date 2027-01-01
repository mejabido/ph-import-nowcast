# Data quality note

Prepared: 2026-12-31; updated 2027-01-01 after target reconciliation gate review. Scope: processed inputs, the monthly nowcast panel (`data/processed/panel.csv`), and figures for the Philippine merchandise import nowcast.

Companion documents: `README.md` (specification), `data/MANIFEST.md` (raw provenance and hashes), and `outputs/qa_report.md` (full check tables). Raw snapshots live under `data/raw/`, which is gitignored; `data/MANIFEST.md` records source URLs, download or capture times (PST, +0800), units, and SHA-256 hashes.

## 1. Coverage

| Dataset | Coverage | Observations | Notes |
| :--- | :--- | :--- | :--- |
| PSA imports (`imports_monthly.csv`) | 2019-01 to 2026-10 | 94 months | 2019–2025 full years; 2026 preliminary through October |
| PSA fuel/nonfuel (`imports_fuel_monthly.csv`) | 2019-01 to 2026-10 | 94 months | Fuel = PSCC chapter 27 only |
| PortWatch daily ports (`port_daily_clean.csv`) | 2019-01-01 to 2026-12-18 | 75,634 port-days | 26 ports × 2,909 days, balanced |
| PortWatch monthly (`port_monthly.csv`) | 2019-01 to 2026-12 | 96 months | 2026-12 partial (18 of 31 days) and excluded from panel |
| Brent (`brent_monthly.csv`) | 1987-05 to 2026-11 | 475 months | FRED `MCOILBRENTEU`, no gaps, no partial month |
| PSA monthly release calendar (`release_dates_monthly.csv`) | 2019-01 to 2026-10 | 94 target months | Parsed from 97 captured release events |
| Panel (`panel.csv`) | 2020-01 to 2026-10 | 82 rows | One row per target month `m`; 24-month test window 2024-11 to 2026-10 |

Panel coverage uses 12 months of pre-2020 history (`2019-01` to `2019-12`) for the first year-on-year values. The panel starts at `2020-01` because that is the first target month with a 12-month lag available in the cleaned imports and port sources.

## 2. Definitions and units

| Variable or series | Definition | Unit |
| :--- | :--- | :--- |
| Target imports, total | PSA monthly merchandise imports, FOB (`total_fob_usd`) | USD |
| Target imports, nonfuel | Total FOB minus PSCC chapter 27 FOB (`nonfuel_fob_usd`) | USD |
| Primary growth targets | `100 * (ln(X_m) - ln(X_{m-12}))` for total and nonfuel (`total_log_yoy_x100`, `nonfuel_log_yoy_x100`) | log YoY × 100 (percentage-point-like scale) |
| Simple growth | `100 * (X_m / X_{m-12} - 1)` (`total_yoy_pct`, `nonfuel_yoy_pct`) | percent |
| Lagged imports | Last month published by `nowcast_date`; asserted to equal `m-1` (`lag_total_fob_usd`, lagged growth columns) | USD and growth units above |
| Brent price control | FRED `MCOILBRENTEU`, Europe Brent Spot Price FOB monthly average | USD per barrel |
| Brent transforms | `brent_log_yoy_x100`; lagged Brent (`lag_brent_usd`) | log YoY × 100; USD per barrel |
| Port activity, primary | Monthly sum of daily incoming shipment estimate (`import`) across all 26 Philippine ports (`port_tons`) | metric tons (Mt when divided by 1e6) |
| Port activity, growth | `100 * (ln(port_tons_m) - ln(port_tons_{m-12}))` (`port_log_yoy_x100`) | log YoY × 100 |
| Port calls, secondary | Monthly sum of PortWatch port calls (`port_calls`) and its log YoY (`port_calls_log_yoy_x100`) | calls; log YoY × 100 |
| Release keys | `release_date` = first PSA release disclosing monthly total imports for `m`; `nowcast_date = release_date - 1 day`; `release_lag_days = release_date - month_end(m)` | ISO dates; days |
| Flags | `is_test_window` (`2024-11` to `2026-10`), `is_pandemic` (`2020-01` to `2021-12`), `complete_inputs` | logical |

`log YoY × 100` means 100 times the log difference from 12 months earlier. It is not the same as simple percentage growth: for example, the `2020-04` total value has `total_log_yoy_x100 = -99.1` and `total_yoy_pct = -62.9`. Both are carried in the panel; log YoY × 100 is the primary target transform.

## 3. Processing and QA summary

- PSA imports: all eight yearly files parsed with BOM and multiline header handling, comma numbers, and trailing blank rows. No duplicate key rows, negative FOB values, or missing months. Detail sum equals `imports_monthly.csv` total FOB to within `1e-6`. Fuel uses commodity code prefix `27` across PSCC2015, PSCC2019, and PSCC2022; no cross-vintage concordance is used.
- Port activity: combined HDX file is canonical; all 26 ports are present on all 2,909 days with no missing or negative values. The `import` aggregate differs from the sum of its category components by at most 4 tons on some days, consistent with rounding; the primary series uses `import` directly.
- Brent: FRED monthly series has 475 months with no gaps, duplicates, or NA values. EIA annual `RBRTE` cross-check differs from annual FRED means by at most 0.28 USD across 39 overlapping years. Macrotrends files are provenance only and not used.
- Release calendar: 97 captured monthly trade release events parsed and cross-checked between listing and detail pages; 94 reference months selected as the earliest release disclosing monthly total imports. All release dates fall after their reference month end; lag range is 24–43 days (median 39). No duplicate reference months.
- Target reconciliation: `R/07_reconcile_target.R` compares latest-vintage summed monthly detail with first-release PSA headline totals on 94 overlapping months. The locked gate is `fail_flagged` (22 pass, max absolute relative difference 11.47% at 2020-03); a separate matched-vintage latest-total diagnostic is also `fail_flagged` (53 pass). Gate output is fail-closed.
- Panel: 82 unique months, no duplicate rows, all timing assertions passed. Release dates are strictly increasing.
- Figures: `outputs/figures/imports_port_levels.png` and `imports_port_yoy.png` use total imports and primary port tonnage only; port calls remain secondary. Both shade 2020–21 and mark the test window.

## 4. Timing and leakage checks

`R/05_build_panel.R` joins inputs on actual release dates rather than assuming fixed release offsets.

| Check | Result |
| :--- | :--- |
| `nowcast_date <= month_end(m)` violations | 0 |
| `nowcast_date >= release_date(m)` violations | 0 |
| Lagged PSA input released after `nowcast_date` | 0 |
| Last published month by `nowcast_date` equals `m-1` | 82 of 82 months |
| Release-date ordering violations | 0 |
| Test-window months | 24 (`2024-11` to `2026-10`) |
| Common evaluation months (`is_test_window & complete_inputs`) | 24; 0 excluded test months |

`D_m = release_date(m) - 1 day` guarantees that `m-1` imports are published and month `m` is not yet released. The test-window release lags are 24–40 days (median 29). This is a pre-release benchmark, not a live point-in-time release schedule: the calendar gives realized release dates, and PSA release dates are not verified as ex-ante announced. Fixed day 15/30/40 sensitivities are planned to describe this limitation.

Leakage scope: the hard release-date guard applies to PSA inputs. PortWatch and Brent are exempt because the available files carry no historical vintage timestamps. PortWatch is a single revised snapshot ending 2026-12-18; FRED has no release timestamps. PortWatch revisions are a documented exception to the real-time rule in the brief, and the backtest is therefore labeled retrospective pseudo-out-of-sample rather than point-in-time.

## 5. Missingness and complete cases

- All 14 core input columns (levels, targets, lagged FOB, Brent, port tonnage, and port calls) have zero missing or non-finite cells across all 82 rows. The only missing cells in the 27-column panel are the six lagged growth columns at `2020-01` (6 cells out of 2,214), because they need `2018-12` values outside source coverage starting `2019-01`.
- `complete_inputs` is `TRUE` for 81 of 82 panel months. The only incomplete month is `2020-01`, because six lagged growth columns need `2018-12` values outside source coverage starting `2019-01`: `lag_total_log_yoy_x100`, `lag_nonfuel_log_yoy_x100`, `lag_total_yoy_pct`, `lag_nonfuel_yoy_pct`, `lag_port_log_yoy_x100`, and `lag_port_calls_log_yoy_x100`.
- Missing values are never imputed or treated as zero. The incomplete month is excluded from the common evaluation mask; all 24 test-window months are complete.
- PortWatch `2026-12` is partial (18 of 31 days) and is excluded; panel coverage ends `2026-10`.

## 6. Outliers and structural breaks

No outlier is removed from the primary data. The 2020–21 pandemic period is flagged by `is_pandemic`; the test window contains no 2020–21 months. The main visible extremes are:

| Month | Series | Value | Log YoY × 100 | Interpretation |
| :--- | :--- | :--- | :--- | :--- |
| 2020-04 | Total imports | USD 3.51 bn | -99.1 | COVID-19 lockdown trough; simple YoY -62.9% |
| 2021-04 | Total imports | USD 8.88 bn | +92.9 | Rebound from 2020 base; simple YoY +153.2% |
| 2020-07 to 2020-10 | Port tonnage | 11.09 to 13.22 Mt (peak 2020-08) | +91.2 to +108.8 | PortWatch incoming shipment estimate spike vs 2020-05/06 (~3.2–5.5 Mt) and 2020-11 (7.22 Mt) |
| 2021-08 to 2021-09 | Port tonnage | 7.42, 5.44 Mt | -57.8, -68.2 | Base effect from 2020 spike; not a drop to abnormal levels |
| 2026-10 | Total imports | USD 17.52 bn | +40.8 | Highest panel month; 2026 data are preliminary |

The 2020 port spike is large relative to adjacent months and produces extreme port YoY values in 2020 and 2021. It is retained because the locked primary specification specifies no outlier removal; the robustness list includes excluding 2020–21 from training. This sharp port break, together with the pandemic import trough, is the main reason the test window and training-window sensitivity are reported separately.

## 7. Caveats and limitations

- **PSA latest vintage and preliminary data:** imports are the latest available vintages, not a historical real-time release panel. October 2026 is preliminary; prior months may be revised. No PSA revision history is reconstructed.
- **Target reconciliation gate failed:** the locked gate compares latest-vintage summed monthly detail with first-release PSA headline totals and requires agreement within 0.5% absolute relative difference for every overlapping month with identical coverage. As of 2027-01-01 the gate is `fail_flagged` (22 of 94 months pass; max absolute relative difference 11.47% at 2020-03; 72 months fail). A separate matched-vintage latest-total diagnostic is also `fail_flagged` (53 of 94 months pass) and does not close the locked gate. The target remains unvalidated; models must report the target-measurement limitation and include sensitivity.
- **PortWatch revised snapshot:** daily values come from one revised combined snapshot ending 2026-12-18; historical revisions are not reconstructed. Revision contamination is a documented limit of the pseudo-out-of-sample backtest.
- **Brent availability assumption:** FRED has no release timestamps. The pipeline assumes the monthly `m` average is available by `nowcast_date`; with release lags of at least 24 days after month end this is plausible but not verifiable from the source file. Brent is an energy-cost proxy, not an import price index.
- **Small sample and break:** 82 panel months and 24 test errors give low statistical power. The 2020–21 pandemic creates a structural break; DM tests are secondary evidence and the training-window sensitivity excluding 2020–21 is reported.
- **Port tonnage is a physical proxy:** incoming shipment tons measure volume, not USD value, and omit air cargo and container-type detail. Port calls count vessel visits and remain secondary.
- **Fuel definition:** nonfuel excludes only PSCC chapter 27 (Mineral fuels, lubricants and related materials); broader fuel-related commodity groups are intentionally excluded to avoid cross-vintage concordance risk.
- **PortWatch per-port files:** the downloaded Balayan per-port arrivals and incoming files are byte-identical to Masao files. They are not used for the primary aggregate; the combined HDX file is canonical and all panel checks use its 26-port coverage. Re-download per-port files only if per-port analysis is needed.
- **Release dates and ex-ante scheduling:** captured dates are realized release dates. The `D_m` rule is a pre-release benchmark using release dates for scheduling and input joins, not proof that PSA pre-announced each date. Fixed day 15/30/40 sensitivity is planned.
- **Public source access:** PSA endpoints return Cloudflare 403 to plain HTTP and headless Chrome; release-date capture requires a local headful browser session. Raw snapshots are immutable in the manifest, but refreshing data requires manual capture or a browser session.
- **Panel not frozen:** `data/processed/panel.csv` is built and checked but not yet frozen with a commit hash and SHA-256 in `data/MANIFEST.md`. Freeze is pending the target reconciliation gate and Gate 1.
