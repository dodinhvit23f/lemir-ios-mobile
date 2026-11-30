import Foundation

public protocol AttendanceRepository: Sendable {
    /// Facilities assigned to the signed-in user.
    func facilities() async throws -> [Facility]
    /// Active shifts.
    func shifts() async throws -> [Shift]
    /// The user's own records, newest first. `page` is 0-based.
    func records(from first: LocalDay, to last: LocalDay, page: Int, size: Int) async throws -> Page<AttendanceRecord>
    /// Check-in or check-out; the server decides which, and saves asynchronously.
    func submit(_ submission: CheckInSubmission) async throws
    func timeLack(month: LocalMonth) async throws -> TimeLack
    func overtimes(month: LocalMonth) async throws -> [OvertimeEntry]
    func add(_ request: OvertimeRequest) async throws
    func deleteOvertime(id: Int) async throws
}

extension AttendanceRepository {
    public func record(on day: LocalDay) async throws -> AttendanceRecord? {
        try await records(from: day, to: day, page: 0, size: 1).items.first
    }
}

public enum LocationUpdate: Equatable, Sendable {
    case fix(Coordinate)
    case denied
    case unavailable
}

public protocol LocationProviding: Sendable {
    /// Asks for permission if needed and reports positions until cancelled.
    func updates() -> AsyncStream<LocationUpdate>
}
