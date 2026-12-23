import Foundation

/// Which field produced an ``AirportSearchResult`` match.
public enum SearchMatchType: String, Sendable {
    case iata
    case icao
    case cityCode = "city_code"
    case city
    case name
    case fuzzy
}

/// Options for ``AirportData/search(_:options:)``.
public struct SearchOptions: Sendable {
    /// Maximum number of results (1-100, default 10).
    public var limit: Int
    /// Only return airports with scheduled commercial service.
    public var scheduledOnly: Bool
    /// Restrict to these airport types (e.g. "large_airport"). `nil` means all.
    public var types: [String]?
    /// Restrict to a 2-letter country code (case-insensitive).
    public var countryCode: String?
    /// Allow typo-tolerant matching (default `true`).
    public var fuzzy: Bool

    public init(
        limit: Int = 10,
        scheduledOnly: Bool = false,
        types: [String]? = nil,
        countryCode: String? = nil,
        fuzzy: Bool = true
    ) {
        self.limit = limit
        self.scheduledOnly = scheduledOnly
        self.types = types
        self.countryCode = countryCode
        self.fuzzy = fuzzy
    }
}

/// An airport returned by ``AirportData/search(_:options:)``, with ranking details.
public struct AirportSearchResult: Equatable, Sendable {
    public let airport: Airport
    /// Relevance score (higher is better). Only meaningful for ordering.
    public let score: Double
    /// The field that produced the match.
    public let matchType: SearchMatchType
}

/// Text normalization shared by search and city lookups (matches airport-data-js).
enum TextNormalizer {
    private static let transliterations: [Character: String] = [
        "ø": "o", "ł": "l", "ß": "ss", "đ": "d", "æ": "ae",
        "œ": "oe", "ð": "d", "þ": "th", "ı": "i",
    ]

    /// Lowercases, strips diacritics ("Zürich" -> "zurich"), folds letters that do not
    /// decompose ("Tromsø" -> "tromso"), and collapses punctuation and whitespace.
    static func normalize(_ value: String) -> String {
        var folded = ""
        for character in value.lowercased() {
            if let replacement = transliterations[character] {
                folded += replacement
            } else {
                folded.append(character)
            }
        }
        var out = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in folded.decomposedStringWithCanonicalMapping.unicodeScalars {
            let v = scalar.value
            if v >= 0x300 && v <= 0x36F { continue }
            if (v >= 0x61 && v <= 0x7A) || (v >= 0x30 && v <= 0x39) {
                if pendingSpace && !out.isEmpty { out.append(" ") }
                pendingSpace = false
                out.append(scalar)
            } else {
                pendingSpace = true
            }
        }
        return String(out)
    }

    /// Strips qualifiers from a municipality: "Paris (Orly, Val-de-Marne)" -> "Paris".
    static func cityBase(_ city: String) -> String {
        let head = city.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "(" || $0 == "," }).first ?? ""
        return head.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Former, English and local city names that differ from the stored municipality,
/// mapped to IATA city codes. Keys are normalized.
let cityAliases: [String: [String]] = [
    // Former names
    "bangalore": ["BLR"], "bombay": ["BOM"], "madras": ["MAA"], "calcutta": ["CCU"],
    "poona": ["PNQ"], "trivandrum": ["TRV"], "cochin": ["COK"], "peking": ["BJS"],
    "canton": ["CAN"], "saigon": ["SGN"], "rangoon": ["RGN"], "kiev": ["IEV"],
    "leningrad": ["LED"],
    // English names where the data uses a local or district name
    "delhi": ["DEL"], "goa": ["GOI", "GOX"], "athens": ["ATH"], "brussels": ["BRU"],
    "taipei": ["TPE"], "nagoya": ["NGO"], "macau": ["MFM"], "macao": ["MFM"],
    "florence": ["FLR"], "venice": ["VCE"], "naples": ["NAP"], "cologne": ["CGN"],
    "saint petersburg": ["LED"], "st petersburg": ["LED"], "rio": ["RIO"], "izmir": ["IZM"],
    // Local names where the data uses the English name
    "roma": ["ROM"], "milano": ["MIL"], "moskva": ["MOW"], "wien": ["VIE"],
    "praha": ["PRG"], "lisboa": ["LIS"], "geneve": ["GVA"], "bruxelles": ["BRU"],
    "munchen": ["MUC"], "koln": ["CGN"],
]

