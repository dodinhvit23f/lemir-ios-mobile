import Foundation
import LemirCore
import Observation

@MainActor
public protocol OrderLiveObserver: AnyObject {
    func orderEventsArrived(_ events: [OrderEvent])
    /// Events may have been missed.
    func ordersNeedResync()
}

/// What to announce after a batch of events.
public enum OrderAlert: Equatable, Sendable {
    case single(OrderNotification)
    case summary(id: UUID, created: Int, updated: Int, cancelled: Int)
}

/// The one consumer of the live feed for a session: batches events, fans them out
/// to open lists, keeps the inbox, and raises one alert per change.
@MainActor @Observable
public final class OrderLiveHub {
    static let summaryThreshold = 3

    public private(set) var inbox = NotificationInbox()
    public private(set) var alert: OrderAlert?

    private let source: any OrderEventSource
    private let window: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let now: @Sendable () -> Date
    private var traces = TraceRegistry()
    private var pending: [OrderEvent] = []
    private var flushTask: Task<Void, Never>?
    private var observers: [WeakObserver] = []
    private var hasRun = false

    private struct WeakObserver {
        weak var value: (any OrderLiveObserver)?
    }

    public init(
        source: any OrderEventSource,
        window: Duration = .seconds(1),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.source = source
        self.window = window
        self.sleep = sleep
        self.now = now
    }

    /// Listens until cancelled. The app runs this while in the foreground.
    public func run() async {
        // Anything may have happened while we were not listening.
        if hasRun { resync() }
        hasRun = true
        for await signal in source.signals() {
            switch signal {
            case let .event(event): enqueue(event)
            case .resync: resync()
            }
        }
        // Deliver what is buffered rather than dropping it.
        flush()
    }

    public func observe(_ observer: any OrderLiveObserver) {
        observers.removeAll { $0.value == nil || $0.value === observer }
        observers.append(WeakObserver(value: observer))
    }

    /// Marks a write of our own so its echo raises no alert.
    public func claim(_ receipt: CommandReceipt) {
        _ = traces.claim(receipt.traceID, now: now())
    }

    public func markRead(_ id: String) { inbox.markRead(id) }
    public func markAllRead() { inbox.markAllRead() }
    public func clearInbox() { inbox.clear() }
    public func dismissAlert() { alert = nil }

    private func enqueue(_ event: OrderEvent) {
        pending.append(event)
        // A fixed window from the first event, not a debounce, so delay is bounded.
        guard flushTask == nil else { return }
        flushTask = Task { [weak self, sleep, window] in
            try? await sleep(window)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func resync() {
        // A refetch supersedes anything still buffered.
        flushTask?.cancel()
        flushTask = nil
        flush()
        for observer in observers {
            observer.value?.ordersNeedResync()
        }
    }

    private func flush() {
        flushTask?.cancel()
        flushTask = nil
        guard !pending.isEmpty else { return }
        let batch = pending
        pending = []

        announce(OrderEventCoalescer.coalesce(batch))
        // Lists get everything: merging is idempotent by version.
        for observer in observers {
            observer.value?.orderEventsArrived(batch)
        }
    }

    private func announce(_ groups: [CoalescedOrderEvent]) {
        let date = now()
        let surfaced = groups.filter { group in
            guard !group.traceIDs.isEmpty else { return true }
            // Claim every id, even after one is found to be new.
            return group.traceIDs.map { traces.claim($0, now: date) }.contains(true)
        }
        guard !surfaced.isEmpty else { return }

        let notifications = surfaced.map { group in
            let event = group.event
            let id = event.traceID.isEmpty
                ? "\(event.order.code)-\(event.order.version)-\(event.type.rawValue)"
                : event.traceID
            return OrderNotification(
                id: id,
                type: event.type,
                orderCode: event.order.code,
                actor: event.actor,
                receivedAt: date
            )
        }
        inbox.add(notifications, now: date)

        if notifications.count <= Self.summaryThreshold {
            // The newest one is what the single toast shows.
            alert = notifications.last.map(OrderAlert.single)
        } else {
            let created = surfaced.count { $0.event.type == .created }
            let cancelled = surfaced.count { $0.event.type == .cancelled }
            alert = .summary(
                id: UUID(),
                created: created,
                updated: surfaced.count - created - cancelled,
                cancelled: cancelled
            )
        }
    }
}
