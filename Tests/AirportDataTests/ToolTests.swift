import XCTest

@testable import AirportData

final class ToolTests: XCTestCase {

    private func run(_ name: String, _ arguments: [String: JSONValue] = [:]) throws -> JSONValue {
        try AirportData.executeTool(name: name, arguments: arguments)
    }

    private func assertInvalid(
        _ name: String, _ arguments: [String: JSONValue], _ message: String, line: UInt = #line
    ) {
        XCTAssertThrowsError(try run(name, arguments), line: line) { error in
            guard case AirportDataError.invalidInput(let text) = error else {
                return XCTFail("\(error)", line: line)
            }
            XCTAssertTrue(text.contains(message), text, line: line)
        }
    }

    /// Valid arguments for every tool, with the expected result where it is short.
    private let calls: [String: [String: JSONValue]] = [
        "getAirportByIata": ["iataCode": " sin "],
        "getAirportByIcao": ["icaoCode": "WSSS"],
        "getAirportByCountryCode": ["countryCode": "SG"],
        "getAirportByContinent": ["continentCode": "an"],
        "searchByName": ["query": "Changi"],
        "findNearbyAirports": ["lat": 1.35, "lon": 103.99],
        "getAirportsByType": ["type": "Heliport", "limit": 2],
        "getAutocompleteSuggestions": ["query": "sing"],
        "calculateDistance": ["code1": "SIN", "code2": "LHR"],
        "getAirportLinks": ["code": "SIN"],
        "getAirportsByTimezone": ["timezone": "Asia/Singapore"],
        "findAirports": ["country_code": "sg", "type": "large_airport"],
        "getAirportStatsByCountry": ["countryCode": "SG"],
        "getAirportStatsByContinent": ["continentCode": "AN"],
        "getLargestAirportsByContinent": ["continentCode": "AS", "limit": 2, "sortBy": "elevation"],
        "getMultipleAirports": ["codes": ["SIN", "ZZZ"]],
        "calculateDistanceMatrix": ["codes": ["SIN", "LHR"]],
        "findNearestAirport": ["lat": 1.35, "lon": 103.99, "type": "large_airport"],
        "validateIataCode": ["code": "SIN"],
        "validateIcaoCode": ["code": "WSSS"],
        "getAirportCount": [:],
        "isAirportOperational": ["code": "SIN"],
        "search": ["query": "New York", "limit": 3, "types": ["large_airport"], "fuzzy": false],
        "getAirportsByCity": ["city": "Singapore"],
        "getAirportsByCityCode": ["cityCode": "SIN"],
        "getUtcOffset": ["code": "JFK", "date": "2026-07-01T12:00:00Z"],
        "getLocalTime": ["code": "JFK", "date": "2026-07-01T12:00:00.500Z"],
        "formatAirportTime": ["code": "JFK", "date": "2026-07-01", "dateStyle": "long"],
    ]

    func testEveryToolRuns() throws {
        XCTAssertEqual(Set(calls.keys), Set(AirportData.airportTools.map(\.name)))
        for (name, arguments) in calls {
            let result = try run(name, arguments)
            XCTAssertNotEqual(result, .null, name)
            if case .array(let items) = result { XCTAssertFalse(items.isEmpty, name) }
        }
    }

    func testSchemasAreClosedObjects() {
        for tool in AirportData.airportTools {
            XCTAssertFalse(tool.description.isEmpty)
            XCTAssertEqual(tool.parameters["type"], "object", tool.name)
            XCTAssertEqual(tool.parameters["additionalProperties"], false, tool.name)
            XCTAssertTrue(tool.parameters.anyValue is [String: Any], tool.name)
        }
    }

