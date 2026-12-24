#!/usr/bin/env python3
"""Generate Sources/AirportData/Resources/airports.json from data/airports.json.

The bundled resource holds the same data column by column, which is about a quarter of
the size of one JSON object per airport:
- `scheduled_service` is 0/1; `elevation_ft` and `runway_length` are ints, or null when missing
- time, country_code, continent and type are indexes into a list of their distinct values
- English Wikipedia links are stored as "~" + the article name
- tracker links are built from the IATA/ICAO code when loading; only exceptions are stored
- `faa_code`, which few airports have, is stored by row number

AirportDataStore.swift reads this format. The script checks that it can restore every row
before writing, and stops if an airport has no coordinates.

Run from the package root:
    python3 scripts/generate_resource.py
"""

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "data" / "airports.json"
DEST = ROOT / "Sources" / "AirportData" / "Resources" / "airports.json"

FORMAT = 2
TEXT = ("iata", "icao", "airport", "city", "city_code", "website")
INDEXED = ("time", "country_code", "continent", "type")
WIKIPEDIA = "https://en.wikipedia.org/wiki/"
TRACKERS = {
    "flightradar24_url": ("https://www.flightradar24.com/airport/", "iata"),
    "radarbox_url": ("https://www.radarbox.com/airport/", "icao"),
    "flightaware_url": ("https://www.flightaware.com/live/airport/", "icao"),
}
FIELDS = {*TEXT, *INDEXED, *TRACKERS, "utc", "latitude", "longitude", "scheduled_service",
          "elevation_ft", "runway_length", "wikipedia", "faa_code"}


def label(airport):
    return airport.get("iata") or airport.get("icao") or airport.get("faa_code") or airport.get("airport")


def to_float(airport, key):
    value = airport.get(key)
    if value is None or value == "":
        raise SystemExit(f"{label(airport)}: {key} is missing")
    return float(value)


def to_int_or_none(value):
    if value is None or value == "":
        return None
    if isinstance(value, str):
        value = value.replace(",", "")
    return int(float(value))


def normalize(airport):
    unknown = set(airport) - FIELDS
    if unknown:
        raise SystemExit(f"{label(airport)}: unknown fields {sorted(unknown)}; add them to the format")
    out = {k: airport.get(k) or "" for k in (*TEXT, *INDEXED, *TRACKERS, "wikipedia", "faa_code")}
    for key in ("utc", "latitude", "longitude"):
        out[key] = to_float(airport, key)
    out["scheduled_service"] = str(airport.get("scheduled_service", "")).upper() == "TRUE"
    out["elevation_ft"] = to_int_or_none(airport.get("elevation_ft"))
    out["runway_length"] = to_int_or_none(airport.get("runway_length"))
    return out


def tracker_url(row, key):
    base, code = TRACKERS[key]
    return base + row[code] if row[code] else ""


def pack(rows):
    out = {"format": FORMAT, "count": len(rows)}
    for key in TEXT:
        out[key] = [r[key] for r in rows]
    for key in INDEXED:
        values = sorted({r[key] for r in rows})
        position = {v: i for i, v in enumerate(values)}
        out[key] = {"values": values, "rows": [position[r[key]] for r in rows]}
    for key in ("utc", "latitude", "longitude"):
        out[key] = [int(r[key]) if r[key].is_integer() else r[key] for r in rows]
    for key in ("elevation_ft", "runway_length"):
        out[key] = [r[key] for r in rows]
    out["scheduled_service"] = [int(r["scheduled_service"]) for r in rows]
    out["wikipedia"] = [
        "~" + r["wikipedia"][len(WIKIPEDIA):] if r["wikipedia"].startswith(WIKIPEDIA) else r["wikipedia"]
        for r in rows
    ]
    out["faa_code"] = {str(i): r["faa_code"] for i, r in enumerate(rows) if r["faa_code"]}
    for key in TRACKERS:
        out[key] = {str(i): r[key] for i, r in enumerate(rows) if r[key] != tracker_url(r, key)}
    return out


def unpack(data):
    rows = []
    for i in range(data["count"]):
        row = {key: data[key][i] for key in (*TEXT, "elevation_ft", "runway_length")}
        row.update({key: data[key]["values"][data[key]["rows"][i]] for key in INDEXED})
        row.update({key: float(data[key][i]) for key in ("utc", "latitude", "longitude")})
        row["scheduled_service"] = data["scheduled_service"][i] == 1
        wiki = data["wikipedia"][i]
        row["wikipedia"] = WIKIPEDIA + wiki[1:] if wiki.startswith("~") else wiki
        row["faa_code"] = data["faa_code"].get(str(i), "")
        row.update({key: data[key].get(str(i), tracker_url(row, key)) for key in TRACKERS})
        rows.append(row)
    return rows


def main():
    rows = [normalize(a) for a in json.loads(SRC.read_text(encoding="utf-8"))]
    text = json.dumps(pack(rows), separators=(",", ":"), ensure_ascii=False)
    if unpack(json.loads(text)) != rows:
        raise SystemExit("The packed data does not restore the original rows")
    DEST.write_text(text, encoding="utf-8")
    print(f"Wrote {len(rows)} airports to {DEST.relative_to(ROOT)} ({len(text.encode()) / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
