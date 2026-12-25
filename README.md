# ph-import-nowcast

Nowcasting monthly Philippine merchandise import value with IMF PortWatch port activity data.

## Research question

Does port activity data improve nowcasts of Philippine import value beyond past imports and import prices?

## Models

- **A. Naive:** last published value
- **B. Baseline:** past imports plus price control
- **C. Port model:** baseline plus PortWatch data

Models are evaluated on year-on-year growth over the last 24 months available at first download. Success means model C has lower RMSE than model B, with a Diebold-Mariano test for statistical support.

## Layout

- `data/raw/` raw downloads and `MANIFEST.md` log
- `data/processed/` cleaned panel
- `data/search-strings.md` raw data search queries
- `R/` analysis scripts
- `outputs/` charts and reports

Status: in setup; data collection begins 28 December 2026.
