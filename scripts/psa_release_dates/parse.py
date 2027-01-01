#!/usr/bin/env python3
"""Parse saved PSA monthly trade listing and detail HTML.

Inputs are raw HTML snapshots under
data/raw/ph-import-data/psa-monthly-releases/. Outputs are written under
data/processed/ph-import-data/psa-monthly-releases/:

- release_events.csv: every captured monthly release event.
- release_dates_monthly.csv: earliest release disclosing monthly total imports
  for each reference month, 2019-01 through 2026-10.
- headline_imports_monthly.csv: first-release headline total imports in USD
  parsed from each target month's earliest import-disclosing release body.
- headline_imports_latest_monthly.csv: latest available published total imports
  per target month across captured release bodies (first-release headline plus
  later revised levels stated in subsequent releases). Diagnostic only; this
  series does not replace the locked first-release reconciliation reference.
"""

from __future__ import annotations

import calendar
import csv
import html
import os
import re
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RAW_DIR = Path(
    os.environ.get(
        "PSA_RAW_DIR",
        ROOT / "data/raw/ph-import-data/psa-monthly-releases",
    )
)
OUT_DIR = Path(
    os.environ.get(
        "PSA_OUT_DIR",
        ROOT / "data/processed/ph-import-data/psa-monthly-releases",
    )
)
BASE_URL = "https://psa.gov.ph"

MONTHS = {
    name: i
    for i, name in enumerate(
        [
            "January",
            "February",
            "March",
            "April",
            "May",
            "June",
            "July",
            "August",
            "September",
            "October",
            "November",
            "December",
        ],
        start=1,
    )
}
TARGET_START = "2019-01"
TARGET_END = "2026-10"

IMPORTS_AMOUNT_RE = re.compile(
    r"(?:USD\s*|\$)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s*(billion|million)",
    re.I,
)
HEADLINE_SECTION_RE = re.compile(
    r"(?:total imported goods|total value of imported goods)"
    r".{0,240}?(?:amounted to|valued at|reached)\s*"
    r"(?:USD\s*|\$)\s*([0-9][0-9,]*(?:\.[0-9]+)?)\s*(billion|million)",
    re.I,
)


def rel_path(path: Path) -> str:
    try:
        return str(path.relative_to(ROOT))
    except ValueError:
        return str(path)


def strip_tags(s: str) -> str:
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", s))).strip()


def parse_listing_pages() -> list[dict]:
    rows = []
    for f in sorted((RAW_DIR / "listing").glob("listing_page_*.html")):
        text = f.read_text(encoding="utf-8")
        for chunk in text.split('<div class="item">')[1:]:
            tm = re.search(
                r'<h4 class="field-content"><a href="([^"]+)">\s*([\s\S]*?)\s*</a>',
                chunk,
            )
            if not tm:
                continue
            dm = re.search(r'<time datetime="([^"]+)">\s*([\s\S]*?)\s*</time>', chunk)
            if not dm:
                continue
            href = tm.group(1)
            url = href if href.startswith("http") else f"{BASE_URL}{href}"
            rows.append(
                {
                    "node_id": href.split("/")[-1],
                    "url": url,
                    "listing_title": strip_tags(tm.group(2)),
                    "listing_datetime": dm.group(1),
                    "listing_date": dm.group(1)[:10],
                    "listing_displayed_date": strip_tags(dm.group(2)),
                    "listing_file": rel_path(f),
                }
            )
    return rows


def parse_detail(node_id: str) -> dict:
    path = RAW_DIR / "detail" / f"detail_{node_id}.html"
    text = path.read_text(encoding="utf-8")

    title_m = re.search(
        r'<div class="views-field views-field-title"><h3 class="field-content">\s*([\s\S]*?)\s*</h3>',
        text,
    )
    date_m = re.search(
        r'<time datetime="([^"]+)">\s*([\s\S]*?)\s*</time>', text
    )
    ref_m = re.search(
        r"Reference Number:\s*([^<]+?)\s*</em>", text, re.S
    )
    body_m = re.search(
        r'<div class="views-field views-field-body"><div class="field-content">([\s\S]*?)</div></div>',
        text,
    )
    body = strip_tags(body_m.group(1)) if body_m else ""

    return {
        "detail_title": strip_tags(title_m.group(1)) if title_m else "",
        "detail_datetime": date_m.group(1) if date_m else "",
        "detail_date": date_m.group(1)[:10] if date_m else "",
        "detail_displayed_date": strip_tags(date_m.group(2)) if date_m else "",
        "reference_no": strip_tags(ref_m.group(1)) if ref_m else "",
        "body_text": body,
        "detail_file": rel_path(path),
    }


