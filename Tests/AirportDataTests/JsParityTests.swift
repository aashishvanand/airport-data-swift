import XCTest

@testable import AirportData

/// Expected values come from airport-data-js 4.1.2 on the same dataset.
final class JsParityTests: XCTestCase {

    private func code(_ a: Airport) -> String { a.iata.isEmpty ? a.icao : a.iata }
    private func codes(_ airports: [Airport]) -> [String] { airports.map(code) }
    private func search(_ query: String, _ options: SearchOptions = SearchOptions(limit: 6)) throws -> [String] {
        try AirportData.search(query, options: options).map { code($0.airport) }
    }
    private func instant(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    func testNormalizesTextLikeJs() {
        let cases: [String: String] = [
            "Zürich": "zurich", "Tromsø": "tromso", "Łódź": "lodz", "Straße": "strasse",
            "São Paulo": "sao paulo", "  New-York!": "new york", "e\u{301}te": "ete",
            "Hồ Chí Minh": "ho chi minh",
        ]
        for (input, expected) in cases {
            XCTAssertEqual(TextNormalizer.normalize(input), expected, input)
        }
    }

    func testSearchRankingMatchesJs() throws {
        let cases: [(String, [String])] = [
            ("New York", ["JFK", "EWR", "LGA", "JRE", "NBP", "NES"]),
            ("LON", ["LHR", "LGW", "STN", "LTN", "LCY", "SEN"]),
            ("heathrow", ["LHR"]),
            ("frankfrut", ["FRA", "HHN", "KFKR", "FFT", "QEF", "K6B4"]),
            ("paris", ["ORY", "CDG", "BVA", "XCR", "JDP", "JPU"]),
            ("zurich", ["ZRH", "LSMD"]),
            ("Bombay", ["BOM", "HLBU"]),
            ("lhr", ["LHR"]),
            ("EGL", ["EGL", "LFDE", "KZ01", "EGLB", "KEG", "YABG"]),
            ("Tromsø", ["TOS"]),
            ("san fran", ["SFO", "SPTE", "SPSF", "SEFM", "PEG", "SI79"]),
            ("munchen", ["MUC", "AGB", "EDNS"]),
            ("sao paulo", ["GRU", "VCP", "CGH", "JHF", "RTE", "OLC"]),
            ("KJFK", ["JFK"]),
            ("tokyo", ["NRT", "HND", "OKO", "TYQ", "RJTI"]),
            ("kiev", ["KBP", "IEV", "GML", "KEL"]),
        ]
        for (query, expected) in cases {
            XCTAssertEqual(try search(query), expected, "search(\(query))")
        }
        let ny = try AirportData.search("New York")
        XCTAssertEqual(ny[0].score, 8129.57)
        XCTAssertEqual(ny[0].matchType, .city)
        XCTAssertEqual(ny[1].matchType, .cityCode)
        XCTAssertEqual(try AirportData.search("KJFK")[0].matchType, .icao)
        XCTAssertEqual(try AirportData.search("frankfrut")[0].matchType, .fuzzy)
        XCTAssertEqual(SearchMatchType.cityCode.rawValue, "city_code")
    }

    func testSearchOptionsAndValidation() throws {
        XCTAssertEqual(try search("paris", SearchOptions(limit: 3, scheduledOnly: true)), ["ORY", "CDG", "BVA"])
        XCTAssertEqual(
            try search("london", SearchOptions(types: ["large_airport"], countryCode: "gb")),
            ["LHR", "LGW", "STN", "LTN", "LCY"]
        )
        // Validation accepts padded types, so the filter must too.
        XCTAssertEqual(
            try search("london", SearchOptions(types: [" LARGE_AIRPORT "], countryCode: "gb")),
            ["LHR", "LGW", "STN", "LTN", "LCY"]
        )
        XCTAssertEqual(try search("frankfrut", SearchOptions(fuzzy: false)), [])

        XCTAssertThrowsError(try AirportData.search("!!"))
        XCTAssertThrowsError(try AirportData.search(String(repeating: "a", count: 101)))
        XCTAssertThrowsError(try AirportData.search("paris", options: SearchOptions(limit: 0)))
        XCTAssertThrowsError(try AirportData.search("paris", options: SearchOptions(limit: 101)))
        XCTAssertThrowsError(try AirportData.search("paris", options: SearchOptions(countryCode: "GBR")))
        XCTAssertThrowsError(try AirportData.search("paris", options: SearchOptions(types: [" "])))
    }

    func testAutocompleteUsesSearchRanking() {
        XCTAssertEqual(
            codes(AirportData.getAutocompleteSuggestions("Lon")),
            ["LHR", "LGW", "STN", "LTN", "LCY", "SEN", "QQW", "BQH", "QQS", "QQK"]
        )
        XCTAssertEqual(
            codes(AirportData.getAutocompleteSuggestions("EGL")),
            ["EGL", "LFDE", "KZ01", "EGLB", "KEG", "YABG", "WIHI", "LHR", "LCY", "EGLJ"]
        )
        XCTAssertEqual(
            codes(AirportData.getAutocompleteSuggestions("zur")),
            ["ZRH", "LSMD", "NCE", "ERZ", "SZY", "SLSU", "EPRD", "RKZ"]
        )
        XCTAssertEqual(AirportData.getAutocompleteSuggestions("L").count, 0)
    }

    func testAirportsByCity() throws {
        func top6(_ city: String) throws -> [String] { Array(codes(try AirportData.getAirportsByCity(city)).prefix(6)) }
        XCTAssertEqual(try top6("London"), ["LHR", "LGW", "STN", "LCY", "YXU", "KUYF"])
        XCTAssertEqual(try top6("sao paulo"), ["GRU", "CGH", "RTE"])
        XCTAssertEqual(try top6("Bombay"), ["BOM"])
        XCTAssertEqual(try top6("New York"), ["JFK", "LGA", "TSS", "JRA", "NYS", "JRB"])
        XCTAssertEqual(try top6("Paris"), ["ORY", "CDG", "KPRG", "LBG", "PRX", "PHT"])
        XCTAssertEqual(try top6("Nowhere"), [])
        XCTAssertEqual(try AirportData.getAirportsByCity("London").count, 10)
        XCTAssertThrowsError(try AirportData.getAirportsByCity(" - "))
    }

    func testAirportsByCityCode() throws {
        XCTAssertEqual(
            codes(try AirportData.getAirportsByCityCode("NYC")),
            ["JFK", "EWR", "LGA", "JRE", "NBP", "NES", "NWS", "TSS", "JRA", "NYS", "JRB"]
        )
        XCTAssertEqual(
            codes(try AirportData.getAirportsByCityCode("lon")),
            ["LHR", "LGW", "STN", "LTN", "LCY", "SEN", "QQW", "BQH", "QQS", "QQK", "QQP", "QQU"]
        )
        XCTAssertEqual(codes(try AirportData.getAirportsByCityCode("TYO")), ["NRT", "HND", "OKO", "TYQ"])
        XCTAssertEqual(try AirportData.getAirportsByCityCode("ZZZ").count, 0)
        XCTAssertThrowsError(try AirportData.getAirportsByCityCode("NY"))
    }

    func testSearchByNameIsAccentInsensitive() throws {
        XCTAssertEqual(codes(try AirportData.searchByName("Zurich")), ["ZRH"])
        XCTAssertThrowsError(try AirportData.searchByName("!!"))
    }

    func testNearbyAndTypeLimits() throws {
        XCTAssertEqual(
            try AirportData.findNearbyAirports(latitude: 51.5074, longitude: -0.1278, radiusKm: 50).count, 26)
        let limited = try AirportData.findNearbyAirports(latitude: 51.5074, longitude: -0.1278, radiusKm: 50, limit: 3)
        XCTAssertEqual(codes(limited.map(\.airport)), ["QQW", "QQU", "QQS"])
        XCTAssertEqual(
            try AirportData.findNearbyAirports(latitude: -16.8, longitude: -179.99, radiusKm: 100).first?.airport.iata,
            "TVU")
        XCTAssertEqual(codes(try AirportData.getAirportsByType("large_airport", limit: 3)), ["AAL", "ABE", "ABQ"])
        XCTAssertEqual(try AirportData.getAirportsByType("airport", limit: 5).count, 5)
    }

    func testNewFieldsFiltersAndCodes() throws {
        XCTAssertEqual(AirportData.getAirportCount(), 18765)
        let faa = AirportData.findAirports(AirportFilter(faaCode: "80f"))
        XCTAssertEqual(faa.count, 1)
        XCTAssertEqual([faa[0].iata, faa[0].icao, faa[0].faaCode], ["ATE", "", "80F"])
        XCTAssertEqual(AirportData.getAirportCount(AirportFilter(cityCode: "nyc")), 11)
        let lhr = try AirportData.getAirportByIata(" lhr ")[0]
        XCTAssertEqual([lhr.icao, lhr.city, lhr.cityCode], ["EGLL", "London", "LON"])
        XCTAssertTrue(AirportData.validateIataCode("sin"))
        XCTAssertTrue(AirportData.validateIcaoCode("wsss"))
        XCTAssertFalse(AirportData.validateIataCode("HBE"))
        let aly = try AirportData.getAirportByIata("ALY")[0]
        XCTAssertEqual(aly.icao, "HEAX")
        XCTAssertEqual(aly.elevationFt, 171)
        XCTAssertEqual(aly.cityCode, "ALY")
    }

    func testTimeHelpersFollowDaylightSavingTime() throws {
        XCTAssertEqual(try AirportData.getUtcOffset("JFK", at: instant("2026-07-01T12:00:00Z")), -4)
        XCTAssertEqual(try AirportData.getUtcOffset("jfk", at: instant("2026-12-01T12:00:00Z")), -5)
        XCTAssertEqual(try AirportData.getUtcOffset("DEL", at: instant("2026-01-01T00:00:00Z")), 5.5)
        XCTAssertThrowsError(try AirportData.getUtcOffset("ZZZ"))

        let cases: [(String, String, String, String, Double, Bool)] = [
            ("LHR", "2026-07-01T12:00:00Z", "Europe/London", "2026-07-01T13:00:00+01:00", 1, true),
            ("KJFK", "2026-11-10T12:00:00Z", "America/New_York", "2026-11-10T07:00:00-05:00", -5, false),
            ("SYD", "2026-01-15T00:00:00Z", "Australia/Sydney", "2026-01-15T11:00:00+11:00", 11, true),
            // Morocco's Ramadan shift is a negative DST.
            ("CMN", "2025-03-15T12:00:00Z", "Africa/Casablanca", "2025-03-15T12:00:00+00:00", 0, true),
        ]
        for (code, at, tz, iso, offset, dst) in cases {
            let t = try AirportData.getLocalTime(code, at: instant(at))
            XCTAssertEqual(t.timeZone, tz)
            XCTAssertEqual(t.iso, iso)
            XCTAssertEqual(t.date, String(iso.prefix(10)))
            XCTAssertEqual(t.time, String(iso.dropFirst(11).prefix(8)))
            XCTAssertEqual(t.utcOffset, offset)
            XCTAssertEqual(t.utcOffsetString, String(iso.suffix(6)))
            XCTAssertEqual(t.isDst, dst, code)
        }

        let nrt = instant("2026-11-10T00:00:00Z")
        let formatted = try AirportData.formatAirportTime("NRT", at: nrt)
        XCTAssertTrue(formatted.hasPrefix("Nov 10, 2026"), formatted)
        XCTAssertTrue(formatted.contains("9:00"), formatted)
        XCTAssertEqual(try AirportData.formatAirportTime("NRT", at: nrt, format: "HH:mm"), "09:00")
    }

    func testSearchMatchesMultiWordTypos() throws {
        let cases: [(String, String, Double)] = [
            ("John F Kenedy", "JFK", 929.57),
            ("Charles de Gaule", "CDG", 926.81),
            ("Kenedy Internatonal", "JFK", 729.57),
            ("heathrow airprt", "LHR", 927.8),
        ]
        for (query, want, score) in cases {
            let top = try AirportData.search(query)[0]
            XCTAssertEqual(code(top.airport), want, query)
            XCTAssertEqual(top.score, score, query)
            XCTAssertEqual(top.matchType, .fuzzy, query)
        }
        XCTAssertFalse(try search("Kenedy zzzzzz", SearchOptions()).contains("JFK"))
        XCTAssertEqual(try search("John F Kenedy", SearchOptions(fuzzy: false)), [])
        // A name match closer than the city match decides the score: "sa josee" is
        // 2 edits from the city "San Jose" but 1 from the name words "San" + "Jose".
        XCTAssertEqual(try search("sa josee").first, "SJC")
    }

    func testSearchNeedsADistinctNameWordPerQueryWord() throws {
        // JFK's name has one "john": a second one must not reuse it, typo or not.
        for q in ["john john kenedy", "john john kennedy"] {
            XCTAssertFalse(try search(q, SearchOptions(limit: 50)).contains("JFK"), q)
        }
        XCTAssertEqual(try search("john kennedy").first, "JFK")
        XCTAssertEqual(try search("kenedy john").first, "JFK")
    }

    func testTimeZoneNames() throws {
        // Retired spellings of the same location are renamed in the data...
        XCTAssertEqual(AirportData.findAirports(AirportFilter()).filter { tzRenames[$0.time] != nil }.map(code), [])
        let goh = try AirportData.getLocalTime("GOH", at: instant("2026-07-01T12:00:00Z"))
        XCTAssertEqual(goh.timeZone, "America/Nuuk")
        XCTAssertEqual(goh.iso, "2026-07-01T11:00:00-01:00")
        XCTAssertEqual(try AirportData.getLocalTime("KBP", at: instant("2026-07-01T12:00:00Z")).timeZone, "Europe/Kyiv")
        // ...but a zone IANA merged into another is still the airport's own zone.
        let yzf = try AirportData.getLocalTime("YZF", at: instant("2026-01-15T12:00:00Z"))
        XCTAssertEqual(yzf.timeZone, "America/Yellowknife")
        XCTAssertEqual(yzf.utcOffset, -7)
        XCTAssertEqual(try AirportData.getAirportByIata("YQT").first?.time, "America/Thunder_Bay")
        XCTAssertTrue(codes(try AirportData.getAirportsByTimezone("America/Yellowknife")).contains("YZF"))
    }

    func testAirportsByRetiredTimeZone() throws {
        for (retired, current, member) in [
            ("Europe/Kiev", "Europe/Kyiv", "KBP"), (" America/Godthab ", "America/Nuuk", "GOH"),
        ] {
            let want = codes(try AirportData.getAirportsByTimezone(current))
            XCTAssertTrue(want.contains(member))
            XCTAssertEqual(codes(try AirportData.getAirportsByTimezone(retired)), want)
        }
    }

    func testPermanentOffsetChangeIsNotDst() throws {
        let cases: [(String, String, Bool)] = [
            // Moscow: summer time until 2010, permanent UTC+4 from March 2011, UTC+3 from October 2014.
            ("SVO", "2010-07-01T12:00:00Z", true),
            ("SVO", "2011-06-01T12:00:00Z", false),
            ("SVO", "2014-12-01T12:00:00Z", false),
            // Turkey: summer time in July 2016, made permanent in September 2016.
            ("IST", "2016-07-01T12:00:00Z", true),
            ("IST", "2016-11-01T12:00:00Z", false),
            // Morocco: back to UTC+1 after Ramadan 2026, so its UTC+0 is DST even where tzdb 2026f
            // makes UTC+0 permanent from October; after October it is the standard.
            ("CMN", "2026-03-15T12:00:00Z", true),
            ("CMN", "2026-12-01T12:00:00Z", false),
            // Seasonal zones are unchanged, in both hemispheres.
            ("DUB", "2026-07-01T12:00:00Z", true),
            ("DUB", "2026-01-15T12:00:00Z", false),
            ("SYD", "2026-01-15T12:00:00Z", true),
            ("SYD", "2026-07-01T12:00:00Z", false),
        ]
        for (code, at, want) in cases {
            XCTAssertEqual(try AirportData.getLocalTime(code, at: instant(at)).isDst, want, "\(code) \(at)")
        }
    }

    func testZoneCandidates() {
        XCTAssertEqual(zoneCandidates("Europe/Kyiv"), ["Europe/Kyiv", "Europe/Kiev"])
        XCTAssertEqual(zoneCandidates("America/Yellowknife"), ["America/Yellowknife", "America/Edmonton"])
    }

    func testReviewDataFixes() throws {
        XCTAssertEqual(codes(try AirportData.getAirportsByCity("Izmir")).sorted(), ["ADB", "IGL"])
        let cases: [(String, Int, String)] = [
            ("CQW", 5730, "Wulong"),  // OurAirports has metres: 1747
            ("HTT", 9662, "Mengnai"),
            ("PZI", 6483, "Panzhihua (Renhe)"),
            ("CXR", 40, "Nha Trang"),
            ("ENU", 466, "Enugu"),
        ]
        for (iata, elevation, city) in cases {
            let a = try XCTUnwrap(AirportData.getAirportByIata(iata).first)
            XCTAssertEqual(a.elevationFt, elevation, iata)
            XCTAssertEqual(a.city, city, iata)
        }
    }

    func testReviewedElevationsAndCityAlias() throws {
        for (iata, elevation) in [("CML", 780), ("DYG", 712), ("MIG", 1703), ("HXD", 9380), ("EYW", 3)] {
            XCTAssertEqual(try AirportData.getAirportByIata(iata).first?.elevationFt, elevation, iata)
        }
        XCTAssertEqual(try search("izmir").prefix(2).sorted(), ["ADB", "IGL"])
    }

    func testFilterByTimeZone() throws {
        let kyiv = codes(AirportData.findAirports(AirportFilter(time: "Europe/Kyiv")))
        XCTAssertTrue(kyiv.contains("KBP"))
        XCTAssertEqual(codes(AirportData.findAirports(AirportFilter(time: " Europe/Kiev\n"))), kyiv)
        XCTAssertEqual(AirportData.getAirportCount(AirportFilter(time: "Nowhere/Land")), 0)
        XCTAssertEqual(try AirportData.getAirportsByTimezone("Nowhere/Land"), [])
        XCTAssertEqual(AirportData.getAirportCount(AirportFilter(time: "")), 0)
    }

    func testFilterFields() throws {
        let sin = try XCTUnwrap(AirportData.getAirportByIata("SIN").first)
        let filters = [
            AirportFilter(iata: " sin\n"), AirportFilter(icao: "wsss"), AirportFilter(airport: sin.airport),
            AirportFilter(latitude: sin.latitude, longitude: sin.longitude),
            AirportFilter(wikipedia: sin.wikipedia), AirportFilter(website: sin.website),
            AirportFilter(flightradar24Url: sin.flightradar24Url), AirportFilter(radarboxUrl: sin.radarboxUrl),
            AirportFilter(flightawareUrl: sin.flightawareUrl),
            AirportFilter(countryCode: "sg", utc: 8, elevationFt: sin.elevationFt, runwayLength: sin.runwayLength),
        ]
        for filter in filters {
            XCTAssertEqual(codes(AirportData.findAirports(filter)), ["SIN"], "\(filter)")
        }
        XCTAssertEqual(AirportData.getAirportCount(AirportFilter(type: " Large_Airport ")), 802)
        // Every filter works for the nearest airport too.
        let nearest = try AirportData.findNearestAirport(
            latitude: 1.35, longitude: 103.8, filter: AirportFilter(minRunwayFt: 13000)
        )
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(nearest?.airport.runwayLength), 13000)
    }

