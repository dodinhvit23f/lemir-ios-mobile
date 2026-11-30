import Foundation
import LemirCore

private struct EmployeeDTO: Decodable {
    struct Facility: Decodable {
        var id: Int?
        var name: String?
    }

    var id: Int?
    /// The login name.
    var employeeId: String?
    var fullName: String?
    var email: String?
    var phoneNumber: String?
    var address: String?
    var dateOfBirth: String?
    var gender: String?
    var role: String?
    var active: Bool?
    var version: Int?
    var shiftId: Int?
    var haveMfa: Bool?
    var facilities: [Facility]?

    var model: Employee? {
        guard let id else { return nil }
        return Employee(
            id: id,
            userName: employeeId ?? "",
            fullName: fullName ?? "",
            email: email ?? "",
            phone: phoneNumber ?? "",
            address: address ?? "",
            birthDate: dateOfBirth.flatMap(DateCoding.day(from:)),
            gender: Gender(wire: gender),
            role: role.flatMap(Role.init(wire:)),
            // The detail response omits the flag.
            isActive: active ?? true,
            version: version ?? 0,
            shiftID: shiftId,
            hasMFA: haveMfa ?? false,
            facilities: (facilities ?? []).compactMap { item in
                item.id.map { NamedRecord(id: $0, name: item.name ?? "") }
            }
        )
    }
}

private struct EmployeeBody: Encodable {
    var userName: String?
    var password: String?
    var active: Bool?
    var role: String
    var facilityIds: [Int]
    var fullName: String
    var email: String
    var phoneNumber: String
    var address: String
    var dateOfBirth: String?
    var gender: String
    var shiftId: Int?

    init(_ draft: EmployeeDraft) {
        userName = draft.isNew ? draft.userName.trimmed : nil
        password = draft.isNew ? draft.password : nil
        active = draft.isNew ? true : nil
        role = draft.role.rawValue
        facilityIds = draft.facilityIDs.sorted()
        fullName = draft.fullName.trimmed
        email = draft.email.trimmed
        phoneNumber = draft.phone.trimmed
        address = draft.address.trimmed
        dateOfBirth = draft.birthDate.map(DateCoding.dayISO)
        gender = draft.gender.rawValue
        shiftId = draft.shiftID
    }
}

public struct RemoteStaffRepository: StaffRepository {
    private let client: APIClient
    private let base = "/admin/v1/employees"

    public init(client: APIClient) {
        self.client = client
    }

    public func list(page: Int, size: Int) async throws -> Page<Employee> {
        struct DTO: Decodable {
            var employees: [EmployeeDTO]?
            var totalPages: Int?
        }
        var query: [URLQueryItem] = []
        query.add("page", page)
        query.add("size", size)
        let dto: DTO? = try await client.optionalValue(APIRequest(.get, .auth, base, query: query))
        return Page(
            items: (dto?.employees ?? []).compactMap(\.model),
            index: page,
            size: size,
            totalPages: dto?.totalPages ?? 0
        )
    }

    public func detail(userName: String) async throws -> Employee {
        let request = APIRequest(.get, .auth, "\(base)/\(QueryEncoding.escape(userName))")
        let dto: EmployeeDTO = try await client.value(request)
        guard let employee = dto.model else { throw AppError.invalidResponse }
        return employee
    }

    public func create(_ draft: EmployeeDraft) async throws {
        try await client.command(APIRequest(.post, .auth, base).json(EmployeeBody(draft)))
    }

    public func update(_ draft: EmployeeDraft) async throws {
        guard let id = draft.id else { throw AppError.invalidResponse }
        try await client.command(APIRequest(.put, .auth, "\(base)/\(id)").json(EmployeeBody(draft)))
    }

    public func setActive(_ active: Bool, employeeID: Int, version: Int) async throws {
        struct Body: Encodable {
            var active: Bool
            var version: Int
        }
        let request = try APIRequest(.put, .auth, "\(base)/\(employeeID)/status")
            .json(Body(active: active, version: version))
        try await client.command(request)
    }

    public func resetPassword(employeeID: Int, version: Int, newPassword: String, code: String) async throws {
        struct Body: Encodable {
            var userId: Int
            var version: Int
            var otp: String
            var newPassword: String
        }
        let request = try APIRequest(.post, .auth, "\(base)/reset-password")
            .json(Body(userId: employeeID, version: version, otp: code, newPassword: newPassword))
        try await client.command(request)
    }

    public func resetMFA(employeeID: Int, version: Int, code: String) async throws {
        struct Body: Encodable {
            var userId: Int
            var version: Int
            var otp: String
        }
        let request = try APIRequest(.post, .auth, "\(base)/reset-mfa")
            .json(Body(userId: employeeID, version: version, otp: code))
        try await client.command(request)
    }

    public func facilityChoices() async throws -> [NamedRecord] {
        let list: [EmployeeDTO.Facility] = try await client.list(
            APIRequest(.get, .auth, "/admin/v1/facilities/light")
        )
        return list.compactMap { item in item.id.map { NamedRecord(id: $0, name: item.name ?? "") } }
    }
}

/// Any JSON value, flattened to display text.
private struct DisplayValue: Decodable {
    var text: String

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            text = ""
        } else if let value = try? container.decode(String.self) {
            text = value
        } else if let value = try? container.decode(Bool.self) {
            text = String(value)
        } else if let value = try? container.decode(Decimal.self) {
            text = NumberText.grouped(value, maximumFractionDigits: 3)
        } else if let value = try? container.decode([DisplayValue].self) {
            text = value.map(\.text).joined(separator: "\n")
        } else if let value = try? container.decode([String: DisplayValue].self) {
            text = value.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.text)" }.joined(separator: "\n")
        } else {
            text = ""
        }
    }
}

public struct RemoteJournalRepository: JournalRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func list(search: String, page: Int, size: Int) async throws -> Page<ChangeLogEntry> {
        struct Item: Decodable {
            var id: Int?
            var username: String?
            var time: String?
            var code: String?
            var fields: [String]?
        }
        var query: [URLQueryItem] = []
        query.add("search", search.trimmed)
        query.add("page", page)
        query.add("size", size)
        let dto: ListPageDTO<Item>? = try await client.optionalValue(
            APIRequest(.get, .api, "/admin/v1/tracking/list", query: query)
        )
        return dto?.page(requested: page, size: size) { item in
            item.id.map {
                ChangeLogEntry(
                    id: $0,
                    userName: item.username ?? "",
                    time: item.time.flatMap(DateCoding.date(from:)),
                    orderCode: item.code ?? "",
                    fields: item.fields ?? []
                )
            }
        } ?? Page(items: [], index: page, size: size, totalPages: 0)
    }

    public func changes(id: Int) async throws -> [FieldChange] {
        struct DTO: Decodable {
            struct Field: Decodable {
                struct Change: Decodable { var oldValue, newValue: DisplayValue? }
                var fieldName: String?
                var change: Change?
            }
            var fields: [Field]?
        }
        let dto: DTO? = try await client.optionalValue(APIRequest(.get, .api, "/admin/v1/tracking/\(id)"))
        return (dto?.fields ?? []).compactMap { field in
            field.fieldName.map {
                FieldChange(
                    field: $0,
                    oldValue: field.change?.oldValue?.text ?? "",
                    newValue: field.change?.newValue?.text ?? ""
                )
            }
        }
    }
}
