import Foundation

/// Errors thrown by AirportData functions.
public enum AirportDataError: LocalizedError, Equatable {
    case noDataFound(String)
    case invalidInput(String)
    /// The dataset in the package's resources is missing or damaged.
    case dataUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .noDataFound(let message), .invalidInput(let message), .dataUnavailable(let message):
            return message
        }
    }
}
