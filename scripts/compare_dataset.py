#!/usr/bin/env python3
"""Print a Markdown summary of how two copies of airports.json differ, or nothing if they match.

    python3 scripts/compare_dataset.py data/airports.json ../airport-data-js/data/airports.json
"""

import json
import sys
from collections import Counter
from pathlib import Path


def label(airport):
    code = airport.get("iata") or airport.get("icao") or airport.get("faa_code") or "no code"
    return f"{airport.get('airport')} ({code})"


def keys(airports):
    """Match airports by IATA code, or else by the next identifier that is set."""
    return {a.get("iata") or a.get("icao") or a.get("faa_code") or a.get("airport"): a for a in airports}


def main():
    ours, theirs = (json.loads(Path(p).read_text(encoding="utf-8")) for p in sys.argv[1:3])
    if ours == theirs:
        return
    old, new = keys(ours), keys(theirs)
    added = [label(new[k]) for k in new if k not in old]
    removed = [label(old[k]) for k in old if k not in new]
    fields = Counter()
    changed = 0
    for key in old.keys() & new.keys():
        a, b = old[key], new[key]
        different = [f for f in a.keys() | b.keys() if a.get(f) != b.get(f)]
        fields.update(different)
        changed += bool(different)

    print("airport-data-js has a newer `data/airports.json`.\n")
    print(f"- Airports: {len(ours)} here, {len(theirs)} upstream")
    print(f"- Airports with changed fields: {changed}")
    for title, names in (("Added", added), ("Removed", removed)):
        if names:
            more = f" and {len(names) - 20} more" if len(names) > 20 else ""
            print(f"- {title}: {', '.join(names[:20])}{more}")
    if fields:
        print("\n| Field | Airports changed |\n|---|---|")
        for field, count in sorted(fields.items(), key=lambda item: (-item[1], item[0])):
            print(f"| `{field}` | {count} |")
    print("\nTo update, follow `.claude/skills/update-airport-data/SKILL.md`.")


if __name__ == "__main__":
    main()
