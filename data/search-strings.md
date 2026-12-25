# Raw data search strings

For the 28–30 Dec raw data search. Google syntax: quotes exact, `OR` uppercase, `site:` domain, `filetype:` format.

## PSA imports, USD

```
site:openstat.psa.gov.ph "Foreign Trade Statistics" imports "FOB Value"
```

```
site:openstat.psa.gov.ph imports "Mineral Fuels, Lubricants and Related Materials"
```

```
site:psa.gov.ph "Summary of Merchandise Trade" imports
```

```
(site:psa.gov.ph OR site:openstat.psa.gov.ph) ("Foreign Trade Statistics" OR "Summary of Merchandise Trade") ("United States Dollar" OR USD) (imports OR import) monthly
```

```
(site:psa.gov.ph OR site:openstat.psa.gov.ph) ("Foreign Trade Statistics" OR "merchandise trade") (xlsx OR csv OR pdf)
```

```
site:psa.gov.ph "Release Calendar" "Foreign Trade Statistics"
```

## Fuel-excluded import value

```
("Mineral Fuels, Lubricants and Related Materials" OR "mineral fuels") imports Philippines PSA monthly USD
```

```
site:openstat.psa.gov.ph imports "mineral fuels" "commodity group"
```

## IMF PortWatch, Philippine ports

```
site:portwatch.imf.org Philippines "port calls"
```

```
("IMF PortWatch" OR "PortWatch") Philippines ("port calls" OR "trade volume") (daily OR monthly) (dataset OR download OR API)
```

```
"PortWatch" "Daily Ports Data" (ArcGIS OR FeatureServer OR API)
```

```
site:arcgis.com "PortWatch" "Philippines" "port calls"
```

```
site:imf.org "PortWatch" "daily port activity" Philippines
```

```
"PortWatch" ("Manila" OR "Batangas" OR "Cebu" OR "Davao" OR "Subic") "port calls"
```

## Price control

Brent:

```
site:fred.stlouisfed.org "Crude Oil Prices: Brent" monthly
```

```
(site:eia.gov OR site:imf.org OR site:worldbank.org) "Brent" ("monthly average" OR monthly) ("spot price" OR "commodity price")
```

```
("IMF Primary Commodity Prices" OR "World Bank Pink Sheet" OR "EIA") Brent monthly
```

Import price index alternative:

```
(site:psa.gov.ph OR site:openstat.psa.gov.ph) ("Import Price Index" OR "Unit Value Index") imports
```

```
site:data.imf.org "Import Price Index" Philippines
```

## Manifest

Record exact download time and file hash in `data/raw/MANIFEST.md` when the first raw file saves. That sets the test-period cutoff.
