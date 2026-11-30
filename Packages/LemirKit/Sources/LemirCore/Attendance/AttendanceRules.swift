import Foundation

public struct Coordinate: Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// False when the user allowed only approximate location, which is useless here.
    public var isPrecise: Bool

    public init(latitude: Double, longitude: Double, isPrecise: Bool = true) {
        self.latitude = latitude
        self.longitude = longitude
        self.isPrecise = isPrecise
    }
}

public enum Geo {
    static let earthRadius = 6_371_000.0

    /// Haversine distance in metres, computed as the server does.
    public static func distance(_ from: Coordinate, latitude: Double, longitude: Double) -> Double {
        func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
        let latDelta = radians(latitude - from.latitude)
        let lonDelta = radians(longitude - from.longitude)
        let a = pow(sin(latDelta / 2), 2)
            + cos(radians(from.latitude)) * cos(radians(latitude)) * pow(sin(lonDelta / 2), 2)
        return earthRadius * 2 * atan2(a.squareRoot(), (1 - a).squareRoot())
    }

    /// The server truncates to whole metres and rejects `>= allowed`.
    public static func isInRange(_ distance: Double, allowed: Int) -> Bool {
        Int(distance) < allowed
    }

    public static func text(_ metres: Double) -> String {
        if metres < 1000 { return "\(Int(metres.rounded())) m" }
        let hundredths = Int((metres / 10).rounded())
        return "\(hundredths / 100).\(hundredths % 100 < 10 ? "0" : "")\(hundredths % 100) km"
    }
}

public struct FacilityProximity: Identifiable, Equatable, Sendable {
    public var facility: Facility
    /// Nil until the location is known.
    public var distance: Double?

    public var id: Int { facility.id }
    public var isInRange: Bool {
        distance.map { Geo.isInRange($0, allowed: facility.allowDistance) } ?? false
    }

    /// Facilities in range first, then nearest first.
    public static func sorted(_ facilities: [Facility], from location: Coordinate?) -> [FacilityProximity] {
        facilities
            .map { facility in
                FacilityProximity(facility: facility, distance: location.map {
                    Geo.distance($0, latitude: facility.latitude, longitude: facility.longitude)
                })
            }
            .sorted { lhs, rhs in
                if lhs.isInRange != rhs.isInRange { return lhs.isInRange }
                return (lhs.distance ?? .infinity) < (rhs.distance ?? .infinity)
            }
    }
}

public enum AttendanceMode: Equatable, Sendable {
    case checkIn, checkOut

    /// What the next record will be, given today's.
    public init(today: AttendanceRecord?) {
        self = today?.checkIn == nil ? .checkIn : .checkOut
    }
}

public enum ReasonKind: Equatable, Sendable {
    /// Checking in more than 30 minutes before the shift.
    case early
    /// Checking out more than 30 minutes after the shift.
    case late
}

public struct ShiftMinutes: Equatable, Sendable {
    public var late: Int?
    public var worked: Int?
    /// Lateness plus leaving early; only lateness until checked out.
    public var lack: Int?

    public init(late: Int?, worked: Int?, lack: Int?) {
        self.late = late
        self.worked = worked
        self.lack = lack
    }
}

public enum ShiftTiming {
    public static let reasonThreshold: TimeInterval = 30 * 60

    /// Whether the server will ask for a reason. It remains the judge.
    public static func reasonNeeded(
        mode: AttendanceMode, shift: Shift, now: Date, recordDay: LocalDay? = nil
    ) -> ReasonKind? {
        let day = mode == .checkOut ? recordDay ?? VNTime.day(of: now) : VNTime.day(of: now)
        let range = shift.range(on: day)
        switch mode {
        case .checkIn:
            return now < range.start.addingTimeInterval(-reasonThreshold) ? .early : nil
        case .checkOut:
            return now > range.end.addingTimeInterval(reasonThreshold) ? .late : nil
        }
    }

    public static func minutes(of record: AttendanceRecord, shift: Shift?) -> ShiftMinutes {
        guard let shift, let checkIn = record.checkIn.map(flooredToMinute) else {
            return ShiftMinutes(late: nil, worked: nil, lack: nil)
        }
        let range = shift.range(on: record.day)
        let late = max(0, TimeRange(start: range.start, end: checkIn).minutes)
        var worked: Int?
        var early = 0
        if let checkOut = record.checkOut.map(flooredToMinute) {
            worked = max(0, TimeRange(start: max(checkIn, range.start), end: min(checkOut, range.end)).minutes)
            early = max(0, TimeRange(start: checkOut, end: range.end).minutes)
        }
        return ShiftMinutes(late: late, worked: worked, lack: late + early)
    }

    public static func flooredToMinute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }
}
