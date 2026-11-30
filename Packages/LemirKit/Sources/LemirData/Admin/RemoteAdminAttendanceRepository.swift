import Foundation
import LemirCore

public struct RemoteAdminAttendanceRepository: AdminAttendanceRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func records(
        from first: LocalDay, to last: LocalDay, userNames: [String], page: Int, size: Int
    ) async throws -> Page<AttendanceRecord> {
        var query = AttendanceQuery.range(from: first, to: last)
        for name in userNames { query.add("userNames", name) }
        query.add("page", page)
        query.add("size", size)
        query.add("sort", "id,desc")
        let dto: AttendancePageDTO? = try await client.optionalValue(
            APIRequest(.get, .auth, "/admin/v1/attendances", query: query)
        )
        return Page(
            items: (dto?.attendances ?? []).compactMap { $0.model() },
            index: page,
            size: dto?.pageSize ?? size,
            totalPages: dto?.totalPages ?? 0
        )
    }

    public func shifts() async throws -> [Shift] {
        let dto: ShiftListDTO? = try await client.optionalValue(APIRequest(.get, .auth, "/admin/v1/shifts"))
        return (dto?.shifts ?? []).compactMap { $0.model() }
    }

    public func saveShift(id: Int?, name: String, start: TimeOfDay, end: TimeOfDay) async throws {
        struct Body: Encodable {
            var name: String
            var startTime: String
            var endTime: String
        }
        let base = "/admin/v1/shifts"
        let request = id.map { APIRequest(.put, .auth, "\(base)/\($0)") } ?? APIRequest(.post, .auth, base)
        try await client.command(request.json(Body(
            name: name.trimmed,
            startTime: DateCoding.clockSeconds(start),
            endTime: DateCoding.clockSeconds(end)
        )))
    }

    public func toggleShift(id: Int) async throws {
        let request = try APIRequest(.put, .auth, "/admin/v1/shifts/\(id)/change-status")
            .json([String: String]())
        try await client.command(request)
    }

    public func assignShift(_ shiftID: Int, toRecord recordID: Int) async throws {
        let request = try APIRequest(.put, .auth, "/admin/v1/attendances/\(recordID)/shift")
            .json(["shiftId": shiftID])
        try await client.command(request)
    }

    public func update(recordID: Int, _ edit: AttendanceEdit) async throws {
        struct Body: Encodable {
            var checkIn: String?
            var checkOut: String?
            var shiftId: Int?
            var reason: String?
        }
        let request = try APIRequest(.put, .auth, "/admin/v1/attendances/\(recordID)").json(Body(
            checkIn: edit.checkIn.map(DateCoding.millisecondISOStamp),
            checkOut: edit.checkOut.map(DateCoding.millisecondISOStamp),
            shiftId: edit.shiftID,
            reason: edit.reason
        ))
        try await client.command(request)
    }

    public func record(_ entry: ManualAttendanceRequest) async throws {
        struct Body: Encodable {
            var employeeId: Int
            var shiftId: Int
            var facilityId: Int
            var checkInDate: String
            var checkInTime: String
            var checkOutTime: String?
            var reason: String
        }
        let request = try APIRequest(.post, .auth, "/admin/v1/attendances/record-manual").json(Body(
            employeeId: entry.employeeID,
            shiftId: entry.shiftID,
            facilityId: entry.facilityID,
            checkInDate: DateCoding.dayISO(entry.day),
            checkInTime: DateCoding.millisecondISOStamp(entry.checkIn),
            checkOutTime: entry.checkOut.map(DateCoding.millisecondISOStamp),
            reason: entry.reason
        ))
        try await client.command(request)
    }

    public func bulkAssign(first: LocalDay, last: LocalDay, assignments: [Int: Int]) async throws {
        struct Body: Encodable {
            struct Assignment: Encodable {
                var userId: Int
                var shiftId: Int
            }
            var startDate: String
            var endDate: String
            var assignments: [Assignment]
        }
        let request = try APIRequest(.post, .auth, "/admin/v1/shifts/employees/assign").json(Body(
            startDate: DateCoding.offsetISOStamp(VNTime.date(first, .startOfDay)),
            endDate: DateCoding.offsetISOStamp(VNTime.date(last, .endOfDay)),
            assignments: assignments.sorted { $0.key < $1.key }
                .map { .init(userId: $0.key, shiftId: $0.value) }
        ))
        try await client.command(request)
    }

    public func employees() async throws -> [NamedRecord] {
        struct DTO: Decodable {
            struct User: Decodable {
                var id: Int?
                var userName: String?
            }
            var users: [User]?
            var totalPages: Int?
        }
        var result: [NamedRecord] = []
        var page = 0
        var totalPages = 1
        // Read every page: bulk assignment needs the complete list.
        while page < totalPages, page < 50 {
            var query: [URLQueryItem] = []
            query.add("page", page)
            query.add("size", 100)
            let dto: DTO? = try await client.optionalValue(
                APIRequest(.get, .auth, "/admin/v1/employees/active", query: query)
            )
            result += (dto?.users ?? []).compactMap { user in
                user.id.map { NamedRecord(id: $0, name: user.userName ?? "") }
            }
            totalPages = dto?.totalPages ?? 0
            page += 1
        }
        return result
    }

    public func facilities() async throws -> [Facility] {
        let list: [FacilityDTO] = try await client.list(APIRequest(.get, .auth, "/admin/v1/facilities"))
        return list.compactMap { $0.model() }
    }

    public func overtimes(month: LocalMonth, userNames: [String]) async throws -> [OvertimeEntry] {
        var query = [URLQueryItem(name: "month", value: DateCoding.monthISO(month))]
        for name in userNames { query.add("userNames", name) }
        let dto: OvertimeListDTO? = try await client.optionalValue(
            APIRequest(.get, .auth, "/admin/v1/overtimes", query: query)
        )
        return (dto?.overtimes ?? []).compactMap { $0.model() }
    }

    public func export(from first: LocalDay, to last: LocalDay) async throws -> ExportedSheet {
        struct DTO: Decodable {
            var spreadsheetUrl: String?
            var recordCount: Int?
            var fileName: String?
        }
        let request = try APIRequest(.post, .auth, "/admin/v1/attendances/export").json([
            "startDate": DateCoding.spacedISOStamp(VNTime.date(first, .startOfDay)),
            "endDate": DateCoding.spacedISOStamp(VNTime.date(last, .endOfDay)),
        ])
        let dto: DTO = try await client.value(request)
        guard let text = dto.spreadsheetUrl, let url = URL(string: text), url.scheme == "https" else {
            throw AppError.invalidResponse
        }
        return ExportedSheet(url: url, recordCount: dto.recordCount ?? 0, fileName: dto.fileName ?? "")
    }
}