/// Precomputed search keys, importance scores and city indexes for a dataset.
final class SearchIndex: @unchecked Sendable {
    struct Key {
        let name: String
        let nameTokens: [String]
        let city: String
        let cityBase: String
    }

    struct Scored {
        let index: Int
        var score: Double
        var matchType: SearchMatchType
    }

    let airports: [Airport]
    let keys: [Key]
    let importance: [Double]
    private let byCity: [String: [Int]]
    private let byCityCode: [String: [Int]]

    init(airports: [Airport]) {
        self.airports = airports
        var keys = [Key]()
        keys.reserveCapacity(airports.count)
        var byCity = [String: [Int]]()
        var byCityCode = [String: [Int]]()
        for (i, airport) in airports.enumerated() {
            let name = TextNormalizer.normalize(airport.airport)
            let key = Key(
                name: name,
                nameTokens: name.split(separator: " ").map(String.init),
                city: TextNormalizer.normalize(airport.city),
                cityBase: TextNormalizer.normalize(TextNormalizer.cityBase(airport.city))
            )
            if !airport.city.isEmpty {
                if !key.city.isEmpty { byCity[key.city, default: []].append(i) }
                if !key.cityBase.isEmpty && key.cityBase != key.city {
                    byCity[key.cityBase, default: []].append(i)
                }
            }
            if !airport.cityCode.isEmpty { byCityCode[airport.cityCode, default: []].append(i) }
            keys.append(key)
        }
        self.keys = keys
        self.importance = airports.map(SearchIndex.importanceScore)
        self.byCity = byCity
        self.byCityCode = byCityCode
    }

    /// Tie-breaker: large scheduled airports first, then IATA-coded, then longer runways.
    static func importanceScore(_ a: Airport) -> Double {
        var score: Double = a.iata.isEmpty ? 0 : 15
        if let runway = a.runwayLength, runway > 0 {
            score += Double(min(runway, 16000)) / 1000
        }
        switch a.type {
        case "large_airport": score += 60
        case "medium_airport": score += 30
        case "small_airport": score += 10
        case "closed": score -= 100
        default: score -= 10
        }
        if a.scheduledService { score += 40 }
        return score
    }

    /// Returns the airports at `indices`, major airports first, keeping order for ties.
    func sortedByImportance(_ indices: [Int]) -> [Airport] {
        indices.enumerated()
            .sorted { lhs, rhs in
                let (a, b) = (importance[lhs.element], importance[rhs.element])
                return a != b ? a > b : lhs.offset < rhs.offset
            }
            .map { airports[$0.element] }
    }

    /// Airports for a normalized city key (plus aliases), major airports first.
    func airports(forCity key: String) -> [Airport] {
        var seen = Set<Int>()
        var indices = [Int]()
        let fromAliases = (cityAliases[key] ?? []).flatMap { byCityCode[$0] ?? [] }
        for i in (byCity[key] ?? []) + fromAliases where seen.insert(i).inserted {
            indices.append(i)
        }
        return sortedByImportance(indices)
    }

    /// Airports for an uppercase IATA city code, major airports first.
    func airports(forCityCode code: String) -> [Airport] {
        sortedByImportance(byCityCode[code] ?? [])
    }