    func testResults() throws {
        let sin = try run("getAirportByIata", ["iataCode": "SIN"])[0]
        XCTAssertEqual(sin?["icao"], "WSSS")
        XCTAssertEqual(sin?["country_code"], "SG")
        XCTAssertEqual(sin?["scheduled_service"], true)

        let search = try run("search", ["query": "New York", "limit": 3])
        XCTAssertEqual(
            [search[0]?["iata"], search[1]?["iata"], search[2]?["iata"], search[3]?["iata"]],
            ["JFK", "EWR", "LGA", nil])
        XCTAssertEqual(search[0]?["matchType"], "city")

        XCTAssertEqual(try run("getMultipleAirports", ["codes": ["SIN", "ZZZ"]])[1], .null)
        XCTAssertEqual(try run("getAirportCount"), 18765)
        XCTAssertEqual(try run("getAirportCount", ["type": .null]), 18765)
        XCTAssertEqual(
            try run("getAirportCount", ["time": "Europe/Kiev"]), try run("getAirportCount", ["time": "Europe/Kyiv"]))
        XCTAssertEqual(try run("getUtcOffset", ["code": "JFK", "date": "2026-07-01T12:00:00Z"]), -4)
        XCTAssertEqual(
            try run("getLocalTime", ["code": "JFK", "date": "2026-07-01T14:00:00+02:00"])["iso"],
            "2026-07-01T08:00:00-04:00"
        )
        XCTAssertEqual(
            try run("formatAirportTime", ["code": "JFK", "date": "2026-07-01T12:00:00Z", "dateStyle": "long"]),
            "July 1, 2026"
        )
        XCTAssertThrowsError(try run("getAirportByIata", ["iataCode": "ZZZ"])) {
            guard case AirportDataError.noDataFound = $0 else { return XCTFail("\($0)") }
        }
    }

    func testRejectsUnknownTools() {
        for name in ["", "constructor", "__proto__", "getairportbyiata", String(repeating: "x", count: 5000)] {
            assertInvalid(name, [:], "Unknown tool")
        }
    }

    func testChecksArguments() {
        assertInvalid("getAirportByIata", [:], "iataCode is required")
        assertInvalid("getAirportByIata", ["iataCode": .null], "iataCode is required")
        assertInvalid("getAirportByIata", ["iataCode": 5], "iataCode must be of type string")
        assertInvalid("getAirportByIata", ["iataCode": "LHRX"], "does not match")
        assertInvalid("search", ["query": "a"], "at least 2 characters")
        assertInvalid("search", ["query": "paris", "limit": 1.5], "limit must be an integer")
        assertInvalid("search", ["query": "paris", "limit": 101], "limit must be <= 100")
        assertInvalid("search", ["query": "paris", "types": ["large_airport", "x"]], "types[1] must be one of")
        assertInvalid("search", ["query": "paris", "types": []], "at least 1 item")
        assertInvalid("search", ["query": "paris", "fuzzy": "yes"], "fuzzy must be of type boolean")
        assertInvalid("searchByName", ["query": .string(String(repeating: "a", count: 1001))], "at most 1000")
        assertInvalid("findNearestAirport", ["lat": 91, "lon": 0], "lat must be <= 90")
        assertInvalid("findNearestAirport", ["lat": .number(.nan), "lon": 0], "finite")
        assertInvalid("findNearbyAirports", ["lat": 0, "lon": 0, "radiusKm": 0], "radiusKm must be >= 1")
        assertInvalid("findAirports", ["type": "spaceport"], "type must be one of")
        assertInvalid("findAirports", ["continent": "XX"], "continent must be one of")
        assertInvalid("findAirports", ["colour": "red"], "colour is not an argument")
        assertInvalid("getAirportCount", ["colour": .null], "colour is not an argument")
        for date in [
            "tomorrow", "2026-07-01T12:00:00", "2026-07-01T12:00:00Zgarbage", "2026-07-01T12:00:00.5Zgarbage",
            "2026-07-01T12:00:00+02:00x", "2026-07-01garbage", "2026-02-31", "2026-02-31T12:00:00Z", "2026-13-01",
        ] {
            assertInvalid("getUtcOffset", ["code": "JFK", "date": .string(date)], "Invalid date")
        }
    }

    func testReadsIsoDates() throws {
        for date in [
            "2026-07-01T14:00:00Z", "2026-07-01T14:00:00.000Z", "2026-07-01T16:00:00+02:00", "2026-07-01T16:00:00+0200",
        ] {
            XCTAssertEqual(try run("getLocalTime", ["code": "LHR", "date": .string(date)])["time"], "15:00:00", date)
        }
        XCTAssertEqual(try run("getLocalTime", ["code": "LHR", "date": "2026-07-01"])["time"], "01:00:00")
    }

    func testJsonText() throws {
        XCTAssertEqual(try AirportData.executeTool(name: "validateIataCode", argumentsJSON: #"{"code":"SIN"}"#), "true")
        let text = try AirportData.executeTool(name: "search", argumentsJSON: #"{"query":"heathrow","limit":1}"#)
        let result = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        XCTAssertEqual(result[0]?["iata"], "LHR")
        for broken in ["", "[]", "{", "null"] {
            XCTAssertThrowsError(try AirportData.executeTool(name: "getAirportCount", argumentsJSON: broken), broken)
        }
    }
}
