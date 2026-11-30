/// A status write. `floristAccounts` replaces the whole assignment list; it is
/// ignored by the admin and sale endpoints.
public struct OrderStatusChange: Equatable, Sendable {
    public var code: String
    public var status: OrderStatus
    public var version: Int
    public var floristAccounts: [String]?

    public init(code: String, status: OrderStatus, version: Int, floristAccounts: [String]? = nil) {
        self.code = code
        self.status = status
        self.version = version
        self.floristAccounts = floristAccounts
    }
}

public enum FloristAction: String, CaseIterable, Sendable {
    /// Claim an unassigned order.
    case take
    /// Remove myself.
    case drop
    /// Mark my work finished.
    case done
    /// Join someone else's order.
    case support

    /// The web client's button rules, minus the ones the server refuses
    /// (it only accepts changes to orders in a florist-writable status).
    public static func available(for order: Order, me: String) -> [FloristAction] {
        guard OrderStatus.floristWritable.contains(order.status) else { return [] }
        let accounts = order.floristAccounts
        if accounts.isEmpty { return [.take] }
        if accounts.contains(me) {
            switch order.status {
            case .inProcess: return [.drop, .done]
            case .doneProcess: return accounts.count > 1 ? [.drop] : []
            default: return []
            }
        }
        return order.status == .inProcess || order.status == .doneProcess ? [.support] : []
    }

    public func change(for order: Order, me: String) -> OrderStatusChange {
        var accounts = order.floristAccounts
        var status = order.status
        switch self {
        case .take:
            accounts = [me]
            status = .inProcess
        case .drop:
            accounts.removeAll { $0 == me }
            if accounts.isEmpty, status == .inProcess { status = .pending }
        case .done:
            status = .doneProcess
        case .support:
            if !accounts.contains(me) { accounts.append(me) }
        }
        return OrderStatusChange(code: order.code, status: status, version: order.version, floristAccounts: accounts)
    }
}
