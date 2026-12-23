import Foundation

/// External links for an airport.
public struct AirportLinks: Equatable, Sendable {
    public let website: String?
    public let wikipedia: String?
    public let flightradar24: String?
    public let radarbox: String?
    public let flightaware: String?
}

/// Statistics about airports in a country.
public struct AirportCountryStats: Equatable, Sendable {
    public let total: Int
    public let byType: [String: Int]
    public let withScheduledService: Int
    /// Average runway length in feet, rounded to a whole number.
    public let averageRunwayLength: Double
    /// Average elevation in feet, rounded to a whole number.
    public let averageElevation: Double
    public let timezones: [String]
}

/// Statistics about airports on a continent.
public struct AirportContinentStats: Equatable, Sendable {
    public let total: Int
    public let byType: [String: Int]
    public let byCountry: [String: Int]
    public let withScheduledService: Int
    /// Average runway length in feet, rounded to a whole number.
    public let averageRunwayLength: Double
    /// Average elevation in feet, rounded to a whole number.
    public let averageElevation: Double
    public let timezones: [String]
}

/// Distance matrix result between multiple airports.
public struct DistanceMatrix: Equatable, Sendable {
    /// Information about each airport in the matrix.
    public struct AirportInfo: Equatable, Sendable {
        public let code: String
        public let name: String
        public let iata: String
        public let icao: String
    }

    public let airports: [AirportInfo]
    public let distances: [String: [String: Double]]
}

/// The kinds of airport in the dataset (see ``Airport/airportType``).
public enum AirportType: String, CaseIterable, Codable, Sendable {
    case largeAirport = "large_airport"
    case mediumAirport = "medium_airport"
    case smallAirport = "small_airport"
    case heliport
    case seaplaneBase = "seaplane_base"
    case closed
}

/// How `getLargestAirportsByContinent` ranks airports.
public enum AirportSortKey: String, CaseIterable, Codable, Sendable {
    case runway
    case elevation
}

/// Filters for ``AirportData/findAirports(_:)``, ``AirportData/getAirportCount(_:)`` and
/// ``AirportData/findNearestAirport(latitude:longitude:filter:)``. Criteria are combined with AND.
/// Codes and types are case-insensitive and may be padded.
public struct AirportFilter: Equatable, Sendable {
    public var countryCode: String?
    public var continent: String?
    /// Airport type, e.g. "large_airport", or "airport" for all airport sizes.
    public var type: String?
    public var hasScheduledService: Bool?
    public var minRunwayFt: Int?
    /// Exact city name (use ``AirportData/getAirportsByCity(_:)`` for a case/accent-insensitive match).
    public var city: String?
    /// IATA city/metro code (e.g. "NYC").
    public var cityCode: String?
    /// FAA location identifier (e.g. "80F").
    public var faaCode: String?
    /// IANA time zone. A retired spelling finds the current name: "Europe/Kiev" matches "Europe/Kyiv".
    public var time: String?
    public var iata: String?
    public var icao: String?
    /// Exact airport name.
    public var airport: String?
    /// The stored UTC offset, a July snapshot that ignores daylight saving time.
    public var utc: Double?
    /// Exact latitude.
    public var latitude: Double?
    /// Exact longitude.
    public var longitude: Double?
    /// Exact elevation in feet.
    public var elevationFt: Int?
    /// Exact runway length in feet (see ``minRunwayFt`` for a minimum).
    public var runwayLength: Int?
    /// Exact URL.
    public var wikipedia: String?
    /// Exact URL.
    public var website: String?
    /// Exact URL.
    public var flightradar24Url: String?
    /// Exact URL.
    public var radarboxUrl: String?
    /// Exact URL.
    public var flightawareUrl: String?

    public init(
        countryCode: String? = nil,
        continent: String? = nil,
        type: String? = nil,
        hasScheduledService: Bool? = nil,
        minRunwayFt: Int? = nil,
        city: String? = nil,
        cityCode: String? = nil,
        faaCode: String? = nil,
        time: String? = nil,
        iata: String? = nil,
        icao: String? = nil,
        airport: String? = nil,
        utc: Double? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        elevationFt: Int? = nil,
        runwayLength: Int? = nil,
        wikipedia: String? = nil,
        website: String? = nil,
        flightradar24Url: String? = nil,
        radarboxUrl: String? = nil,
        flightawareUrl: String? = nil
    ) {
        self.countryCode = countryCode
        self.continent = continent
        self.type = type
        self.hasScheduledService = hasScheduledService
        self.minRunwayFt = minRunwayFt
        self.city = city
        self.cityCode = cityCode
        self.faaCode = faaCode
        self.time = time
        self.iata = iata
        self.icao = icao
        self.airport = airport
        self.utc = utc
        self.latitude = latitude
        self.longitude = longitude
        self.elevationFt = elevationFt
        self.runwayLength = runwayLength
        self.wikipedia = wikipedia
        self.website = website
        self.flightradar24Url = flightradar24Url
        self.radarboxUrl = radarboxUrl
        self.flightawareUrl = flightawareUrl
    }

    /// Whether any criterion is set.
    var isActive: Bool { self != AirportFilter() }
}

/// The original, smaller filter for finding the nearest airport.
@available(*, deprecated, message: "Use AirportFilter, which has more criteria")
public struct NearestAirportFilter: Sendable {
    public var type: String?
    public var countryCode: String?
    public var hasScheduledService: Bool?

    public init(
        type: String? = nil,
        countryCode: String? = nil,
        hasScheduledService: Bool? = nil
    ) {
        self.type = type
        self.countryCode = countryCode
        self.hasScheduledService = hasScheduledService
    }
}

/// An airport with an additional distance field (used for nearby/nearest results).
public struct AirportWithDistance: Equatable, Sendable {
    public let airport: Airport
    /// Distance in kilometers from the reference point.
    public let distance: Double
}

/// The local time at an airport for a given instant.
public struct AirportLocalTime: Equatable, Sendable {
    /// IANA time zone of the airport (e.g. "America/New_York").
    public let timeZone: String
    /// Local date-time with offset in ISO 8601 form, e.g. "2026-11-10T07:00:00-05:00".
    public let iso: String
    /// Local calendar date, "YYYY-MM-DD".
    public let date: String
    /// Local wall-clock time, "HH:mm:ss" (24-hour).
    public let time: String
    /// UTC offset in hours at that instant (e.g. -5, 5.5).
    public let utcOffset: Double
    /// UTC offset as "+HH:MM" / "-HH:MM".
    public let utcOffsetString: String
    /// Whether daylight saving time is in effect at that instant.
    public let isDst: Bool
}
