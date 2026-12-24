---
name: update-airport-data
description: Sync data/airports.json from airport-data-js into airport-data-swift, regenerate derived data files, check dependencies, bump the patch version and release. Use when the user says the JS library has new airport data, asks to update/sync airports, or asks for a data release.
---

# Update airport data (airport-data-swift)

`airport-data-js` is the source of truth for the dataset. This repo ships a copy of it.
Work from the repo root. The weekly `data-sync` workflow opens an issue when upstream has newer data.

## 1. Get the new data

```bash
git checkout main && git pull --ff-only
curl -fsSL -o data/airports.json https://raw.githubusercontent.com/aashishvanand/airport-data-js/main/data/airports.json
git diff --stat data/airports.json   # nothing changed? stop, there is nothing to release
```

Then validate it. Report new problems upstream; list only accepted ones in the script's `KNOWN`, and drop entries that are fixed:
```bash
python3 scripts/check_dataset.py
```

## 2. Scan field types before touching code

Upstream sometimes changes value types (for example, `""` became `null` for missing
`elevation_ft` / `runway_length` in JS 4.0.0). Compare old against new for every field:

```bash
git show HEAD:data/airports.json > /tmp/old_airports.json
python3 - <<'EOF'
import json
from collections import Counter
o = json.load(open('/tmp/old_airports.json')); n = json.load(open('data/airports.json'))
print('count', len(o), '->', len(n))
for f in n[0]:
    co = Counter(type(a.get(f)).__name__ for a in o); cn = Counter(type(a.get(f)).__name__ for a in n)
    if co.keys() != cn.keys():
        print(f, dict(co), '->', dict(cn))
old = {(a['iata'], a['icao']) for a in o}
print('added', [(a['iata'], a['icao'], a['airport']) for a in n if (a['iata'], a['icao']) not in old])
EOF
```

If a field gains a new type (`NoneType`, `str` in a numeric field, and so on), check that the decoder below handles it
and add a test for it. Also read the top of the upstream changelog for data fixes and breaking type changes:
`curl -fsSL https://raw.githubusercontent.com/aashishvanand/airport-data-js/main/CHANGELOG.md | head -80`.

Decoder: `AirportDataStore.decodeAirports` reads the packed resource with `JSONSerialization`; `null` becomes `nil`.

## 3. Regenerate derived files

The bundled resource holds the data column by column (see the top of the script for the format). The script stops if an
airport has no coordinates or a field it does not know, and checks that it can restore every row.
```bash
python3 scripts/generate_resource.py   # writes Sources/AirportData/Resources/airports.json
```
If you change the format, change `FORMAT` in the script and `decodeAirports` with it. `DatasetTests` compares the loaded
airports with `data/airports.json`.

If the upstream tool definitions (`src/tools.ts`) changed, regenerate them too. A new tool needs a case in
`AirportTools.swift`, or a line in the script's `NOT_PORTED`:
```bash
node scripts/generate_tool_schemas.mjs   # reads main on GitHub, writes Sources/AirportData/ToolSchemas.swift
```

## 4. Check for dependency updates

There are no package dependencies. Check `.github/workflows/*.yml` action versions and open dependabot PRs (`gh pr list`).

## 5. Bump the version (patch for data-only updates)

Add a `CHANGELOG.md` entry for the new version, listing the upstream data fixes.

Set the new version in `VERSION`, which the release workflow reads. It must have an entry in `CHANGELOG.md`.
Update the `from:` version in the README's install snippet.
Check the existing tags with `git ls-remote --tags origin`. They have no `v` prefix, for example `1.0.1`.

## 6. Verify locally (same checks as CI)

```bash
swift build
swift test
```

If a test fails, confirm the failure comes from a real data change (new airport count, corrected
coordinates, and so on) before you update the expected value.

## 7. Open a pull request into main, then wait for CI

Never push to `main` or `release` directly. Stage explicit paths only, and never use `git add .`, because there are
untracked local files. Also add any source or test file you changed (for example `Tests/AirportDataTests/AirportDataTests.swift`).

```bash
git checkout -b data/sync-X.Y.Z
git add VERSION README.md CHANGELOG.md data/airports.json Sources/AirportData/Resources/airports.json
git commit -m "feat: sync airport data with airport-data-js and bump version to X.Y.Z"
git push -u origin HEAD
gh pr create --base main --fill
gh pr checks --watch
```
Merge the pull request once CI is green and the CodeRabbit review is addressed.

## 8. Release (only after CI on main is green; publishing is irreversible)

Open a pull request from `main` into `release`:
```bash
gh pr create --base release --head main --title "Release X.Y.Z" --body "<summary from CHANGELOG.md>"
```
`release` holds merge commits that are not on `main`, so don't fast-forward it; always merge through a pull request.
They need no merging back into `main`.

The workflow reads the version from `VERSION`, runs CI, then tags the commit and creates a GitHub Release. It stops if the
tag already exists.
```bash
gh pr merge <number> --merge --subject "Release X.Y.Z"
```
Check that both the tag and the GitHub Release exist:
```bash
git ls-remote --tags origin X.Y.Z
gh release view X.Y.Z
```
If only the tag exists, a rerun of the workflow stops at the tag check. Create the release by hand:
`gh release create X.Y.Z --verify-tag --title X.Y.Z --generate-notes`.
