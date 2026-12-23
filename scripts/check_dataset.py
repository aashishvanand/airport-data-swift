#!/usr/bin/env python3
"""Validate data/airports.json: unique codes, coordinates, known values and plausible numbers.

    python3 scripts/check_dataset.py [file]
"""

import json
import re
import sys
from collections import Counter
from pathlib import Path

DEFAULT = Path(__file__).resolve().parent.parent / "data" / "airports.json"
CONTINENTS = {"AF", "AN", "AS", "EU", "NA", "OC", "SA"}
TYPES = {"large_airport", "medium_airport", "small_airport", "heliport", "seaplane_base", "closed"}
CODES = {"iata": r"[A-Z]{3}", "icao": r"[A-Z0-9]{4}", "city_code": r"[A-Z]{3}", "faa_code": r"[A-Z0-9]{3,4}"}
LINKS = ("website", "wikipedia", "flightradar24_url", "radarbox_url", "flightaware_url")

# Problems that come from airport-data-js. Fix them there, then remove them here.
KNOWN = {
    "KNS: runway_length is -10",
    "LST: runway_length is -10",
    "YR6: iata is 'YR6'",
}


def is_number(value, low, high):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and low <= value <= high


def problems(airports):
    for key in ("iata", "icao"):
        for code, count in Counter(a.get(key) for a in airports if a.get(key)).items():
            if count > 1:
                yield f"{key} {code} is used by {count} airports"
    for i, a in enumerate(airports):
        name = a.get("iata") or a.get("icao") or f"row {i} ({a.get('airport')})"
        for key, pattern in CODES.items():
            if a.get(key) and not re.fullmatch(pattern, a[key]):
                yield f"{name}: {key} is {a[key]!r}"
        if not is_number(a.get("latitude"), -90, 90) or not is_number(a.get("longitude"), -180, 180):
            yield f"{name}: coordinates are {a.get('latitude')!r}, {a.get('longitude')!r}"
        if not is_number(a.get("utc"), -12, 14):
            yield f"{name}: utc is {a.get('utc')!r}"
        if a.get("elevation_ft") not in (None, "") and not is_number(a["elevation_ft"], -1500, 15000):
            yield f"{name}: elevation_ft is {a['elevation_ft']!r}"
        if a.get("runway_length") not in (None, "") and not is_number(a["runway_length"], 0, 20000):
            yield f"{name}: runway_length is {a['runway_length']!r}"
        if not re.fullmatch(r"[A-Z]{2}", a.get("country_code") or ""):
            yield f"{name}: country_code is {a.get('country_code')!r}"
        if a.get("continent") not in CONTINENTS:
            yield f"{name}: continent is {a.get('continent')!r}"
        if a.get("type") not in TYPES:
            yield f"{name}: type is {a.get('type')!r}"
        if a.get("scheduled_service") not in ("TRUE", "FALSE"):
            yield f"{name}: scheduled_service is {a.get('scheduled_service')!r}"
        for key in ("airport", "time"):
            if not (a.get(key) or "").strip():
                yield f"{name}: {key} is empty"
        for key in LINKS:
            if a.get(key) and not re.fullmatch(r"https?://\S+", a[key]):
                yield f"{name}: {key} is {a[key]!r}"


def main():
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT
    airports = json.loads(path.read_text(encoding="utf-8"))
    found = [p for p in problems(airports) if p not in KNOWN]
    print("\n".join(found[:50]))
    if found or not airports:
        raise SystemExit(f"{len(found)} problems in {len(airports)} airports")
    print(f"{len(airports)} airports are valid")


if __name__ == "__main__":
    main()
