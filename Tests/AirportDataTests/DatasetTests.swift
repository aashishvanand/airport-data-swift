import XCTest

@testable import AirportData

/// The packed resource and the indexes give the same answers as the source data and full scans.
final class DatasetTests: XCTestCase {

    private var all: [Airport] { AirportDataStore.shared.airports }

    func testResourceHoldsTheSourceData() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("data/airports.json"))
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(rows.count, all.count)
        for (row, a) in zip(rows, all) {
            func text(_ key: String) -> String { row[key] as? String ?? "" }
            func number(_ key: String) -> Double? { (row[key] as? NSNumber)?.doubleValue }
            let same =
                text("iata") == a.iata && text("icao") == a.icao && text("faa_code") == a.faaCode
                && text("time") == a.time && text("country_code") == a.countryCode
                && text("continent") == a.continent && text("airport") == a.airport && text("type") == a.type
                && text("city") == a.city && text("city_code") == a.cityCode
                && text("wikipedia") == a.wikipedia && text("website") == a.website
                && text("flightradar24_url") == a.flightradar24Url && text("radarbox_url") == a.radarboxUrl
                && text("flightaware_url") == a.flightawareUrl
                && (text("scheduled_service") == "TRUE") == a.scheduledService
                && number("utc") == a.utcSnapshot
                && number("latitude") == a.latitude && number("longitude") == a.longitude
                && number("elevation_ft") == a.elevationFt.map(Double.init)
                && number("runway_length") == a.runwayLength.map(Double.init)
            if !same { return XCTFail("\(a.id) differs from the source: \(a)") }
        }
    }

    func testRejectsBrokenResources() {
        for text in ["", "[]", "{}", #"{"format":1,"count":0}"#, #"{"format":2,"count":1,"iata":[]}"#] {
            XCTAssertThrowsError(try AirportDataStore.decodeAirports(Data(text.utf8)), text)
        }
    }

    func testIdsAreUnique() {
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
    }

    func testEveryTypeIsKnown() {
        XCTAssertEqual(Set(all.map(\.airportType)), Set(AirportType.allCases))
        XCTAssertEqual(AirportData.getAirportsByType(.heliport), AirportData.getAirportsByType("heliport"))
    }

    func testAirportRoundTripsThroughJson() throws {
        let sample = [all[0], all[4845]] + all.filter { !$0.faaCode.isEmpty }.prefix(3)
        for airport in sample {
            let data = try JSONEncoder().encode(airport)
            XCTAssertEqual(try JSONDecoder().decode(Airport.self, from: data), airport)
            // The tools' JSON is the same object, with null for missing numbers.
            guard case .object(let fields) = airport.json else { return XCTFail("not an object") }
            XCTAssertEqual(
                try JSONDecoder().decode(JSONValue.self, from: data),
                .object(fields.filter { $0.value != .null })
            )
        }
    }

    /// Points where a latitude band or a longitude pre-filter could go wrong, plus a spread of others.
    private let points: [(Double, Double)] = [
        (90, 0), (-90, 0), (89.9, 170), (-89.5, -20), (0, 180), (0, -180), (-16.8, -179.99), (-17.5, 179.9),
        (65, 179.9), (0, 0), (51.5074, -0.1278), (71, -156), (-54.8, -68.3), (35.5, 139.8), (-40, -120),
    ]

    private func distance(_ point: (Double, Double), _ a: Airport) -> Double {
        AirportData.haversineDistance(lat1: point.0, lon1: point.1, lat2: a.latitude, lon2: a.longitude)
    }

    func testNearbyMatchesAFullScan() {
        for point in points {
            let distances = all.map { (id: $0.id, distance: distance(point, $0)) }
            for radius in [50.0, 700, 6000, 11000] {
                let want = distances.filter { $0.distance <= radius }
                let got = AirportData.findNearbyAirports(latitude: point.0, longitude: point.1, radiusKm: radius)
                XCTAssertEqual(Set(got.map(\.airport.id)), Set(want.map(\.id)), "\(point) \(radius) km")
                XCTAssertEqual(got.map(\.distance), want.map(\.distance).sorted(), "\(point) \(radius) km")
            }
        }
    }

    func testNearestMatchesAFullScan() throws {
        for point in points {
            let want = try XCTUnwrap(all.map { distance(point, $0) }.min())
            let got = try XCTUnwrap(AirportData.findNearestAirport(latitude: point.0, longitude: point.1))
            XCTAssertEqual(got.distance, want, accuracy: 0.0051, "\(point)")
            XCTAssertEqual(distance(point, got.airport), want, "\(point)")
        }
    }

    func testOddCoordinatesDoNotCrash() {
        for value in [Double.nan, .infinity, -.infinity, 1e300] {
            _ = AirportData.findNearbyAirports(latitude: value, longitude: value, radiusKm: 10)
            _ = AirportData.findNearbyAirports(latitude: 0, longitude: 0, radiusKm: value, limit: -1)
            _ = AirportData.findNearestAirport(latitude: value, longitude: 0)
            _ = AirportData.findNearestAirport(latitude: 0, longitude: value)
        }
    }

    func testIndexesMatchFullScans() throws {
        XCTAssertEqual(try AirportData.getAirportByCountryCode("in"), all.filter { $0.countryCode == "IN" })
        XCTAssertEqual(try AirportData.getAirportByContinent("oc"), all.filter { $0.continent == "OC" })
        XCTAssertEqual(AirportData.getAirportsByType("airport"), all.filter { $0.type.hasSuffix("_airport") })
        XCTAssertEqual(AirportData.getAirportsByType("airport", limit: -1), [])
        let filter = AirportFilter(countryCode: "US", continent: "NA", type: "airport", minRunwayFt: 9000)
        let want = all.filter {
            $0.countryCode == "US" && $0.continent == "NA" && $0.type.hasSuffix("_airport")
                && ($0.runwayLength ?? 0) >= 9000
        }
        XCTAssertFalse(want.isEmpty)
        XCTAssertEqual(AirportData.findAirports(filter), want)
        let largest = try AirportData.getLargestAirportsByContinent("EU", limit: 50)
        XCTAssertEqual(
            largest.map(\.runwayLength),
            Array(all.filter { $0.continent == "EU" }.map { $0.runwayLength ?? 0 }.sorted(by: >).prefix(50))
        )
    }

    func testConcurrentUse() {
        DispatchQueue.concurrentPerform(iterations: 64) { i in
            _ = try? AirportData.formatAirportTime(i % 2 == 0 ? "NRT" : "JFK", format: i % 3 == 0 ? "HH:mm" : nil)
            _ = try? AirportData.getLargestAirportsByContinent("AS", sortBy: i % 2 == 0 ? .runway : .elevation)
            _ = AirportData.findNearestAirport(latitude: Double(i), longitude: 10)
        }
        let noon = Date(timeIntervalSince1970: 1_782_907_200)  // 2026-07-01T12:00:00Z
        XCTAssertEqual(try AirportData.formatAirportTime("NRT", at: noon, format: "HH:mm"), "21:00")
        XCTAssertEqual(try AirportData.formatAirportTime("JFK", at: noon, format: "HH:mm"), "08:00")
    }
}
