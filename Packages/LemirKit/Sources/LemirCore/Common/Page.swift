/// One page of a server list. `index` is always 0-based here, whatever the
/// endpoint that produced it reports.
public struct Page<Item: Sendable>: Sendable {
    public var items: [Item]
    public var index: Int
    public var size: Int
    public var totalPages: Int

    public init(items: [Item], index: Int, size: Int, totalPages: Int) {
        self.items = items
        self.index = index
        self.size = size
        self.totalPages = totalPages
    }

    public var hasNext: Bool { index + 1 < totalPages }

    public func map<Other: Sendable>(_ transform: (Item) throws -> Other) rethrows -> Page<Other> {
        Page<Other>(items: try items.map(transform), index: index, size: size, totalPages: totalPages)
    }
}

extension Page: Equatable where Item: Equatable {}
