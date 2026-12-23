import Foundation

/// Keeps recent `DateFormatter`s, which are slow to create. Formatting happens under the lock,
/// since a formatter is shared between callers.
final class FormatterCache: @unchecked Sendable {
    struct Key: Hashable {
        let zone: TimeZone
        let locale: Locale
        let dateStyle: DateFormatter.Style
        let timeStyle: DateFormatter.Style
        let format: String?
    }

    static let shared = FormatterCache()
    private static let capacity = 64

    private var formatters: [Key: DateFormatter] = [:]
    private let lock = NSLock()

    func string(from date: Date, with key: Key) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let cached = formatters[key] { return cached.string(from: date) }

        let formatter = DateFormatter()
        formatter.timeZone = key.zone
        formatter.locale = key.locale
        if let format = key.format {
            formatter.dateFormat = format
        } else {
            formatter.dateStyle = key.dateStyle
            formatter.timeStyle = key.timeStyle
        }
        if formatters.count >= Self.capacity { formatters.removeAll() }
        formatters[key] = formatter
        return formatter.string(from: date)
    }
}
