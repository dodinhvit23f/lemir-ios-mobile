/// Server roles. The backend assigns exactly one per account, but tokens carry a list.
public enum Role: String, Sendable, Codable, CaseIterable {
    case admin = "ADMIN"
    case manager = "MANAGER"
    case user = "USER"
    case florist = "FLORIST"
    case sale = "SALE"

    public init?(wire: String) {
        var value = wire.uppercased()
        if value.hasPrefix("ROLE_") { value.removeFirst(5) }
        self.init(rawValue: value)
    }
}

/// Which family of order endpoints the signed-in account uses.
public enum OrderScope: String, Sendable, Equatable {
    case admin, sale, florist
}

public enum AppTab: String, Sendable, Hashable, CaseIterable {
    case dashboard, orders, attendance, customers, products, more
}

/// What the signed-in account may see and do. Screens ask this type instead of
/// checking role names themselves.
public struct RoleCapabilities: Equatable, Sendable {
    public let roles: Set<Role>

    public init(roles: Set<Role>) {
        self.roles = roles
    }

    public var orderScope: OrderScope? {
        if roles.contains(.admin) { return .admin }
        if roles.contains(.sale) { return .sale }
        if roles.contains(.florist) { return .florist }
        return nil
    }

    /// The auth server rejects `/user/**` for administrators and managers.
    public var canSelfAttend: Bool {
        !roles.isDisjoint(with: [.user, .florist, .sale]) && !roles.contains(.admin)
    }

    public var canManageCatalog: Bool { orderScope == .admin || orderScope == .sale }
    public var canAdminister: Bool { roles.contains(.admin) }
    public var canCreateOrders: Bool { canManageCatalog }
    public var canDeleteProducts: Bool { canAdminister }

    /// Empty for an account this app cannot serve (for example a manager).
    public var tabs: [AppTab] {
        switch orderScope {
        case .admin: [.dashboard, .orders, .attendance, .more]
        case .sale: [.orders, .attendance, .customers, .products, .more]
        case .florist: [.orders, .attendance, .more]
        case nil: canSelfAttend ? [.attendance, .more] : []
        }
    }
}

public struct SessionIdentity: Equatable, Sendable, Codable {
    public var username: String
    public var roles: Set<Role>
    public var tenant: String

    public init(username: String, roles: Set<Role>, tenant: String) {
        self.username = username
        self.roles = roles
        self.tenant = tenant
    }

    public var capabilities: RoleCapabilities { RoleCapabilities(roles: roles) }
}
