#!/usr/bin/env python3
"""Print a Markdown table of line coverage per source file from `swift test --show-codecov-path`."""

import json
import sys
from pathlib import Path

files = [f for f in json.loads(Path(sys.argv[1]).read_text())["data"][0]["files"] if "/Sources/" in f["filename"]]
if not files:
    raise SystemExit("No coverage for Sources/")
print("| File | Lines covered |\n|---|---|")
covered = total = 0
for f in sorted(files, key=lambda f: f["filename"]):
    lines = f["summary"]["lines"]
    covered += lines["covered"]
    total += lines["count"]
    print(f"| {Path(f['filename']).name} | {lines['percent']:.1f}% |")
print(f"| **Total** | **{100 * covered / total:.1f}%** |")
