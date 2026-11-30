import Foundation

public struct Facility: Identifiable, Equatable, Sendable {
    public var id: Int
    public var name: String
    public var address: String
    public var latitude: Double
    public var longitude: Double
    /// Radius in metres within which attendance is accepted.
    public var allowDistance: Int
    public var isActive: Bool

    public init(
        id: Int, name: String, address: String = "", latitude: Double, longitude: Double,
        allowDistance: Int, isActive: Bool = true
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.allowDistance = allowDistance
        self.isActive = isActive
    }
}

public struct Shift: Identifiable, Equatable, Sendable {
    public var id: Int
    public var name: String
    public var start: TimeOfDay
    public var end: TimeOfDay
    public var isActive: Bool

    public init(id: Int, name: String, start: TimeOfDay, end: TimeOfDay, isActive: Bool = true) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.isActive = isActive
    }

    /// Ends the following day.
    public var isOvernight: Bool { end.minutesSinceMidnight <= start.minutesSinceMidnight }

    /// The shift as it falls on `day`.
    public func range(on day: LocalDay) -> TimeRange {
        TimeRange(
            start: VNTime.date(day, start),
            end: VNTime.date(isOvernight ? day.adding(days: 1) : day, end)
        )
    }
}

public struct TimeRange: Equatable, Sendable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public var minutes: Int { Int(end.timeIntervalSince(start) / 60) }

    /// `18:00 - 19:30`; a range ending at the following midnight reads `- 24:00`.
    public var clockText: String {
        let endTime = VNTime.time(of: end)
        let endsAtMidnight = endTime.minutesSinceMidnight == 0 && VNTime.day(of: end) != VNTime.day(of: start)
        return "\(DateCoding.displayTime(start)) - \(endsAtMidnight ? "24:00" : DateCoding.clock(endTime))"
    }
}

public struct AttendanceRecord: Identifiable, Equatable, Sendable {
    public var id: Int
    public var userID: Int?
    public var userName: String
    public var fullName: String
    /// The working day the record belongs to.
    public var day: LocalDay
    public var checkIn: Date?
    public var checkOut: Date?
    public var shiftID: Int?
    public var insertedBy: String?
    public var updatedBy: String?
    public var reason: String?

    public init(
        id: Int, userID: Int? = nil, userName: String = "", fullName: String = "", day: LocalDay,
        checkIn: Date? = nil, checkOut: Date? = nil, shiftID: Int? = nil,
        insertedBy: String? = nil, updatedBy: String? = nil, reason: String? = nil
    ) {
        self.id = id
        self.userID = userID
        self.userName = userName
        self.fullName = fullName
        self.day = day
        self.checkIn = checkIn
        self.checkOut = checkOut
        self.shiftID = shiftID
        self.insertedBy = insertedBy
        self.updatedBy = updatedBy
        self.reason = reason
    }
}

/// A month's shortfall against assigned shifts, in minutes.
public struct TimeLack: Equatable, Sendable {
    public var totalMissing: Int
    public var overtime: Int
    public var covered: Int
    public var remainingMissing: Int
    public var extraOvertime: Int

    public init(totalMissing: Int = 0, overtime: Int = 0, covered: Int = 0, remainingMissing: Int = 0, extraOvertime: Int = 0) {
        self.totalMissing = totalMissing
        self.overtime = overtime
        self.covered = covered
        self.remainingMissing = remainingMissing
        self.extraOvertime = extraOvertime
    }
}

public struct OvertimeEntry: Identifiable, Equatable, Sendable {
    public var id: Int
    public var attendanceID: Int
    public var range: TimeRange
    public var minutes: Int
    public var userName: String?
    public var fullName: String?

    public init(id: Int, attendanceID: Int, range: TimeRange, minutes: Int? = nil, userName: String? = nil, fullName: String? = nil) {
        self.id = id
        self.attendanceID = attendanceID
        self.range = range
        self.minutes = minutes ?? range.minutes
        self.userName = userName
        self.fullName = fullName
    }
}

public struct OvertimeRequest: Equatable, Sendable {
    public var range: TimeRange
    public var reason: String?

    public init(range: TimeRange, reason: String? = nil) {
        self.range = range
        self.reason = reason
    }
}

public enum DurationText {
    /// 90 → `1h 30m`, 45 → `45m`, 120 → `2h`.
    public static func minutes(_ value: Int) -> String {
        let total = max(0, value)
        let (hours, rest) = (total / 60, total % 60)
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }
}
