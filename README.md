# ph-import-nowcast

**Work in progress.** Nowcasting monthly Philippine merchandise import value with IMF PortWatch port activity data.

## Overview

This project tests whether IMF PortWatch port activity data improves nowcasts of monthly Philippine merchandise import value beyond past imports and import prices. It compares a naive model, a baseline model using past imports plus a price control, and a port model that adds PortWatch data. Models use year-on-year growth and are evaluated on RMSE over the last 24 months available at the first download, with a Diebold-Mariano test and robustness checks. Inputs come from PSA trade statistics, IMF PortWatch, and a price control; analysis is in R.

## Status

Work in progress, currently in setup. Data collection starts 28 December 2026. No data, models, or results yet.

## Installation

Requires R. Clone the repository:

```sh
git clone https://github.com/mejabido/ph-import-nowcast.git
cd ph-import-nowcast
```

Package dependencies and any lockfile will be added as the analysis scripts are built.

## Usage

No analysis pipeline yet. Future scripts will live in `R/` and run from the project root. Raw downloads will be logged in `data/raw/MANIFEST.md`.

## Demo

No demo yet. Charts and reports will be saved under `outputs/`.

## Project structure

- `R/` analysis scripts (to be added)
- `data/raw/` raw downloads and `MANIFEST.md` log
- `data/processed/` cleaned panel
- `data/search-strings.md` raw data search queries
- `outputs/` charts and reports

## License

MIT
