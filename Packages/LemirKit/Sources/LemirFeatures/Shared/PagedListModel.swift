import LemirCore
import Observation

/// An infinitely scrolling server list. Shared by every simple list screen:
/// changing the query restarts it, and late responses are dropped.
@MainActor @Observable
public final class PagedListModel<Query: Equatable & Sendable, Item: Identifiable & Sendable> {
    public typealias Fetch = @Sendable (Query, _ page: Int) async throws -> Page<Item>

    public private(set) var query: Query
    public private(set) var items: [Item] = []
    public private(set) var phase: LoadPhase = .idle
    public private(set) var isLoadingMore = false
    /// A failure that left the current rows in place.
    public var error: AppError?

    private var loadedPages = 0
    private var totalPages = 0
    private var generation = 0
    private let fetch: Fetch

    public init(query: Query, fetch: @escaping Fetch) {
        self.query = query
        self.fetch = fetch
    }

    public var hasMore: Bool { loadedPages < totalPages }

    public func start() async {
        if phase == .idle { await reload() }
    }

    public func apply(_ query: Query) async {
        self.query = query
        await reload()
    }

    public func reload() async {
        generation += 1
        let current = generation
        items = []
        loadedPages = 0
        totalPages = 0
        isLoadingMore = false
        phase = .loading
        do {
            let page = try await fetch(query, 0)
            guard current == generation else { return }
            items = page.items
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
            let page = try await fetch(query, loadedPages)
            guard current == generation else { return }
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            loadedPages += 1
            totalPages = page.totalPages
        } catch {
            guard current == generation else { return }
            report(error)
        }
    }

    /// Refetches the loaded pages without clearing the screen.
    public func refresh() async {
        guard phase == .loaded else {
            if case .failed = phase { await reload() }
            if phase == .idle { await reload() }
            return
        }
        generation += 1
        let current = generation
        isLoadingMore = false
        do {
            var fetched: [Item] = []
            var seen = Set<Item.ID>()
            var pages = 0
            var total = 0
            repeat {
                let page = try await fetch(query, pages)
                guard current == generation else { return }
                fetched += page.items.filter { seen.insert($0.id).inserted }
                total = page.totalPages
                pages += 1
            } while pages < max(loadedPages, 1) && pages < total
            items = fetched
            loadedPages = pages
            totalPages = total
        } catch {
            guard current == generation else { return }
            report(error)
        }
    }

    /// Replaces one row, for example after toggling it.
    public func replace(_ item: Item) {
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = item }
    }

    private func report(_ failure: any Error) {
        let failure = AppError(failure)
        if failure != .cancelled { error = failure }
    }
}
