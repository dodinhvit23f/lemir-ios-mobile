import Foundation

/// How the delivery fee is charged.
public enum DeliveryFeeOption {
    public static let shopPays = 0
    public static let customerPays = 1
    public static let customerPaysWithVAT = 2
}

public enum VATOption {
    public static let all = [0, 5, 8, 10]
    public static let standard = 8
}

public struct PriceInput: Equatable, Sendable {
    public var listPrice: Money
    public var discount: Money
    public var deliveryFee: Money
    public var deposit: Money
    public var deliveryFeeOption: Int
    public var vatPercent: Int

    public init(
        listPrice: Money = .zero,
        discount: Money = .zero,
        deliveryFee: Money = .zero,
        deposit: Money = .zero,
        deliveryFeeOption: Int = DeliveryFeeOption.customerPays,
        vatPercent: Int = VATOption.standard
    ) {
        self.listPrice = listPrice
        self.discount = discount
        self.deliveryFee = deliveryFee
        self.deposit = deposit
        self.deliveryFeeOption = deliveryFeeOption
        self.vatPercent = vatPercent
    }

    var chargedDeliveryFee: Money {
        deliveryFeeOption == DeliveryFeeOption.customerPays
            || deliveryFeeOption == DeliveryFeeOption.customerPaysWithVAT ? deliveryFee : .zero
    }
}

public struct PriceBreakdown: Equatable, Sendable {
    public var listPrice: Money
    public var salePrice: Money
    public var vatFee: Money
    public var total: Money
    public var remaining: Money
}

/// The two price formulas of the web client.
public enum PriceCalculator {
    /// From the list price to what the customer pays.
    public static func totals(_ input: PriceInput) -> PriceBreakdown {
        let rate = Decimal(input.vatPercent) / 100
        let salePrice = input.listPrice - input.discount
        var vat = salePrice.amount * rate
        if input.deliveryFeeOption == DeliveryFeeOption.customerPaysWithVAT {
            vat += input.deliveryFee.amount * rate
        }
        let total = salePrice + input.chargedDeliveryFee + Money(vat)
        return PriceBreakdown(
            listPrice: input.listPrice,
            salePrice: salePrice,
            vatFee: Money(vat),
            total: total,
            remaining: total - input.deposit
        )
    }

    /// From the total the customer pays (delivery included) back to the pre-tax price.
    /// `input.listPrice` is ignored. The item price is rounded to a whole đồng and
    /// VAT absorbs the difference, so the total stays exact.
    public static func fromTotal(_ total: Money, _ input: PriceInput) -> PriceBreakdown {
        let factor = 1 + Decimal(input.vatPercent) / 100
        let shipping = input.chargedDeliveryFee
        let shippingPart = input.deliveryFeeOption == DeliveryFeeOption.customerPaysWithVAT
            ? input.deliveryFee.amount * factor
            : shipping.amount
        let salePrice = Money(max(Decimal.zero, ((total.amount - shippingPart) / factor).rounded()))
        return PriceBreakdown(
            listPrice: salePrice + input.discount,
            salePrice: salePrice,
            vatFee: total - shipping - salePrice,
            total: total,
            remaining: total - input.deposit
        )
    }
}
