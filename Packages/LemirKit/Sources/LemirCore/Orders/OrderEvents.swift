import Foundation

public enum OrderEventType: String, Sendable, CaseIterable {
    case created = "ORDER_CREATED"
    case updated = "ORDER_UPDATED"
    case cancelled = "ORDER_CANCEL"
    case paid = "ORDER_PAID"
    case taskedByFlorist = "ORDER_TASKED_BY_FLORIST"
    case supportedByFlorist = "ORDER_SUPPORTED_BY_FLORIST"
    case preliminaryTaken = "ORDER_PRELIMINARY_TAKEN_BY_FLORIST"
    case preliminaryDropped = "ORDER_PRELIMINARY_DROPPED_BY_FLORIST"
    case doneProcess = "ORDER_DONE_PROCESS"

    public var isUpdateLike: Bool { self != .created && self != .cancelled }
}

public struct OrderEvent: Equatable, Sendable {
    public var type: OrderEventType
    public var order: Order
    public var actor: String
    public var traceID: String

    public init(type: OrderEventType, order: Order, actor: String, traceID: String) {
        self.type = type
        self.order = order
        self.actor = actor
        self.traceID = traceID
    }
}

public enum OrderStreamSignal: Equatable, Sendable {
    case event(OrderEvent)
    /// Events may have been missed (reconnect, overflow): refetch.
    case resync
}

public protocol OrderEventSource: Sendable {
    /// A live feed that reconnects on its own until the consumer stops iterating.
    func signals() -> AsyncStream<OrderStreamSignal>
}

public struct CoalescedOrderEvent: Equatable, Sendable {
    /// The newest event for the order, labelled "created" if the group created it.
    public var event: OrderEvent
    /// Every trace id of the group, for ignoring the echo of our own writes.
    public var traceIDs: [String]
}

public enum OrderEventCoalescer {
    /// One entry per order, keeping the highest version (the later event wins a tie),
    /// in order of first appearance.
    public static func coalesce(_ events: [OrderEvent]) -> [CoalescedOrderEvent] {
        var order: [String] = []
        var groups: [String: (event: OrderEvent, traceIDs: [String], created: Bool)] = [:]
        for event in events {
            let code = event.order.code
            let trace = event.traceID.isEmpty ? [] : [event.traceID]
            if var group = groups[code] {
                if event.order.version >= group.event.order.version { group.event = event }
                group.traceIDs += trace
                group.created = group.created || event.type == .created
                groups[code] = group
            } else {
                order.append(code)
                groups[code] = (event, trace, event.type == .created)
            }
        }
        return order.map { code in
            var (event, traceIDs, created) = groups[code]!
            if created, event.type.isUpdateLike { event.type = .created }
            return CoalescedOrderEvent(event: event, traceIDs: traceIDs)
        }
    }
}

/// Remembers recently seen trace ids so one write raises at most one alert.
public struct TraceRegistry: Sendable {
    public static let lifetime: TimeInterval = 15
    private var expiry: [String: Date] = [:]

    public init() {}

    /// True for the first claim of an id. An empty id is always new.
    public mutating func claim(_ id: String, now: Date) -> Bool {
        expiry = expiry.filter { $0.value > now }
        guard !id.isEmpty else { return true }
        if expiry[id] != nil { return false }
        expiry[id] = now.addingTimeInterval(Self.lifetime)
        return true
    }
}

public struct OrderNotification: Identifiable, Equatable, Sendable {
    public let id: String
    public var type: OrderEventType
    public var orderCode: String
    public var actor: String
    public var receivedAt: Date
    public var isRead: Bool

    public init(id: String, type: OrderEventType, orderCode: String, actor: String, receivedAt: Date, isRead: Bool = false) {
        self.id = id
        self.type = type
        self.orderCode = orderCode
        self.actor = actor
        self.receivedAt = receivedAt
        self.isRead = isRead
    }
}

/// Newest first, at most 200 entries from the last 24 hours.
public struct NotificationInbox: Equatable, Sendable {
    public static let capacity = 200
    public static let retention: TimeInterval = 24 * 3600

    public private(set) var items: [OrderNotification] = []

    public init() {}

    public var unreadCount: Int { items.count { !$0.isRead } }

    public mutating func add(_ new: [OrderNotification], now: Date) {
        var seen = Set(items.map(\.id))
        let fresh = new.filter { seen.insert($0.id).inserted }
        items = (fresh.reversed() + items).filter { now.timeIntervalSince($0.receivedAt) < Self.retention }
        if items.count > Self.capacity { items.removeLast(items.count - Self.capacity) }
    }

    public mutating func markRead(_ id: String) {
        if let index = items.firstIndex(where: { $0.id == id }) { items[index].isRead = true }
    }

    public mutating func markAllRead() {
        for index in items.indices { items[index].isRead = true }
    }

    public mutating func clear() { items = [] }
}
