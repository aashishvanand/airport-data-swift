import Foundation

/// A tool definition for LLM function calling. The names and schemas are those of airport-data-js.
public struct AirportTool: Codable, Hashable, Sendable {
    public let name: String
    public let description: String
    /// JSON Schema of the arguments. Use ``JSONValue/anyValue`` for SDKs that take `[String: Any]`.
    public let parameters: JSONValue
}

extension AirportData {
    /// Tool definitions for this library's functions, for OpenAI function calling, Anthropic tool
    /// use and similar APIs. Run the calls the model makes with ``executeTool(name:arguments:)``.
    ///
    /// ```swift
    /// // Anthropic takes the schema as `input_schema`, OpenAI as `parameters`.
    /// let tools = AirportData.airportTools.map {
    ///     ["name": $0.name, "description": $0.description, "input_schema": $0.parameters.anyValue] as [String: Any]
    /// }
    /// ```
    public static let airportTools: [AirportTool] = {
        do {
            return try JSONDecoder().decode([AirportTool].self, from: Data(toolSchemasJSON.utf8))
        } catch {
            preconditionFailure("AirportData: ToolSchemas.swift is malformed: \(error)")
        }
    }()

    private static let toolsByName = Dictionary(uniqueKeysWithValues: airportTools.map { ($0.name, $0) })

    /// Runs a tool call: checks the arguments against the tool's schema, then calls the function.
    ///
    /// ```swift
    /// let result = try AirportData.executeTool(name: "search", arguments: ["query": "New York", "limit": 3])
    /// result[0]?["iata"]  // "JFK"
    /// ```
    /// Airports have the field names of the dataset (`country_code`, `elevation_ft`, ...).
    /// - Parameters:
    ///   - name: The name of a tool in ``airportTools``.
    ///   - arguments: The arguments. `null` counts as left out.
    /// - Returns: The function's result as JSON.
    /// - Throws: `AirportDataError.invalidInput` for an unknown tool or arguments that do not match
    ///   its schema, `.dataUnavailable` if the dataset cannot be loaded, or whatever the function throws.
    public static func executeTool(name: String, arguments: [String: JSONValue] = [:]) throws -> JSONValue {
        guard let tool = toolsByName[name] else {
            let known = airportTools.map(\.name).joined(separator: ", ")
            throw AirportDataError.invalidInput("Unknown tool: \(name.prefix(64)). Available tools: \(known)")
        }
        let checked = try ToolArguments(arguments, for: tool)
        // Some functions find nothing without the dataset. A model must not take that for an answer.
        try load()
        return try dispatch(name, checked)
    }

    /// Runs a tool call with the arguments and the result as JSON text, as LLM APIs send them.
    public static func executeTool(name: String, argumentsJSON: String) throws -> String {
        guard let arguments = try? JSONDecoder().decode([String: JSONValue].self, from: Data(argumentsJSON.utf8)) else {
            throw AirportDataError.invalidInput("Invalid arguments for \(name.prefix(64)): expected a JSON object")
        }
        let result = try executeTool(name: name, arguments: arguments)
        // Older encoders reject a bare number, string or Boolean, so encode an array and unwrap it.
        let data = try JSONEncoder().encode([result])
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }

