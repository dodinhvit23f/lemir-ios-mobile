import Foundation
import LemirCore

public actor FakeAttendanceRepository: AttendanceRepository {
    public var facilityList: [Facility] = []
    public var shiftList: [Shift] = []
    /// Successive answers per day; the last one repeats.
    private var recordQueues: [LocalDay: [AttendanceRecord?]] = [:]
    public var overtimeList: [OvertimeEntry] = []
    public var overtimeListFailure: AppError?
    public var submitFailure: AppError?
    /// Fails the n-th overtime post (0-based).
    public var failingPost: Int?
    public private(set) var submissions: [CheckInSubmission] = []
    public private(set) var posted: [OvertimeRequest] = []
    public private(set) var recordCalls = 0

    public init() {}

    public func set(facilities: [Facility] = [], shifts: [Shift] = []) {
        facilityList = facilities
        shiftList = shifts
    }

    public func set(records: [AttendanceRecord?], on day: LocalDay) { recordQueues[day] = records }
    public func set(overtimes: [OvertimeEntry]) { overtimeList = overtimes }
    public func set(overtimeListFailure: AppError?) { self.overtimeListFailure = overtimeListFailure }
    public func set(submitFailure: AppError?) { self.submitFailure = submitFailure }
    public func set(failingPost: Int?) { self.failingPost = failingPost }

    public func facilities() async throws -> [Facility] { facilityList }
    public func shifts() async throws -> [Shift] { shiftList }

    public func records(from first: LocalDay, to last: LocalDay, page: Int, size: Int) async throws -> Page<AttendanceRecord> {
        guard first == last else {
            let rows = recordQueues.values.compactMap { $0.first ?? nil }.sorted { $0.day > $1.day }
            return Page(items: rows, index: page, size: size, totalPages: 1)
        }
        recordCalls += 1
        var queue = recordQueues[first] ?? []
        let record = queue.first ?? nil
        if queue.count > 1 {
            queue.removeFirst()
            recordQueues[first] = queue
        }
        return Page(items: record.map { [$0] } ?? [], index: 0, size: size, totalPages: 1)
    }

    public func submit(_ submission: CheckInSubmission) async throws {
        submissions.append(submission)
        if let submitFailure { throw submitFailure }
    }

    public func timeLack(month: LocalMonth) async throws -> TimeLack { TimeLack(remainingMissing: 13) }

    public func overtimes(month: LocalMonth) async throws -> [OvertimeEntry] {
        if let overtimeListFailure { throw overtimeListFailure }
        return overtimeList
    }

    public func add(_ request: OvertimeRequest) async throws {
        if posted.count == failingPost { throw AppError.code("ERROR_ATTENDANCE_031") }
        posted.append(request)
    }

    public func deleteOvertime(id: Int) async throws {
        overtimeList.removeAll { $0.id == id }
    }
}

public struct FakeLocationProvider: LocationProviding {
    private let list: [LocationUpdate]

    public init(_ list: [LocationUpdate]) {
        self.list = list
    }

    public func updates() -> AsyncStream<LocationUpdate> {
        AsyncStream { continuation in
            list.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }
}
