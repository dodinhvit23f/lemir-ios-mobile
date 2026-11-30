import Foundation

public enum Gender: String, Sendable, CaseIterable {
    case male = "MALE"
    case female = "FEMALE"
    case other = "OTHER"

    /// Customer records accept only these two.
    public static let customerChoices: [Gender] = [.male, .female]

    public init?(wire: String?) {
        guard let wire else { return nil }
        self.init(rawValue: wire.uppercased())
    }
}

public struct SpecialDay: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var day: LocalDay?
    public var title: String

    public init(id: UUID = UUID(), day: LocalDay? = nil, title: String = "") {
        self.id = id
        self.day = day
        self.title = title
    }

    var isBlank: Bool { day == nil && title.isBlank }
}

public enum CustomerIssue: Equatable, Sendable {
    case missingName
    case missingPhone
    case missingGender
    case incompleteSpecialDay
}

public struct Customer: Identifiable, Equatable, Sendable {
    /// Zero until the server has assigned one.
    public var id: Int
    public var name: String
    public var phones: [String]
    public var gender: Gender?
    public var moneySpent: Money
    public var debt: Money
    /// Profile links keyed by network.
    public var social: [CustomerSource: String]
    public var specialDays: [SpecialDay]

    /// The networks a profile can hold.
    public static let socialNetworks: [CustomerSource] = [
        .facebook, .tiktok, .instagram, .zalo, .telegram, .email,
    ]

    public init(
        id: Int = 0, name: String = "", phones: [String] = [""], gender: Gender? = nil,
        moneySpent: Money = .zero, debt: Money = .zero,
        social: [CustomerSource: String] = [:], specialDays: [SpecialDay] = []
    ) {
        self.id = id
        self.name = name
        self.phones = phones
        self.gender = gender
        self.moneySpent = moneySpent
        self.debt = debt
        self.social = social
        self.specialDays = specialDays
    }

    public var isNew: Bool { id == 0 }

    public func validate() -> [CustomerIssue] {
        var issues: [CustomerIssue] = []
        if name.isBlank { issues.append(.missingName) }
        if phones.allSatisfy(\.isBlank) { issues.append(.missingPhone) }
        if gender == nil || gender == .other { issues.append(.missingGender) }
        // A half-filled day would otherwise be dropped without a word.
        if specialDays.contains(where: { !$0.isBlank && ($0.day == nil || $0.title.isBlank) }) {
            issues.append(.incompleteSpecialDay)
        }
        return issues
    }

    /// Trims text and drops empty rows before saving.
    public func normalized() -> Customer {
        var copy = self
        copy.name = name.trimmed
        copy.phones = phones.map(\.trimmed).filter { !$0.isEmpty }
        copy.social = social.mapValues(\.trimmed).filter { !$0.value.isEmpty }
        copy.specialDays = specialDays.filter { !$0.isBlank }
        return copy
    }
}

public protocol CustomerRepository: Sendable {
    /// `page` is 0-based.
    func list(search: String, page: Int, size: Int) async throws -> Page<Customer>
    func detail(id: Int) async throws -> Customer
    func create(_ customer: Customer) async throws
    func update(_ customer: Customer) async throws
}
