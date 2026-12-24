# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
Changes follow [airport-data-js](https://github.com/aashishvanand/airport-data-js/blob/main/CHANGELOG.md), which this library ports.

## [2.0.0] - 2026-12-24

Brings the dataset in line with airport-data-js 4.2.0 (18,766 airports) and the behavior with 4.1.2, with LLM tools, more filters and a smaller, faster dataset. Some calls now need `try`, see below.

### 💥 Breaking Changes

- **`findNearbyAirports`, `findNearestAirport` and `getAirportsByType` throw** `.invalidInput` for coordinates out of range, a radius or limit that is not positive, and a blank type, as in airport-data-js ([#11](https://github.com/aashishvanand/airport-data-swift/issues/11)). Add `try` to these calls.
- **`getAirportsByTimezone` returns `[]` for a zone without airports** instead of throwing `.noDataFound`.
- **A dataset that cannot be loaded no longer crashes the app** ([#13](https://github.com/aashishvanand/airport-data-swift/issues/13)). Functions that throw report the new `AirportDataError.dataUnavailable`; the others find nothing. A `switch` over `AirportDataError` needs a case for it. `AirportData.load()` loads the dataset ahead of time and reports the problem.

### 🆕 New Features

- **LLM tools** ([#12](https://github.com/aashishvanand/airport-data-swift/issues/12)): `airportTools` has the JSON Schema definitions of airport-data-js for all 28 functions, and `executeTool` runs a call after checking its name and arguments.
- **More filters** ([#11](https://github.com/aashishvanand/airport-data-swift/issues/11)): `AirportFilter` also takes `time` (retired zone names included), `iata`, `icao`, `airport`, `utc`, coordinates, elevation, runway length and the links. `findNearestAirport` takes the same filter.
- `Airport` is `Codable` (with the dataset's field names), `Hashable` and `Identifiable`. `AirportWithDistance`, `AirportSearchResult` and `AirportFilter` are `Equatable`.
- `AirportType` and `AirportSortKey` enums, `Airport.airportType`, and `getAirportsByType(.largeAirport)`.
- Documentation catalog for the Swift Package Index.

### ⚠️ Deprecations

- `Airport.utc`: use `getUtcOffset(_:at:)`, which accounts for daylight saving time.
- `NearestAirportFilter`: use `AirportFilter`.
- `sortBy` as a string: use `.runway` or `.elevation`.

### 🔄 Changes

- **Malformed input throws `.invalidInput` instead of `.noDataFound`**: IATA, ICAO, country and continent codes of the wrong form, and blank time zones.
- `searchByName` and `getAirportsByCity` reject text over 100 characters.
- Average runway lengths and elevations are whole numbers, and the distance of `findNearestAirport` has 2 decimals, as in airport-data-js.
- A `minRunwayFt` of 0 or less also matches airports without a known runway length.

### 🐛 Fixes

- **`getLargestAirportsByContinent` no longer crashes on a negative limit** ([#10](https://github.com/aashishvanand/airport-data-swift/issues/10)). A limit outside 1 to 1000 or an unknown `sortBy` throws `.invalidInput`.
- Distances between opposite points on the globe are no longer NaN because of rounding.
- Newlines around codes, types and time zones are ignored, and the keys of a distance matrix are trimmed.

### 🗃️ Data

- **Runway lengths corrected** ([airport-data-js#294](https://github.com/aashishvanand/airport-data-js/issues/294)) from OurAirports: 3,340 corrected, 3,905 filled in and 6 implausible values cleared. Istanbul IST had 4,100 ft; it is 13,451. Buffalo BUF had 15 ft; it is 8,829.
  - Results that use runway length change: `minRunwayFt` filters, `getLargestAirportsByContinent`, average runway lengths, and the order of some searches. `search("Paris")` now starts with CDG instead of ORY.
- **Added Zaozhuang Yiyun Airport** (`ZZH`/`ZSZF`), and updated 11 city names and 10 elevations.
- **Removed wrong ICAO codes, tracker links and elevations from 13 Dutch rail and bus stations**, such as `QYM` (Amersfoort).
- Bishkek BSZ has its city code again.

### 🚀 Performance

- **The bundled dataset is 2.3 MB instead of 9.8 MB** and loads in less than half the time ([#13](https://github.com/aashishvanand/airport-data-swift/issues/13)).
- Nearby, nearest, country, continent, type and time zone lookups use indexes instead of scanning every airport. `getLargestAirportsByContinent` and `formatAirportTime` reuse their sort order and formatters.

## [1.1.0] - 2026-12-04

Brings the library in line with airport-data-js 4.1.0, 4.1.1 and the fixes after them, on the same dataset (18,765 airports).

### 🆕 New Features

- **`search`**: ranked, accent-insensitive, typo-tolerant search across codes, cities and names, with metro-area expansion and former city names.
- **City lookups**: `getAirportsByCity` by city name and `getAirportsByCityCode` by IATA metro code (e.g. `NYC`).
- **Time helpers**: `getUtcOffset`, `getLocalTime` and `formatAirportTime` give an airport's DST-aware UTC offset and local time.
- **New fields**: `city`, `cityCode` and `faaCode` on every airport, and matching `findAirports` filters.
- Optional limits for nearby and by-type lookups; nearby results come back nearest first with their distance.

### 🔄 Changes

- **Codes are trimmed and case-insensitive**: IATA, ICAO, country, continent and city codes, validation included (`'lhr'`, `' LHR '` and `'LHR'` are the same).
- `getAutocompleteSuggestions` uses the search ranking; `searchByName` is accent-insensitive.
- Search queries need at least 2 letters or digits after normalization.

### 🐛 Fixes

- **Dataset synced with airport-data-js**: duplicate airports merged, HBE is now ALY (Alexandria), continent, coordinate and city corrections, HTTPS links.
- **Elevations corrected for about 9,600 airports**, from OurAirports where a record with the airport's code lies within 10 km (Key West EYW had 19,371 ft; it is 3). Seven airports where OurAirports is wrong too are overridden: DYG 712 ft, MIG 1,703 ft, HXD 9,380 ft, CQW 5,730 ft, HTT 9,662 ft, PZI 6,483 ft and CML 780 ft. No airport is above 14,600 ft.
- **Fuzzy search matches typos in multi-word names**: `John F Kenedy` and `Charles de Gaule` now find JFK and CDG. Every query word must match a different word of the name, as a prefix or within its own typo budget (1 edit from 4 letters, 2 from 8), so `john john kenedy` does not match JFK.
- **A closer name match decides the fuzzy score**: `sa josee` ranks San Jose SJC first.
- **Time zones**: `America/Godthab` (56 airports) is now `America/Nuuk` and `Europe/Kiev` (3) `Europe/Kyiv`. Zones IANA merged into others, such as `America/Yellowknife`, keep their own name. `getAirportsByTimezone` also accepts the retired spellings, ignores surrounding whitespace and rejects a blank name. Zones load even where the system lacks the old names.
- **`isDst` is false after a permanent offset change** (Moscow after October 2014, Turkey after September 2016, Morocco after October 2026). Real summer time is unchanged, including Morocco's Ramadan shift.
- **City names**: Cam Ranh CXR is in Nha Trang and Enugu ENU in Enugu; `Izmir` finds both ADB and IGL.
- The `types` search filter ignores surrounding whitespace.
- Local time is derived from the UTC offset, so the two always agree even where the bundled ICU and the system time zone data differ (Swift 5.10 on Linux).

### 🔧 Tooling

- CodeRabbit reviews and CI run on pull requests into `release` as well as `main`.

## [1.0.1]

Earlier releases are listed on the [releases page](https://github.com/aashishvanand/airport-data-swift/releases).
