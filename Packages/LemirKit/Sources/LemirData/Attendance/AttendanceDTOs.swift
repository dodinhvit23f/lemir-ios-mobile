import Foundation
import LemirCore

struct FacilityDTO: Decodable {
    var id: Int?
    var name: String?
    var address: String?
    var latitude: Double?
    var longitude: Double?
    var allowDistance: Int?
    var active: Bool?

    func model() -> Facility? {
        guard let id, let latitude, let longitude else { return nil }
        return Facility(
            id: id,
            name: name ?? "",
            address: address ?? "",
            latitude: latitude,
            longitude: longitude,
            allowDistance: allowDistance ?? 0,
            isActive: active ?? true
        )
    }
}

struct ShiftListDTO: Decodable {
    struct Item: Decodable {
        var id: Int?
        var name: String?
        var startTime: String?
        var endTime: String?
        var isActive: Bool?
        /// Some serializers drop the `is` prefix.
        var active: Bool?

        func model() -> Shift? {
            guard let id,
                  let start = startTime.flatMap(DateCoding.time(from:)),
                  let end = endTime.flatMap(DateCoding.time(from:))
            else { return nil }
            return Shift(id: id, name: name ?? "", start: start, end: end, isActive: isActive ?? active ?? true)
        }
    }

    var shifts: [Item]?
}

struct AttendanceRecordDTO: Decodable {
    var id: Int?
    var userId: Int?
    var userName: String?
    var fullName: String?
    var checkInDate: String?
    var checkIn: String?
    var checkOut: String?
    var shiftId: Int?
    var insertedBy: String?
    var updatedBy: String?
    var reason: String?

    func model() -> AttendanceRecord? {
        let checkIn = checkIn.flatMap(DateCoding.date(from:))
        // `checkInDate` is `yyyy-MM-dd+07:00`: only the day matters.
        let day = checkInDate.flatMap(DateCoding.day(from:)) ?? checkIn.map(VNTime.day(of:))
        guard let id, let day else { return nil }
        return AttendanceRecord(
            id: id,
            userID: userId,
            userName: userName ?? "",
            fullName: fullName ?? "",
            day: day,
            checkIn: checkIn,
            checkOut: checkOut.flatMap(DateCoding.date(from:)),
            shiftID: shiftId,
            insertedBy: insertedBy,
            updatedBy: updatedBy,
            reason: reason
        )
    }
}

/// The auth server's attendance page; `page` is 1-based.
struct AttendancePageDTO: Decodable {
    var attendances: [AttendanceRecordDTO]?
    var totalPages: Int?
    var pageSize: Int?
}

struct TimeLackDTO: Decodable {
    var totalMissingMinutes: Int?
    var overtimeMinutes: Int?
    var coveredMinutes: Int?
    var remainingMissingMinutes: Int?
    var extraOvertimeMinutes: Int?

    var model: TimeLack {
        TimeLack(
            totalMissing: totalMissingMinutes ?? 0,
            overtime: overtimeMinutes ?? 0,
            covered: coveredMinutes ?? 0,
            remainingMissing: remainingMissingMinutes ?? 0,
            extraOvertime: extraOvertimeMinutes ?? 0
        )
    }
}

struct OvertimeListDTO: Decodable {
    struct Item: Decodable {
        var id: Int?
        var attendanceId: Int?
        var startAt: String?
        var endAt: String?
        var minutes: Int?
        var userName: String?
        var fullName: String?

        func model() -> OvertimeEntry? {
            guard let id,
                  let start = startAt.flatMap(DateCoding.date(from:)),
                  let end = endAt.flatMap(DateCoding.date(from:))
            else { return nil }
            return OvertimeEntry(
                id: id,
                attendanceID: attendanceId ?? 0,
                range: TimeRange(start: start, end: end),
                minutes: minutes,
                userName: userName,
                fullName: fullName
            )
        }
    }

    var overtimes: [Item]?
}
