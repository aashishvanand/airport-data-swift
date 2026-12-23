# Airport Data Swift

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Faashishvanand%2Fairport-data-swift%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/aashishvanand/airport-data-swift)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Faashishvanand%2Fairport-data-swift%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/aashishvanand/airport-data-swift)

A comprehensive Swift library for retrieving airport information by IATA codes, ICAO codes, and various other criteria. This library provides easy access to a large dataset of airports worldwide with detailed information including coordinates, timezone, type, and external links.

## Installation

### Swift Package Manager

Add the following to your `Package.swift` dependencies:

```swift
dependencies: [
    .package(url: "https://github.com/aashishvanand/airport-data-swift.git", from: "2.0.0")
]
```

Then add `AirportData` to your target's dependencies:

```swift
.target(
    name: "YourTarget",
    dependencies: ["AirportData"]
)
```

Or in Xcode: **File > Add Package Dependencies** and enter:
```
https://github.com/aashishvanand/airport-data-swift.git
```

## Features

- Comprehensive airport database with worldwide coverage (18,000+ airports)
- Search by IATA codes, ICAO codes, country, continent, and more
- Ranked, typo-tolerant search across codes, cities and names (`search`)
- City and metro-area lookups (`getAirportsByCity`, `getAirportsByCityCode`)
- DST-aware local time helpers (`getUtcOffset`, `getLocalTime`, `formatAirportTime`)
- Case- and whitespace-insensitive codes (`"lhr"`, `" LHR "` and `"LHR"` are equivalent)
- Geographic proximity search with customizable radius
- External links to Wikipedia, airport websites, and flight tracking services
- Distance calculation between airports using the Haversine formula
- Filter by airport type (large_airport, medium_airport, small_airport, heliport, seaplane_base)
- Timezone-based airport lookup
- Autocomplete suggestions for search interfaces
- Advanced multi-criteria filtering
- Statistical analysis by country and continent
- Bulk operations for multiple airports
- Code validation utilities
- Airport ranking by runway length and elevation
- Thread-safe with lazy loading and in-memory caching
- Tool definitions and a dispatcher for LLM function calling (`airportTools`, `executeTool`)
- Zero external dependencies
- Supports iOS 13+, macOS 10.15+, tvOS 13+, watchOS 6+

## Airport Data Structure

Each `Airport` struct contains the following properties:

```swift
public struct Airport: Codable, Hashable, Identifiable {
    let iata: String              // 3-letter IATA code
    let icao: String              // 4-letter ICAO code
    let time: String              // Timezone identifier (e.g. "Asia/Singapore")
    var utc: Double               // Deprecated: July snapshot that ignores DST. Use getUtcOffset
    let countryCode: String       // 2-letter ISO country code
    let continent: String         // 2-letter continent code (AS, EU, NA, SA, AF, OC, AN)
    let airport: String           // Airport name
    let latitude: Double          // Latitude coordinate
    let longitude: Double         // Longitude coordinate
    let elevationFt: Int?         // Elevation in feet
    let type: String              // Airport type
    var airportType: AirportType? // The type as an enum
    let scheduledService: Bool    // Has scheduled commercial service
    let wikipedia: String         // Wikipedia URL
    let website: String           // Airport website URL
    let runwayLength: Int?        // Longest runway in feet
    let flightradar24Url: String  // Flightradar24 tracking URL
    let radarboxUrl: String       // RadarBox tracking URL
    let flightawareUrl: String    // FlightAware tracking URL
    let faaCode: String           // FAA identifier for US airports without a 4-letter ICAO code (e.g. "80F")
    let city: String              // City or municipality served ("" when unknown)
    let cityCode: String          // IATA city/metro code, e.g. "NYC", "LON" ("" when unknown)
}
```

## Basic Usage

```swift
import AirportData

// Get airport by IATA code
let airports = try AirportData.getAirportByIata("SIN")
print(airports.first!.airport) // "Singapore Changi Airport"

// Get airport by ICAO code
let airports = try AirportData.getAirportByIcao("WSSS")
print(airports.first!.countryCode) // "SG"

// Search airports by name
let airports = try AirportData.searchByName("Singapore")
print(airports.count) // Multiple airports matching "Singapore"

// Find nearby airports (within 50km of coordinates)
let nearby = try AirportData.findNearbyAirports(latitude: 1.35019, longitude: 103.994003, radiusKm: 50)
print(nearby) // Airports near Singapore Changi
```

## API Reference

### Core Search Functions

#### `getAirportByIata(_:)`
Finds airports by their 3-letter IATA code.

```swift
let airports = try AirportData.getAirportByIata("LHR")
// Returns array of airports with IATA code 'LHR'
```

