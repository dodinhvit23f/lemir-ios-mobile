import Foundation
import LemirCore
import Observation

public enum LoadPhase: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed(AppError)
}

public enum OrderListMessage: Equatable, Sendable {
    case conflict(orderCode: String)
    case zaloSent
    case zaloMissingFlorist
    case failure(AppError)
}

/// The order list of every role. Differences between roles come from `scope`.
@MainActor @Observable
public final class OrderListModel: OrderLiveObserver {
    public let scope: OrderScope
    public let username: String

    /// What the filter controls show.
    public var draft: OrderFilter
    /// What the visible rows were fetched with. Only this drives requests and merges.
    public private(set) var applied: OrderFilter
    public private(set) var orders: [Order] = []
    public private(set) var phase: LoadPhase = .idle
    public private(set) var isLoadingMore = false
    /// Orders with a write in progress.
    public private(set) var busy: Set<String> = []
    public var message: OrderListMessage?

    private var loadedPages = 0
    private var totalPages = 0
    /// Bumped whenever the query changes, so late responses are dropped.
    private var generation = 0
    /// Live events for busy orders, replayed once the write finishes.
    private var deferred: [OrderEvent] = []
    private var reconcileTask: Task<Void, Never>?

    private let repository: any OrderRepository
    private weak var hub: OrderLiveHub?
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void

    static let reconcileDelay = Duration.seconds(3)
    static let resyncDelay = Duration.milliseconds(500)

    public init(
        scope: OrderScope,
        username: String,
        repository: any OrderRepository,
        hub: OrderLiveHub? = nil,
        initialFilter: OrderFilter? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.scope = scope
        self.username = username
        self.repository = repository
        self.hub = hub
        self.now = now
        self.sleep = sleep
        let filter = initialFilter ?? .standard(scope: scope, today: VNTime.day(of: now()))
        draft = filter
        applied = filter
        hub?.observe(self)
    }

    public var today: LocalDay { VNTime.day(of: now()) }
    public var hasMore: Bool { loadedPages < totalPages }
    /// The draft differs from what is shown.
    public var hasUnappliedChanges: Bool { draft != applied }

    // MARK: Querying

    public func start() async {
        if phase == .idle { await reload() }
    }

    public func applyDraft() async {
        applied = draft
        await reload()
    }

    /// Quick chips apply immediately.
    public func toggle(_ range: QuickRange) async {
        draft = draft.toggling(range, today: today, scope: scope)
        await applyDraft()
    }

    public func resetFilter() async {
        draft = .standard(scope: scope, today: today)
        await applyDraft()
    }

    /// Starts over from the first page, discarding the current rows.
    public func reload() async {
        generation += 1
        let current = generation
        reconcileTask?.cancel()
        orders = []
        loadedPages = 0
        totalPages = 0
        isLoadingMore = false
        phase = .loading
        do {
            let page = try await repository.list(query(page: 0))
            guard current == generation else { return }
            orders = page.items
            loadedPages = 1
            totalPages = page.totalPages
            phase = .loaded
        } catch {
            guard current == generation else { return }
            let failure = AppError(error)
            phase = failure == .cancelled ? .idle : .failed(failure)
        }
    }