    private static func dispatch(_ name: String, _ args: ToolArguments) throws -> JSONValue {
        switch name {
        case "getAirportByIata": return json(try getAirportByIata(args.string("iataCode")))
        case "getAirportByIcao": return json(try getAirportByIcao(args.string("icaoCode")))
        case "getAirportByCountryCode": return json(try getAirportByCountryCode(args.string("countryCode")))
        case "getAirportByContinent": return json(try getAirportByContinent(args.string("continentCode")))
        case "searchByName": return json(try searchByName(args.string("query")))
        case "getAirportsByType": return json(try getAirportsByType(args.string("type"), limit: args.int("limit")))
        case "getAutocompleteSuggestions": return json(getAutocompleteSuggestions(args.string("query")))
        case "getAirportsByTimezone": return json(try getAirportsByTimezone(args.string("timezone")))
        case "getAirportsByCity": return json(try getAirportsByCity(args.string("city")))
        case "getAirportsByCityCode": return json(try getAirportsByCityCode(args.string("cityCode")))
        case "findAirports": return json(findAirports(args.filter))
        case "getAirportCount": return .number(Double(getAirportCount(args.filter)))
        case "getLargestAirportsByContinent":
            return json(
                try getLargestAirportsByContinent(
                    args.string("continentCode"),
                    limit: args.int("limit") ?? 10,
                    sortBy: args.optionalString("sortBy").flatMap(AirportSortKey.init) ?? .runway
                ))
        case "getMultipleAirports":
            return .array(getMultipleAirports(args.strings("codes") ?? []).map { $0.map(\.json) ?? .null })

        case "findNearbyAirports":
            return .array(
                try findNearbyAirports(
                    latitude: args.number("lat"),
                    longitude: args.number("lon"),
                    radiusKm: args.optionalNumber("radiusKm") ?? 100,
                    limit: args.int("limit")
                ).map(\.json))
        case "findNearestAirport":
            return try findNearestAirport(
                latitude: args.number("lat"), longitude: args.number("lon"), filter: args.filter
            )?.json ?? .null
        case "search":
            let options = SearchOptions(
                limit: args.int("limit") ?? 10,
                scheduledOnly: args.bool("scheduledOnly") ?? false,
                types: args.strings("types"),
                countryCode: args.optionalString("country_code"),
                fuzzy: args.bool("fuzzy") ?? true
            )
            return .array(
                try search(args.string("query"), options: options).map {
                    $0.airport.json.adding(["score": .number($0.score), "matchType": .string($0.matchType.rawValue)])
                })

        case "calculateDistance":
            return .number(try calculateDistance(args.string("code1"), args.string("code2")))
        case "calculateDistanceMatrix":
            let matrix = try calculateDistanceMatrix(args.strings("codes") ?? [])
            return [
                "airports": .array(
                    matrix.airports.map {
                        [
                            "code": .string($0.code), "name": .string($0.name),
                            "iata": .string($0.iata), "icao": .string($0.icao),
                        ]
                    }),
                "distances": .object(matrix.distances.mapValues { .object($0.mapValues(JSONValue.number)) }),
            ]
        case "validateIataCode": return .bool(validateIataCode(args.string("code")))
        case "validateIcaoCode": return .bool(validateIcaoCode(args.string("code")))
        case "isAirportOperational": return .bool(try isAirportOperational(args.string("code")))
        case "getAirportLinks":
            let links = try getAirportLinks(args.string("code"))
            func link(_ url: String?) -> JSONValue { url.map(JSONValue.string) ?? .null }
            return [
                "website": link(links.website), "wikipedia": link(links.wikipedia),
                "flightradar24": link(links.flightradar24), "radarbox": link(links.radarbox),
                "flightaware": link(links.flightaware),
            ]

        case "getAirportStatsByCountry":
            let stats = try getAirportStatsByCountry(args.string("countryCode"))
            return json(
                total: stats.total, byType: stats.byType, scheduled: stats.withScheduledService,
                runway: stats.averageRunwayLength, elevation: stats.averageElevation, timezones: stats.timezones
            )
        case "getAirportStatsByContinent":
            let stats = try getAirportStatsByContinent(args.string("continentCode"))
            return json(
                total: stats.total, byType: stats.byType, scheduled: stats.withScheduledService,
                runway: stats.averageRunwayLength, elevation: stats.averageElevation, timezones: stats.timezones
            ).adding(["byCountry": counts(stats.byCountry)])

        case "getUtcOffset": return .number(try getUtcOffset(args.string("code"), at: args.date()))
        case "getLocalTime":
            let time = try getLocalTime(args.string("code"), at: args.date())
            return [
                "timeZone": .string(time.timeZone), "iso": .string(time.iso), "date": .string(time.date),
                "time": .string(time.time), "utcOffset": .number(time.utcOffset),
                "utcOffsetString": .string(time.utcOffsetString), "isDst": .bool(time.isDst),
            ]
        case "formatAirportTime":
            // As in JS, one given style leaves out the other part; with none, both have a default.
            let dateStyle = args.style("dateStyle")
            let timeStyle = args.style("timeStyle")
            let unset = dateStyle == nil && timeStyle == nil
            return .string(
                try formatAirportTime(
                    args.string("code"),
                    at: args.date(),
                    locale: Locale(identifier: args.optionalString("locale") ?? "en_US"),
                    dateStyle: dateStyle ?? (unset ? .medium : .none),
                    timeStyle: timeStyle ?? (unset ? .short : .none)
                ))

        default:
            // ToolSchemas.swift was regenerated with a tool that has no case above.
            throw AirportDataError.invalidInput("Tool \(name) is not implemented")
        }
    }

    // MARK: - Results

