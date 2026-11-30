import Foundation
import LemirCore

/// One shape covers the admin, sale and florist order DTOs and the live-event
/// payload; each omits what it does not have.
struct OrderDTO: Decodable {
    var orderCode: String?
    var version: Int?
    var status: String?
    var customerName: String?
    var customerPhone: String?
    var receiverName: String?
    var receiverPhone: String?
    var deliveryAddress: String?
    var deliveryDateStart: String?
    var deliveryDateEnd: String?
    var estimateStart: String?
    var customerSource: String?
    var socialLink: String?
    var samplePictureLink: [String]?
    var orderDescription: String?
    var customerRemark: String?
    var bannerContent: String?
    var actualPrice: Money?
    var discountAmount: Money?
    var deliveryFee: Money?
    var deliveryFeeOption: Int?
    var vatFee: Money?
    var vatFeeOption: Int?
    var salePrice: Money?
    var totalAmount: Money?
    var depositAmount: Money?
    var remainingAmount: Money?
    var saleAccount: String?
    var floristAccount: String?
    var preliminaryBy: String?
    var customerId: Int?
    var productId: Int?
    var parentCode: String?
    var editor: String?

    /// Nil when the record has no code and so cannot be addressed.
    func model() -> Order? {
        guard let orderCode, !orderCode.isEmpty else { return nil }
        return Order(
            code: orderCode,
            version: version ?? 0,
            status: OrderStatus(rawValue: status ?? "pending"),
            customerName: customerName ?? "",
            customerPhone: customerPhone,
            receiverName: receiverName,
            receiverPhone: receiverPhone,
            deliveryAddress: deliveryAddress,
            deliveryStart: deliveryDateStart.flatMap(DateCoding.date(from:)),
            deliveryEnd: deliveryDateEnd.flatMap(DateCoding.date(from:)),
            estimateStart: estimateStart.flatMap(DateCoding.date(from:)),
            source: customerSource.map(CustomerSource.init(rawValue:)),
            socialLink: socialLink,
            imageLinks: (samplePictureLink ?? []).filter { !$0.isEmpty && $0 != "null" },
            details: orderDescription ?? "",
            remark: customerRemark ?? "",
            banner: bannerContent ?? "",
            listPrice: actualPrice,
            discount: discountAmount,
            deliveryFee: deliveryFee,
            deliveryFeeOption: deliveryFeeOption,
            vatFee: vatFee,
            vatPercent: vatFeeOption,
            salePrice: salePrice,
            total: totalAmount,
            deposit: depositAmount,
            remaining: remainingAmount,
            saleAccounts: AccountList.split(saleAccount),
            floristAccounts: AccountList.split(floristAccount),
            preliminaryBy: AccountList.split(preliminaryBy),
            customerID: customerId,
            productID: productId,
            parentCode: parentCode,
            editor: editor
        )
    }
}

struct OrderWriteDTO: Encodable {
    var customerName: String
    var customerPhone: String
    var deliveryAddress: String
    var socialLink: String
    var customerSource: String
    var receiverName: String
    var receiverPhone: String
    var orderDescription: String
    var customerRemark: String
    var bannerContent: String
    var deliveryDateStart: String
    var deliveryDateEnd: String
    var estimateStart: String?
    var samplePictureLink: [String]
    var actualPrice: Money
    var salePrice: Money
    var discountAmount: Money
    var deliveryFee: Money
    var deliveryFeeOption: Int
    var vatFee: Money
    var vatFeeOption: Int
    var totalAmount: Money
    var depositAmount: Money
    var remainingAmount: Money
    var saleAccount: String
    var floristAccount: String?
    var customerId: Int?
    var productId: Int?
    var orderCode: String?
    var version: Int?
    var editor: String?
    var status: String?

    init(_ request: OrderWriteRequest) {
        customerName = request.customerName
        customerPhone = request.customerPhone
        deliveryAddress = request.deliveryAddress
        socialLink = request.socialLink
        customerSource = request.source.rawValue
        receiverName = request.receiverName
        receiverPhone = request.receiverPhone
        orderDescription = request.details
        customerRemark = request.remark
        bannerContent = request.banner
        deliveryDateStart = DateCoding.zonedStamp(request.deliveryStart)
        deliveryDateEnd = DateCoding.zonedStamp(request.deliveryEnd)
        estimateStart = request.estimateStart.map(DateCoding.zonedStamp)
        samplePictureLink = request.imageLinks
        actualPrice = request.price.listPrice
        salePrice = request.price.salePrice
        discountAmount = request.discount
        deliveryFee = request.deliveryFee
        deliveryFeeOption = request.deliveryFeeOption
        vatFee = request.price.vatFee
        vatFeeOption = request.vatPercent
        totalAmount = request.price.total
        depositAmount = request.deposit
        remainingAmount = request.price.remaining
        saleAccount = AccountList.join(request.saleAccounts)
        floristAccount = request.floristAccounts.map(AccountList.join)
        customerId = request.customerID
        productId = request.productID
        orderCode = request.update?.code
        version = request.update?.version
        editor = request.update?.editor
        status = request.update?.status.rawValue
    }
}

/// The business API's page shape; `page` is 1-based.
struct ListPageDTO<Item: Decodable>: Decodable {
    var page: Int?
    var totalPage: Int?
    var pageSize: Int?
    var list: [Item]?

    func page<Model: Sendable>(requested: Int, size: Int, _ transform: (Item) -> Model?) -> Page<Model> {
        Page(
            items: (list ?? []).compactMap(transform),
            // Tracking the requested index avoids depending on each endpoint's base.
            index: requested,
            size: pageSize ?? size,
            totalPages: totalPage ?? 0
        )
    }
}
