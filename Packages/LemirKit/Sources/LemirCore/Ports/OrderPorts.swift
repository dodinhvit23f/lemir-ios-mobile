import Foundation

public protocol OrderRepository: Sendable {
    func list(_ query: OrderQuery) async throws -> Page<Order>
    /// Admin and sale only: the florist API has no detail endpoint.
    func detail(code: String, scope: OrderScope) async throws -> Order
    func create(_ request: OrderWriteRequest, scope: OrderScope) async throws -> CommandReceipt
    func update(_ request: OrderWriteRequest, scope: OrderScope) async throws -> CommandReceipt
    func changeStatus(_ change: OrderStatusChange, scope: OrderScope) async throws -> CommandReceipt
    func notifyZalo(code: String, scope: OrderScope) async throws -> CommandReceipt
    /// The admin order report as an Excel file. Paging and sorting do not apply.
    func export(_ filter: OrderFilter) async throws -> Data
    /// The customer's name for a phone number, if known.
    func customerName(phone: String) async throws -> String?
}

/// Account names for the admin's staff pickers.
public protocol StaffDirectory: Sendable {
    func accounts(withRoles roles: [Role]) async throws -> [String]
}

/// Small non-secret values kept between launches.
public protocol KeyValueStore: Sendable {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
}

public final class InMemoryKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    public init() {}

    public func data(forKey key: String) -> Data? { lock.withLock { values[key] } }
    public func set(_ data: Data?, forKey key: String) { lock.withLock { values[key] = data } }
}