#### `getAirportByIcao(_:)`
Finds airports by their 4-character ICAO code.

```swift
let airports = try AirportData.getAirportByIcao("EGLL")
// Returns array of airports with ICAO code 'EGLL'
```

#### `searchByName(_:)`
Searches for airports by name (case- and accent-insensitive, at least 2 Latin letters or digits).

```swift
let airports = try AirportData.searchByName("Heathrow")
// Returns airports with 'Heathrow' in their name
let zurich = try AirportData.searchByName("Zurich") // matches "Zürich"
```

#### `search(_:options:)`
Unified, ranked search: exact IATA > ICAO > IATA city/metro code > exact city > city prefix >
name prefix > substring > typo-tolerant match, with major scheduled-service airports first.
Case- and accent-insensitive. An exact city match pulls in the rest of the metro area, and common
former names are recognized (Bombay, Peking, Saigon, Kiev, Roma, München, ...).

```swift
let results = try AirportData.search("New York")   // JFK, EWR, LGA, ...
print(results[0].airport.iata, results[0].matchType, results[0].score)

try AirportData.search("LON")                      // LHR, LGW, STN, LTN, LCY, SEN
try AirportData.search("frankfrut")                // typo-tolerant: FRA first
try AirportData.search("paris", options: SearchOptions(
    limit: 3,                                      // 1-100, default 10
    scheduledOnly: true,
    types: ["large_airport"],
    countryCode: "FR",
    fuzzy: true
))
```

#### `getAirportsByCity(_:)`
Airports serving a city (case- and accent-insensitive exact match, major airports first).

```swift
let airports = try AirportData.getAirportsByCity("sao paulo") // GRU, CGH, ...
let bombay = try AirportData.getAirportsByCity("Bombay")      // BOM
```

#### `getAirportsByCityCode(_:)`
All airports sharing an IATA city/metro code.

```swift
let nyc = try AirportData.getAirportsByCityCode("NYC") // JFK, EWR, LGA, ...
```

### Geographic Functions

#### `findNearbyAirports(latitude:longitude:radiusKm:limit:)`
Finds airports within a specified radius of given coordinates.

```swift
let nearby = try AirportData.findNearbyAirports(latitude: 51.5074, longitude: -0.1278, radiusKm: 100)
// Returns airports within 100km of London, sorted by distance
let closest3 = try AirportData.findNearbyAirports(latitude: 51.5074, longitude: -0.1278, radiusKm: 100, limit: 3)
```

#### `calculateDistance(_:_:)`
Calculates the great-circle distance between two airports using IATA or ICAO codes.

```swift
let distance = try AirportData.calculateDistance("LHR", "JFK")
// Returns distance in kilometers (approximately 5540)
```

#### `findNearestAirport(latitude:longitude:filter:)`
Finds the single nearest airport to given coordinates, optionally with the same filters as `findAirports`.
The distance is in kilometers, rounded to 2 decimals.

```swift
// Find nearest airport to coordinates
let nearest = try AirportData.findNearestAirport(latitude: 1.35019, longitude: 103.994003)

// Find nearest large airport with scheduled service
let nearestHub = try AirportData.findNearestAirport(
    latitude: 1.35019,
    longitude: 103.994003,
    filter: AirportFilter(type: "large_airport", hasScheduledService: true)
)
```

### Filtering Functions

#### `getAirportByCountryCode(_:)`
Finds all airports in a specific country.

```swift
let usAirports = try AirportData.getAirportByCountryCode("US")
// Returns all airports in the United States
```

#### `getAirportByContinent(_:)`
Finds all airports on a specific continent.

```swift
let asianAirports = try AirportData.getAirportByContinent("AS")
// Continent codes: AS, EU, NA, SA, AF, OC, AN
```

#### `getAirportsByType(_:limit:)`
Finds airports by their type.

```swift
let largeAirports = try AirportData.getAirportsByType("large_airport")
// Types: large_airport, medium_airport, small_airport, heliport, seaplane_base

// Use "airport" to match all airport types
let allAirports = try AirportData.getAirportsByType("airport")

// At most 5 results
let firstFive = try AirportData.getAirportsByType("large_airport", limit: 5)
```

#### `getAirportsByTimezone(_:)`
Finds all airports within a specific timezone.

```swift
let londonAirports = try AirportData.getAirportsByTimezone("Europe/London")
```

### Advanced Functions

#### `findAirports(_:)`
Finds airports matching multiple criteria.

