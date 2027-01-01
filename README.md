# ph-import-nowcast

Nowcasting monthly Philippine merchandise import value with IMF PortWatch port activity data.

## Problem Statement

Official monthly Philippine merchandise trade statistics from the Philippine Statistics Authority (PSA) are released 24–43 days after month end (median 39 days; 94 monthly target months, 2019-01 to 2026-10). This leaves an information gap between month end and the first official release. The project targets an early monthly read on Philippine merchandise imports for analysts before that release.

## Overview

This project tests whether IMF PortWatch port activity data improves nowcasts of monthly Philippine merchandise import value beyond past imports and energy prices. It compares three models:

- **Model A (naive):** last published year-on-year import growth.
- **Model B (baseline):** past imports plus a Brent crude price control.
- **Model C (port):** Model B plus IMF PortWatch port activity.

Inputs are [PSA monthly trade statistics](https://psa.gov.ph/statistics/export-import/monthly/index) via the PSA OpenStat portal (openstat.psa.gov.ph), [IMF PortWatch](https://portwatch.imf.org/), and a [Brent crude price control](https://fred.stlouisfed.org/series/MCOILBRENTEU). Analysis is in R.

## Goals & Non-Goals

### Goals

- Build a monthly nowcast panel for 2020-01 to 2026-10 (82 months) at `data/processed/panel.csv`.
- Compare Models A, B, and C on retrospective pseudo-out-of-sample RMSE over the frozen 24-month test window, 2024-11 to 2026-10.
- Define success as lower RMSE for Model C than Model B on the primary endpoint: total imports log year-on-year growth ×100. Report the Diebold–Mariano test as secondary evidence; a null result is valid.
- Document data provenance, QA checks, caveats, and reproducible scripts.

### Non-Goals

- Exports; removed as out of scope.
- Live or production nowcasting.
- Primary container-type or per-port breakdown; port calls remain secondary.
- Air-cargo coverage.
- Historical revision-vintage reconstruction.
- Causal claims about port activity and imports.
- Broader fuel definitions; the fuel-excluded target uses PSCC chapter 27 only (defined in Models).
- Tuning model specifications on the test window.

## Status

Work in progress as of 2027-01-01: raw inputs have been acquired and cleaned, the monthly nowcast panel has been built with QA checks, the imports/port figures and `outputs/data_quality_note.md` exist, and target reconciliation is wired into the QA report. The locked first-release reconciliation gate is `fail_flagged` (22 of 94 months pass; target unvalidated, panel not frozen). A separate matched-vintage latest-total diagnostic passes 53 of 94 months and is diagnostic only. Pre-registration, Models A–C, and results are planned; no models or results yet. See Architecture and Data Flow and Project Structure for the current-versus-planned inventory. The first-download anchor is recorded in `data/MANIFEST.md`.

## Models

The panel covers 2020-01 to 2026-10. Each row is one target month `m`. The targets are total and nonfuel Philippine merchandise import value in USD FOB (free on board: value at the port of export, excluding international freight and insurance). Nonfuel excludes PSCC (Philippine Standard Commodity Classification) chapter 27 (Mineral fuels, lubricants and related materials) across the PSCC2015, PSCC2019, and PSCC2022 vintages; the chapter 27 code prefix is stable across all three. Primary target columns are `total_log_yoy_x100` and `nonfuel_log_yoy_x100`; the primary endpoint is `total_log_yoy_x100`. Simple year-on-year growth is retained for both series as extra columns `total_yoy_pct` and `nonfuel_yoy_pct`.

| Model | Inputs | Role |
| :--- | :--- | :--- |
| A (naive) | Last published log year-on-year growth of the same target series, `g_{m-1}^s` | Benchmark |
| B (baseline) | Lagged total import level, lagged target and nonfuel log year-on-year growth, and the Brent price control | Controls for past imports and energy prices |
| C (port) | Model B plus IMF PortWatch port activity | Tests whether port data improves the nowcast |

For target month `m` and target series `s` in {total, nonfuel}, let `y_m^s = 100 * (ln(X_m^s) - ln(X_{m-12}^s))` be log year-on-year growth ×100; `L_{m-1} = ln(X_{m-1}^{total})` the log total FOB USD imports in `m-1`; `g_{m-1}^s` the log year-on-year growth ×100 of series `s` in `m-1`; `b_m` and `b_{m-1}` Brent USD per barrel in months `m` and `m-1`; `b_yoy_m` Brent log year-on-year growth ×100 in `m`; and `port_yoy_m` the log year-on-year growth ×100 of all-26-port monthly incoming shipment tonnage in `m`.

- **Model A:** `yhat_m^s = g_{m-1}^s`.
- **Model B:** For the total target, `yhat_m^total = alpha + b1*L_{m-1} + b2*g_{m-1}^total + b3*g_{m-1}^nonfuel + b4*b_m + b5*b_yoy_m + b6*b_{m-1}`. For the nonfuel target, the same regression without the separate nonfuel term: `yhat_m^nonfuel = alpha + b1*L_{m-1} + b2*g_{m-1}^nonfuel + b3*b_m + b4*b_yoy_m + b5*b_{m-1}`.
- **Model C:** Model B plus `port_yoy_m` for the same target series.
- **Estimator and training:** Ordinary least squares with an intercept, estimated in R with `lm()`. Expanding training window starting 2020-01, minimum 24 training months. At each nowcast date, re-estimate using only target months `t < m` whose targets and inputs are available then. Regressors enter in the stated units with no scaling or standardization. `is_pandemic` is not a regressor in the primary specification; it marks 2020-01 to 2021-12 for the training-window robustness check. No outlier removal in the primary specification; log-growth outliers are inspected and reported in QA.

**Input definitions**

- **Price control:** FRED (Federal Reserve Economic Data) `MCOILBRENTEU`: Europe Brent Spot Price FOB monthly average, USD per barrel. It is an energy-cost proxy, not an import price index. The series covers 475 months, 1987-05 to 2026-11, with no gaps and no partial month, and covers all panel and test months. Inputs are Brent for month `m`, its log year-on-year change, and lagged Brent. EIA (U.S. Energy Information Administration) annual `RBRTE` (Europe Brent Spot Price FOB, annual average) is an annual cross-check only; Macrotrends (a market-data site) is retained for provenance only.
- **Lagged imports:** last month published by the nowcast date via the release calendar. The panel build asserts, not merely assumes, that this month equals `m-1`; a violation fails the build. Inputs include total FOB level, target log year-on-year growth, and nonfuel log year-on-year growth.
- **Port activity:** all 26 Philippine ports from the combined IMF PortWatch file distributed via HDX (Humanitarian Data Exchange); the primary series is the monthly sum of the daily incoming shipment estimate (`import`, metric tons), in log year-on-year growth ×100. Port calls are secondary. There is no container-type split; the combined file ends 2026-12-18.
- **Nowcast date:** `D_m = release_date(m) - 1 day`, where `release_date(m)` is the first PSA monthly release that discloses total imports for reference month `m`. This guarantees `m-1` imports are published and month `m` is not yet out. The captured calendar has 94 target months (2019-01 to 2026-10), with release lags of 24–43 days (median 39).
- **Panel keys and flags:** keys `target_month`, `release_date`, `nowcast_date`, and `release_lag_days`; flags `is_test_window` (2024-11 to 2026-10), `is_pandemic` (2020-01 to 2021-12), and `complete_inputs`. `complete_inputs` is true when release and nowcast dates, total and nonfuel FOB, lagged imports, Brent for `m` and `m-1`, and complete 26-port monthly tonnage are all present and valid. Missing values are never treated as zero.

## Evaluation Protocol

- **Anchor and test window:** First-download anchor is 2026-12-26 14:55:29 PST (+0800), recorded in `data/MANIFEST.md`. The test window is the last 24 months available at that time: 2024-11 to 2026-10 (24 monthly errors).
- **Backtest type:** The 24-month backtest is a retrospective pseudo-out-of-sample exercise on latest-vintage data, not a real-time point-in-time test. PSA data come from the latest available vintages (2026 values preliminary through October); PortWatch is a single revised snapshot ending 2026-12-18; FRED carries no release timestamps. Freezing hashes fixes file identity, not vintage.
- **Point-in-time and leakage guard:** For every input, use only observations dated on or before `nowcast_date`. The guard hard-fails when `nowcast_date <= month_end(m)`, when `nowcast_date >= release_date(m)`, or when any PSA input is released after `nowcast_date` (join on release dates, not assumed offsets). PortWatch and Brent are exempt from the hard release-date guard because the available files carry no historical vintage timestamps; the exemption is a documented revision-contamination limit. The Brent availability assumption is that the monthly `m` value is available by `nowcast_date`, which is at least 24 days after month end; this assumption is recorded in the pre-registration.
- **Forward track:** Starting from the first-download anchor, capture immutable hashed snapshots of every input before each nowcast date. This is the only leakage-free evaluation track and is reported as provisional until enough months accumulate.
- **Pre-registration:** Before running the test window, commit `outputs/preregistration.md` fixing equations, lag set, estimator, training window, minimum sample, missing-data rule, robustness list, primary endpoint, decision rule, and multiple-testing policy. Record its SHA-256 hash and freeze date in `data/MANIFEST.md`. No test results are viewed before the freeze.
- **Target reconciliation gate:** Before freezing results, reconcile summed monthly import detail against the official PSA headline monthly total import series. Accept when the absolute relative difference is ≤0.5% for every overlapping month and detail and reference cover identical months; fail and flag otherwise. The gate is fail-closed: every status other than `pass` writes outputs and exits non-zero. The first-release headline reference (`headline_imports_monthly.csv`) was parsed on 2026-12-31; as of 2027-01-01 the gate is `fail_flagged` (22 of 94 months pass, max absolute relative difference 11.47% at 2020-03). The latest captured published total imports (`headline_imports_latest_monthly.csv`) form a separate matched-vintage diagnostic (`53` of `94` months pass) that does not close the locked gate. Until the locked gate passes, report the summed series as unvalidated and include a target-measurement limitation.
- **Common evaluation mask:** Evaluate Models A, B, and C on the same months: `is_test_window & complete_inputs`. Report excluded months. The panel build fails on missing months, incomplete port months, or non-26-port coverage.
- **Metrics:** RMSE is primary on the primary endpoint. Secondary results: RMSE for nonfuel and for simple year-on-year growth. The Diebold–Mariano (DM) test is secondary evidence: a paired test of whether two forecasts have equal expected squared-error loss. Report the loss differential (difference in squared errors), HAC (heteroskedasticity- and autocorrelation-consistent) standard-error lag rule, small-sample treatment, effect size, and confidence interval. With 24 forecast errors the test has low power; report the multiple-comparison context. Also report lead time to official release and performance by release-lag horizon.
- **Robustness checks (fixed before viewing results):** (1) exclude 2020–21 from training; (2) simple year-on-year growth instead of log year-on-year growth ×100 as the target; (3) port calls instead of port tonnage as the port activity series; (4) port activity lagged one month; (5) drop the most recent 6 test months (2026-05 to 2026-10) as a revision-sensitivity check.
- **Inspection outputs:** RMSE, errors over time, and a training-window comparison with and without 2020–21. The test window contains no 2020–21 months, so there is no test-error split by pandemic period. At the first test nowcast (2024-11), the training sample is 2020-01 to 2024-10 (58 months); excluding 2020–21 leaves 34 months, above the 24-month minimum.
- **Release-date ex-ante caveat:** The captured calendar gives realized PSA release dates; the repository does not verify that PSA announced each date before `D_m`. The `D_m` rule is therefore a pre-release benchmark that uses release-calendar hindsight for scheduling only, not for model inputs. For ex-ante use, report a descriptive fixed-horizon sensitivity at 15, 30, and 40 days after month end using only inputs available at each horizon; this does not change the success test.

## Architecture and Data Flow

Raw downloads are saved under `data/raw/` (gitignored) and logged with URL, download time, units, and SHA-256 in `data/MANIFEST.md`. Raw snapshots are archived as an immutable versioned release artifact; `scripts/fetch_raw.sh` (planned) retrieves and verifies them by hash so the manifest is checkable from a clone. Processed CSVs, scripts, and `data/MANIFEST.md` are tracked.

```text
data/raw/ (PSA imports, PortWatch, Brent, saved PSA HTML)
  -> R/01_clean_imports.R -> data/processed/ph-import-data/imports_monthly.csv, imports_fuel_monthly.csv; outputs/fuel_code_map.csv
  -> R/02_clean_portwatch.R -> data/processed/port-activity/port_daily_clean.csv, port_monthly.csv
  -> R/03_clean_brent.R -> data/processed/brent-crude-history/brent_monthly.csv
  -> scripts/psa_release_dates/capture.mjs + parse.py -> data/processed/ph-import-data/psa-monthly-releases/release_events.csv, release_dates_monthly.csv, headline_imports_monthly.csv, headline_imports_latest_monthly.csv
  -> R/05_build_panel.R -> data/processed/panel.csv, outputs/qa/panel_checks.csv
  -> R/07_reconcile_target.R -> outputs/qa/target_reconciliation*.csv (gate and latest-total diagnostic)
  -> R/04_qa_report.R -> outputs/qa_report.md, outputs/qa/*.csv
  -> R/06_plot_imports_port.R -> outputs/figures/*.png
  -> planned models A-C -> model report
```

## Alternatives Considered

| Decision | Rejected alternative | Rationale |
| :--- | :--- | :--- |
| Nowcast date | Fixed day-5 rule | A day-5 nowcast is issued on day 5 of the month after month end. PSA lags are 24–43 days, so month `m-1` imports are unpublished in 64 of the 94 target months in the captured calendar (2019-01 to 2026-10); the nowcast falls back to month `m-2` (lag-2). The release-day-minus-one rule guarantees `m-1` is published and `m` is not, at the cost of a one-day lead time. Intermediate fixed horizons (day 15, 30, 40) are reported as descriptive sensitivity because release dates are not verified as pre-announced. |
| Port variable | Port calls as primary | Port calls count vessel visits, not shipment volume; incoming shipment tonnage aligns better with the volume of merchandise imports. Port calls are kept as a secondary QA measure and robustness variant. |
| Port source | Per-port PortWatch files | The per-port Balayan (a Philippine port) files are byte-identical to the Masao (a Philippine port) files (same MD5) and disagree with the combined file. The combined HDX file has a distinct Balayan series and is canonical. |
| Price control | Macrotrends Brent or EIA annual as primary | Macrotrends is a market-data site whose monthly series ends with a partial 2026-12-22 point; EIA annual `RBRTE` is annual. FRED `MCOILBRENTEU` is monthly, covers 475 months from 1987-05 to 2026-11 with no gaps and no partial month, and covers all panel and test months. EIA annual is a cross-check and Macrotrends is provenance only (see Models). |
| Release calendar | Assumed fixed release offsets | Actual release lags vary from 24 to 43 days; scraped first-release dates prevent look-ahead leakage in the panel join. |
| Fuel exclusion | Broader fuel definitions or full PSCC concordance | Broader fuel definitions require a full cross-vintage PSCC concordance across PSCC2015, PSCC2019, and PSCC2022. The chapter 27 prefix is stable across all three vintages, so broader definitions were rejected to avoid concordance risk and scope expansion. |
| Revisions | Historical vintage reconstruction | Older PSA vintages and historical PortWatch snapshots are not readily available; the backtest uses latest vintages and is labeled pseudo-out-of-sample, with a forward snapshot track as the leakage-free alternative. |
| PSA/OpenStat access | API or alternate host | The PSA OpenStat API returns a Cloudflare 403 challenge, and the legacy `pxweb.psa.gov.ph` host does not resolve. Manual browser downloads are logged in `data/MANIFEST.md`, with no challenge bypass. |

## Risks & Limits

| Risk or limit | Impact | Mitigation or handling | Residual limitation |
| :--- | :--- | :--- | :--- |
| Revision and vintage risk | Latest-vintage PSA data (2026 preliminary through October), a single revised PortWatch snapshot ending 2026-12-18, and timestamp-free FRED data; the backtest is not point-in-time. | Label the backtest pseudo-out-of-sample; freeze hashes in `data/MANIFEST.md`; run the forward snapshot track from the anchor; document the PortWatch and Brent exemptions in Evaluation Protocol. | The 24-month backtest does not measure errors against real-time vintages. |
| Partial latest PortWatch month | PortWatch ends 2026-12-18 (18 of 31 days); the latest month is incomplete. | Flag incomplete months and exclude them from the panel; the panel ends 2026-10. | 2026-12 is not used. |
| Small sample and structural break | An 82-month panel and 24-month test window include the 2020–21 pandemic break; the test window has 24 monthly errors. | Flag `is_pandemic`; exclude 2020–21 from training in the robustness check; report effect sizes and confidence intervals; treat DM as secondary. | Low statistical power; DM cannot establish significance with 24 errors. |
| Proxy and scope limits | Port tonnage is a physical-volume proxy for USD import value; air cargo is omitted; there is no container split; Brent is an energy-cost proxy, not an import price index; the nonfuel target is PSCC chapter 27 only. | Keep port calls as secondary; report scope limits; avoid causal claims. | Conclusions apply only to these proxies and the chapter 27 nonfuel definition. |
| Source fragility and access | PSA endpoints return Cloudflare 403 to plain HTTP and headless Chrome; capture needs a headful Chrome/Chromium session; all inputs are public and no credentials are used. | Run capture in a local headful browser session; track capture scripts and manifest hashes; archive snapshots; do not bypass the challenge. | Live recapture needs an interactive browser session and network access. |
| Open validation gap | Summed monthly detail fails the locked first-release reconciliation gate (22 of 94 months pass); the mixed-vintage comparison can reflect PSA revisions and scope differences. | Apply the fail-closed target-reconciliation gate in Evaluation Protocol, report the latest-total diagnostic separately, label the target unvalidated while the gate fails, and include sensitivity results if needed. | Locked gate is `fail_flagged` as of 2027-01-01; panel remains unfrozen. |
| Multiple comparisons | A/B/C comparisons plus robustness variants increase false-positive risk. | Pre-register specifications and checks; treat DM as secondary; report confidence intervals; keep a finite robustness list. | Unregistered exploratory comparisons are not corrected. |
| Scalability | Extending history, adding ports, or refreshing monthly requires new captures, hashes, release-calendar updates, and manifest entries; manual capture does not support unattended refresh. | Document snapshot steps; provide a verification script; have the panel build validate 26-port coverage. | Manual capture and the browser dependency limit update frequency. |

## Installation

Prerequisites: R 4.6.2 with `data.table`, `lubridate`, `knitr`, and `ggplot2` 4.0.5. Python 3.15.3 (standard library only). Node.js 26.15.0, using its built-in WebSocket for Chrome DevTools Protocol (CDP) capture. A headful Chrome/Chromium session is required: PSA returns Cloudflare 403 to plain HTTP and headless Chrome, so capture runs in a normal browser session and does not bypass the challenge. No credentials are needed. `.tool-versions` records toolchain versions; R dependencies are not locked yet, so add `renv.lock` before freezing models.

Clone the repository:

```sh
git clone https://github.com/mejabido/ph-import-nowcast.git
cd ph-import-nowcast
```

## Usage

Run scripts from the project root. Existing cleaning, panel, QA, and figure scripts, in order:

```sh
Rscript R/01_clean_imports.R
Rscript R/02_clean_portwatch.R
Rscript R/03_clean_brent.R
Rscript R/05_build_panel.R
Rscript R/07_reconcile_target.R
Rscript R/04_qa_report.R
Rscript R/06_plot_imports_port.R
```

`R/07_reconcile_target.R` writes its gate and diagnostic CSVs before exiting non-zero when the locked gate is not `pass`. Run `R/04_qa_report.R` afterward; it reads those outputs and reports the gate status.

Rebuild the monthly PSA release calendar from captured HTML:

```sh
node scripts/psa_release_dates/capture.mjs
python3 scripts/psa_release_dates/parse.py
```

Planned model scripts write `outputs/sprint2_report.md` (second work sprint report). The cleaned-data pipeline ends at `outputs/qa_report.md`, `data/processed/panel.csv`, and `outputs/figures/*.png`.

## Demo

No runnable demo yet. Current inspectable outputs are `outputs/qa_report.md`, `outputs/data_quality_note.md`, `outputs/qa/target_reconciliation*.csv`, `data/processed/panel.csv`, and `outputs/figures/*.png`. Planned pre-registration and model report are listed under Usage.

## Project Structure

- `R/` — cleaning, panel, QA, and figure scripts; planned model scripts.
- `scripts/` — `psa_release_dates/` capture and parse scripts; planned `fetch_raw.sh` verification script.
- `data/MANIFEST.md` — tracked raw download log, provenance, timestamps, units, and hashes.
- `data/raw/` — gitignored raw downloads and saved HTML snapshots.
- `data/processed/` — cleaned source tables under `ph-import-data/`, `port-activity/`, and `brent-crude-history/`, plus `panel.csv`.
- `data/search-strings.md` — raw data search queries.
- `outputs/` — `qa_report.md`, `data_quality_note.md`, `fuel_code_map.csv`, `qa/` checks including target-reconciliation gate and diagnostic CSVs, and `figures/`; planned pre-registration and model report.
- `LICENSE` — MIT license text.

## License

[MIT](LICENSE)
