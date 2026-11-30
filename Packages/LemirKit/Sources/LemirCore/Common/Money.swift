import Foundation

/// An amount in Vietnamese đồng. Backed by `Decimal` because VAT can produce fractions,
/// which the backend accepts and the web client preserves.
public struct Money: Hashable, Comparable, Sendable {
    public var amount: Decimal

    public init(_ amount: Decimal) {
        self.amount = amount
    }

    public init(_ amount: Int) {
        self.amount = Decimal(amount)
    }

    public static let zero = Money(Decimal.zero)

    public var isZero: Bool { amount == 0 }
    public var isPositive: Bool { amount > 0 }

    public static func < (lhs: Money, rhs: Money) -> Bool { lhs.amount < rhs.amount }
    public static func + (lhs: Money, rhs: Money) -> Money { Money(lhs.amount + rhs.amount) }
    public static func - (lhs: Money, rhs: Money) -> Money { Money(lhs.amount - rhs.amount) }

    /// Grouped with commas (`1,250,000`) like the web app. Written by hand so that
    /// Linux and iOS produce identical text regardless of locale data.
    public var formatted: String {
        NumberText.grouped(amount, maximumFractionDigits: 3)
    }

    /// Parses user input such as `1,250,000`. Returns nil when there are no digits.
    public init?(userInput: String) {
        let cleaned = userInput.filter { $0.isASCII && ($0.isNumber || $0 == ".") }
        guard cleaned.contains(where: \.isNumber),
              cleaned.filter({ $0 == "." }).count <= 1,
              let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
        else { return nil }
        self.amount = value
    }
}

extension Money: Codable {
    public init(from decoder: any Decoder) throws {
        amount = try decoder.singleValueContainer().decode(Decimal.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(amount)
    }
}

extension Decimal {
    /// Rounds to `scale` fraction digits, halves away from zero.
    public func rounded(scale: Int = 0) -> Decimal {
        var source = self
        var result = Decimal()
        NSDecimalRound(&result, &source, scale, .plain)
        return result
    }

    public var doubleValue: Double { NSDecimalNumber(decimal: self).doubleValue }
}

public enum NumberText {
    public static func grouped(_ value: Decimal, maximumFractionDigits: Int = 0) -> String {
        let rounded = value.rounded(scale: maximumFractionDigits)
        var text = "\(rounded.magnitude)"
        var fraction = ""
        if let dot = text.firstIndex(of: ".") {
            fraction = String(text[dot...])
            text = String(text[..<dot])
        }
        var groups: [Substring] = []
        var rest = Substring(text)
        while rest.count > 3 {
            groups.insert(rest.suffix(3), at: 0)
            rest = rest.dropLast(3)
        }
        groups.insert(rest, at: 0)
        return (rounded < 0 ? "-" : "") + groups.joined(separator: ",") + fraction
    }
}
