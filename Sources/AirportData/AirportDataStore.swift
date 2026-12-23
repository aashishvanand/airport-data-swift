import Foundation

/// Lookup tables over the dataset. Values are row numbers in ascending order.
struct AirportIndexes {
    let byCountry: [String: [Int]]
    let byContinent: [String: [Int]]
    let byType: [String: [Int]]
    /// Keyed by the current zone name, see `tzKey(_:)`.
    let byZone: [String: [Int]]
    /// Every row, ordered by latitude.
    let latitudeOrder: [Int]
    /// The latitudes of `latitudeOrder`, for binary search.
    let latitudes: [Double]

    init(_ airports: [Airport]) {
        byCountry = Dictionary(grouping: airports.indices) { airports[$0].countryCode }
        byContinent = Dictionary(grouping: airports.indices) { airports[$0].continent }
        byType = Dictionary(grouping: airports.indices) { airports[$0].type }
        byZone = Dictionary(grouping: airports.indices) { tzKey(airports[$0].time) }
        latitudeOrder = airports.indices.sorted {
            let (a, b) = (airports[$0].latitude, airports[$1].latitude)
            return a != b ? a < b : $0 < $1
        }
        latitudes = latitudeOrder.map { airports[$0].latitude }
    }

    /// Position in `latitudeOrder` of the first airport at or north of `latitude`.
    func firstPosition(atOrAbove latitude: Double) -> Int {
        var low = 0
        var high = latitudes.count
        while low < high {
            let mid = (low + high) / 2
            if latitudes[mid] < latitude { low = mid + 1 } else { high = mid }
        }
        return low
    }
}

/// Internal data store that lazily loads and caches airport data with indexed lookups.
final class AirportDataStore: @unchecked Sendable {
    static let shared = AirportDataStore { try loadAirports() }

    private struct Loaded {
        let airports: [Airport]
        let byIata: [String: [Airport]]
        let byIcao: [String: [Airport]]
    }

    private let source: () throws -> [Airport]
    /// The outcome is kept either way: a missing resource does not come back.
    private var _loaded: Result<Loaded, AirportDataError>?
    private var _indexes: AirportIndexes?
    private var _searchIndex: SearchIndex?
    private var _largest: [String: [Airport]] = [:]
    /// Recursive, because building one cache reads another.
    private let lock = NSRecursiveLock()