    /// Levenshtein distance of two ASCII byte strings, `max + 1` once it exceeds `max`.
    static func boundedEditDistance(_ a: [UInt8], _ b: [UInt8], _ max: Int) -> Int {
        if abs(a.count - b.count) > max { return max + 1 }
        var prev = Array(0...b.count)
        var curr = [Int](repeating: 0, count: b.count + 1)
        if a.isEmpty { return b.count }
        for i in 1...a.count {
            curr[0] = i
            var rowMin = curr[0]
            if !b.isEmpty {
                for j in 1...b.count {
                    let cost = a[i - 1] == b[j - 1] ? 0 : 1
                    curr[j] = Swift.min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
                    rowMin = Swift.min(rowMin, curr[j])
                }
            }
            if rowMin > max { return max + 1 }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }

    /// Shared ranking for search and autocomplete. `countryCode` must be uppercase.
    func rank(_ query: String, options: SearchOptions, countryCode: String?) -> [Scored] {
        let q = TextNormalizer.normalize(query)
        guard q.count >= 2 else { return [] }
        let qBytes = Array(q.utf8)
        let upper = query.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let qTokens = q.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        let maxEdits = q.count >= 8 ? 2 : (q.count >= 4 ? 1 : 0)
        let typeFilter: Set<String>? =
            (options.types?.isEmpty ?? true)
            ? nil : Set(options.types!.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })

        func passes(_ a: Airport) -> Bool {
            if options.scheduledOnly && !a.scheduledService { return false }
            if let types = typeFilter, !types.contains(a.type.lowercased()) { return false }
            if let cc = countryCode, a.countryCode != cc { return false }
            return true
        }

        var matchedCityCodes = cityAliases[q] ?? []
        var scored = [Scored]()

        // Multi-word typos ("john f kenedy"): every query word must match some name word,
        // as a prefix (0 edits) or within the word's own typo budget, and the summed edits
        // must stay within the whole query's budget.
        var tokenDistances = [String: Int]()
        func tokenDistance(_ token: String, _ target: String) -> Int {
            let cacheKey = token + " " + target
            if let d = tokenDistances[cacheKey] { return d }
            var d = 0
            if !target.hasPrefix(token) {
                let budget = token.utf8.count >= 8 ? 2 : (token.utf8.count >= 4 ? 1 : 0)
                d = Self.boundedEditDistance(Array(token.utf8), Array(target.utf8), budget)
                if d > budget { d = maxEdits + 1 }
            }
            tokenDistances[cacheKey] = d
            return d
        }
        // Every query word must match a different name word; the edits add up and the total
        // must stay within the query's budget ("john f kenedy" -> John F. Kennedy, but not
        // "john john kenedy", which has one "john" too many). The cheapest assignment wins.
        func multiTokenDistance(_ nameTokens: [String]) -> Int {
            if qTokens.count > nameTokens.count { return maxEdits + 1 }
            var candidates: [[(d: Int, j: Int)]] = []
            for t in qTokens {
                let options = nameTokens.indices
                    .map { j in (d: tokenDistance(t, nameTokens[j]), j: j) }
                    .filter { $0.d <= maxEdits }
                    .sorted { $0.d != $1.d ? $0.d < $1.d : $0.j < $1.j }
                if options.isEmpty { return maxEdits + 1 }
                candidates.append(options)
            }
            // Words with the fewest options first, so dead ends are found early.
            let order = candidates.indices.sorted {
                candidates[$0].count != candidates[$1].count ? candidates[$0].count < candidates[$1].count : $0 < $1
            }
            var best = maxEdits + 1
            var used = [Bool](repeating: false, count: nameTokens.count)
            func assign(_ pos: Int, _ total: Int) {
                if total >= best { return }
                if pos == order.count {
                    best = total
                    return
                }
                for option in candidates[order[pos]] {
                    if total + option.d >= best { break }
                    if used[option.j] { continue }
                    used[option.j] = true
                    assign(pos + 1, total + option.d)
                    used[option.j] = false
                }
            }
            assign(0, 0)
            return best
        }

        for (i, a) in airports.enumerated() {
            guard passes(a) else { continue }
            let key = keys[i]
            let hasCity = !key.city.isEmpty
            var score = -1.0
            var matchType = SearchMatchType.name

            if !a.iata.isEmpty && a.iata == upper {
                score = 10000
                matchType = .iata
            } else if !a.icao.isEmpty && a.icao == upper {
                score = 9500
                matchType = .icao
            } else if !a.cityCode.isEmpty && a.cityCode == upper && upper.count == 3 {
                score = 9000
                matchType = .cityCode
            } else if hasCity && (key.city == q || key.cityBase == q) {
                score = 8000
                matchType = .city
                if !a.cityCode.isEmpty && a.type != "closed" && !matchedCityCodes.contains(a.cityCode) {
                    matchedCityCodes.append(a.cityCode)
                }
            } else if hasCity && key.city.hasPrefix(q) {
                score = 7000
                matchType = .city
            } else if key.name.hasPrefix(q) {
                score = 6500
                matchType = .name
            } else if qTokens.allSatisfy({ t in key.nameTokens.contains { $0.hasPrefix(t) } })
                && (qTokens.count == 1 || prefixesDistinctWords(qTokens, key.nameTokens))
            {
                score = 5000
                matchType = .name
            } else if key.name.contains(q) {
                score = 4000
                matchType = .name
            } else if hasCity && key.city.contains(q) {
                score = 4000
                matchType = .city
            } else if !a.iata.isEmpty && q.count == 2 && a.iata.hasPrefix(upper) {
                score = 3000
                matchType = .iata
            } else if !a.icao.isEmpty && upper.count >= 3 && a.icao.hasPrefix(upper) {
                score = 3000
                matchType = .icao
            } else if options.fuzzy && maxEdits > 0 {
                var best = maxEdits + 1
                if hasCity { best = Self.boundedEditDistance(qBytes, Array(key.city.utf8), maxEdits) }
                if best > 0 {
                    if qTokens.count == 1 {
                        for token in key.nameTokens {
                            best = Swift.min(best, Self.boundedEditDistance(qBytes, Array(token.utf8), maxEdits))
                            if best <= 1 { break }
                        }
                    } else {
                        best = Swift.min(best, multiTokenDistance(key.nameTokens))
                    }
                }
                if best <= maxEdits {
                    score = 1000 - Double(best) * 200
                    matchType = .fuzzy
                }
            }

            if score < 0 { continue }
            scored.append(Scored(index: i, score: score + importance[i], matchType: matchType))
        }

        // Metro expansion: an exact city match ("new york") also pulls in the other airports
        // of that city's IATA metro code (EWR is listed under "Newark" but belongs to NYC).
        if !matchedCityCodes.isEmpty {
            var position = [Int: Int]()
            for (p, s) in scored.enumerated() { position[s.index] = p }
            for code in matchedCityCodes {
                for i in byCityCode[code] ?? [] where passes(airports[i]) {
                    let score = 8000 + importance[i]
                    if let p = position[i] {
                        if scored[p].score < score {
                            scored[p].score = score
                            scored[p].matchType = .cityCode
                        }
                        continue
                    }
                    position[i] = scored.count
                    scored.append(Scored(index: i, score: score, matchType: .cityCode))
                }
            }
        }

        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        return Array(scored.prefix(options.limit))
    }
}

