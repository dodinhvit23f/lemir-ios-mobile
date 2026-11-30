import Foundation

/// A day an administrator records for someone.
public struct ManualAttendance: Equatable, Sendable {
    public var employeeID: Int?
    public var shiftID: Int?
    public var facilityID: Int?
    public var day: LocalDay
    public var checkIn: TimeOfDay?
    public var checkOut: TimeOfDay?
    public var reason: String

    public init(
        employeeID: Int? = nil, shiftID: Int? = nil, facilityID: Int? = nil, day: LocalDay,
        checkIn: TimeOfDay? = nil, checkOut: TimeOfDay? = nil, reason: String = ""
    ) {
        self.employeeID = employeeID
        self.shiftID = shiftID
        self.facilityID = facilityID
        self.day = day
        self.checkIn = checkIn
        self.checkOut = checkOut
        self.reason = reason
    }
}

public enum AdminAttendanceIssue: Equatable, Sendable {
    case missingEmployee
    case missingShift
    case missingFacility
    case missingCheckIn
    case dayInFuture
    case checkOutNotAfterCheckIn
    case missingReason
    case reasonTooLong(maximum: Int)
    case nothingChanged
    case missingShiftName
    case rangeNotInFuture
    case rangeTooLong(days: Int)
    case noAssignments
}

/// A validated check-in and check-out pair.
public struct ManualAttendanceRequest: Equatable, Sendable {
    public var employeeID: Int
    public var shiftID: Int
    public var facilityID: Int
    public var day: LocalDay
    public var checkIn: Date
    public var checkOut: Date?
    public var reason: String
}

/// Only the changed fields of an existing record.
public struct AttendanceEdit: Equatable, Sendable {
    public var checkIn: Date?
    public var checkOut: Date?
    public var shiftID: Int?
    public var reason: String?

    public init(checkIn: Date? = nil, checkOut: Date? = nil, shiftID: Int? = nil, reason: String? = nil) {
        self.checkIn = checkIn
        self.checkOut = checkOut
        self.shiftID = shiftID
        self.reason = reason
    }
}

public enum AdminAttendanceRules {
    public static let reasonLimit = 500
    public static let bulkRangeLimit = 31

    public static func request(
        _ entry: ManualAttendance, shifts: [Shift], today: LocalDay
    ) -> Result<ManualAttendanceRequest, AdminAttendanceRejection> {
        guard let employeeID = entry.employeeID else { return .failure(.init(.missingEmployee)) }
        guard let shiftID = entry.shiftID else { return .failure(.init(.missingShift)) }
        guard let facilityID = entry.facilityID else { return .failure(.init(.missingFacility)) }
        guard entry.day <= today else { return .failure(.init(.dayInFuture)) }
        guard let start = entry.checkIn else { return .failure(.init(.missingCheckIn)) }
        let reason = entry.reason.trimmed
        guard !reason.isEmpty else { return .failure(.init(.missingReason)) }
        guard reason.count <= reasonLimit else { return .failure(.init(.reasonTooLong(maximum: reasonLimit))) }

        let checkIn = VNTime.date(entry.day, start)
        var checkOut: Date?
        if let end = entry.checkOut {
            // An overnight shift ends on the following day.
            let overnight = shifts.first { $0.id == shiftID }?.isOvernight == true
            let day = overnight && end <= start ? entry.day.adding(days: 1) : entry.day
            let date = VNTime.date(day, end)
            guard date > checkIn else { return .failure(.init(.checkOutNotAfterCheckIn)) }
            checkOut = date
        }
        return .success(ManualAttendanceRequest(
            employeeID: employeeID, shiftID: shiftID, facilityID: facilityID,
            day: entry.day, checkIn: checkIn, checkOut: checkOut, reason: reason
        ))
    }

    public static func edit(
        of record: AttendanceRecord, checkIn: Date?, checkOut: Date?, shiftID: Int?, reason: String
    ) -> Result<AttendanceEdit, AdminAttendanceRejection> {
        func changed(_ new: Date?, _ old: Date?) -> Date? {
            guard let new else { return nil }
            guard let old else { return new }
            // The form edits whole minutes.
            return ShiftTiming.flooredToMinute(new) == ShiftTiming.flooredToMinute(old) ? nil : new
        }
        let text = reason.trimmed
        guard text.count <= reasonLimit else { return .failure(.init(.reasonTooLong(maximum: reasonLimit))) }
        if let start = checkIn ?? record.checkIn, let end = checkOut ?? record.checkOut, end <= start {
            return .failure(.init(.checkOutNotAfterCheckIn))
        }
        let edit = AttendanceEdit(
            checkIn: changed(checkIn, record.checkIn),
            checkOut: changed(checkOut, record.checkOut),
            shiftID: shiftID == record.shiftID ? nil : shiftID,
            reason: text.isEmpty ? nil : text
        )
        if edit.checkIn == nil, edit.checkOut == nil, edit.shiftID == nil {
            return .failure(.init(.nothingChanged))
        }
        return .success(edit)
    }

    /// Shift assignment over a future range of at most 31 days.
    public static func bulkIssue(
        first: LocalDay, last: LocalDay, assignmentCount: Int, today: LocalDay
    ) -> AdminAttendanceIssue? {
        if first <= today || last < first { return .rangeNotInFuture }
        if first.days(to: last) + 1 > bulkRangeLimit { return .rangeTooLong(days: bulkRangeLimit) }
        return assignmentCount == 0 ? .noAssignments : nil
    }
}

public struct AdminAttendanceRejection: Error, Equatable, Sendable {
    public var issue: AdminAttendanceIssue

    public init(_ issue: AdminAttendanceIssue) {
        self.issue = issue
    }
}

public struct ExportedSheet: Equatable, Sendable {
    public var url: URL
    public var recordCount: Int
    public var fileName: String

    public init(url: URL, recordCount: Int, fileName: String) {
        self.url = url
        self.recordCount = recordCount
        self.fileName = fileName
    }
}

public protocol AdminAttendanceRepository: Sendable {
    /// Newest first. An empty `userNames` means everyone. `page` is 0-based.
    func records(
        from first: LocalDay, to last: LocalDay, userNames: [String], page: Int, size: Int
    ) async throws -> Page<AttendanceRecord>
    /// Every shift, active or not.
    func shifts() async throws -> [Shift]
    func saveShift(id: Int?, name: String, start: TimeOfDay, end: TimeOfDay) async throws
    func toggleShift(id: Int) async throws
    func assignShift(_ shiftID: Int, toRecord recordID: Int) async throws
    func update(recordID: Int, _ edit: AttendanceEdit) async throws
    /// The server saves this asynchronously.
    func record(_ request: ManualAttendanceRequest) async throws
    func bulkAssign(first: LocalDay, last: LocalDay, assignments: [Int: Int]) async throws
    /// Every employee that can be assigned a shift.
    func employees() async throws -> [NamedRecord]
    func facilities() async throws -> [Facility]
    func overtimes(month: LocalMonth, userNames: [String]) async throws -> [OvertimeEntry]
    func export(from first: LocalDay, to last: LocalDay) async throws -> ExportedSheet
}
