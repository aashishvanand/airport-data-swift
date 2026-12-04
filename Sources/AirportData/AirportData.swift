import Foundation

/// A comprehensive library for retrieving airport information by IATA codes, ICAO codes,
/// and various other criteria.
///
/// All methods are synchronous and thread-safe. Data is lazily loaded on first access
/// and cached for subsequent calls.
///
/// ## Usage
/// ```swift
/// let airports = try AirportData.getAirportByIata("SIN")
/// let distance = try AirportData.calculateDistance("LHR", "JFK")
/// ```
public enum AirportData {

    private static var store: AirportDataStore { AirportDataStore.shared }

    // MARK: - Core Search Functions

    /// Finds airports by their 3-letter IATA code.
    /// - Parameter iataCode: The IATA code to search for (case-insensitive).
    /// - Returns: An array of airports matching the IATA code.
    /// - Throws: `AirportDataError.noDataFound` if no airports match.
    public static func getAirportByIata(_ iataCode: String) throws -> [Airport] {
        let code = iataCode.uppercased().trimmingCharacters(in: .whitespaces)
        guard let airports = store.iataIndex[code], !airports.isEmpty else {
            throw AirportDataError.noDataFound("No data found for IATA code: \(iataCode)")
        }
        return airports
    }

    /// Finds airports by their 4-character ICAO code.
    /// - Parameter icaoCode: The ICAO code to search for (case-insensitive).
    /// - Returns: An array of airports matching the ICAO code.
    /// - Throws: `AirportDataError.noDataFound` if no airports match.
    public static func getAirportByIcao(_ icaoCode: String) throws -> [Airport] {
        let code = icaoCode.uppercased().trimmingCharacters(in: .whitespaces)
        guard let airports = store.icaoIndex[code], !airports.isEmpty else {
            throw AirportDataError.noDataFound("No data found for ICAO code: \(icaoCode)")
        }
        return airports
    }

    /// Searches for airports by name. Partial, case- and accent-insensitive matching
    /// ("Zurich" matches "Zürich"). For city-aware, ranked results use ``search(_:options:)``.
    /// - Parameter query: The search query (at least 2 Latin letters or digits).
    /// - Returns: An array of airports whose names contain the query string.
    /// - Throws: `AirportDataError.invalidInput` if the query has fewer than 2 Latin letters or digits.
    public static func searchByName(_ query: String) throws -> [Airport] {
        let normalized = TextNormalizer.normalize(query)
        guard normalized.count >= 2 else {
            throw AirportDataError.invalidInput("Search query must contain at least 2 Latin letters or digits")
        }
        let index = store.searchIndex
        return index.airports.indices
            .filter { index.keys[$0].name.contains(normalized) }
            .map { index.airports[$0] }
    }