def extract_headline_imports(body_text: str) -> dict | None:
    """Extract the release's headline total import value in USD.

    Two layouts exist in the captured PSA releases:
    - 2019 and early 2020 Highlights pages: "USD X billion ... were imported
      goods" in the opening trade summary.
    - February 2020 onward (Highlights and IMTS): the "C. IMPORTS" section
      states "total imported goods ... amounted to USD X billion".
    """
    section_idx = body_text.find("C. IMPORTS")
    if section_idx >= 0:
        section = body_text[section_idx : section_idx + 1400]
        m = HEADLINE_SECTION_RE.search(section)
        method = "imports_section_sentence"
        if m:
            value = _amount_to_usd(m.group(1), m.group(2))
            return {
                "headline_fob_usd": value,
                "extraction_method": method,
                "extraction_evidence": m.group(0).strip(),
            }

    phrase_idx = body_text.lower().find("were imported goods")
    if phrase_idx >= 0:
        prefix = body_text[max(0, phrase_idx - 200) : phrase_idx]
        amounts = list(IMPORTS_AMOUNT_RE.finditer(prefix))
        if amounts:
            m = amounts[-1]
            return {
                "headline_fob_usd": _amount_to_usd(m.group(1), m.group(2)),
                "extraction_method": "trade_summary_sentence",
                "extraction_evidence": (
                    prefix[m.start() :] + "were imported goods"
                ).strip(),
            }

    return None


def extract_same_month_prior_year_imports(body_text: str) -> dict | None:
    """Extract the prior-year same-month total import level when stated."""
    section_idx = body_text.find("C. IMPORTS")
    if section_idx < 0:
        return None
    section = body_text[section_idx : section_idx + 750]
    m = re.search(
        r"(?:from|than)\s+(?:the\s+)?(?:USD\s*|\$)\s*"
        r"([0-9][0-9,]*(?:\.[0-9]+)?)\s*(billion|million)"
        r"[^.]{0,120}?(?:same month|same period)",
        section,
        re.I,
    )
    if not m:
        return None
    return {
        "prior_year_fob_usd": _amount_to_usd(m.group(1), m.group(2)),
        "extraction_method": "same_month_prior_year_sentence",
        "extraction_evidence": section[max(0, m.start() - 100) : m.end()].strip(),
    }


def extract_since_month_imports(body_text: str) -> list[dict]:
    """Extract revised prior-month import levels stated in since-clauses."""
    section_idx = body_text.find("C. IMPORTS")
    if section_idx < 0:
        return []
    section = body_text[section_idx : section_idx + 900]
    found = []
    for m in re.finditer(
        r"import value was[^.]{0,120}?since\s+"
        r"(January|February|March|April|May|June|July|August|September|October|November|December)"
        r"\s+(\d{4})\s+with\s+(?:USD\s*|\$)\s*"
        r"([0-9][0-9,]*(?:\.[0-9]+)?)\s*(billion|million)",
        section,
        re.I,
    ):
        month = MONTHS[m.group(1).capitalize()]
        found.append(
            {
                "reference_month": f"{int(m.group(2)):04d}-{month:02d}",
                "latest_fob_usd": _amount_to_usd(m.group(3), m.group(4)),
                "extraction_method": "since_month_level_sentence",
                "extraction_evidence": m.group(0).strip(),
            }
        )
    return found


def _amount_to_usd(number_text: str, unit: str) -> int:
    value = float(number_text.replace(",", ""))
    if unit.lower() == "million":
        value /= 1000.0
    return int(round(value * 1e9))


def displayed_date_matches(iso_date: str, displayed: str) -> bool:
    try:
        expected = date.fromisoformat(iso_date)
    except ValueError:
        return False
    # Displayed format: "Tuesday, December 29,  2026" (double space possible).
    m = re.search(r"(\w+)\s+(\d{1,2}),\s*(\d{4})", displayed)
    if not m:
        return False
    month, day, year = m.group(1), int(m.group(2)), int(m.group(3))
    if month not in MONTHS:
        return False
    try:
        got = date(year, MONTHS[month], day)
    except ValueError:
        return False
    return got == expected and displayed.split(",")[0].strip() in (
        "Monday",
        "Tuesday",
        "Wednesday",
        "Thursday",
        "Friday",
        "Saturday",
        "Sunday",
    ) and got.strftime("%A") == displayed.split(",")[0].strip()


