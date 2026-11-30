import Foundation

/// Every date format used on the wire or on screen, in one place. Parsing and
/// formatting are done by hand: the formats are few, fixed and always GMT+7,
/// and this avoids sharing mutable `DateFormatter` instances across threads.
public enum DateCoding {

    // MARK: Parsing

    /// Reads any timestamp either backend produces: `dd-MM-yyyy` or `yyyy-MM-dd`,
    /// followed by `T` or a space, a time, optional fraction and optional offset.
    /// A missing offset means GMT+7.
    public static func date(from string: String) -> Date? {
        var scanner = Scanner(string)
        guard let day = scanner.day() else { return nil }
        guard scanner.consume(oneOf: "T ") else { return nil }
        guard let hour = scanner.number(digits: 2), scanner.consume(oneOf: ":"),
              let minute = scanner.number(digits: 2),
              (0..<24).contains(hour), (0..<60).contains(minute)
        else { return nil }
        var second = 0
        if scanner.consume(oneOf: ":") {
            guard let value = scanner.number(digits: 2), (0..<60).contains(value) else { return nil }
            second = value
        }
        var fraction = 0.0
        if scanner.consume(oneOf: ".") {
            var scale = 0.1
            while let digit = scanner.digit() {
                fraction += Double(digit) * scale
                scale /= 10
            }
        }
        var offset = VNTime.secondsFromGMT
        if scanner.consume(oneOf: "Z") {
            offset = 0
        } else if let sign = scanner.sign() {
            guard let hours = scanner.number(digits: 2) else { return nil }
            _ = scanner.consume(oneOf: ":")
            let minutes = scanner.number(digits: 2) ?? 0
            offset = sign * (hours * 3600 + minutes * 60)
        }
        guard scanner.isAtEnd else { return nil }
        let wallClock = VNTime.date(day, TimeOfDay(hour: hour, minute: minute, second: second))
        return wallClock.addingTimeInterval(Double(VNTime.secondsFromGMT - offset) + fraction)
    }

    /// Reads the leading calendar day of `dd-MM-yyyy…` or `yyyy-MM-dd…`.
    public static func day(from string: String) -> LocalDay? {
        var scanner = Scanner(string)
        return scanner.day()
    }

    public static func time(from string: String) -> TimeOfDay? {
        let parts = string.split(separator: ":").map { Int($0) }
        guard parts.count >= 2, let hour = parts[0], let minute = parts[1],
              (0..<24).contains(hour), (0..<60).contains(minute)
        else { return nil }
        let second = parts.count > 2 ? (parts[2] ?? 0) : 0
        return TimeOfDay(hour: hour, minute: minute, second: second)
    }

    // MARK: Wire formats

    /// `dd-MM-yyyy'T'HH:mm:ss+07:00` — order bodies and attendance queries.
    public static func zonedStamp(_ date: Date) -> String {
        "\(dayDMY(VNTime.day(of: date)))T\(clockSeconds(VNTime.time(of: date)))+07:00"
    }

    /// `dd-MM-yyyy HH:mm:ss` — order list queries.
    public static func queryStamp(_ day: LocalDay, _ time: TimeOfDay) -> String {
        "\(dayDMY(day)) \(clockSeconds(time))"
    }

    /// `yyyy-MM-dd'T'HH:mm:ss` without offset — overtime requests.
    public static func localISOStamp(_ date: Date) -> String {
        "\(dayISO(VNTime.day(of: date)))T\(clockSeconds(VNTime.time(of: date)))"
    }

    /// `yyyy-MM-dd'T'HH:mm:ss+07:00` — shift assignment.
    public static func offsetISOStamp(_ date: Date) -> String {
        localISOStamp(date) + "+07:00"
    }

    /// `yyyy-MM-dd'T'HH:mm:ss.000+07:00` — manual attendance edits.
    public static func millisecondISOStamp(_ date: Date) -> String {
        localISOStamp(date) + ".000+07:00"
    }

    /// `yyyy-MM-dd HH:mm:ss` — attendance export.
    public static func spacedISOStamp(_ date: Date) -> String {
        "\(dayISO(VNTime.day(of: date))) \(clockSeconds(VNTime.time(of: date)))"
    }

    // MARK: Days and times

    public static func dayDMY(_ day: LocalDay) -> String {
        "\(pad(day.day))-\(pad(day.month))-\(pad(day.year, 4))"
    }

    public static func dayISO(_ day: LocalDay) -> String {
        "\(pad(day.year, 4))-\(pad(day.month))-\(pad(day.day))"
    }

    public static func daySlash(_ day: LocalDay) -> String {
        "\(pad(day.day))/\(pad(day.month))/\(pad(day.year, 4))"
    }

    public static func dayMonth(_ day: LocalDay) -> String {
        "\(pad(day.day))/\(pad(day.month))"
    }

    public static func monthISO(_ month: LocalMonth) -> String {
        "\(pad(month.year, 4))-\(pad(month.month))"
    }

    public static func monthSlash(_ month: LocalMonth) -> String {
        "\(pad(month.month))/\(pad(month.year, 4))"
    }

    public static func clock(_ time: TimeOfDay) -> String {
        "\(pad(time.hour)):\(pad(time.minute))"
    }

    public static func clockSeconds(_ time: TimeOfDay) -> String {
        "\(clock(time)):\(pad(time.second))"
    }

    // MARK: Display

    public static func displayDay(_ date: Date) -> String { dayDMY(VNTime.day(of: date)) }
    public static func displayTime(_ date: Date) -> String { clock(VNTime.time(of: date)) }

    public static func displayDayTime(_ date: Date) -> String {
        "\(displayDay(date)) \(displayTime(date))"
    }

    private static func pad(_ value: Int, _ width: Int = 2) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }

    private struct Scanner {
        private let bytes: [UInt8]
        private var index = 0

        init(_ string: String) { bytes = Array(string.utf8) }

        var isAtEnd: Bool { index == bytes.count }

        mutating func digit() -> Int? {
            guard index < bytes.count, (48...57).contains(bytes[index]) else { return nil }
            defer { index += 1 }
            return Int(bytes[index] - 48)
        }

        mutating func number(digits: Int) -> Int? {
            let start = index
            var value = 0
            for _ in 0..<digits {
                guard let next = digit() else {
                    index = start
                    return nil
                }
                value = value * 10 + next
            }
            return value
        }

        mutating func consume(oneOf characters: String) -> Bool {
            guard index < bytes.count, characters.utf8.contains(bytes[index]) else { return false }
            index += 1
            return true
        }

        mutating func sign() -> Int? {
            if consume(oneOf: "+") { return 1 }
            if consume(oneOf: "-") { return -1 }
            return nil
        }

        mutating func day() -> LocalDay? {
            let parsed: (Int, Int, Int)?
            if let year = number(digits: 4) {
                guard consume(oneOf: "-"), let month = number(digits: 2),
                      consume(oneOf: "-"), let day = number(digits: 2)
                else { return nil }
                parsed = (year, month, day)
            } else if let day = number(digits: 2) {
                guard consume(oneOf: "-/"), let month = number(digits: 2),
                      consume(oneOf: "-/"), let year = number(digits: 4)
                else { return nil }
                parsed = (year, month, day)
            } else {
                parsed = nil
            }
            guard let (year, month, day) = parsed, (1...12).contains(month), day >= 1 else { return nil }
            let value = LocalDay(year: year, month: month, day: day)
            // Rejects impossible days such as 31-02, which the calendar would roll over.
            return VNTime.day(of: VNTime.date(value)) == value ? value : nil
        }
    }
}
