import Foundation
import LemirCore

enum AttendanceQuery {
    /// The list takes offset timestamps covering whole days.
    static func range(from first: LocalDay, to last: LocalDay) -> [URLQueryItem] {
        [
            URLQueryItem(name: "startDate", value: DateCoding.zonedStamp(VNTime.date(first, .startOfDay))),
            URLQueryItem(name: "endDate", value: DateCoding.zonedStamp(VNTime.date(last, .endOfDay))),
        ]
    }
}

public struct RemoteAttendanceRepository: AttendanceRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func facilities() async throws -> [Facility] {
        let list: [FacilityDTO] = try await client.list(APIRequest(.get, .auth, "/user/v1/facilities"))
        return list.compactMap { $0.model() }
    }

    public func shifts() async throws -> [Shift] {
        let dto: ShiftListDTO? = try await client.optionalValue(APIRequest(.get, .auth, "/user/v1/shifts"))
        return (dto?.shifts ?? []).compactMap { $0.model() }
    }

    public func records(from first: LocalDay, to last: LocalDay, page: Int, size: Int) async throws -> Page<AttendanceRecord> {
        var query = AttendanceQuery.range(from: first, to: last)
        query.add("page", page)
        query.add("size", size)
        query.add("sort", "checkInDate,desc")
        let dto: AttendancePageDTO? = try await client.optionalValue(
            APIRequest(.get, .auth, "/user/v1/attendances", query: query)
        )
        return Page(
            items: (dto?.attendances ?? []).compactMap { $0.model() },
            index: page,
            size: dto?.pageSize ?? size,
            totalPages: dto?.totalPages ?? 0
        )
    }

    public func submit(_ submission: CheckInSubmission) async throws {
        struct Body: Encodable {
            var latitude: Double
            var longitude: Double
            var facilityId: Int
            var shiftId: Int
            var reason: String?
        }
        let request = try APIRequest(.post, .auth, "/user/v1/attendances/lemir/record").json(Body(
            latitude: submission.latitude,
            longitude: submission.longitude,
            facilityId: submission.facilityID,
            shiftId: submission.shiftID,
            reason: submission.reason
        ))
        try await client.command(request)
    }

    public func timeLack(month: LocalMonth) async throws -> TimeLack {
        let request = APIRequest(.get, .auth, "/user/v1/attendances/time-lack", query: [
            URLQueryItem(name: "month", value: DateCoding.monthISO(month)),
        ])
        let dto: TimeLackDTO? = try await client.optionalValue(request)
        return dto?.model ?? TimeLack()
    }

    public func overtimes(month: LocalMonth) async throws -> [OvertimeEntry] {
        let request = APIRequest(.get, .auth, "/user/v1/overtimes", query: [
            URLQueryItem(name: "month", value: DateCoding.monthISO(month)),
        ])
        let dto: OvertimeListDTO? = try await client.optionalValue(request)
        return (dto?.overtimes ?? []).compactMap { $0.model() }
    }

    public func add(_ overtime: OvertimeRequest) async throws {
        struct Body: Encodable {
            var startAt: String
            var endAt: String
            var reason: String?
        }
        let request = try APIRequest(.post, .auth, "/user/v1/overtimes").json(Body(
            startAt: DateCoding.localISOStamp(overtime.range.start),
            endAt: DateCoding.localISOStamp(overtime.range.end),
            reason: overtime.reason
        ))
        try await client.command(request)
    }

    public func deleteOvertime(id: Int) async throws {
        try await client.command(APIRequest(.delete, .auth, "/user/v1/overtimes/\(id)"))
    }
}