    public func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        let current = generation
        isLoadingMore = true
        defer { if current == generation { isLoadingMore = false } }
        do {
            let page = try await repository.list(query(page: loadedPages))
            guard current == generation else { return }
            let known = Set(orders.map(\.code))
            // Rows shift between pages as orders change; skip repeats.
            orders += page.items.filter { !known.contains($0.code) }
            loadedPages += 1
            totalPages = page.totalPages
        } catch {
            guard current == generation else { return }
            report(AppError(error))
        }
    }

    /// Refetches every loaded page without clearing the screen.
    public func refresh() async {
        guard phase == .loaded else {
            if case .failed = phase { await reload() }
            return
        }
        let current = generation
        let pageCount = max(loadedPages, 1)
        do {
            var fetched: [Order] = []
            var seen = Set<String>()
            var total = 0
            var received = 0
            for index in 0..<pageCount {
                let page = try await repository.list(query(page: index))
                guard current == generation else { return }
                total = page.totalPages
                received += 1
                fetched += page.items.filter { seen.insert($0.code).inserted }
                if !page.hasNext { break }
            }
            // A live event may be newer than what this response was built from.
            let latest = Dictionary(orders.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
            orders = fetched.map { row in
                if let known = latest[row.code], known.version > row.version { known } else { row }
            }
            loadedPages = received
            totalPages = total
        } catch {
            guard current == generation else { return }
            report(AppError(error))
        }
    }

    private func query(page: Int) -> OrderQuery {
        OrderQuery(scope: scope, filter: applied, page: page)
    }

    // MARK: Actions

    public func actions(for order: Order) -> [FloristAction] {
        scope == .florist ? FloristAction.available(for: order, me: username) : []
    }

    public func perform(_ action: FloristAction, on code: String) async {
        guard scope == .florist, let order = order(code), actions(for: order).contains(action) else { return }
        await write(action.change(for: order, me: username))
    }

    /// Admin and sale may move an order to any status.
    public func setStatus(_ status: OrderStatus, on code: String) async {
        guard scope != .florist, let order = order(code), order.status != status else { return }
        await write(OrderStatusChange(code: code, status: status, version: order.version))
    }

    /// The row changes only after the server accepts the write.
    private func write(_ change: OrderStatusChange) async {
        let code = change.code
        guard busy.insert(code).inserted else { return }
        var succeeded = false
        do {
            let receipt = try await repository.changeStatus(change, scope: scope)
            hub?.claim(receipt)
            succeeded = true
            // Look the row up again: live updates may have moved it meanwhile.
            if let index = orders.firstIndex(where: { $0.code == code }), orders[index].version == change.version {
                orders[index].status = change.status
                orders[index].version = change.version + 1
                if scope == .florist, let accounts = change.floristAccounts {
                    orders[index].floristAccounts = accounts
                }
            }
        } catch {
            let failure = AppError(error)
            if failure == .conflict {
                message = .conflict(orderCode: code)
            } else {
                report(failure)
            }
        }

        if scope != .florist {
            // The server may adjust what we sent (a paid debt becomes "done").
            await reloadRow(code)
        }
        busy.remove(code)
        replayDeferred(for: code)
        if !succeeded || scope == .florist {
            await refresh()
        }
    }

    private func reloadRow(_ code: String) async {
        let current = generation
        guard let fresh = try? await repository.detail(code: code, scope: scope),
              current == generation,
              let index = orders.firstIndex(where: { $0.code == code }),
              fresh.version >= orders[index].version
        else { return }
        orders[index] = fresh
    }

    public func notifyZalo(_ code: String) async {
        guard busy.insert(code).inserted else { return }
        do {
            hub?.claim(try await repository.notifyZalo(code: code, scope: scope))
            message = .zaloSent
        } catch {
            let failure = AppError(error)
            if failure.has("order_florist_not_assigned") {
                message = .zaloMissingFlorist
            } else {
                report(failure)
            }
        }
        busy.remove(code)
        replayDeferred(for: code)
    }

    public private(set) var isExporting = false

    /// The report for the applied filter. Admin only.
    public func export() async -> Data? {
        guard scope == .admin, !isExporting else { return nil }
        isExporting = true
        defer { isExporting = false }
        do {
            return try await repository.export(applied)
        } catch {
            report(AppError(error))
            return nil
        }
    }

    private func order(_ code: String) -> Order? {
        orders.first { $0.code == code }
    }

    private func report(_ error: AppError) {
        guard error != .cancelled else { return }
        message = .failure(error)
    }

    // MARK: Live updates

    public func orderEventsArrived(_ events: [OrderEvent]) {
        guard phase == .loaded else { return }
        deferred += events.filter { busy.contains($0.order.code) }
        merge(events)
    }

    public func ordersNeedResync() {
        schedule(after: Self.resyncDelay)
    }

    private func replayDeferred(for code: String) {
        let waiting = deferred.filter { $0.order.code == code }
        guard !waiting.isEmpty else { return }
        deferred.removeAll { $0.order.code == code }
        merge(waiting)
    }

    private func merge(_ events: [OrderEvent]) {
        let outcome = OrderEventReducer.apply(
            events,
            to: orders,
            matcher: OrderMatcher(scope: scope, filter: applied, today: today),
            allPagesLoaded: !hasMore,
            locked: busy
        )
        if outcome.orders != orders { orders = outcome.orders }
        if outcome.needsReconcile { schedule(after: Self.reconcileDelay) }
    }

    /// Refetches once things have been quiet for `delay`.
    private func schedule(after delay: Duration) {
        reconcileTask?.cancel()
        reconcileTask = Task { [weak self, sleep] in
            do {
                try await sleep(delay)
            } catch {
                return
            }
            await self?.refresh()
        }
    }
}