    /// - Parameter source: Reads the airports, once, on first use.
    init(source: @escaping () throws -> [Airport]) {
        self.source = source
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private var loaded: Result<Loaded, AirportDataError> {
        locked {
            if let cached = _loaded { return cached }
            let result: Result<Loaded, AirportDataError>
            do {
                let airports = try source()
                result = .success(
                    Loaded(
                        airports: airports,
                        byIata: Dictionary(grouping: airports.filter { !$0.iata.isEmpty }) { $0.iata },
                        byIcao: Dictionary(grouping: airports.filter { !$0.icao.isEmpty }) { $0.icao }
                    ))
            } catch {
                result = .failure(.dataUnavailable("The airport dataset could not be loaded: \(error)"))
            }
            _loaded = result
            return result
        }
    }

    /// Loads the dataset if needed, and throws if it cannot be loaded.
    func load() throws {
        _ = try loaded.get()
    }

    /// All airports in the database (none if it could not be loaded, see `load()`).
    var airports: [Airport] { (try? loaded.get())?.airports ?? [] }

    /// Index of airports by uppercase IATA code.
    var iataIndex: [String: [Airport]] { (try? loaded.get())?.byIata ?? [:] }

    /// Index of airports by uppercase ICAO code.
    var icaoIndex: [String: [Airport]] { (try? loaded.get())?.byIcao ?? [:] }

    /// Country, continent, type, time zone and latitude indexes (built on first use).
    var indexes: AirportIndexes {
        locked {
            if let cached = _indexes { return cached }
            let built = AirportIndexes(airports)
            _indexes = built
            return built
        }
    }

    /// Search keys, importance scores and city indexes (built on first use).
    var searchIndex: SearchIndex {
        locked {
            if let cached = _searchIndex { return cached }
            let built = SearchIndex(airports: airports)
            _searchIndex = built
            return built
        }
    }

    /// A continent's airports, largest first (sorted once per continent and key).
    func largestAirports(onContinent continent: String, by key: AirportSortKey) -> [Airport] {
        locked {
            let cacheKey = "\(continent):\(key.rawValue)"
            if let cached = _largest[cacheKey] { return cached }
            let all = airports
            func value(_ i: Int) -> Int {
                (key == .elevation ? all[i].elevationFt : all[i].runwayLength) ?? 0
            }
            let sorted = (indexes.byContinent[continent] ?? [])
                .sorted { value($0) != value($1) ? value($0) > value($1) : $0 < $1 }
                .map { all[$0] }
            // Only known continents are cached, so bad input cannot grow the cache.
            if !sorted.isEmpty { _largest[cacheKey] = sorted }
            return sorted
        }
    }

    // MARK: - Loading

    struct LoadError: Error, CustomStringConvertible {
        let description: String
    }

    private static func loadAirports() throws -> [Airport] {
        guard let url = Bundle.module.url(forResource: "airports", withExtension: "json") else {
            throw LoadError(description: "airports.json is not in the resource bundle")
        }
        return try decodeAirports(Data(contentsOf: url))
    }

    /// Decodes the column-by-column format written by scripts/generate_resource.py.
    static func decodeAirports(_ data: Data) throws -> [Airport] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            root["format"] as? Int == 2, let count = root["count"] as? Int
        else {
            throw LoadError(description: "unknown dataset format")
        }

        func column<T>(_ key: String, of type: T.Type = T.self) throws -> [T] {
            guard let values = root[key] as? [T], values.count == count else {
                throw LoadError(description: "column \(key) is missing or malformed")
            }
            return values
        }
        func numbers(_ key: String) throws -> [Double] {
            try column(key, of: NSNumber.self).map(\.doubleValue)
        }
        func optionalInts(_ key: String) throws -> [Int?] {
            try column(key, of: Any.self).map { ($0 as? NSNumber)?.intValue }
        }
        func indexed(_ key: String) throws -> [String] {
            guard let packed = root[key] as? [String: Any],
                let values = packed["values"] as? [String],
                let rows = packed["rows"] as? [Int], rows.count == count,
                rows.allSatisfy(values.indices.contains)
            else {
                throw LoadError(description: "column \(key) is missing or malformed")
            }
            return rows.map { values[$0] }
        }
        func sparse(_ key: String) throws -> [Int: String] {
            guard let rows = root[key] as? [String: String] else {
                throw LoadError(description: "column \(key) is missing or malformed")
            }
            var values: [Int: String] = [:]
            for (text, value) in rows {
                guard let row = Int(text), (0..<count).contains(row), values.updateValue(value, forKey: row) == nil
                else {
                    throw LoadError(description: "column \(key) has an invalid or repeated row \(text)")
                }
            }
            return values
        }

        let iata: [String] = try column("iata")
        let icao: [String] = try column("icao")
        let name: [String] = try column("airport")
        let city: [String] = try column("city")
        let cityCode: [String] = try column("city_code")
        let website: [String] = try column("website")
        let wikipedia: [String] = try column("wikipedia")
        let time = try indexed("time")
        let countryCode = try indexed("country_code")
        let continent = try indexed("continent")
        let type = try indexed("type")
        let utc = try numbers("utc")
        let latitude = try numbers("latitude")
        let longitude = try numbers("longitude")
        let scheduled = try numbers("scheduled_service")
        let elevation = try optionalInts("elevation_ft")
        let runway = try optionalInts("runway_length")
        let faaCode = try sparse("faa_code")
        let flightradar24 = try sparse("flightradar24_url")
        let radarbox = try sparse("radarbox_url")
        let flightaware = try sparse("flightaware_url")

        func link(_ base: String, _ code: String) -> String { code.isEmpty ? "" : base + code }

        return (0..<count).map { i in
            Airport(
                iata: iata[i],
                icao: icao[i],
                time: time[i],
                utc: utc[i],
                countryCode: countryCode[i],
                continent: continent[i],
                airport: name[i],
                latitude: latitude[i],
                longitude: longitude[i],
                elevationFt: elevation[i],
                type: type[i],
                scheduledService: scheduled[i] == 1,
                wikipedia: wikipedia[i].hasPrefix("~")
                    ? "https://en.wikipedia.org/wiki/" + wikipedia[i].dropFirst() : wikipedia[i],
                website: website[i],
                runwayLength: runway[i],
                flightradar24Url: flightradar24[i] ?? link("https://www.flightradar24.com/airport/", iata[i]),
                radarboxUrl: radarbox[i] ?? link("https://www.radarbox.com/airport/", icao[i]),
                flightawareUrl: flightaware[i] ?? link("https://www.flightaware.com/live/airport/", icao[i]),
                faaCode: faaCode[i] ?? "",
                city: city[i],
                cityCode: cityCode[i]
            )
        }
    }
}
