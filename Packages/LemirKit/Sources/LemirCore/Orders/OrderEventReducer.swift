import Foundation

/// The client-side mirror of a list query, used to place live events.
public struct OrderMatcher: Sendable {
    public var scope: OrderScope
    public var filter: OrderFilter
    public var today: LocalDay

    public init(scope: OrderScope, filter: OrderFilter, today: LocalDay) {
        self.scope = scope
        self.filter = filter
        self.today = today
    }

    /// - Parameter ignoringSearch: the server's text search cannot be mirrored
    ///   exactly, so it must not remove rows the server already returned.
    public func matches(_ order: Order, ignoringSearch: Bool = false) -> Bool {
        if scope == .florist, !OrderStatus.floristVisible.contains(order.status) { return false }
        if !filter.statuses.isEmpty, !filter.statuses.contains(order.status) { return false }
        if !matchesDates(order) { return false }
        if scope == .admin, !matchesStaff(order) { return false }
        return ignoringSearch || matchesSearch(order)
    }

    private func matchesDates(_ order: Order) -> Bool {
        // The server filters by creation date here, which events do not carry.
        if scope != .florist, filter.sort == .newestCreated { return true }
        let start = filter.resolvedStart
        let end = filter.resolvedEnd
        guard let delivery = order.deliveryStart else { return start == nil && end == nil }

        if scope == .admin {
            // Overlap between the delivery window and the filter range.
            if let start, (order.deliveryEnd ?? delivery) < VNTime.date(start.day, start.time) { return false }
            if let end, delivery > VNTime.date(end.day, end.time) { return false }
            return true
        }
        // Sale and florist lists compare the delivery day only.
        let day = VNTime.day(of: delivery)
        let firstDay = start?.day ?? defaultFirstDay
        if day < firstDay { return false }
        if let end, day > end.day { return false }
        return true
    }

    /// Without a start date the sale and florist lists go back three months.
    private var defaultFirstDay: LocalDay {
        let month = today.calendarMonth.adding(months: -3)
        return LocalDay(year: month.year, month: month.month, day: min(today.day, month.lastDay.day))
    }

    private func matchesStaff(_ order: Order) -> Bool {
        if let sale = filter.saleAccount, !AccountList.join(order.saleAccounts).containsIgnoringCase(sale) {
            return false
        }
        guard let florist = filter.floristAccount else { return true }
        if florist == OrderFilter.unassigned { return order.floristAccounts.isEmpty }
        return AccountList.join(order.floristAccounts).containsIgnoringCase(florist)
    }

    private func matchesSearch(_ order: Order) -> Bool {
        let term = filter.search.trimmed
        guard !term.isEmpty else { return true }
        let fields = [order.code, order.customerName, order.receiverName, order.customerPhone, order.receiverPhone]
        return fields.contains { $0?.containsIgnoringCase(term) == true }
    }
}

extension OrderSort {
    /// True when `lhs` belongs before `rhs`.
    public func areInOrder(_ lhs: Order, _ rhs: Order) -> Bool {
        let (lhsStart, lhsEnd) = lhs.deliveryKey
        let (rhsStart, rhsEnd) = rhs.deliveryKey
        let startAscending: Bool
        let endAscending: Bool
        switch self {
        case .deliveryEarliest: (startAscending, endAscending) = (true, true)
        case .deliveryLatest, .newestCreated: (startAscending, endAscending) = (false, false)
        case .deliveryDayDescending: (startAscending, endAscending) = (false, true)
        }
        if lhsStart != rhsStart { return (lhsStart < rhsStart) == startAscending }
        if lhsEnd != rhsEnd { return (lhsEnd < rhsEnd) == endAscending }
        return lhs.code < rhs.code
    }
}

extension Order {
    fileprivate var deliveryKey: (Date, Date) {
        (deliveryStart ?? .distantPast, deliveryEnd ?? .distantPast)
    }
}

extension String {
    func containsIgnoringCase(_ other: String) -> Bool {
        lowercased().contains(other.lowercased())
    }
}

public struct MergeOutcome: Equatable, Sendable {
    public var orders: [Order]
    /// Rows were added, removed or moved: page boundaries may be stale, refetch when quiet.
    public var needsReconcile: Bool
}

/// Applies live events to a loaded list without a round trip.
public enum OrderEventReducer {
    public static func apply(
        _ events: [OrderEvent],
        to current: [Order],
        matcher: OrderMatcher,
        allPagesLoaded: Bool,
        locked: Set<String> = []
    ) -> MergeOutcome {
        var orders = current
        var needsReconcile = false
        let sort = matcher.filter.sort

        func insert(_ order: Order) {
            // A newly created order tops the creation-date sort.
            let index = sort == .newestCreated
                ? 0
                : orders.firstIndex { sort.areInOrder(order, $0) } ?? orders.endIndex
            // Past the last loaded row it belongs to a page not fetched yet.
            if index == orders.endIndex, !allPagesLoaded, !orders.isEmpty { return }
            orders.insert(order, at: index)
        }

        for event in events {
            let incoming = event.order.projected(for: matcher.scope)
            // Our own write for this order is in flight; its result wins.
            if locked.contains(incoming.code) { continue }

            guard let index = orders.firstIndex(where: { $0.code == incoming.code }) else {
                if matcher.matches(incoming) {
                    insert(incoming)
                    needsReconcile = true
                }
                continue
            }
            let existing = orders[index]
            // Stale events, including the echo of a change we already applied.
            guard incoming.version > existing.version else { continue }

            if !matcher.matches(incoming, ignoringSearch: true) {
                orders.remove(at: index)
                needsReconcile = true
                continue
            }
            let next = incoming.keepingMissingFields(of: existing)
            if sort != .newestCreated, next.deliveryKey != existing.deliveryKey {
                orders.remove(at: index)
                insert(next)
                needsReconcile = true
            } else {
                orders[index] = next
            }
        }
        return MergeOutcome(orders: orders, needsReconcile: needsReconcile)
    }
}

extension Order {
    /// Keeps list-only values that an event payload may omit.
    fileprivate func keepingMissingFields(of previous: Order) -> Order {
        var merged = self
        merged.customerID = customerID ?? previous.customerID
        merged.productID = productID ?? previous.productID
        return merged
    }
}
