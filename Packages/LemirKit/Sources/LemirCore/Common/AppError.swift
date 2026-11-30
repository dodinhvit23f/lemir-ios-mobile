import Foundation

/// The only error type that crosses the repository boundary.
public enum AppError: Error, Equatable, Sendable {
    /// The request never reached the server.
    case offline
    /// The session is no longer valid.
    case unauthorized
    case forbidden
    /// Someone else changed the record first (optimistic lock).
    case conflict
    case notFound(code: String?)
    /// A business or validation rejection. `codes` holds backend keys such as
    /// `ERROR_AUTH_007` or `phone_duplicate`; `fields` maps field name to message.
    case rejected(codes: [String], fields: [String: String])
    case server(status: Int)
    case invalidResponse
    /// A write failed in transit, so it may or may not have been applied.
    case outcomeUnknown
    case cancelled
    case configuration(String)

    public static func code(_ code: String) -> AppError {
        .rejected(codes: [code], fields: [:])
    }

    public func has(_ code: String) -> Bool {
        switch self {
        case let .rejected(codes, fields):
            codes.contains(code) || fields.values.contains(code)
        case let .notFound(found):
            found == code
        default:
            false
        }
    }

    /// Wraps any thrown error so callers only ever deal with `AppError`.
    public init(_ error: any Error) {
        if let known = error as? AppError {
            self = known
        } else if error is CancellationError {
            self = .cancelled
        } else {
            self = .invalidResponse
        }
    }
}
