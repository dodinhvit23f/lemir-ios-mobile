import Foundation

/// The body of a create or update call. An update replaces the whole record.
public struct OrderWriteRequest: Equatable, Sendable {
    public var customerName: String
    public var customerPhone: String
    public var deliveryAddress: String
    public var socialLink: String
    public var source: CustomerSource
    public var receiverName: String
    public var receiverPhone: String
    public var details: String
    public var remark: String
    public var banner: String
    public var deliveryStart: Date
    public var deliveryEnd: Date
    public var estimateStart: Date?
    public var imageLinks: [String]
    public var price: PriceBreakdown
    public var discount: Money
    public var deliveryFee: Money
    public var deliveryFeeOption: Int
    public var vatPercent: Int
    public var deposit: Money
    public var saleAccounts: [String]
    /// Nil for the sale endpoint, which does not accept florist assignment.
    public var floristAccounts: [String]?
    public var customerID: Int?
    public var productID: Int?
    /// Set for updates only.
    public var update: Update?

    public struct Update: Equatable, Sendable {
        public var code: String
        public var version: Int
        public var editor: String
        public var status: OrderStatus
    }
}

public enum OrderValidationIssue: Equatable, Sendable {
    case missingCustomerName
    case missingCustomerPhone
    case missingListPrice
    case missingAddress
    case missingImage
    case missingSaleAccount
    case deliveryEndsBeforeStart
    case tooManyImages(maximum: Int)
    case addressTooLong(maximum: Int)
    case bannerTooLong(maximum: Int)
    case descriptionTooLong(maximum: Int)
    case negativeAmount
    case imagesNotUploaded
}