/// Whether each query word starts a different name word ("john john" needs two "john"s).
/// A small bipartite match: a word takes a free name word, or moves its owner elsewhere.
func prefixesDistinctWords(_ qTokens: [String], _ nameTokens: [String]) -> Bool {
    if qTokens.count > nameTokens.count { return false }
    var owner = [Int?](repeating: nil, count: nameTokens.count)  // name word -> query word
    func place(_ qi: Int, _ seen: inout [Bool]) -> Bool {
        for ni in nameTokens.indices where !seen[ni] && nameTokens[ni].hasPrefix(qTokens[qi]) {
            seen[ni] = true
            if let other = owner[ni], !place(other, &seen) { continue }
            owner[ni] = qi
            return true
        }
        return false
    }
    for qi in qTokens.indices {
        var seen = [Bool](repeating: false, count: nameTokens.count)
        if !place(qi, &seen) { return false }
    }
    return true
}

/// One key per location: the current name for a retired spelling (Europe/Kiev -> Europe/Kyiv).
func tzKey(_ name: String) -> String { tzRenames[name] ?? name }

private let tzRetiredNames: [String: [String]] = Dictionary(grouping: tzRenames.keys.sorted(), by: { tzRenames[$0]! })

/// Names to try for a stored zone, best first: the current name, its retired spellings, the
/// stored name, then the zone each of those links to in 'backward'. On Linux, Foundation
/// reads the system zoneinfo, which may lack legacy names such as America/Yellowknife
/// (Ubuntu 24.04 without tzdata-legacy); the link target loads instead.
func zoneCandidates(_ name: String) -> [String] {
    let current = tzKey(name)
    var names = [current] + (tzRetiredNames[current] ?? []) + [name]
    names += names.compactMap { tzBackwardLinks[$0] }
    var seen = Set<String>()
    return names.filter { seen.insert($0).inserted }
}
