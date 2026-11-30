import Foundation

public enum OvertimeSlot: Hashable, Sendable {
    /// Before the shift.
    case early
    /// After the shift.
    case late
}

/// A record's logged overtime. At most one entry per side may be added.
public struct RecordOvertime: Equatable, Sendable {
    public var early: OvertimeEntry?
    public var late: OvertimeEntry?
    /// Older data with more than one entry per side is still shown.
    public var extra: [OvertimeEntry]

    public init(early: OvertimeEntry? = nil, late: OvertimeEntry? = nil, extra: [OvertimeEntry] = []) {
        self.early = early
        self.late = late
        self.extra = extra
    }

    public func isTaken(_ slot: OvertimeSlot) -> Bool {
        slot == .early ? early != nil : late != nil
    }

    public var all: [OvertimeEntry] { [early, late].compactMap { $0 } + extra }
}

/// What the manual overtime form asks for.
public struct OvertimeInput: Equatable, Sendable {
    public var day: LocalDay
    public var start: TimeOfDay?
    /// `00:00` after a later start means midnight at the end of the day.
    public var end: TimeOfDay?
    /// Runs from the shift end into the next morning.
    public var isOvernight: Bool
    public var reason: String

    public init(day: LocalDay, start: TimeOfDay? = nil, end: TimeOfDay? = nil, isOvernight: Bool = false, reason: String = "") {
        self.day = day
        self.start = start
        self.end = end
        self.isOvernight = isOvernight
        self.reason = reason
    }
}

public enum OvertimeIssue: Error, Equatable, Sendable {
    case outsideWindow(days: Int)
    case noRecord
    case noShift
    case noCheckOut
    case missingTimes
    case endNotAfterStart
    case overlapsNextShift
    case inFuture
    case slotTaken(OvertimeSlot)
    case reasonTooLong(maximum: Int)
}

public enum OvertimePlanner {
    public static let reasonLimit = 100
    public static let backdateDays = 14

    public static func isLoggable(_ day: LocalDay, today: LocalDay) -> Bool {
        day <= today && day >= today.adding(days: -backdateDays)
    }

    /// From check-in to the shift start, when the user arrived before it.
    public static func earlyRange(_ record: AttendanceRecord, _ shift: Shift) -> TimeRange? {
        guard let checkIn = record.checkIn.map(ShiftTiming.flooredToMinute) else { return nil }
        let start = shift.range(on: record.day).start
        return checkIn < start ? TimeRange(start: checkIn, end: start) : nil
    }

    /// From the shift end to check-out, when the user stayed after it.
    public static func lateRange(_ record: AttendanceRecord, _ shift: Shift) -> TimeRange? {
        guard let checkOut = record.checkOut.map(ShiftTiming.flooredToMinute) else { return nil }
        let end = shift.range(on: record.day).end
        return checkOut > end ? TimeRange(start: end, end: checkOut) : nil
    }

    /// The server takes one calendar day per entry, so ranges are cut at midnight.
    public static func splitByDay(_ range: TimeRange) -> [TimeRange] {
        var parts: [TimeRange] = []
        var cursor = range.start
        while cursor < range.end {
            let midnight = VNTime.date(VNTime.day(of: cursor).adding(days: 1))
            let end = min(range.end, midnight)
            parts.append(TimeRange(start: cursor, end: end))
            cursor = end
        }
        return parts
    }

    public static func slot(of range: TimeRange, shift: Shift, day: LocalDay) -> OvertimeSlot? {
        let bounds = shift.range(on: day)
        if range.end <= bounds.start { return .early }
        if range.start >= bounds.end { return .late }
        return nil
    }

    /// Sorts each record's entries into the early and late slots.
    public static func group(
        _ entries: [OvertimeEntry], records: [AttendanceRecord], shifts: [Shift]
    ) -> [Int: RecordOvertime] {
        let byRecord = Dictionary(grouping: entries, by: \.attendanceID)
        var result: [Int: RecordOvertime] = [:]
        for record in records {
            guard let own = byRecord[record.id] else { continue }
            let shift = shifts.first { $0.id == record.shiftID }
            var grouped = RecordOvertime()
            for (index, entry) in own.sorted(by: { $0.range.start < $1.range.start }).enumerated() {
                // Without the shift, fall back to order: first is early, second late.
                let slot = shift.map { slot(of: entry.range, shift: $0, day: record.day) }
                    ?? (index == 0 ? .early : .late)
                if slot == .early, grouped.early == nil {
                    grouped.early = entry
                } else if slot == .late, grouped.late == nil {
                    grouped.late = entry
                } else {
                    grouped.extra.append(entry)
                }
            }
            result[record.id] = grouped
        }
        return result
    }

    /// Validates the form and returns the entries to post, one per calendar day.
    public static func plan(
        _ input: OvertimeInput,
        record: AttendanceRecord?,
        shift: Shift?,
        logged: RecordOvertime,
        nextDayLogged: RecordOvertime = RecordOvertime(),
        now: Date
    ) throws(OvertimeIssue) -> [OvertimeRequest] {
        guard isLoggable(input.day, today: VNTime.day(of: now)) else {
            throw .outsideWindow(days: backdateDays)
        }
        guard let record else { throw .noRecord }
        guard let shift else { throw .noShift }
        guard record.checkOut != nil else { throw .noCheckOut }
        let reason = input.reason.trimmed
        guard reason.count <= reasonLimit else { throw .reasonTooLong(maximum: reasonLimit) }

        let ranges: [TimeRange]
        if input.isOvernight, !shift.isOvernight {
            guard let end = input.end else { throw .missingTimes }
            let bounds = shift.range(on: input.day)
            let nextMorning = VNTime.date(input.day.adding(days: 1), end)
            guard nextMorning > bounds.end else { throw .endNotAfterStart }
            guard nextMorning <= bounds.start.addingTimeInterval(86_400) else { throw .overlapsNextShift }
            ranges = splitByDay(TimeRange(start: bounds.end, end: nextMorning))
        } else {
            guard let start = input.start, let end = input.end else { throw .missingTimes }
            let from = VNTime.date(input.day, start)
            var to = VNTime.date(input.day, end)
            if to <= from, end.minutesSinceMidnight == 0 {
                to = VNTime.date(input.day.adding(days: 1))
            }
            guard to > from else { throw .endNotAfterStart }
            ranges = [TimeRange(start: from, end: to)]
        }

        guard let first = ranges.first, let last = ranges.last else { throw .endNotAfterStart }
        guard last.end <= now else { throw .inFuture }
        if let slot = slot(of: first, shift: shift, day: input.day), logged.isTaken(slot) {
            throw .slotTaken(slot)
        }
        // The part after midnight counts as the next day's early entry.
        if ranges.count > 1, nextDayLogged.isTaken(.early) { throw .slotTaken(.early) }

        return requests(ranges, reason: reason)
    }

    /// The reason is sent once: the server appends it to the day's record.
    public static func requests(_ ranges: [TimeRange], reason: String?) -> [OvertimeRequest] {
        ranges.enumerated().map { index, range in
            OvertimeRequest(range: range, reason: index == 0 && reason?.isEmpty == false ? reason : nil)
        }
    }
}

/// Overtime chosen at check-in, waiting for the check-out the server requires.
public struct PendingOvertime: Codable, Equatable, Sendable {
    public var day: LocalDay
    public var reason: String
    public var account: String

    public init(day: LocalDay, reason: String, account: String) {
        self.day = day
        self.reason = reason
        self.account = account
    }
}
