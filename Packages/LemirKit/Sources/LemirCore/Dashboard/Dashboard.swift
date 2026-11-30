import Foundation

public struct DateSpan: Hashable, Sendable {
    public var first: LocalDay
    public var last: LocalDay

    public init(_ first: LocalDay, _ last: LocalDay) {
        self.first = first
        self.last = last
    }

    public static func months(_ from: LocalMonth, _ to: LocalMonth) -> DateSpan {
        DateSpan(from.firstDay, to.lastDay)
    }
}

public enum FinanceRange: Int, CaseIterable, Sendable {
    case month = 1
    case year = 12
    case threeYears = 36
}

public enum DashboardRanges {
    /// The server rejects spans of 365 days or more; eleven months always fit.
    static let monthsPerRequest = 11

    /// The last `range` calendar months and the same number before them, each cut
    /// into spans the server accepts.
    public static func comparison(_ range: FinanceRange, today: LocalDay) -> (current: [DateSpan], previous: [DateSpan]) {
        let end = today.calendarMonth
        let count = range.rawValue
        return (
            spans(from: end.adding(months: 1 - count), to: end),
            spans(from: end.adding(months: 1 - 2 * count), to: end.adding(months: -count))
        )
    }

    public static func spans(from first: LocalMonth, to last: LocalMonth) -> [DateSpan] {
        var result: [DateSpan] = []
        var start = first
        while start <= last {
            let end = min(start.adding(months: monthsPerRequest - 1), last)
            result.append(.months(start, end))
            start = end.adding(months: 1)
        }
        return result
    }

    /// The twelve months ending with the current one, oldest first.
    public static func trailingYear(today: LocalDay) -> [LocalMonth] {
        let end = today.calendarMonth
        return (0..<12).map { end.adding(months: $0 - 11) }
    }

    /// Percentage change, or nil when there is nothing to compare with.
    public static func delta(_ current: Money, _ previous: Money) -> Double? {
        guard !previous.isZero else { return nil }
        return ((current.amount - previous.amount) / abs(previous.amount) * 100).doubleValue
    }
}

public struct FinanceFigures: Equatable, Sendable {
    public var revenue: Money
    public var total: Money
    public var vat: Money
    public var deliveryFee: Money

    public init(revenue: Money = .zero, total: Money = .zero, vat: Money = .zero, deliveryFee: Money = .zero) {
        self.revenue = revenue
        self.total = total
        self.vat = vat
        self.deliveryFee = deliveryFee
    }

    public static func + (lhs: FinanceFigures, rhs: FinanceFigures) -> FinanceFigures {
        FinanceFigures(
            revenue: lhs.revenue + rhs.revenue,
            total: lhs.total + rhs.total,
            vat: lhs.vat + rhs.vat,
            deliveryFee: lhs.deliveryFee + rhs.deliveryFee
        )
    }
}

public struct OrderCounts: Equatable, Sendable {
    public var inProgress: Int
    public var inDebt: Int
    public var done: Int

    public init(inProgress: Int = 0, inDebt: Int = 0, done: Int = 0) {
        self.inProgress = inProgress
        self.inDebt = inDebt
        self.done = done
    }
}

/// A sale's or florist's own month.
public struct PersonalSummary: Equatable, Sendable {
    public var inProgress: Int
    public var inDebt: Int
    public var done: Int
    public var orders: Int
    public var revenue: Money
    public var sharedOrders: Int
    public var sharedRevenue: Money

    public init(
        inProgress: Int = 0, inDebt: Int = 0, done: Int = 0, orders: Int = 0, revenue: Money = .zero,
        sharedOrders: Int = 0, sharedRevenue: Money = .zero
    ) {
        self.inProgress = inProgress
        self.inDebt = inDebt
        self.done = done
        self.orders = orders
        self.revenue = revenue
        self.sharedOrders = sharedOrders
        self.sharedRevenue = sharedRevenue
    }
}

public struct StaffPerformance: Identifiable, Equatable, Sendable {
    /// Everyone credited; empty for unassigned work.
    public var names: [String]
    public var orders: Int
    public var revenue: Money

    public var id: String { names.joined(separator: ",") }

    public init(names: [String], orders: Int, revenue: Money) {
        self.names = names
        self.orders = orders
        self.revenue = revenue
    }
}

public protocol DashboardRepository: Sendable {
    func counts(_ span: DateSpan) async throws -> OrderCounts
    func finance(_ span: DateSpan) async throws -> FinanceFigures
    func debt(_ span: DateSpan) async throws -> Money
    func performance(role: Role, _ span: DateSpan) async throws -> [StaffPerformance]
    /// Sale and florist only.
    func personal(_ span: DateSpan, scope: OrderScope) async throws -> PersonalSummary
}
