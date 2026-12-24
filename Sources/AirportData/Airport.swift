import Foundation

/// Represents an airport with all associated metadata.
///
/// Encodes to JSON with the field names of the dataset and airport-data-js
/// (`country_code`, `elevation_ft`, ...).
public struct Airport: Codable, Hashable, Identifiable, Sendable {
    /// The ICAO code, or else the IATA code, FAA code or name. Unique within the dataset.
    public var id: String {
        [icao, iata, faaCode].first { !$0.isEmpty } ?? airport
    }

    /// 3-letter IATA code (may be empty for some airports)
    public let iata: String
    /// 4-letter ICAO code (may be empty for some airports)
    public let icao: String
    /// Timezone identifier (e.g. "Asia/Singapore")
    public let time: String
    /// UTC offset in hours. A July snapshot that ignores daylight saving time.
    @available(*, deprecated, message: "Ignores daylight saving time. Use AirportData.getUtcOffset(_:at:)")
    public var utc: Double { utcSnapshot }
    let utcSnapshot: Double
    /// 2-letter ISO country code
    public let countryCode: String
    /// 2-letter continent code (AS, EU, NA, SA, AF, OC, AN)
    public let continent: String
    /// Airport name
    public let airport: String
    /// Latitude coordinate
    public let latitude: Double
    /// Longitude coordinate
    public let longitude: Double
    /// Elevation in feet (nil if not available)
    public let elevationFt: Int?
    /// Airport type (large_airport, medium_airport, small_airport, heliport, seaplane_base)
    public let type: String
    /// ``type`` as an enum, or `nil` for a value this version does not know.
    public var airportType: AirportType? { AirportType(rawValue: type) }
    /// Whether the airport has scheduled commercial service
    public let scheduledService: Bool
    /// Wikipedia URL (may be empty)
    public let wikipedia: String
    /// Airport website URL (may be empty)
    public let website: String
    /// Longest runway length in feet (nil if not available)
    public let runwayLength: Int?
    /// Flightradar24 tracking URL
    public let flightradar24Url: String
    /// RadarBox tracking URL
    public let radarboxUrl: String
    /// FlightAware tracking URL
    public let flightawareUrl: String
    /// FAA location identifier for US airports whose FAA code is not a 4-character ICAO code
    /// (e.g. "80F"). Empty otherwise.
    public let faaCode: String
    /// City or municipality served (e.g. "New York"). Empty when unknown.
    public let city: String
    /// IATA city/metro area code (e.g. "NYC" for JFK, LGA and EWR). Equals the airport's own
    /// IATA code for single-airport cities. Empty when unknown.
    public let cityCode: String

    enum CodingKeys: String, CodingKey {
        case iata, icao, time
        case utcSnapshot = "utc"
        case countryCode = "country_code"
        case continent, airport, latitude, longitude
        case elevationFt = "elevation_ft"
        case type
        case scheduledService = "scheduled_service"
        case wikipedia, website
        case runwayLength = "runway_length"
        case flightradar24Url = "flightradar24_url"
        case radarboxUrl = "radarbox_url"
        case flightawareUrl = "flightaware_url"
        case faaCode = "faa_code"
        case city
        case cityCode = "city_code"
    }

    public init(
        iata: String,
        icao: String,
        time: String,
        utc: Double,
        countryCode: String,
        continent: String,
        airport: String,
        latitude: Double,
        longitude: Double,
        elevationFt: Int?,
        type: String,
        scheduledService: Bool,
        wikipedia: String,
        website: String,
        runwayLength: Int?,
        flightradar24Url: String,
        radarboxUrl: String,
        flightawareUrl: String,
        faaCode: String = "",
        city: String = "",
        cityCode: String = ""
    ) {
        self.iata = iata
        self.icao = icao
        self.time = time
        self.utcSnapshot = utc
        self.countryCode = countryCode
        self.continent = continent
        self.airport = airport
        self.latitude = latitude
        self.longitude = longitude
        self.elevationFt = elevationFt
        self.type = type
        self.scheduledService = scheduledService
        self.wikipedia = wikipedia
        self.website = website
        self.runwayLength = runwayLength
        self.flightradar24Url = flightradar24Url
        self.radarboxUrl = radarboxUrl
        self.flightawareUrl = flightawareUrl
        self.faaCode = faaCode
        self.city = city
        self.cityCode = cityCode
    }
}
