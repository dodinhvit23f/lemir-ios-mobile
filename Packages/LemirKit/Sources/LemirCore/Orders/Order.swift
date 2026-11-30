import Foundation

/// An order as seen by any role. Which optional fields are present depends on the
/// scope: the florist list, for instance, carries no phone, address or deposit.
public struct Order: Identifiable, Equatable, Sendable {
    public var code: String
    public var version: Int
    public var status: OrderStatus
    public var customerName: String
    public var customerPhone: String?
    public var receiverName: String?
    public var receiverPhone: String?
    public var deliveryAddress: String?
    public var deliveryStart: Date?
    public var deliveryEnd: Date?
    /// When the florist should finish.
    public var estimateStart: Date?
    public var source: CustomerSource?
    public var socialLink: String?
    public var imageLinks: [String]
    public var details: String
    public var remark: String
    public var banner: String
    public var listPrice: Money?
    public var discount: Money?
    public var deliveryFee: Money?
    public var deliveryFeeOption: Int?
    public var vatFee: Money?
    public var vatPercent: Int?
    public var salePrice: Money?
    public var total: Money?
    public var deposit: Money?
    public var remaining: Money?
    public var saleAccounts: [String]
    public var floristAccounts: [String]
    public var preliminaryBy: [String]
    public var customerID: Int?
    public var productID: Int?
    public var parentCode: String?
    public var editor: String?

    public var id: String { code }

    public init(
        code: String,
        version: Int = 0,
        status: OrderStatus = .pending,
        customerName: String = "",
        customerPhone: String? = nil,
        receiverName: String? = nil,
        receiverPhone: String? = nil,
        deliveryAddress: String? = nil,
        deliveryStart: Date? = nil,
        deliveryEnd: Date? = nil,
        estimateStart: Date? = nil,
        source: CustomerSource? = nil,
        socialLink: String? = nil,
        imageLinks: [String] = [],
        details: String = "",
        remark: String = "",
        banner: String = "",
        listPrice: Money? = nil,
        discount: Money? = nil,
        deliveryFee: Money? = nil,
        deliveryFeeOption: Int? = nil,
        vatFee: Money? = nil,
        vatPercent: Int? = nil,
        salePrice: Money? = nil,
        total: Money? = nil,
        deposit: Money? = nil,
        remaining: Money? = nil,
        saleAccounts: [String] = [],
        floristAccounts: [String] = [],
        preliminaryBy: [String] = [],
        customerID: Int? = nil,
        productID: Int? = nil,
        parentCode: String? = nil,
        editor: String? = nil
    ) {
        self.code = code
        self.version = version
        self.status = status
        self.customerName = customerName
        self.customerPhone = customerPhone
        self.receiverName = receiverName
        self.receiverPhone = receiverPhone
        self.deliveryAddress = deliveryAddress
        self.deliveryStart = deliveryStart
        self.deliveryEnd = deliveryEnd
        self.estimateStart = estimateStart
        self.source = source
        self.socialLink = socialLink
        self.imageLinks = imageLinks
        self.details = details
        self.remark = remark
        self.banner = banner
        self.listPrice = listPrice
        self.discount = discount
        self.deliveryFee = deliveryFee
        self.deliveryFeeOption = deliveryFeeOption
        self.vatFee = vatFee
        self.vatPercent = vatPercent
        self.salePrice = salePrice
        self.total = total
        self.deposit = deposit
        self.remaining = remaining
        self.saleAccounts = saleAccounts
        self.floristAccounts = floristAccounts
        self.preliminaryBy = preliminaryBy
        self.customerID = customerID
        self.productID = productID
        self.parentCode = parentCode
        self.editor = editor
    }

    /// Deposit as a share of the total, to one decimal place.
    public var depositPercentText: String {
        guard let deposit, let total, !deposit.isZero, !total.isZero else { return "0%" }
        let tenths = (deposit.amount / total.amount * 1000).rounded()
        return "\(tenths / 10)%"
    }

    /// Strips what the scope's own list endpoint would not return. Live events
    /// carry the full admin order to every role.
    public func projected(for scope: OrderScope) -> Order {
        var copy = self
        switch scope {
        case .admin:
            break
        case .sale:
            copy.floristAccounts = []
            copy.preliminaryBy = []
        case .florist:
            copy.customerPhone = nil
            copy.receiverName = nil
            copy.receiverPhone = nil
            copy.deliveryAddress = nil
            copy.socialLink = nil
            copy.deposit = nil
            copy.total = nil
            copy.remaining = nil
            copy.saleAccounts = []
        }
        return copy
    }
}

/// Staff assignments travel as one comma-separated string.
public enum AccountList {
    public static func split(_ text: String?) -> [String] {
        (text ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public static func join(_ accounts: [String]) -> String {
        accounts.joined(separator: ",")
    }
}

public enum SocialLink {
    /// A link safe to open: web schemes only. A bare host such as `fb.com/lan`
    /// is completed with https; `none` and free text yield nil.
    public static func url(from text: String?) -> URL? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, !raw.contains(" ")
        else { return nil }
        let lowered = raw.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
            return URL(string: raw)
        }
        // Any other explicit scheme (javascript:, tel:, …) is refused.
        let beforeSlash = raw.prefix(while: { $0 != "/" })
        guard !beforeSlash.contains(":"), beforeSlash.contains("."),
              beforeSlash.first != ".", beforeSlash.last != "."
        else { return nil }
        return URL(string: "https://" + raw)
    }

    public static func isPlaceholder(_ text: String?) -> Bool {
        let value = (text ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        return value.isEmpty || value == "none"
    }
}

public enum ImageLink {
    /// Drive thumbnail links take a size suffix, e.g. `&sz=s330`.
    public static func url(_ link: String, size: Int) -> URL? {
        let value = link.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, value != "null" else { return nil }
        guard value.contains("drive.google.com/thumbnail") else { return URL(string: value) }
        return URL(string: "\(value)&sz=s\(size)")
    }
}