    private static func json(_ airports: [Airport]) -> JSONValue { .array(airports.map(\.json)) }

    private static func counts(_ values: [String: Int]) -> JSONValue {
        .object(values.mapValues { .number(Double($0)) })
    }

    private static func json(
        total: Int, byType: [String: Int], scheduled: Int, runway: Double, elevation: Double, timezones: [String]
    ) -> JSONValue {
        [
            "total": .number(Double(total)), "byType": counts(byType),
            "withScheduledService": .number(Double(scheduled)),
            "averageRunwayLength": .number(runway), "averageElevation": .number(elevation),
            "timezones": .array(timezones.map(JSONValue.string)),
        ]
    }
}

extension JSONValue {
    fileprivate func adding(_ fields: [String: JSONValue]) -> JSONValue {
        guard case .object(let own) = self else { return self }
        return .object(own.merging(fields) { $1 })
    }
}

extension Airport {
    /// The same object as `Codable` writes, without going through an encoder.
    var json: JSONValue {
        func number(_ value: Int?) -> JSONValue { value.map { .number(Double($0)) } ?? .null }
        return [
            "iata": .string(iata), "icao": .string(icao), "faa_code": .string(faaCode),
            "time": .string(time), "utc": .number(utcSnapshot),
            "country_code": .string(countryCode), "continent": .string(continent),
            "airport": .string(airport), "city": .string(city), "city_code": .string(cityCode),
            "latitude": .number(latitude), "longitude": .number(longitude),
            "elevation_ft": number(elevationFt), "runway_length": number(runwayLength),
            "type": .string(type), "scheduled_service": .bool(scheduledService),
            "wikipedia": .string(wikipedia), "website": .string(website),
            "flightradar24_url": .string(flightradar24Url), "radarbox_url": .string(radarboxUrl),
            "flightaware_url": .string(flightawareUrl),
        ]
    }
}

extension AirportWithDistance {
    fileprivate var json: JSONValue { airport.json.adding(["distance": .number(distance)]) }
}

/// Arguments that have been checked against a tool's schema and normalized as the check read them.
private struct ToolArguments {
    /// Longest string accepted for any argument, whatever its schema says.
    private static let maxStringLength = 1000

    private var values: [String: JSONValue] = [:]

    init(_ arguments: [String: JSONValue], for tool: AirportTool) throws {
        guard case .object(let properties)? = tool.parameters["properties"] else {
            throw AirportDataError.invalidInput("Tool \(tool.name) has no schema")
        }
        var problems = arguments.keys.filter { properties[$0] == nil }.sorted()
            .map { "\($0.prefix(64)) is not an argument of this tool" }
        let given = arguments.filter { $0.value != .null }
        if case .array(let required)? = tool.parameters["required"] {
            for case .string(let key) in required where given[key] == nil { problems.append("\(key) is required") }
        }
        for (key, value) in given.sorted(by: { $0.key < $1.key }) {
            guard let schema = properties[key] else { continue }
            do {
                values[key] = try Self.check(value, schema, name: key, path: key)
            } catch let problem as Problem {
                problems.append(problem.text)
            }
        }
        guard problems.isEmpty else {
            throw AirportDataError.invalidInput(
                "Invalid arguments for \(tool.name): \(problems.joined(separator: "; "))")
        }
    }

    // MARK: Reading. Required arguments are present and typed once the check has passed.

    func optionalString(_ key: String) -> String? {
        if case .string(let value)? = values[key] { return value }
        return nil
    }
    func optionalNumber(_ key: String) -> Double? {
        if case .number(let value)? = values[key] { return value }
        return nil
    }
    func string(_ key: String) -> String { optionalString(key) ?? "" }
    func number(_ key: String) -> Double { optionalNumber(key) ?? .nan }
    /// Rounded up, which only matters for `min_runway_ft`: the schema makes it a number, not an integer.
    func int(_ key: String) -> Int? { optionalNumber(key).map { Int(exactly: $0.rounded(.up)) ?? .max } }
    func bool(_ key: String) -> Bool? {
        if case .bool(let value)? = values[key] { return value }
        return nil
    }
    func strings(_ key: String) -> [String]? {
        guard case .array(let items)? = values[key] else { return nil }
        return items.compactMap { if case .string(let value) = $0 { return value } else { return nil } }
    }

    var filter: AirportFilter {
        AirportFilter(
            countryCode: optionalString("country_code"),
            continent: optionalString("continent"),
            type: optionalString("type"),
            hasScheduledService: bool("has_scheduled_service"),
            minRunwayFt: int("min_runway_ft"),
            cityCode: optionalString("city_code"),
            time: optionalString("time")
        )
    }