def extract_reference_month(title: str) -> str:
    m = re.search(
        r"\b(January|February|March|April|May|June|July|August|September|October|November|December)"
        r"\s+(\d{4})\b",
        title,
        re.I,
    )
    if not m:
        return ""
    month = MONTHS[m.group(1).capitalize()]
    return f"{int(m.group(2)):04d}-{month:02d}"


def month_end(ym: str) -> date:
    year, month = map(int, ym.split("-"))
    return date(year, month, calendar.monthrange(year, month)[1])


def main() -> None:
    listing = parse_listing_pages()
    by_node = {}
    for row in listing:
        by_node.setdefault(row["node_id"], row)

    events = []
    headlines_by_node = {}
    for node_id, lrow in by_node.items():
        detail_path = RAW_DIR / "detail" / f"detail_{node_id}.html"
        if not detail_path.exists():
            continue
        d = parse_detail(node_id)
        title = d["detail_title"] or lrow["listing_title"]
        release_date = d["detail_date"] or lrow["listing_date"]
        body_l = d["body_text"].lower()
        headlines_by_node[node_id] = extract_headline_imports(d["body_text"])
        # Combined highlights/IMTS releases disclose these aggregates. Keep the
        # flags explicit so revisions or other release streams can be tagged.
        has_imports = "total imports" in body_l
        has_exports = "total exports" in body_l
        has_total_trade = "total external trade" in body_l or "total trade" in body_l
        ref_month = extract_reference_month(title)
        weekday_ok = (
            displayed_date_matches(release_date, d["detail_displayed_date"])
            and displayed_date_matches(lrow["listing_date"], lrow["listing_displayed_date"])
        )
        listing_detail_agree = (
            lrow["listing_title"] == d["detail_title"]
            and lrow["listing_date"] == d["detail_date"]
        )
        events.append(
            {
                "node_id": node_id,
                "release_date": release_date,
                "release_datetime_placeholder": d["detail_datetime"],
                "weekday_matches": weekday_ok,
                "listing_detail_agree": listing_detail_agree,
                "title": title,
                "release_series": (
                    "IMTS"
                    if title.lower().startswith("international merchandise trade")
                    else "Highlights"
                    if title.lower().startswith("highlights")
                    else "other"
                ),
                "reference_month": ref_month,
                "reference_month_end": month_end(ref_month).isoformat()
                if ref_month
                else "",
                "lag_days": (
                    (
                        date.fromisoformat(release_date)
                        - month_end(ref_month)
                    ).days
                    if ref_month
                    else ""
                ),
                "discloses_total_imports": has_imports,
                "discloses_total_exports": has_exports,
                "discloses_total_trade": has_total_trade,
                "is_preliminary": "(preliminary)" in title.lower(),
                "reference_no": d["reference_no"],
                "url": lrow["url"],
                "listing_file": lrow["listing_file"],
                "detail_file": d["detail_file"],
            }
        )

    events.sort(key=lambda r: (r["release_date"], r["node_id"]))

    # First release disclosing monthly total imports per reference month.
    first_by_month = {}
    for ev in events:
        if not ev["discloses_total_imports"] or not ev["reference_month"]:
            continue
        ref = ev["reference_month"]
        if ref not in first_by_month:
            first_by_month[ref] = ev
    for ev in events:
        ev["is_first_import_release"] = (
            first_by_month.get(ev["reference_month"], {}).get("node_id")
            == ev["node_id"]
        )

    target_months = []
    y, m = map(int, TARGET_START.split("-"))
    while f"{y:04d}-{m:02d}" <= TARGET_END:
        target_months.append(f"{y:04d}-{m:02d}")
        m += 1
        if m == 13:
            y, m = y + 1, 1

    # Latest available published total import level per target month. Start
    # from the locked first-release headline, then apply later revised levels
    # stated in subsequent captured releases, in release-date order.
    latest_by_month = {}
    for ref in target_months:
        ev = first_by_month.get(ref)
        if not ev:
            continue
        headline = headlines_by_node.get(ev["node_id"])
        if not headline:
            continue
        latest_by_month[ref] = {
            "reference_month": ref,
            "latest_fob_usd": headline["headline_fob_usd"],
            "extraction_method": headline["extraction_method"],
            "source_reference_month": ref,
            "source_release_date": ev["release_date"],
            "source_node_id": ev["node_id"],
            "source_release_title": ev["title"],
            "source_url": ev["url"],
            "source_detail_file": ev["detail_file"],
        }

    def apply_latest(target: str, value: int, method: str, ev: dict) -> None:
        if target not in target_months:
            return
        current = latest_by_month.get(target)
        if current and current["source_release_date"] >= ev["release_date"]:
            return
        latest_by_month[target] = {
            "reference_month": target,
            "latest_fob_usd": value,
            "extraction_method": method,
            "source_reference_month": ev["reference_month"],
            "source_release_date": ev["release_date"],
            "source_node_id": ev["node_id"],
            "source_release_title": ev["title"],
            "source_url": ev["url"],
            "source_detail_file": ev["detail_file"],
        }

    for ev in events:
        detail = parse_detail(ev["node_id"])
        prior = extract_same_month_prior_year_imports(detail["body_text"])
        if prior and ev["reference_month"]:
            year, month = map(int, ev["reference_month"].split("-"))
            apply_latest(
                f"{year - 1:04d}-{month:02d}",
                prior["prior_year_fob_usd"],
                prior["extraction_method"],
                ev,
            )
        for mention in extract_since_month_imports(detail["body_text"]):
            apply_latest(
                mention["reference_month"],
                mention["latest_fob_usd"],
                mention["extraction_method"],
                ev,
            )

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    event_fields = list(events[0].keys())
    with (OUT_DIR / "release_events.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=event_fields)
        w.writeheader()
        w.writerows(events)

    monthly_fields = [
        "reference_month",
        "release_date",
        "node_id",
        "reference_no",
        "release_series",
        "release_title",
        "lag_days",
        "url",
    ]
    with (OUT_DIR / "release_dates_monthly.csv").open(
        "w", newline="", encoding="utf-8"
    ) as f:
        w = csv.DictWriter(f, fieldnames=monthly_fields)
        w.writeheader()
        for ref in target_months:
            ev = first_by_month.get(ref)
            if not ev:
                continue
            w.writerow(
                {
                    "reference_month": ref,
                    "release_date": ev["release_date"],
                    "node_id": ev["node_id"],
                    "reference_no": ev["reference_no"],
                    "release_series": ev["release_series"],
                    "release_title": ev["title"],
                    "lag_days": ev["lag_days"],
                    "url": ev["url"],
                }
            )

    headline_fields = [
        "reference_month",
        "headline_fob_usd",
        "extraction_method",
        "release_date",
        "node_id",
        "reference_no",
        "release_series",
        "release_title",
        "url",
        "detail_file",
    ]
    missing_headlines = []
    with (OUT_DIR / "headline_imports_monthly.csv").open(
        "w", newline="", encoding="utf-8"
    ) as f:
        w = csv.DictWriter(f, fieldnames=headline_fields)
        w.writeheader()
        for ref in target_months:
            ev = first_by_month.get(ref)
            if not ev:
                continue
            headline = headlines_by_node.get(ev["node_id"])
            if not headline:
                missing_headlines.append(ref)
                continue
            w.writerow(
                {
                    "reference_month": ref,
                    "headline_fob_usd": headline["headline_fob_usd"],
                    "extraction_method": headline["extraction_method"],
                    "release_date": ev["release_date"],
                    "node_id": ev["node_id"],
                    "reference_no": ev["reference_no"],
                    "release_series": ev["release_series"],
                    "release_title": ev["title"],
                    "url": ev["url"],
                    "detail_file": ev["detail_file"],
                }
            )

    if missing_headlines:
        raise SystemExit(
            "Missing headline import value for: " + ", ".join(missing_headlines)
        )

    missing_latest = [m for m in target_months if m not in latest_by_month]
    if missing_latest:
        raise SystemExit(
            "Missing latest total import value for: " + ", ".join(missing_latest)
        )

    latest_fields = [
        "reference_month",
        "latest_fob_usd",
        "extraction_method",
        "source_reference_month",
        "source_release_date",
        "source_node_id",
        "source_release_title",
        "source_url",
        "source_detail_file",
    ]
    with (OUT_DIR / "headline_imports_latest_monthly.csv").open(
        "w", newline="", encoding="utf-8"
    ) as f:
        w = csv.DictWriter(f, fieldnames=latest_fields)
        w.writeheader()
        for ref in target_months:
            w.writerow(latest_by_month[ref])

    print(f"Events: {len(events)}")
    print(f"Months with imports release: {len(first_by_month)}")
    print(f"Target months covered: {sum(m in first_by_month for m in target_months)}/{len(target_months)}")
    print(f"Wrote {OUT_DIR / 'release_events.csv'}")
    print(f"Wrote {OUT_DIR / 'release_dates_monthly.csv'}")
    print(f"Wrote {OUT_DIR / 'headline_imports_monthly.csv'}")
    print(f"Wrote {OUT_DIR / 'headline_imports_latest_monthly.csv'}")


if __name__ == "__main__":
    main()