    func testRejectsMalformedInput() {
        func assertInvalid<T>(_ call: @autoclosure () throws -> T, line: UInt = #line) {
            XCTAssertThrowsError(try call(), line: line) {
                guard case AirportDataError.invalidInput = $0 else { return XCTFail("\($0)", line: line) }
            }
        }
        assertInvalid(try AirportData.getAirportByIata("LH"))
        assertInvalid(try AirportData.getAirportByIata("LH1"))
        assertInvalid(try AirportData.getAirportByIata(""))
        assertInvalid(try AirportData.getAirportByIcao("EGL"))
        assertInvalid(try AirportData.getAirportByIcao("EG-L"))
        assertInvalid(try AirportData.getAirportByCountryCode("GBR"))
        assertInvalid(try AirportData.getAirportByContinent("Asia"))
        assertInvalid(try AirportData.getAirportsByTimezone(" \n"))
        assertInvalid(try AirportData.searchByName(String(repeating: "a", count: 101)))
        assertInvalid(try AirportData.getAirportsByCity(String(repeating: "a", count: 101)))
        for value in [Double.nan, .infinity, -90.1, 91] {
            assertInvalid(try AirportData.findNearbyAirports(latitude: value, longitude: 0, radiusKm: 10))
            assertInvalid(try AirportData.findNearestAirport(latitude: value, longitude: 0))
            assertInvalid(try AirportData.findNearbyAirports(latitude: 0, longitude: value * 2, radiusKm: 10))
            assertInvalid(try AirportData.findNearestAirport(latitude: 0, longitude: value * 2))
        }
        for radius in [0, -1, Double.nan, .infinity] {
            assertInvalid(try AirportData.findNearbyAirports(latitude: 0, longitude: 0, radiusKm: radius))
        }
        assertInvalid(try AirportData.findNearbyAirports(latitude: 0, longitude: 0, radiusKm: 10, limit: 0))
        assertInvalid(try AirportData.getAirportsByType(" "))
        assertInvalid(try AirportData.getAirportsByType("heliport", limit: 0))
        assertInvalid(try AirportData.getAirportsByType(.heliport, limit: -1))
        for limit in [0, -1, 1001] {
            assertInvalid(try AirportData.getLargestAirportsByContinent("AS", limit: limit))
        }
    }