    func style(_ key: String) -> DateFormatter.Style? {
        optionalString(key).flatMap { ["full": .full, "long": .long, "medium": .medium, "short": .short][$0] }
    }

    /// The `date` argument, or now.
    func date() throws -> Date {
        guard let text = optionalString("date")?.trimmingCharacters(in: .whitespacesAndNewlines) else { return Date() }
        // The formatter ignores text after the date, so check the whole form first.
        let day = "[0-9]{4}-[0-9]{2}-[0-9]{2}"
        let dateTime = "\(day)T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})"
        if text.range(of: "^(\(day)|\(dateTime))$", options: .regularExpression) != nil {
            let formatter = ISO8601DateFormatter()
            // A date alone means midnight UTC. The formatter turns February 31 into March 3, so
            // the day must also come back unchanged.
            let midnight = "\(text.prefix(10))T00:00:00Z"
            if let start = formatter.date(from: midnight), formatter.string(from: start) == midnight {
                if text.contains(".") { formatter.formatOptions.insert(.withFractionalSeconds) }
                if let date = text.contains("T") ? formatter.date(from: text) : start { return date }
            }
        }
        throw AirportDataError.invalidInput(
            "Invalid date. Provide an ISO 8601 date-time with \"Z\" or a UTC offset, e.g. \"2026-07-01T09:00:00Z\""
        )
    }

    // MARK: Checking

    private struct Problem: Error {
        let text: String
        init(_ text: String) { self.text = text }
    }

    /// Checks a value against the JSON Schema keywords that the tools use, and returns it as the
    /// library will read it: enum and pattern strings trimmed, continents uppercase, types lowercase.
    private static func check(_ value: JSONValue, _ schema: JSONValue, name: String, path: String) throws -> JSONValue {
        func limit(_ keyword: String) -> Double? {
            if case .number(let limit)? = schema[keyword] { return limit }
            return nil
        }
        func require(_ condition: Bool, _ problem: @autoclosure () -> String) throws {
            if !condition { throw Problem("\(path) \(problem())") }
        }
        func shown(_ limit: Double) -> String { "\(JSONValue.number(limit).anyValue)" }

        switch (schema["type"], value) {
        case (.string("string")?, .string(let text)):
            let length = Double(text.unicodeScalars.count)
            let longest = limit("maxLength") ?? Double(maxStringLength)
            try require(length <= longest, "must have at most \(shown(longest)) characters")
            if let min = limit("minLength") {
                try require(length >= min, "must have at least \(shown(min)) characters")
            }
            var normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if name == "continent" || name == "continentCode" { normalized = normalized.uppercased() }
            if name == "type" || name == "types" { normalized = normalized.lowercased() }
            var isNormalized = false
            if case .string(let pattern)? = schema["pattern"] {
                isNormalized = true
                try require(
                    normalized.range(of: pattern, options: .regularExpression) != nil, "does not match \(pattern)"
                )
            }
            if case .array(let allowed)? = schema["enum"] {
                isNormalized = true
                let names = allowed.compactMap { $0.anyValue as? String }
                try require(names.contains(normalized), "must be one of \(names.joined(separator: ", "))")
            }
            return .string(isNormalized ? normalized : text)

        case (.string("number")?, .number(let number)), (.string("integer")?, .number(let number)):
            try require(number.isFinite, "must be a finite number")
            if schema["type"] == .string("integer") {
                try require(number == number.rounded(), "must be an integer")
            }
            if let min = limit("minimum") { try require(number >= min, "must be >= \(shown(min))") }
            if let max = limit("maximum") { try require(number <= max, "must be <= \(shown(max))") }
            return value

        case (.string("boolean")?, .bool):
            return value

        case (.string("array")?, .array(let items)):
            let count = Double(items.count)
            if let min = limit("minItems") { try require(count >= min, "must have at least \(shown(min)) item(s)") }
            if let max = limit("maxItems") { try require(count <= max, "must have at most \(shown(max)) item(s)") }
            guard let itemSchema = schema["items"] else { return value }
            return .array(
                try items.enumerated().map {
                    try check($0.element, itemSchema, name: name, path: "\(path)[\($0.offset)]")
                })

        default:
            throw Problem("\(path) must be of type \(schema["type"]?.anyValue as? String ?? "unknown")")
        }
    }
}
