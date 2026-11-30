import Foundation
import LemirCore

private struct CustomerDTO: Codable {
    struct Day: Codable {
        var date: String?
        var title: String?
    }

    var id: Int?
    var name: String?
    var phone: [String]?
    var gender: String?
    var moneySpend: Money?
    var debitMoney: Money?
    var social: [String: String]?
    var specialDays: [Day]?

    var model: Customer? {
        guard let id else { return nil }
        let links = (social ?? [:]).map { (CustomerSource(rawValue: $0.key), $0.value) }
        return Customer(
            id: id,
            name: name ?? "",
            phones: phone ?? [],
            gender: Gender(wire: gender),
            moneySpent: moneySpend ?? .zero,
            debt: debitMoney ?? .zero,
            social: Dictionary(links, uniquingKeysWith: { first, _ in first }),
            specialDays: (specialDays ?? []).map {
                SpecialDay(day: $0.date.flatMap(DateCoding.day(from:)), title: $0.title ?? "")
            }
        )
    }

    init(_ customer: Customer) {
        id = customer.isNew ? nil : customer.id
        name = customer.name
        phone = customer.phones
        gender = customer.gender?.rawValue
        // Computed by the server; echoed so that a full replace cannot reset them.
        moneySpend = customer.moneySpent
        debitMoney = customer.debt
        social = Dictionary(uniqueKeysWithValues: customer.social.map { ($0.key.rawValue, $0.value) })
        specialDays = customer.specialDays.compactMap { day in
            day.day.map { Day(date: DateCoding.dayDMY($0), title: day.title) }
        }
    }
}

public struct RemoteCustomerRepository: CustomerRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func list(search: String, page: Int, size: Int) async throws -> Page<Customer> {
        var query: [URLQueryItem] = []
        query.add("search", search.trimmed)
        query.add("page", page)
        query.add("size", size)
        let dto: ListPageDTO<CustomerDTO>? = try await client.optionalValue(
            APIRequest(.get, .api, "/customer/v1/list", query: query)
        )
        return dto?.page(requested: page, size: size) { $0.model }
            ?? Page(items: [], index: page, size: size, totalPages: 0)
    }

    public func detail(id: Int) async throws -> Customer {
        let dto: CustomerDTO = try await client.value(APIRequest(.get, .api, "/customer/v1/\(id)/detail"))
        guard let customer = dto.model else { throw AppError.invalidResponse }
        return customer
    }

    public func create(_ customer: Customer) async throws {
        let request = try APIRequest(.post, .api, "/customer/v1/create").json(CustomerDTO(customer))
        // This endpoint answers with the bare record, not the envelope.
        let created: CustomerDTO = try await client.bare(request)
        guard created.id != nil else { throw AppError.invalidResponse }
    }

    public func update(_ customer: Customer) async throws {
        let request = try APIRequest(.put, .api, "/customer/v1/\(customer.id)").json(CustomerDTO(customer))
        _ = try await client.body(request)
    }
}

private struct CategoryDTO: Codable {
    var id: Int?
    var name: String?
    var version: Int?

    var model: LemirCore.Category? {
        id.map { LemirCore.Category(id: $0, name: name ?? "", version: version ?? 0) }
    }
}

private struct ProductDTO: Decodable {
    var id: Int?
    var name: String?
    var code: String?
    var price: Money?
    var ceremonyPrice: Money?
    var imgUrl: String?
    var description: String?
    var sellingTurn: Int?
    var deleted: Bool?
    var categoryIDs: [Int]?
    var categories: [CategoryDTO]?
    var createdBy: String?
    var updatedBy: String?

    var model: Product? {
        guard let id else { return nil }
        return Product(
            id: id,
            name: name ?? "",
            code: code ?? "",
            price: price ?? .zero,
            ceremonyPrice: ceremonyPrice ?? .zero,
            imageLinks: Product.links(from: imgUrl),
            details: description ?? "",
            soldCount: sellingTurn ?? 0,
            isDeleted: deleted ?? false,
            categories: (categories ?? []).compactMap(\.model),
            categoryIDs: categoryIDs ?? [],
            createdBy: createdBy,
            updatedBy: updatedBy
        )
    }
}

public struct RemoteProductRepository: ProductRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    /// Only the admin and sale roles have product endpoints.
    private func path(_ scope: OrderScope) -> String {
        scope == .admin ? "/admin/v1/product" : "/sale/v1/product"
    }

    public func list(search: String, page: Int, size: Int, scope: OrderScope) async throws -> Page<Product> {
        var query: [URLQueryItem] = []
        query.add("search", search.trimmed)
        query.add("page", page)
        query.add("size", size)
        let dto: ListPageDTO<ProductDTO>? = try await client.optionalValue(
            APIRequest(.get, .api, "\(path(scope))/list", query: query)
        )
        return dto?.page(requested: page, size: size) { $0.model }
            ?? Page(items: [], index: page, size: size, totalPages: 0)
    }

    public func detail(id: Int, scope: OrderScope) async throws -> Product {
        let dto: ProductDTO = try await client.value(APIRequest(.get, .api, "\(path(scope))/\(id)"))
        guard let product = dto.model else { throw AppError.invalidResponse }
        return product
    }

    public func save(_ draft: ProductDraft) async throws {
        struct Body: Encodable {
            var name: String
            var price: Money
            var ceremonyPrice: Money
            var imgUrl: String
            var description: String
            var categoryIDs: [Int]
        }
        // The web client writes through the sale endpoints for administrators too.
        let base = path(.sale)
        let request = draft.id.map { APIRequest(.put, .api, "\(base)/\($0)") } ?? APIRequest(.post, .api, base)
        try await client.command(request.json(Body(
            name: draft.name.trimmed,
            price: draft.price ?? .zero,
            ceremonyPrice: draft.ceremonyPrice ?? .zero,
            imgUrl: draft.images.compactMap(\.link).joined(separator: ","),
            description: draft.details,
            categoryIDs: draft.categoryIDs.sorted()
        )))
    }

    public func toggleDeleted(id: Int) async throws {
        try await client.command(APIRequest(.delete, .api, "\(path(.sale))/\(id)"))
    }

    public func categories(scope: OrderScope) async throws -> [LemirCore.Category] {
        let base = scope == .admin ? "/admin/v1/category" : "/sale/v1/category"
        let list: [CategoryDTO] = try await client.list(APIRequest(.get, .api, "\(base)/list"))
        return list.compactMap(\.model)
    }

    public func saveCategory(id: Int?, name: String, version: Int) async throws {
        let base = "/admin/v1/category"
        let request = id.map { APIRequest(.put, .api, "\(base)/\($0)") } ?? APIRequest(.post, .api, base)
        try await client.command(request.json(CategoryDTO(
            id: id,
            name: name.trimmed,
            version: id == nil ? nil : version
        )))
    }
}
