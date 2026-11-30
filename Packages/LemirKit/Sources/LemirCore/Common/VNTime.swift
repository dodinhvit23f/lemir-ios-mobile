import Foundation

/// The business runs on Vietnam wall-clock time (GMT+7, no daylight saving),
/// whatever the phone's own time zone is.
public enum VNTime {
    public static let secondsFromGMT = 7 * 3600
    public static let timeZone = TimeZone(secondsFromGMT: secondsFromGMT)!

    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2  // Monday
        calendar.locale = Locale(identifier: "vi_VN")
        return calendar
    }()

    public static func day(of date: Date) -> LocalDay {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return LocalDay(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    public static func time(of date: Date) -> TimeOfDay {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return TimeOfDay(hour: parts.hour!, minute: parts.minute!, second: parts.second!)
    }

    public static func date(_ day: LocalDay, _ time: TimeOfDay = .startOfDay) -> Date {
        let parts = DateComponents(
            year: day.year, month: day.month, day: day.day,
            hour: time.hour, minute: time.minute, second: time.second
        )
        return calendar.date(from: parts)!
    }
}

/// A calendar day without a time or zone.
public struct LocalDay: Hashable, Comparable, Sendable, Codable, Identifiable {
    public var id: Int { year * 10_000 + month * 100 + day }

    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public func adding(days: Int) -> LocalDay {
        let date = VNTime.calendar.date(byAdding: .day, value: days, to: VNTime.date(self))!
        return VNTime.day(of: date)
    }

    /// Whole days from `self` to `other`; negative when `other` is earlier.
    public func days(to other: LocalDay) -> Int {
        let seconds = VNTime.date(other).timeIntervalSince(VNTime.date(self))
        return Int((seconds / 86_400).rounded())
    }

    public var calendarMonth: LocalMonth { LocalMonth(year: year, month: month) }

    /// Monday of this day's week.
    public var startOfWeek: LocalDay {
        // Foundation numbers weekdays from Sunday = 1.
        let weekday = VNTime.calendar.component(.weekday, from: VNTime.date(self))
        return adding(days: -((weekday + 5) % 7))
    }
}

public struct LocalMonth: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public static func < (lhs: LocalMonth, rhs: LocalMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    public func adding(months: Int) -> LocalMonth {
        let index = year * 12 + (month - 1) + months
        return LocalMonth(year: index / 12, month: index % 12 + 1)
    }

    public var firstDay: LocalDay { LocalDay(year: year, month: month, day: 1) }
    public var lastDay: LocalDay { adding(months: 1).firstDay.adding(days: -1) }
}

public struct TimeOfDay: Hashable, Comparable, Sendable, Codable {
    public let hour: Int
    public let minute: Int
    public let second: Int

    public init(hour: Int, minute: Int = 0, second: Int = 0) {
        self.hour = hour
        self.minute = minute
        self.second = second
    }

    public static let startOfDay = TimeOfDay(hour: 0)
    public static let endOfDay = TimeOfDay(hour: 23, minute: 59, second: 59)

    public var secondsSinceMidnight: Int { hour * 3600 + minute * 60 + second }
    public var minutesSinceMidnight: Int { hour * 60 + minute }

    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool {
        lhs.secondsSinceMidnight < rhs.secondsSinceMidnight
    }
}
