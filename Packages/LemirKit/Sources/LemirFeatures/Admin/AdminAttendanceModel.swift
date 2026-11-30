import Foundation
import LemirCore
import Observation

public struct AdminAttendanceQuery: Equatable, Sendable {
    public var first: LocalDay
    public var last: LocalDay
    /// Empty means everyone.
    public var userNames: [String]

    public init(first: LocalDay, last: LocalDay, userNames: [String] = []) {
        self.first = first
        self.last = last
        self.userNames = userNames
    }
}

public enum AdminAttendanceMessage: Equatable, Sendable {
    case invalid(AdminAttendanceIssue)
    case saved
    /// Accepted; the record appears shortly.
    case queued
    case failure(AppError)
}

/// The administrator's view of everyone's attendance.
@MainActor @Observable
public final class AdminAttendanceModel {
    public typealias Records = PagedListModel<AdminAttendanceQuery, AttendanceRecord>
    static let pageSize = 30
    static let queuedRefreshDelay = Duration.milliseconds(1500)

    public let records: Records
    public var draft: AdminAttendanceQuery
    public private(set) var shifts: [Shift] = []
    public private(set) var employees: [NamedRecord] = []
    public private(set) var facilities: [Facility] = []
    public private(set) var overtime: [OvertimeEntry] = []
    public private(set) var isWorking = false
    public var message: AdminAttendanceMessage?

    private let repository: any AdminAttendanceRepository
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        repository: any AdminAttendanceRepository,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.repository = repository
        self.now = now
        self.sleep = sleep
        let today = VNTime.day(of: now())
        let query = AdminAttendanceQuery(first: today.calendarMonth.firstDay, last: today)
        draft = query
        records = Records(query: query) { query, page in
            try await repository.records(
                from: query.first, to: query.last, userNames: query.userNames, page: page, size: Self.pageSize
            )
        }
    }

    public var today: LocalDay { VNTime.day(of: now()) }
    public var activeShifts: [Shift] { shifts.filter(\.isActive) }

    public func shift(_ id: Int?) -> Shift? {
        shifts.first { $0.id == id }
    }

    public func overtime(for record: AttendanceRecord) -> RecordOvertime {
        OvertimePlanner.group(overtime, records: [record], shifts: shifts)[record.id] ?? RecordOvertime()
    }

    public func load() async {
        async let list: Void = records.start()
        async let setup: Void = loadSetup()
        async let extra: Void = loadOvertime()
        _ = await (list, setup, extra)
    }

    public func applyDraft() async {
        if draft.last < draft.first { draft.last = draft.first }
        async let list: Void = records.apply(draft)
        async let extra: Void = loadOvertime()
        _ = await (list, extra)
    }

    public func refresh() async {
        async let list: Void = records.refresh()
        async let setup: Void = loadSetup()
        async let extra: Void = loadOvertime()
        _ = await (list, setup, extra)
    }

    private func loadSetup() async {
        do {
            async let shifts = repository.shifts()
            async let employees = repository.employees()
            async let facilities = repository.facilities()
            self.shifts = try await shifts
            self.employees = try await employees
            self.facilities = try await facilities
        } catch {
            report(error)
        }
    }

    /// Overtime comes per month; collect every month the filter touches.
    private func loadOvertime() async {
        let query = records.query
        var months: [LocalMonth] = []
        var month = query.first.calendarMonth
        while month <= query.last.calendarMonth, months.count < 12 {
            months.append(month)
            month = month.adding(months: 1)
        }
        var entries: [OvertimeEntry] = []
        for month in months {
            // Optional detail: the list is useful without it.
            entries += (try? await repository.overtimes(month: month, userNames: query.userNames)) ?? []
        }
        if query == records.query { overtime = entries }
    }

    // MARK: Writes

    @discardableResult
    public func assign(shiftID: Int, to record: AttendanceRecord) async -> Bool {
        await write { try await repository.assignShift(shiftID, toRecord: record.id) }
    }

    public func edit(
        _ record: AttendanceRecord, checkIn: Date?, checkOut: Date?, shiftID: Int?, reason: String
    ) async -> Bool {
        switch AdminAttendanceRules.edit(
            of: record, checkIn: checkIn, checkOut: checkOut, shiftID: shiftID, reason: reason
        ) {
        case let .success(edit):
            return await write { try await repository.update(recordID: record.id, edit) }
        case let .failure(rejection):
            message = .invalid(rejection.issue)
            return false
        }
    }

    public func recordManually(_ entry: ManualAttendance) async -> Bool {
        switch AdminAttendanceRules.request(entry, shifts: shifts, today: today) {
        case let .success(request):
            return await write(queued: true) { try await repository.record(request) }
        case let .failure(rejection):
            message = .invalid(rejection.issue)
            return false
        }
    }

    public func saveShift(_ shift: Shift?, name: String, start: TimeOfDay, end: TimeOfDay) async -> Bool {
        guard !name.isBlank else {
            message = .invalid(.missingShiftName)
            return false
        }
        return await write {
            try await repository.saveShift(id: shift?.id, name: name, start: start, end: end)
        }
    }

    public func toggle(_ shift: Shift) async {
        _ = await write { try await repository.toggleShift(id: shift.id) }
    }

    public func bulkAssign(first: LocalDay, last: LocalDay, assignments: [Int: Int]) async -> Bool {
        if let issue = AdminAttendanceRules.bulkIssue(
            first: first, last: last, assignmentCount: assignments.count, today: today
        ) {
            message = .invalid(issue)
            return false
        }
        return await write(queued: true) {
            try await repository.bulkAssign(first: first, last: last, assignments: assignments)
        }
    }

    public func export() async -> ExportedSheet? {
        guard !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            return try await repository.export(from: records.query.first, to: records.query.last)
        } catch {
            report(error)
            return nil
        }
    }

    private func write(queued: Bool = false, _ operation: () async throws -> Void) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        message = nil
        do {
            try await operation()
        } catch {
            report(error)
            if AppError(error) == .conflict { await refresh() }
            return false
        }
        message = queued ? .queued : .saved
        // Queued writes land shortly after the response.
        if queued { try? await sleep(Self.queuedRefreshDelay) }
        await refresh()
        return true
    }

    private func report(_ error: any Error) {
        let failure = AppError(error)
        if failure != .cancelled { message = .failure(failure) }
    }
}
