import Foundation

public struct Category: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var version: Int

    public init(id: Int, name: String, version: Int = 0) {
        self.id = id
        self.name = name
        self.version = version
    }
}

public struct Product: Identifiable, Equatable, Sendable {
    public var id: Int
    public var name: String
    /// Assigned by the server.
    public var code: String
    public var price: Money
    public var ceremonyPrice: Money
    public var imageLinks: [String]
    public var details: String
    public var soldCount: Int
    public var isDeleted: Bool
    public var categories: [Category]
    public var categoryIDs: [Int]
    public var createdBy: String?
    public var updatedBy: String?

    public init(
        id: Int, name: String, code: String = "", price: Money = .zero, ceremonyPrice: Money = .zero,
        imageLinks: [String] = [], details: String = "", soldCount: Int = 0, isDeleted: Bool = false,
        categories: [Category] = [], categoryIDs: [Int] = [], createdBy: String? = nil, updatedBy: String? = nil
    ) {
        self.id = id
        self.name = name
        self.code = code
        self.price = price
        self.ceremonyPrice = ceremonyPrice
        self.imageLinks = imageLinks
        self.details = details
        self.soldCount = soldCount
        self.isDeleted = isDeleted
        self.categories = categories
        self.categoryIDs = categoryIDs
        self.createdBy = createdBy
        self.updatedBy = updatedBy
    }

    /// Images travel as one comma-separated string.
    public static func links(from joined: String?) -> [String] {
        AccountList.split(joined).filter { $0 != "null" }
    }
}

public enum ProductIssue: Equatable, Sendable {
    case missingName
    case missingPrice
    case missingCeremonyPrice
    case missingCategory
    case missingImage
}

public struct ProductDraft: Equatable, Sendable {
    /// Nil for a new product.
    public var id: Int?
    public var name = ""
    public var price: Money?
    public var ceremonyPrice: Money?
    public var details = ""
    public var categoryIDs: Set<Int> = []
    public var images: [DraftImage] = []

    public init() {}

    public init(_ product: Product) {
        id = product.id
        name = product.name
        price = product.price
        ceremonyPrice = product.ceremonyPrice
        details = product.details
        let ids = product.categoryIDs.isEmpty ? product.categories.map(\.id) : product.categoryIDs
        categoryIDs = Set(ids)
        images = product.imageLinks.map { DraftImage(content: .remote($0)) }
    }

    public func validate() -> [ProductIssue] {
        var issues: [ProductIssue] = []
        if name.isBlank { issues.append(.missingName) }
        if price?.isPositive != true { issues.append(.missingPrice) }
        if ceremonyPrice?.isPositive != true { issues.append(.missingCeremonyPrice) }
        if categoryIDs.isEmpty { issues.append(.missingCategory) }
        if images.isEmpty { issues.append(.missingImage) }
        return issues
    }
}

public protocol ProductRepository: Sendable {
    func list(search: String, page: Int, size: Int, scope: OrderScope) async throws -> Page<Product>
    func detail(id: Int, scope: OrderScope) async throws -> Product
    /// Every image of the draft must already be stored.
    func save(_ draft: ProductDraft) async throws
    /// Deletes a product, or restores a deleted one.
    func toggleDeleted(id: Int) async throws
    func categories(scope: OrderScope) async throws -> [Category]
    /// Creates when `id` is nil.
    func saveCategory(id: Int?, name: String, version: Int) async throws
}