```swift
// Find large airports in Great Britain with scheduled service
let airports = AirportData.findAirports(AirportFilter(
    countryCode: "GB",
    type: "large_airport",
    hasScheduledService: true
))

// Find airports with minimum runway length
let longRunwayAirports = AirportData.findAirports(AirportFilter(
    minRunwayFt: 10000
))

// City, metro code and FAA identifier filters
let nycAirports = AirportData.findAirports(AirportFilter(cityCode: "NYC"))

// Time zone; retired names such as "Europe/Kiev" work too
let kyivTime = AirportData.findAirports(AirportFilter(time: "Europe/Kyiv"))
```

#### `getAutocompleteSuggestions(_:)`
Provides up to 10 autocomplete suggestions, ranked like `search` (codes, partial ICAO codes,
cities, metro codes and names; major airports first). Queries shorter than 2 characters return `[]`.

```swift
let suggestions = AirportData.getAutocompleteSuggestions("Lon")
// LHR, LGW, STN, LTN, LCY, ...
```

#### `getAirportLinks(_:)`
Gets external links for an airport using IATA or ICAO code.

```swift
let links = try AirportData.getAirportLinks("SIN")
// Returns AirportLinks with website, wikipedia, flightradar24, radarbox, flightaware
```

### Time Zone & Local Time

These use the airport's IANA time zone, so they follow daylight saving time.
The examples below use this instant:

```swift
let july = ISO8601DateFormatter().date(from: "2026-07-01T12:00:00Z")!
```

#### `getUtcOffset(_:at:)`

```swift
let offset = try AirportData.getUtcOffset("JFK", at: july) // -4 (EDT); -5 in December
```

#### `getLocalTime(_:at:)`

```swift
let local = try AirportData.getLocalTime("LHR", at: july)
// local.iso == "2026-07-01T13:00:00+01:00", local.isDst == true
```

#### `formatAirportTime(_:at:locale:dateStyle:timeStyle:format:)`

```swift
try AirportData.formatAirportTime("NRT")                         // e.g. "Nov 10, 2026 at 9:00 AM"
try AirportData.formatAirportTime("CDG", locale: Locale(identifier: "fr_FR"), dateStyle: .none)
try AirportData.formatAirportTime("NRT", format: "HH:mm zzz")    // custom pattern
```

### Statistical & Analytical Functions

#### `getAirportStatsByCountry(_:)`
Gets comprehensive statistics about airports in a specific country.

```swift
let stats = try AirportData.getAirportStatsByCountry("US")
print(stats.total)                // Total airports
print(stats.byType)               // Count by type
print(stats.withScheduledService)  // Airports with scheduled service
print(stats.averageRunwayLength)   // Average runway length in feet
print(stats.averageElevation)      // Average elevation in feet
print(stats.timezones)             // All timezones
```

#### `getAirportStatsByContinent(_:)`
Gets comprehensive statistics about airports on a specific continent.

```swift
let stats = try AirportData.getAirportStatsByContinent("AS")
print(stats.byCountry)  // Count by country code
```

#### `getLargestAirportsByContinent(_:limit:sortBy:)`
Gets the largest airports on a continent by runway length or elevation. `limit` is 1 to 1000.

```swift
// Top 5 by runway length
let airports = try AirportData.getLargestAirportsByContinent("AS", limit: 5, sortBy: .runway)

// Top 10 by elevation
let highAltitude = try AirportData.getLargestAirportsByContinent("SA", limit: 10, sortBy: .elevation)
```

### Bulk Operations

#### `getMultipleAirports(_:)`
Fetches multiple airports by their IATA or ICAO codes in one call.

```swift
let airports = AirportData.getMultipleAirports(["SIN", "LHR", "JFK", "WSSS"])
// Returns [Airport?] — nil for codes not found
```

#### `calculateDistanceMatrix(_:)`
Calculates distances between all pairs of airports in a list.

```swift
let matrix = try AirportData.calculateDistanceMatrix(["SIN", "LHR", "JFK"])
// matrix.airports — info about each airport
// matrix.distances["SIN"]!["LHR"]! — distance in km
```

### Validation & Utilities

#### `validateIataCode(_:)`
Validates if an IATA code exists in the database.

```swift
AirportData.validateIataCode("SIN")  // true
AirportData.validateIataCode("XYZ")  // false
```

#### `validateIcaoCode(_:)`
Validates if an ICAO code exists in the database.

```swift
AirportData.validateIcaoCode("WSSS")  // true
AirportData.validateIcaoCode("XXXX")  // false
```

#### `getAirportCount(_:)`
Gets the count of airports matching the given filters.

```swift
let total = AirportData.getAirportCount()

let count = AirportData.getAirportCount(AirportFilter(
    countryCode: "US",
    type: "large_airport"
))
```

#### `isAirportOperational(_:)`
Checks if an airport has scheduled commercial service.

