import LemirCore
import Observation

/// Name suggestions for the order form. Nothing is filled in until the user picks
/// one, and a failed lookup never gets in the way.
@MainActor @Observable
public final class CustomerLookup {
    static let minimumLength = 2
    static let pageSize = 10

    public private(set) var suggestions: [CustomerSummary] = []
    public private(set) var hasMore = false

    private var term = ""
    private var nextPage = 0
    private var generation = 0
    private var isLoading = false
    /// The name last picked, which needs no suggestions.
    private var chosen = ""

    private let search: any CustomerSearching
    private let debounce: Duration
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        search: any CustomerSearching,
        debounce: Duration = .milliseconds(350),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.search = search
        self.debounce = debounce
        self.sleep = sleep
    }

    public func remember(chosen name: String) {
        chosen = name.trimmed
        clear()
    }

    public func clear() {
        generation += 1
        suggestions = []
        hasMore = false
        isLoading = false
    }

    /// Call from a task keyed on the name, so typing cancels the previous call.
    public func nameChanged(_ name: String) async {
        let value = name.trimmed
        guard value.count >= Self.minimumLength, value != chosen else {
            clear()
            return
        }
        generation += 1
        let current = generation
        do {
            try await sleep(debounce)
            let page = try await search.search(value, page: 0, size: Self.pageSize)
            guard current == generation else { return }
            term = value
            nextPage = 1
            suggestions = page.items
            hasMore = page.hasNext
            isLoading = false
        } catch {
            if current == generation { clear() }
        }
    }

    public func loadMore() async {
        guard hasMore, !isLoading else { return }
        let current = generation
        isLoading = true
        defer { if current == generation { isLoading = false } }
        guard let page = try? await search.search(term, page: nextPage, size: Self.pageSize),
              current == generation
        else { return }
        let known = Set(suggestions.map(\.id))
        suggestions += page.items.filter { !known.contains($0.id) }
        nextPage += 1
        hasMore = page.hasNext
    }
}
