/// Semantic colour of a status. The design system maps each to a theme colour,
/// so there is exactly one status-to-colour table in the app.
public enum StatusTone: Sendable {
    case danger, warning, debt, success, neutral
}

/// Lower-case wire value. A struct rather than an enum so that a status added on
/// the server never breaks decoding.
public struct OrderStatus: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue.lowercased()
    }

    public static let pending = OrderStatus(rawValue: "pending")
    /// Set only by the backend; the web client has no action for it.
    public static let preliminary = OrderStatus(rawValue: "preliminary")
    public static let inProcess = OrderStatus(rawValue: "in_process")
    public static let doneProcess = OrderStatus(rawValue: "done_process")
    public static let inDelivery = OrderStatus(rawValue: "in_delivery")
    public static let doneDelivery = OrderStatus(rawValue: "done_delivery")
    public static let inDebit = OrderStatus(rawValue: "in_debit")
    public static let done = OrderStatus(rawValue: "done")
    public static let cancel = OrderStatus(rawValue: "cancel")

    /// The statuses a person can pick, in the order the web client lists them.
    public static let selectable: [OrderStatus] = [
        .pending, .inProcess, .doneProcess, .inDelivery, .doneDelivery, .cancel, .inDebit, .done,
    ]

    /// A florist may only move an order between these.
    public static let floristWritable: Set<OrderStatus> = [.pending, .preliminary, .inProcess, .doneProcess]
    /// What the florist order list returns.
    public static let floristVisible: Set<OrderStatus> = floristWritable.union([.done])

    public var tone: StatusTone {
        switch self {
        case .doneProcess, .inDelivery, .doneDelivery: .warning
        case .inDebit: .debt
        case .done: .success
        case .cancel: .neutral
        default: .danger
        }
    }
}

/// Where the customer came from. Sent upper-case; received lower-case.
public struct CustomerSource: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue.uppercased()
    }

    public static let facebook = CustomerSource(rawValue: "FACEBOOK")
    public static let instagram = CustomerSource(rawValue: "INSTAGRAM")
    public static let zalo = CustomerSource(rawValue: "ZALO")
    public static let tiktok = CustomerSource(rawValue: "TIKTOK")
    public static let telegram = CustomerSource(rawValue: "TELEGRAM")
    public static let hotline = CustomerSource(rawValue: "HOTLINE")
    public static let regularCustomer = CustomerSource(rawValue: "REGULAR_CUSTOMER")
    public static let staff = CustomerSource(rawValue: "CUSTOMER")
    public static let email = CustomerSource(rawValue: "EMAIL")
    public static let other = CustomerSource(rawValue: "OTHER")

    public static let selectable: [CustomerSource] = [
        .facebook, .instagram, .zalo, .tiktok, .telegram, .hotline, .regularCustomer, .staff, .email, .other,
    ]
}
