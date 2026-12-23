# ``AirportData``

Look up, search and compare more than 18,000 airports, offline.

## Overview

Every function is a static method of the ``AirportData/AirportData`` enum. The dataset ships with the
package, loads on first use and stays in memory. All functions can be called from any thread.

```swift
import AirportData

let singapore = try AirportData.getAirportByIata("SIN")
let newYork = try AirportData.search("New York", options: SearchOptions(limit: 3))
let distance = try AirportData.calculateDistance("LHR", "JFK")  // kilometers
```

## Topics

### Essentials

- ``AirportData/AirportData``
- ``Airport``
- ``AirportType``
- ``AirportDataError``

### Searching and filtering

- ``SearchOptions``
- ``AirportSearchResult``
- ``SearchMatchType``
- ``AirportFilter``

### Results

- ``AirportWithDistance``
- ``DistanceMatrix``
- ``AirportLinks``
- ``AirportLocalTime``
- ``AirportCountryStats``
- ``AirportContinentStats``
- ``AirportSortKey``

### LLM tools

- ``AirportTool``
- ``JSONValue``