/// Everything the order form edits. A value type, so "has anything changed?" is
/// simply `draft != original`.
public struct OrderDraft: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case create
        case clone(sourceCode: String)
        case update(Original)
    }

    /// The parts of an existing order that must be sent back unchanged.
    public struct Original: Equatable, Sendable {
        public var code: String
        public var version: Int
        public var status: OrderStatus
        public var customerID: Int?
        public var customerPhone: String
        public var productID: Int?
        /// Kept when it is not expressible as "N minutes before delivery".
        public var unrepresentableEstimate: Date?
        public var saleAccounts: [String]
        public var floristAccounts: [String]
    }

    public static let addressLimit = 1000
    public static let bannerLimit = 1000
    public static let descriptionLimit = 8000

    public var mode: Mode
    public var customerName = ""
    public var customerPhone = ""
    public var deliveryAddress = ""
    public var socialLink = ""
    public var source = CustomerSource.facebook
    public var receiverName = ""
    public var receiverPhone = ""
    public var details = ""
    public var remark = ""
    public var banner = ""
    public var deliveryStart: Date
    public var deliveryEnd: Date
    /// "Finish this many minutes before delivery".
    public var prepareMinutes: Int?
    public var listPrice: Money?
    public var discount: Money?
    public var deliveryFee: Money?
    public var deposit: Money?
    public var deliveryFeeOption = DeliveryFeeOption.customerPays
    public var vatPercent = VATOption.standard
    /// When set, the total is the input and the list price is derived from it.
    public private(set) var enteredTotal: Money?
    public var saleAccounts: [String] = []
    public var floristAccounts: [String] = []
    public var images: [DraftImage] = []

    public init(mode: Mode = .create, now: Date) {
        self.mode = mode
        // Seconds are meaningless to the user and would defeat equality checks.
        let minute = VNTime.time(of: now)
        let start = VNTime.date(VNTime.day(of: now), TimeOfDay(hour: minute.hour, minute: minute.minute))
        deliveryStart = start
        deliveryEnd = start
    }

    public static func editing(_ order: Order, now: Date) -> OrderDraft {
        var draft = OrderDraft(now: now)
        draft.copyContent(of: order)
        draft.deliveryStart = order.deliveryStart ?? draft.deliveryStart
        draft.deliveryEnd = order.deliveryEnd ?? draft.deliveryStart
        draft.deposit = order.deposit
        draft.floristAccounts = order.floristAccounts
        var unrepresentable: Date?
        if let estimate = order.estimateStart {
            let minutes = Int(draft.deliveryStart.timeIntervalSince(estimate) / 60)
            if minutes > 0 {
                draft.prepareMinutes = minutes
            } else {
                unrepresentable = estimate
            }
        }
        draft.mode = .update(Original(
            code: order.code,
            version: order.version,
            status: order.status,
            customerID: order.customerID,
            customerPhone: order.customerPhone ?? "",
            productID: order.productID,
            unrepresentableEstimate: unrepresentable,
            saleAccounts: order.saleAccounts,
            floristAccounts: order.floristAccounts
        ))
        return draft
    }

    /// A new order prefilled from another: dates, deposit and florists start over.
    public static func cloning(_ order: Order, now: Date) -> OrderDraft {
        var draft = OrderDraft(mode: .clone(sourceCode: order.code), now: now)
        draft.copyContent(of: order)
        return draft
    }

    private mutating func copyContent(of order: Order) {
        customerName = order.customerName
        customerPhone = order.customerPhone ?? ""
        deliveryAddress = order.deliveryAddress ?? ""
        socialLink = SocialLink.isPlaceholder(order.socialLink) ? "" : order.socialLink ?? ""
        source = order.source ?? .other
        receiverName = order.receiverName ?? ""
        receiverPhone = order.receiverPhone ?? ""
        details = order.details
        remark = order.remark
        banner = order.banner
        listPrice = order.listPrice
        discount = order.discount
        deliveryFee = order.deliveryFee
        deliveryFeeOption = order.deliveryFeeOption ?? DeliveryFeeOption.customerPays
        vatPercent = order.vatPercent ?? VATOption.standard
        saleAccounts = order.saleAccounts
        images = order.imageLinks.map { DraftImage(content: .remote($0)) }
    }

    public var isUpdate: Bool {
        if case .update = mode { true } else { false }
    }

    public var isTotalDriven: Bool { enteredTotal != nil }

    /// Switches between "list price in" and "total in", carrying the current figures over.
    public mutating func setTotalDriven(_ enabled: Bool) {
        guard enabled != isTotalDriven else { return }
        let current = price
        if enabled {
            enteredTotal = current.total
        } else {
            enteredTotal = nil
            listPrice = current.listPrice
        }
    }

    public mutating func enterTotal(_ total: Money) {
        enteredTotal = total
    }

    private var priceInput: PriceInput {
        PriceInput(
            listPrice: listPrice ?? .zero,
            discount: discount ?? .zero,
            deliveryFee: deliveryFee ?? .zero,
            deposit: deposit ?? .zero,
            deliveryFeeOption: deliveryFeeOption,
            vatPercent: vatPercent
        )
    }

    public var price: PriceBreakdown {
        if let enteredTotal {
            PriceCalculator.fromTotal(enteredTotal, priceInput)
        } else {
            PriceCalculator.totals(priceInput)
        }
    }

    /// Problems in the order the user should fix them. `actor` is the signed-in account.
    public func validate(scope: OrderScope, actor: String) -> [OrderValidationIssue] {
        var issues: [OrderValidationIssue] = []
        if customerName.isBlank { issues.append(.missingCustomerName) }
        if customerPhone.isBlank { issues.append(.missingCustomerPhone) }
        if listPrice == nil, enteredTotal == nil { issues.append(.missingListPrice) }
        if deliveryAddress.isBlank { issues.append(.missingAddress) }
        if images.isEmpty { issues.append(.missingImage) }
        if effectiveSaleAccounts(scope: scope, actor: actor).isEmpty { issues.append(.missingSaleAccount) }
        if deliveryStart > deliveryEnd { issues.append(.deliveryEndsBeforeStart) }
        if images.count > ImageUpload.maximumPerRecord {
            issues.append(.tooManyImages(maximum: ImageUpload.maximumPerRecord))
        }
        if deliveryAddress.count > Self.addressLimit { issues.append(.addressTooLong(maximum: Self.addressLimit)) }
        if banner.count > Self.bannerLimit { issues.append(.bannerTooLong(maximum: Self.bannerLimit)) }
        if details.count > Self.descriptionLimit {
            issues.append(.descriptionTooLong(maximum: Self.descriptionLimit))
        }
        let amounts = [price.salePrice, price.total, discount ?? .zero, deliveryFee ?? .zero, deposit ?? .zero]
        if amounts.contains(where: { $0 < .zero }) { issues.append(.negativeAmount) }
        return issues
    }

    private func effectiveSaleAccounts(scope: OrderScope, actor: String) -> [String] {
        scope == .admin ? saleAccounts : [actor].filter { !$0.isEmpty }
    }

    /// Throws the first problem. Every image must have been uploaded by now.
    public func request(scope: OrderScope, actor: String) throws(OrderDraftError) -> OrderWriteRequest {
        if let issue = validate(scope: scope, actor: actor).first {
            throw OrderDraftError(issue: issue)
        }
        let links = images.compactMap(\.link)
        guard links.count == images.count else { throw OrderDraftError(issue: .imagesNotUploaded) }

        let price = price
        var estimate = prepareMinutes.flatMap { minutes in
            minutes > 0 ? deliveryStart.addingTimeInterval(Double(-minutes * 60)) : nil
        }
        var customerID: Int?
        var productID: Int?
        var update: OrderWriteRequest.Update?
        if case let .update(original) = mode {
            if estimate == nil { estimate = original.unrepresentableEstimate }
            // A changed phone means a different customer: let the server resolve it again.
            customerID = customerPhone.trimmed == original.customerPhone.trimmed ? original.customerID : nil
            productID = original.productID
            update = .init(code: original.code, version: original.version, editor: actor, status: original.status)
        }

        return OrderWriteRequest(
            customerName: customerName.trimmed,
            customerPhone: customerPhone.trimmed,
            deliveryAddress: deliveryAddress.trimmed,
            socialLink: socialLink.isBlank ? "none" : socialLink.trimmed,
            source: source,
            receiverName: receiverName.trimmed,
            receiverPhone: receiverPhone.trimmed,
            details: details,
            remark: remark,
            banner: banner,
            deliveryStart: deliveryStart,
            deliveryEnd: deliveryEnd,
            estimateStart: estimate,
            imageLinks: links,
            price: price,
            discount: discount ?? .zero,
            deliveryFee: deliveryFee ?? .zero,
            deliveryFeeOption: deliveryFeeOption,
            vatPercent: vatPercent,
            deposit: deposit ?? .zero,
            saleAccounts: effectiveSaleAccounts(scope: scope, actor: actor),
            floristAccounts: scope == .admin ? floristAccounts : nil,
            customerID: customerID,
            productID: productID,
            update: update
        )
    }
}

public struct OrderDraftError: Error, Equatable {
    public var issue: OrderValidationIssue
}

extension String {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isBlank: Bool { trimmed.isEmpty }
}