    func testTrimsNewlines() throws {
        XCTAssertEqual(try AirportData.getAirportByIata("LHR\n").first?.icao, "EGLL")
        XCTAssertEqual(
            try AirportData.calculateDistance("LHR\n", "\tJFK"), try AirportData.calculateDistance("LHR", "JFK"))
        XCTAssertTrue(AirportData.validateIcaoCode("egll\r\n"))
        XCTAssertEqual(AirportData.getMultipleAirports(["sin\n"]).first??.iata, "SIN")
        let matrix = try AirportData.calculateDistanceMatrix([" sin ", "lhr"])
        XCTAssertEqual(matrix.airports.map(\.code), ["SIN", "LHR"])
        XCTAssertNotNil(matrix.distances["SIN"]?["LHR"])
    }

    func testRoundsLikeJs() throws {
        let stats = try AirportData.getAirportStatsByCountry("US")
        XCTAssertEqual(stats.averageRunwayLength, stats.averageRunwayLength.rounded())
        XCTAssertEqual(stats.averageElevation, stats.averageElevation.rounded())
        let nearest = try XCTUnwrap(try AirportData.findNearestAirport(latitude: 51.5074, longitude: -0.1278))
        XCTAssertEqual(nearest.distance, (nearest.distance * 100).rounded() / 100)
    }