```swift
let operational = try AirportData.isAirportOperational("SIN")  // true
```

### LLM Tools

`airportTools` holds a JSON Schema definition for each function, the same ones as in
[airport-data-js](https://github.com/aashishvanand/airport-data-js). Pass them to a model, then run its calls with `executeTool`,
which rejects unknown tools and checks the arguments against the schema first.

```swift
// Anthropic takes the schema as `input_schema`, OpenAI as `parameters`
let tools = AirportData.airportTools.map {
    ["name": $0.name, "description": $0.description, "input_schema": $0.parameters.anyValue] as [String: Any]
}

let result = try AirportData.executeTool(name: "search", arguments: ["query": "New York", "limit": 3])
result[0]?["iata"]  // "JFK"

// Or with JSON text in and out
let json = try AirportData.executeTool(name: "getAirportByIata", argumentsJSON: #"{"iataCode": "LHR"}"#)
```

## Error Handling

Methods that can fail throw `AirportDataError`: `.invalidInput` for malformed input, such as a 2-letter
IATA code, `.noDataFound` when nothing matches, and `.dataUnavailable` if the bundled dataset cannot be loaded.

The dataset loads on first use. Call `try AirportData.load()` to load it earlier, for example at launch. Functions
that do not throw, such as `findAirports`, find nothing if it cannot be loaded.

```swift
do {
    let airport = try AirportData.getAirportByIata("XYZ")
} catch let error as AirportDataError {
    print(error.localizedDescription)  // "No data found for IATA code: XYZ"
}
```

## Examples

### Find airports near a city

```swift
let parisAirports = try AirportData.findNearbyAirports(latitude: 48.8566, longitude: 2.3522, radiusKm: 100)
print("Found \(parisAirports.count) airports near Paris")
for result in parisAirports {
    print("\(result.airport.iata) - \(result.airport.airport) (\(Int(result.distance)) km)")
}
```

### Get flight distance

```swift
let distance = try AirportData.calculateDistance("SIN", "LHR")
print("Distance: \(Int(distance)) km")
```

### Build an airport search interface

```swift
let suggestions = AirportData.getAutocompleteSuggestions("New York") // JFK, EWR, LGA, ...
for airport in suggestions {
    print("\(airport.iata) - \(airport.airport)")
}
```

### Filter airports by multiple criteria

```swift
let asianHubs = AirportData.findAirports(AirportFilter(
    continent: "AS",
    type: "large_airport",
    hasScheduledService: true
))
```

### Get airport statistics

```swift
let usStats = try AirportData.getAirportStatsByCountry("US")
print("Total airports: \(usStats.total)")
print("Large airports: \(usStats.byType["large_airport"] ?? 0)")
print("Average runway length: \(Int(usStats.averageRunwayLength)) ft")
```

### Bulk operations

```swift
let airports = AirportData.getMultipleAirports(["SIN", "LHR", "JFK", "NRT"])
for airport in airports.compactMap({ $0 }) {
    print("\(airport.iata): \(airport.airport)")
}

let matrix = try AirportData.calculateDistanceMatrix(["SIN", "LHR", "JFK"])
print("SIN to LHR: \(Int(matrix.distances["SIN"]!["LHR"]!)) km")
print("LHR to JFK: \(Int(matrix.distances["LHR"]!["JFK"]!)) km")
```

### Validation utilities

```swift
let codes = ["SIN", "XYZ", "LHR"]
for code in codes {
    let isValid = AirportData.validateIataCode(code)
    print("\(code): \(isValid ? "Valid" : "Invalid")")
}
```

## Related Libraries

| Platform | Package |
|----------|---------|
| JavaScript | [airport-data-js](https://github.com/aashishvanand/airport-data-js) |
| Python | [airport-data-python](https://github.com/aashishvanand/airport-data-python) |
| Dart/Flutter | [airport-data-dart](https://github.com/aashishvanand/airport-data-dart) |
| Rust | [airport-data-rust](https://github.com/aashishvanand/airport-data-rust) |
| Go | [airport-data-go](https://github.com/aashishvanand/airport-data-go) |
| Kotlin | [airport-data-kotlin](https://github.com/aashishvanand/airport-data-kotlin) |

## Data Source

The dataset is maintained in [airport-data-js](https://github.com/aashishvanand/airport-data-js) and draws on
[OurAirports](https://ourairports.com/data/), whose data is in the public domain.

## License

This project is licensed under the Creative Commons Attribution 4.0 International (CC BY 4.0) - see the [LICENSE](LICENSE) file for details.

## Contributing

Contributions, issues, and feature requests are welcome! See the [Contributing Guide](CONTRIBUTING.md) for details on the development workflow, branch structure, and release process.