    /// Unified, ranked airport search across codes, cities and names.
    ///
    /// Ranking: exact IATA > exact ICAO > IATA city/metro code ("NYC", "LON") > exact city >
    /// city prefix > name prefix > name word prefix > substring > typo-tolerant match.
    /// Within each tier, large airports with scheduled service rank first. Matching is case-
    /// and accent-insensitive ("zurich" finds "Zürich"), an exact city match pulls in the rest
    /// of the metro area, and common former names are recognized ("Bombay", "Peking", "Roma").
    ///
    /// ```swift
    /// try AirportData.search("New York").map(\.airport.iata)  // ["JFK", "EWR", "LGA", ...]
    /// try AirportData.search("frankfrut").first?.airport.iata  // "FRA"
    /// try AirportData.search("paris", options: SearchOptions(limit: 3, scheduledOnly: true))
    /// ```
    /// - Parameters:
    ///   - query: Search text (at most 100 characters, with at least 2 Latin letters or digits).
    ///   - options: Limit and filters.
    /// - Returns: Ranked results, each with a score and match type.
    /// - Throws: `AirportDataError.invalidInput` if the query or options are invalid.
    public static func search(_ query: String, options: SearchOptions = SearchOptions()) throws -> [AirportSearchResult] {
        guard query.unicodeScalars.count <= 100 else {
            throw AirportDataError.invalidInput("Search query must not exceed 100 characters")
        }
        guard TextNormalizer.normalize(query).count >= 2 else {
            throw AirportDataError.invalidInput("Search query must contain at least 2 Latin letters or digits")
        }
        guard (1...100).contains(options.limit) else {
            throw AirportDataError.invalidInput("Invalid limit. Must be between 1 and 100")
        }
        if let types = options.types,
           types.isEmpty || types.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            throw AirportDataError.invalidInput("Invalid types. Expected a non-empty array of airport type strings")
        }
        var countryCode: String?
        if let cc = options.countryCode?.trimmingCharacters(in: .whitespaces) {
            guard cc.count == 2, cc.allSatisfy({ $0.isASCII && $0.isLetter }) else {
                throw AirportDataError.invalidInput("Invalid countryCode. Expected a 2-letter country code, e.g. \"GB\"")
            }
            countryCode = cc.uppercased()
        }
        let index = store.searchIndex
        return index.rank(query, options: options, countryCode: countryCode).map {
            AirportSearchResult(
                airport: index.airports[$0.index],
                score: ($0.score * 100).rounded() / 100,
                matchType: $0.matchType
            )
        }
    }

    /// Finds airports serving a city: a case- and accent-insensitive exact match on the city name,
    /// major scheduled-service airports first. Common former and alternative names are recognized
    /// ("Bombay", "Bangalore", "Peking", "Athens", "Roma").
    ///
    /// Some airports list the municipality they are in rather than the metro area they serve
    /// (EWR is "Newark"); use ``getAirportsByCityCode(_:)`` for metro areas.
    /// - Parameter city: City name (e.g. "London", "São Paulo", "sao paulo").
    /// - Returns: Matching airports (empty if none).
    /// - Throws: `AirportDataError.invalidInput` if the city is blank.
    public static func getAirportsByCity(_ city: String) throws -> [Airport] {
        let key = TextNormalizer.normalize(city)
        guard !key.isEmpty else {
            throw AirportDataError.invalidInput("City must be a non-empty string")
        }
        return store.searchIndex.airports(forCity: key)
    }

    /// Finds all airports sharing an IATA city/metro code ("NYC" -> JFK, EWR, LGA, ...;
    /// "LON" -> LHR, LGW, STN, ...), major airports first. Case-insensitive.
    /// - Parameter cityCode: 3-letter IATA city code.
    /// - Returns: Matching airports (empty if none).
    /// - Throws: `AirportDataError.invalidInput` if the code is not 3 letters.
    public static func getAirportsByCityCode(_ cityCode: String) throws -> [Airport] {
        let code = cityCode.trimmingCharacters(in: .whitespaces).uppercased()
        guard code.count == 3, code.allSatisfy({ $0.isASCII && $0.isUppercase }) else {
            throw AirportDataError.invalidInput("Invalid city code format. Please provide a 3-letter code, e.g. \"NYC\"")
        }
        return store.searchIndex.airports(forCityCode: code)
    }

    // MARK: - Geographic Functions

    /// Finds airports within a specified radius of given coordinates.
    /// - Parameters:
    ///   - latitude: Latitude of the reference point.
    ///   - longitude: Longitude of the reference point.
    ///   - radiusKm: Radius in kilometers.
    ///   - limit: Optional maximum number of results (the nearest ones).
    /// - Returns: An array of `AirportWithDistance` sorted by distance.
    public static func findNearbyAirports(
        latitude: Double,
        longitude: Double,
        radiusKm: Double,
        limit: Int? = nil
    ) -> [AirportWithDistance] {
        var results: [AirportWithDistance] = []
        for airport in store.airports {
            let dist = haversineDistance(
                lat1: latitude, lon1: longitude,
                lat2: airport.latitude, lon2: airport.longitude
            )
            if dist <= radiusKm {
                results.append(AirportWithDistance(airport: airport, distance: dist))
            }
        }
        let sorted = results.sorted { $0.distance < $1.distance }
        if let limit = limit { return Array(sorted.prefix(max(limit, 0))) }
        return sorted
    }

    /// Calculates the great-circle distance between two airports.
    /// - Parameters:
    ///   - code1: IATA or ICAO code of the first airport.
    ///   - code2: IATA or ICAO code of the second airport.
    /// - Returns: Distance in kilometers.
    /// - Throws: `AirportDataError.noDataFound` if either airport is not found.
    public static func calculateDistance(_ code1: String, _ code2: String) throws -> Double {
        let airport1 = try resolveAirport(code1)
        let airport2 = try resolveAirport(code2)
        return haversineDistance(
            lat1: airport1.latitude, lon1: airport1.longitude,
            lat2: airport2.latitude, lon2: airport2.longitude
        )
    }

    /// Finds the single nearest airport to given coordinates.
    /// - Parameters:
    ///   - latitude: Latitude of the reference point.
    ///   - longitude: Longitude of the reference point.
    ///   - filter: Optional filters to narrow the search.
    /// - Returns: The nearest airport with distance information, or `nil` if none match the filter.
    public static func findNearestAirport(
        latitude: Double,
        longitude: Double,
        filter: NearestAirportFilter? = nil
    ) -> AirportWithDistance? {
        var bestDistance = Double.greatestFiniteMagnitude
        var bestAirport: Airport?

        for airport in store.airports {
            if let f = filter {
                if let t = f.type, airport.type.lowercased() != t.lowercased() { continue }
                if let cc = f.countryCode, airport.countryCode.uppercased() != cc.uppercased() { continue }
                if let hs = f.hasScheduledService, airport.scheduledService != hs { continue }
            }
            let dist = haversineDistance(
                lat1: latitude, lon1: longitude,
                lat2: airport.latitude, lon2: airport.longitude
            )
            if dist < bestDistance {
                bestDistance = dist
                bestAirport = airport
            }
        }
        guard let found = bestAirport else { return nil }
        return AirportWithDistance(airport: found, distance: bestDistance)
    }

    // MARK: - Filtering Functions

    /// Finds all airports in a specific country.
    /// - Parameter countryCode: 2-letter ISO country code (case-insensitive).
    /// - Returns: An array of airports in the country.
    /// - Throws: `AirportDataError.noDataFound` if no airports found.
    public static func getAirportByCountryCode(_ countryCode: String) throws -> [Airport] {
        let code = countryCode.uppercased().trimmingCharacters(in: .whitespaces)
        let results = store.airports.filter { $0.countryCode.uppercased() == code }
        guard !results.isEmpty else {
            throw AirportDataError.noDataFound("No data found for country code: \(countryCode)")
        }
        return results
    }

    /// Finds all airports on a specific continent.
    /// - Parameter continentCode: 2-letter continent code (AS, EU, NA, SA, AF, OC, AN).
    /// - Returns: An array of airports on the continent.
    /// - Throws: `AirportDataError.noDataFound` if no airports found.
    public static func getAirportByContinent(_ continentCode: String) throws -> [Airport] {
        let code = continentCode.uppercased().trimmingCharacters(in: .whitespaces)
        let results = store.airports.filter { $0.continent.uppercased() == code }
        guard !results.isEmpty else {
            throw AirportDataError.noDataFound("No data found for continent code: \(continentCode)")
        }
        return results
    }

    /// Finds airports by their type.
    /// - Parameter type: Airport type (large_airport, medium_airport, small_airport, heliport, seaplane_base).
    ///   Use "airport" to match all airport types (large, medium, small).
    /// - Parameter limit: Optional maximum number of results.
    /// - Returns: An array of matching airports.
    public static func getAirportsByType(_ type: String, limit: Int? = nil) -> [Airport] {
        let lowered = type.lowercased().trimmingCharacters(in: .whitespaces)
        let matches: (Airport) -> Bool = lowered == "airport"
            ? { $0.type.lowercased().contains("airport") }
            : { $0.type.lowercased() == lowered }
        guard let limit = limit else { return store.airports.filter(matches) }
        var results: [Airport] = []
        for airport in store.airports where results.count < limit && matches(airport) {
            results.append(airport)
        }
        return results
    }

    /// Finds all airports within a specific timezone.
    /// - Parameter timezone: Timezone identifier (e.g. "Europe/London"). A retired spelling
    ///   finds the airports under its current name: "Europe/Kiev" finds those in "Europe/Kyiv".
    /// - Returns: An array of airports in the timezone.
    /// - Throws: `AirportDataError.noDataFound` if no airports found.
    public static func getAirportsByTimezone(_ timezone: String) throws -> [Airport] {
        let key = tzKey(timezone.trimmingCharacters(in: .whitespaces))
        let results = store.airports.filter { tzKey($0.time) == key }
        guard !results.isEmpty else {
            throw AirportDataError.noDataFound("No data found for timezone: \(timezone)")
        }
        return results
    }

    // MARK: - Advanced Functions

    /// Finds airports matching multiple criteria.
    /// - Parameter filter: An `AirportFilter` with the criteria to match.
    /// - Returns: An array of matching airports.
    public static func findAirports(_ filter: AirportFilter) -> [Airport] {
        return store.airports.filter { airport in
            if let cc = filter.countryCode {
                guard airport.countryCode.uppercased() == cc.trimmingCharacters(in: .whitespaces).uppercased() else { return false }
            }
            if let cont = filter.continent {
                guard airport.continent.uppercased() == cont.trimmingCharacters(in: .whitespaces).uppercased() else { return false }
            }
            if let city = filter.city {
                guard airport.city == city else { return false }
            }
            if let code = filter.cityCode {
                guard airport.cityCode == code.trimmingCharacters(in: .whitespaces).uppercased() else { return false }
            }
            if let code = filter.faaCode {
                guard airport.faaCode == code.trimmingCharacters(in: .whitespaces).uppercased() else { return false }
            }
            if let t = filter.type {
                let loweredFilter = t.lowercased()
                let loweredType = airport.type.lowercased()
                if loweredFilter == "airport" {
                    guard loweredType.contains("airport") else { return false }
                } else {
                    guard loweredType == loweredFilter else { return false }
                }
            }
            if let hs = filter.hasScheduledService {
                guard airport.scheduledService == hs else { return false }
            }
            if let minRunway = filter.minRunwayFt {
                guard let runway = airport.runwayLength, runway >= minRunway else { return false }
            }
            return true
        }
    }

    /// Provides up to 10 autocomplete suggestions, ranked like ``search(_:options:)`` without typo
    /// tolerance: IATA/ICAO codes (including partial ICAO codes), cities, metro codes and names,
    /// major airports first.
    /// - Parameter query: The search query (2-100 characters; anything else returns `[]`).
    /// - Returns: Up to 10 matching airports.
    public static func getAutocompleteSuggestions(_ query: String) -> [Airport] {
        let length = query.unicodeScalars.count
        guard length >= 2 && length <= 100 else { return [] }
        let index = store.searchIndex
        return index.rank(query, options: SearchOptions(limit: 10, fuzzy: false), countryCode: nil)
            .map { index.airports[$0.index] }
    }

    /// Gets external links for an airport.
    /// - Parameter code: IATA or ICAO code.
    /// - Returns: An `AirportLinks` struct with available external links.
    /// - Throws: `AirportDataError.noDataFound` if the airport is not found.
    public static func getAirportLinks(_ code: String) throws -> AirportLinks {
        let airport = try resolveAirport(code)
        return AirportLinks(
            website: airport.website.isEmpty ? nil : airport.website,
            wikipedia: airport.wikipedia.isEmpty ? nil : airport.wikipedia,
            flightradar24: airport.flightradar24Url.isEmpty ? nil : airport.flightradar24Url,
            radarbox: airport.radarboxUrl.isEmpty ? nil : airport.radarboxUrl,
            flightaware: airport.flightawareUrl.isEmpty ? nil : airport.flightawareUrl
        )
    }

    // MARK: - Statistical & Analytical Functions

    /// Gets comprehensive statistics about airports in a specific country.
    /// - Parameter countryCode: 2-letter ISO country code.
    /// - Returns: An `AirportCountryStats` with comprehensive statistics.
    /// - Throws: `AirportDataError.noDataFound` if no airports found for the country.
    public static func getAirportStatsByCountry(_ countryCode: String) throws -> AirportCountryStats {
        let airports = try getAirportByCountryCode(countryCode)
        return buildCountryStats(airports)
    }

    /// Gets comprehensive statistics about airports on a specific continent.
    /// - Parameter continentCode: 2-letter continent code.
    /// - Returns: An `AirportContinentStats` with comprehensive statistics.
    /// - Throws: `AirportDataError.noDataFound` if no airports found for the continent.
    public static func getAirportStatsByContinent(_ continentCode: String) throws -> AirportContinentStats {
        let airports = try getAirportByContinent(continentCode)
        return buildContinentStats(airports)
    }

    /// Gets the largest airports on a continent by runway length or elevation.
    /// - Parameters:
    ///   - continentCode: 2-letter continent code.
    ///   - limit: Maximum number of results (default 10).
    ///   - sortBy: Sort criterion - "runway" (default) or "elevation".
    /// - Returns: An array of airports sorted by the specified criterion.
    /// - Throws: `AirportDataError.noDataFound` if no airports found.
    public static func getLargestAirportsByContinent(
        _ continentCode: String,
        limit: Int = 10,
        sortBy: String = "runway"
    ) throws -> [Airport] {
        let airports = try getAirportByContinent(continentCode)

        let sorted: [Airport]
        if sortBy.lowercased() == "elevation" {
            sorted = airports.sorted { ($0.elevationFt ?? 0) > ($1.elevationFt ?? 0) }
        } else {
            sorted = airports.sorted { ($0.runwayLength ?? 0) > ($1.runwayLength ?? 0) }
        }

        return Array(sorted.prefix(limit))
    }

    // MARK: - Bulk Operations

    /// Fetches multiple airports by their IATA or ICAO codes in one call.
    /// - Parameter codes: An array of IATA or ICAO codes.
    /// - Returns: An array of `Airport?` in the same order as the input codes.
    ///   Returns `nil` for codes that are not found.
    public static func getMultipleAirports(_ codes: [String]) -> [Airport?] {
        return codes.map { code in
            let upper = code.uppercased().trimmingCharacters(in: .whitespaces)
            if let airports = store.iataIndex[upper], let first = airports.first {
                return first
            }
            if let airports = store.icaoIndex[upper], let first = airports.first {
                return first
            }
            return nil
        }
    }

    /// Calculates distances between all pairs of airports in a list.
    /// - Parameter codes: An array of IATA or ICAO codes (minimum 2).
    /// - Returns: A `DistanceMatrix` with airport info and pairwise distances.
    /// - Throws: `AirportDataError.invalidInput` if fewer than 2 codes are provided.
    ///   `AirportDataError.noDataFound` if any code is not found.
    public static func calculateDistanceMatrix(_ codes: [String]) throws -> DistanceMatrix {
        guard codes.count >= 2 else {
            throw AirportDataError.invalidInput("At least 2 airport codes are required for distance matrix")
        }

        var resolvedAirports: [(code: String, airport: Airport)] = []
        for code in codes {
            let airport = try resolveAirport(code)
            resolvedAirports.append((code: code.uppercased(), airport: airport))
        }

        let airportInfos = resolvedAirports.map { item in
            DistanceMatrix.AirportInfo(
                code: item.code,
                name: item.airport.airport,
                iata: item.airport.iata,
                icao: item.airport.icao
            )
        }

        var distances = [String: [String: Double]]()
        for i in 0..<resolvedAirports.count {
            let codeI = resolvedAirports[i].code
            var row = [String: Double]()
            for j in 0..<resolvedAirports.count {
                let codeJ = resolvedAirports[j].code
                if i == j {
                    row[codeJ] = 0
                } else {
                    let dist = haversineDistance(
                        lat1: resolvedAirports[i].airport.latitude,
                        lon1: resolvedAirports[i].airport.longitude,
                        lat2: resolvedAirports[j].airport.latitude,
                        lon2: resolvedAirports[j].airport.longitude
                    )
                    row[codeJ] = round(dist)
                }
            }
            distances[codeI] = row
        }

        return DistanceMatrix(airports: airportInfos, distances: distances)
    }

    // MARK: - Validation & Utilities

    /// Validates if an IATA code exists in the database.
    /// - Parameter code: The IATA code to validate.
    /// - Returns: `true` if the code is 3 letters (any case) and exists in the database.
    public static func validateIataCode(_ code: String) -> Bool {
        let normalized = code.trimmingCharacters(in: .whitespaces).uppercased()
        guard normalized.count == 3,
              normalized.allSatisfy({ $0.isUppercase && $0.isASCII }) else {
            return false
        }
        return store.iataIndex[normalized] != nil
    }

    /// Validates if an ICAO code exists in the database.
    /// - Parameter code: The ICAO code to validate.
    /// - Returns: `true` if the code is 4 letters or digits (any case) and exists in the database.
    public static func validateIcaoCode(_ code: String) -> Bool {
        let normalized = code.trimmingCharacters(in: .whitespaces).uppercased()
        guard normalized.count == 4,
              normalized.allSatisfy({ ($0.isUppercase || $0.isNumber) && $0.isASCII }) else {
            return false
        }
        return store.icaoIndex[normalized] != nil
    }

    /// Gets the count of airports matching the given filters without fetching all data.
    /// - Parameter filter: Optional `AirportFilter`. If `nil`, returns total count.
    /// - Returns: The number of matching airports.
    public static func getAirportCount(_ filter: AirportFilter? = nil) -> Int {
        guard let f = filter else {
            return store.airports.count
        }
        return findAirports(f).count
    }

    /// Checks if an airport has scheduled commercial service.
    /// - Parameter code: IATA or ICAO code.
    /// - Returns: `true` if the airport has scheduled service.
    /// - Throws: `AirportDataError.noDataFound` if the airport is not found.
    public static func isAirportOperational(_ code: String) throws -> Bool {
        let airport = try resolveAirport(code)
        return airport.scheduledService
    }

    // MARK: - Time Zone & Local Time

    /// The airport's stored zone name and a `TimeZone` for it.
    private static func namedTimeZone(forAirport code: String) throws -> (name: String, zone: TimeZone) {
        let airport = try resolveAirport(code)
        for name in zoneCandidates(airport.time) {
            if let zone = TimeZone(identifier: name) { return (airport.time, zone) }
        }
        throw AirportDataError.invalidInput("Unknown time zone '\(airport.time)' for airport \(code)")
    }

    private static func timeZone(forAirport code: String) throws -> TimeZone {
        try namedTimeZone(forAirport: code).zone
    }

    /// Whether `date` is shifted from its zone's standard offset.
    ///
    /// The standard offset is the lower of the January/July offsets, which works in both
    /// hemispheres and counts a temporary backward shift (Morocco's Ramadan change, a
    /// negative DST) as DST.
    ///
    /// A permanent change of the standard offset is not DST. When the new offset holds from
    /// the instant through all of the next year (checked on the 1st and 15th of each
    /// remaining month, which a temporary shift such as Morocco's Ramadan change fails): a
    /// backward change is the new standard (Moscow, October 2014; Morocco, October 2026); a
    /// forward one asks the zone's DST flag, which tells a DST period later made permanent
    /// (Turkey, summer 2016) from a new standard (Turkey after September 2016). The flag is
    /// only read for forward shifts because zones with negative DST set it differently
    /// depending on how the tz database was compiled.
    /// Same rule as airport-data-js and airport-data-python.
    private static func isDaylightSaving(_ zone: TimeZone, at date: Date, year: Int, offset: Int) -> Bool {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func offsetAt(_ y: Int, _ month: Int, _ day: Int = 1) -> Int? {
            utc.date(from: DateComponents(year: y, month: month, day: day)).map { zone.secondsFromGMT(for: $0) }
        }
        guard let jan = offsetAt(year, 1), let jul = offsetAt(year, 7) else { return false }
        let standard = min(jan, jul)
        if offset == standard { return false }
        if year < 9999, offsetAt(year + 1, 1) == offset, offsetAt(year + 1, 7) == offset {
            let holds = (1...12).allSatisfy { month in
                [1, 15].allSatisfy { day in
                    guard let d = utc.date(from: DateComponents(year: year, month: month, day: day)), d > date else { return true }
                    return zone.secondsFromGMT(for: d) == offset
                }
            }
            if holds { return offset > standard && zone.isDaylightSavingTime(for: date) }
        }
        return true
    }

    /// Gets an airport's real UTC offset at a given moment, accounting for daylight saving time.
    /// Prefer this over ``Airport/utc``, which is a July snapshot.
    ///
    /// ```swift
    /// try AirportData.getUtcOffset("JFK", at: july)     // -4 (EDT)
    /// try AirportData.getUtcOffset("JFK", at: december) // -5 (EST)
    /// ```
    /// - Parameters:
    ///   - code: IATA or ICAO code.
    ///   - date: The instant to evaluate (default: now).
    /// - Returns: Offset in hours (e.g. -5, 5.5).
    /// - Throws: `AirportDataError.noDataFound` if the airport is not found.
    public static func getUtcOffset(_ code: String, at date: Date = Date()) throws -> Double {
        let zone = try timeZone(forAirport: code)
        return Double(zone.secondsFromGMT(for: date)) / 3600
    }

    /// Gets the local date and time at an airport, accounting for daylight saving time.
    /// - Parameters:
    ///   - code: IATA or ICAO code.
    ///   - date: The instant to convert (default: now).
    /// - Returns: Local time details.
    /// - Throws: `AirportDataError.noDataFound` if the airport is not found.
    public static func getLocalTime(_ code: String, at date: Date = Date()) throws -> AirportLocalTime {
        let (zoneName, zone) = try namedTimeZone(forAirport: code)
        let offset = zone.secondsFromGMT(for: date)

        // Wall-clock time from the same offset, read in UTC. Calendar(timeZone: zone) can use
        // different tz data than secondsFromGMT (Swift 5.10 on Linux pairs an old bundled ICU
        // with the system zoneinfo), which made the time and the offset disagree for Nuuk.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: date.addingTimeInterval(TimeInterval(offset))
        )

        let minutes = abs(offset) / 60
        let offsetString = String(format: "%@%02d:%02d", offset < 0 ? "-" : "+", minutes / 60, minutes % 60)
        let dateString = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        let timeString = String(format: "%02d:%02d:%02d", parts.hour!, parts.minute!, parts.second!)
        return AirportLocalTime(
            timeZone: zoneName,
            iso: "\(dateString)T\(timeString)\(offsetString)",
            date: dateString,
            time: timeString,
            utcOffset: Double(offset) / 3600,
            utcOffsetString: offsetString,
            isDst: isDaylightSaving(zone, at: date, year: parts.year!, offset: offset)
        )
    }

    /// Formats an instant in an airport's local time with `DateFormatter`.
    ///
    /// With no `format`, uses `dateStyle` and `timeStyle` (default medium date and short time,
    /// e.g. "Nov 10, 2026 at 9:00 AM" in en_US). With a `format` (a `DateFormatter` pattern such
    /// as "HH:mm zzz"), the styles are ignored.
    /// - Parameters:
    ///   - code: IATA or ICAO code.
    ///   - date: The instant to format (default: now).
    ///   - locale: Locale for names and localized styles (default: en_US).
    /// - Throws: `AirportDataError.noDataFound` if the airport is not found.
    public static func formatAirportTime(
        _ code: String,
        at date: Date = Date(),
        locale: Locale = Locale(identifier: "en_US"),
        dateStyle: DateFormatter.Style = .medium,
        timeStyle: DateFormatter.Style = .short,
        format: String? = nil
    ) throws -> String {
        let formatter = DateFormatter()
        formatter.timeZone = try timeZone(forAirport: code)
        formatter.locale = locale
        if let format = format {
            formatter.dateFormat = format
        } else {
            formatter.dateStyle = dateStyle
            formatter.timeStyle = timeStyle
        }
        return formatter.string(from: date)
    }

    // MARK: - Internal Helpers

    /// Resolves an airport by IATA or ICAO code.
    private static func resolveAirport(_ code: String) throws -> Airport {
        let upper = code.uppercased().trimmingCharacters(in: .whitespaces)
        if let airports = store.iataIndex[upper], let first = airports.first {
            return first
        }
        if let airports = store.icaoIndex[upper], let first = airports.first {
            return first
        }
        throw AirportDataError.noDataFound("No data found for airport code: \(code)")
    }

    /// Calculates the great-circle distance between two points using the Haversine formula.
    /// - Returns: Distance in kilometers.
    private static func haversineDistance(
        lat1: Double, lon1: Double,
        lat2: Double, lon2: Double
    ) -> Double {
        let earthRadiusKm = 6371.0
        let dLat = degreesToRadians(lat2 - lat1)
        let dLon = degreesToRadians(lon2 - lon1)

        let a = sin(dLat / 2) * sin(dLat / 2) +
                cos(degreesToRadians(lat1)) * cos(degreesToRadians(lat2)) *
                sin(dLon / 2) * sin(dLon / 2)
        let c = 2 * atan2(sqrt(a), sqrt(1 - a))

        return earthRadiusKm * c
    }

    private static func degreesToRadians(_ degrees: Double) -> Double {
        return degrees * .pi / 180.0
    }

    private static func buildCountryStats(_ airports: [Airport]) -> AirportCountryStats {
        var byType = [String: Int]()
        var scheduledCount = 0
        var runwaySum = 0.0
        var runwayCount = 0
        var elevSum = 0.0
        var elevCount = 0
        var timezoneSet = Set<String>()

        for airport in airports {
            byType[airport.type, default: 0] += 1
            if airport.scheduledService { scheduledCount += 1 }
            if let rl = airport.runwayLength {
                runwaySum += Double(rl)
                runwayCount += 1
            }
            if let el = airport.elevationFt {
                elevSum += Double(el)
                elevCount += 1
            }
            if !airport.time.isEmpty {
                timezoneSet.insert(airport.time)
            }
        }

        return AirportCountryStats(
            total: airports.count,
            byType: byType,
            withScheduledService: scheduledCount,
            averageRunwayLength: runwayCount > 0 ? runwaySum / Double(runwayCount) : 0,
            averageElevation: elevCount > 0 ? elevSum / Double(elevCount) : 0,
            timezones: timezoneSet.sorted()
        )
    }

    private static func buildContinentStats(_ airports: [Airport]) -> AirportContinentStats {
        var byType = [String: Int]()
        var byCountry = [String: Int]()
        var scheduledCount = 0
        var runwaySum = 0.0
        var runwayCount = 0
        var elevSum = 0.0
        var elevCount = 0
        var timezoneSet = Set<String>()

        for airport in airports {
            byType[airport.type, default: 0] += 1
            byCountry[airport.countryCode, default: 0] += 1
            if airport.scheduledService { scheduledCount += 1 }
            if let rl = airport.runwayLength {
                runwaySum += Double(rl)
                runwayCount += 1
            }
            if let el = airport.elevationFt {
                elevSum += Double(el)
                elevCount += 1
            }
            if !airport.time.isEmpty {
                timezoneSet.insert(airport.time)
            }
        }

        return AirportContinentStats(
            total: airports.count,
            byType: byType,
            byCountry: byCountry,
            withScheduledService: scheduledCount,
            averageRunwayLength: runwayCount > 0 ? runwaySum / Double(runwayCount) : 0,
            averageElevation: elevCount > 0 ? elevSum / Double(elevCount) : 0,
            timezones: timezoneSet.sorted()
        )
    }
}