    @available(*, deprecated)
    func testDeprecatedOverloads() throws {
        XCTAssertEqual(
            try AirportData.getLargestAirportsByContinent("AS", limit: 3, sortBy: "Elevation"),
            try AirportData.getLargestAirportsByContinent("AS", limit: 3, sortBy: .elevation)
        )
        XCTAssertThrowsError(try AirportData.getLargestAirportsByContinent("AS", sortBy: "size"))
        XCTAssertEqual(
            try AirportData.findNearestAirport(
                latitude: 1.35, longitude: 103.8, filter: NearestAirportFilter(type: "large_airport", countryCode: "MY")
            )?.airport.countryCode,
            "MY"
        )
        // 1.1 took an optional filter, so passing one must still compile. None means unfiltered.
        var filter: NearestAirportFilter?
        let unfiltered = try AirportData.findNearestAirport(latitude: 1.35, longitude: 103.8)
        XCTAssertEqual(try AirportData.findNearestAirport(latitude: 1.35, longitude: 103.8, filter: filter), unfiltered)
        XCTAssertEqual(try AirportData.findNearestAirport(latitude: 1.35, longitude: 103.8, filter: nil), unfiltered)
        filter = NearestAirportFilter(countryCode: "MY")
        XCTAssertEqual(
            try AirportData.findNearestAirport(latitude: 1.35, longitude: 103.8, filter: filter)?.airport.countryCode,
            "MY"
        )
        XCTAssertEqual(try AirportData.getAirportByIata("DEL").first?.utc, 5.5)
    }
}
