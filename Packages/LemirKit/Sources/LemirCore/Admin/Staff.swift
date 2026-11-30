import Foundation

public struct NamedRecord: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

public struct Employee: Identifiable, Equatable, Sendable {
    public var id: Int
    public var userName: String
    public var fullName: String
    public var email: String
    public var phone: String
    public var address: String
    public var birthDate: LocalDay?
    public var gender: Gender?
    public var role: Role?
    public var isActive: Bool
    public var version: Int
    public var shiftID: Int?
    public var hasMFA: Bool
    public var facilities: [NamedRecord]

    public init(
        id: Int, userName: String, fullName: String = "", email: String = "", phone: String = "",
        address: String = "", birthDate: LocalDay? = nil, gender: Gender? = nil, role: Role? = nil,
        isActive: Bool = true, version: Int = 0, shiftID: Int? = nil, hasMFA: Bool = false,
        facilities: [NamedRecord] = []
    ) {
        self.id = id
        self.userName = userName
        self.fullName = fullName
        self.email = email
        self.phone = phone
        self.address = address
        self.birthDate = birthDate
        self.gender = gender
        self.role = role
        self.isActive = isActive
        self.version = version
        self.shiftID = shiftID
        self.hasMFA = hasMFA
        self.facilities = facilities
    }
}

public enum EmployeeIssue: Equatable, Sendable {
    case missingFullName
    case missingEmail
    case invalidEmail
    case missingFacility
    case missingUserName
    case password(PasswordIssue)
}

public struct EmployeeDraft: Equatable, Sendable {
    /// Nil for a new employee.
    public var id: Int?
    public var userName = ""
    /// Only used when creating.
    public var password = ""
    public var fullName = ""
    public var email = ""
    public var phone = ""
    public var address = ""
    public var birthDate: LocalDay?
    public var gender = Gender.female
    public var role = Role.sale
    public var facilityIDs: Set<Int> = []
    /// Sent back unchanged so an update does not clear it.
    public var shiftID: Int?

    public static let roleChoices: [Role] = [.sale, .florist]

    public init() {}

    public init(_ employee: Employee) {
        id = employee.id
        userName = employee.userName
        fullName = employee.fullName
        email = employee.email
        phone = employee.phone
        address = employee.address
        birthDate = employee.birthDate
        gender = employee.gender ?? .female
        role = employee.role ?? .sale
        facilityIDs = Set(employee.facilities.map(\.id))
        shiftID = employee.shiftID
    }

    public var isNew: Bool { id == nil }

    public func validate() -> [EmployeeIssue] {
        var issues: [EmployeeIssue] = []
        if fullName.isBlank { issues.append(.missingFullName) }
        if email.isBlank {
            issues.append(.missingEmail)
        } else if !Self.looksLikeEmail(email.trimmed) {
            issues.append(.invalidEmail)
        }
        if facilityIDs.isEmpty { issues.append(.missingFacility) }
        if isNew {
            if userName.isBlank { issues.append(.missingUserName) }
            if let problem = PasswordPolicy.validateAssigned(password) { issues.append(.password(problem)) }
        }
        return issues
    }

    static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".")
            && !parts[1].hasPrefix(".") && !parts[1].hasSuffix(".") && !text.contains(" ")
    }
}

public protocol StaffRepository: Sendable {
    /// `page` is 0-based.
    func list(page: Int, size: Int) async throws -> Page<Employee>
    func detail(userName: String) async throws -> Employee
    func create(_ draft: EmployeeDraft) async throws
    func update(_ draft: EmployeeDraft) async throws
    func setActive(_ active: Bool, employeeID: Int, version: Int) async throws
    /// `code` is the administrator's own authenticator code.
    func resetPassword(employeeID: Int, version: Int, newPassword: String, code: String) async throws
    func resetMFA(employeeID: Int, version: Int, code: String) async throws
    func facilityChoices() async throws -> [NamedRecord]
}

public struct ChangeLogEntry: Identifiable, Equatable, Sendable {
    public var id: Int
    public var userName: String
    public var time: Date?
    public var orderCode: String
    public var fields: [String]

    public init(id: Int, userName: String, time: Date?, orderCode: String, fields: [String]) {
        self.id = id
        self.userName = userName
        self.time = time
        self.orderCode = orderCode
        self.fields = fields
    }
}

public struct FieldChange: Identifiable, Equatable, Sendable {
    public var field: String
    public var oldValue: String
    public var newValue: String

    public var id: String { field }

    public init(field: String, oldValue: String, newValue: String) {
        self.field = field
        self.oldValue = oldValue
        self.newValue = newValue
    }
}

public protocol JournalRepository: Sendable {
    /// `search` matches the start of the editor's user name.
    func list(search: String, page: Int, size: Int) async throws -> Page<ChangeLogEntry>
    func changes(id: Int) async throws -> [FieldChange]
}
