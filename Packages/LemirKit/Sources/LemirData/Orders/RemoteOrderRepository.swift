import Foundation
import LemirCore

extension OrderScope {
    fileprivate var path: String { "/\(rawValue)/v1/order" }
}

enum OrderQueryItems {
    static func items(for query: OrderQuery) -> [URLQueryItem] {
        var items = filterItems(query.filter, scope: query.scope)
        items.add("page", query.page)
        items.add("size", query.size)
        for value in sortValues(query.filter.sort) {
            items.add("sort", value)
        }
        return items
    }

    static func filterItems(_ filter: OrderFilter, scope: OrderScope) -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        items.add("search", filter.search.trimmed)
        items.add("startDate", filter.resolvedStart.map { DateCoding.queryStamp($0.day, $0.time) })
        items.add("endDate", filter.resolvedEnd.map { DateCoding.queryStamp($0.day, $0.time) })
        for status in filter.statuses.map(\.rawValue).sorted() {
            items.add("statuses", status)
        }
        if scope == .admin {
            items.add("saleAccount", filter.saleAccount)
            items.add("floristAccount", filter.floristAccount)
        }
        return items
    }

    /// The `*Range` names are the only delivery sort fields every list accepts.
    static func sortValues(_ sort: OrderSort) -> [String] {
        switch sort {
        case .deliveryEarliest: ["deliveryStartRange,asc", "deliveryEndRange,asc"]
        case .deliveryLatest: ["deliveryStartRange,desc", "deliveryEndRange,desc"]
        case .deliveryDayDescending: ["deliveryStartRange,desc", "deliveryEndRange,asc"]
        case .newestCreated: ["orderDate,desc"]
        }
    }
}

public struct RemoteOrderRepository: OrderRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func list(_ query: OrderQuery) async throws -> Page<Order> {
        let request = APIRequest(.get, .api, "\(query.scope.path)/list", query: OrderQueryItems.items(for: query))
        let dto: ListPageDTO<OrderDTO>? = try await client.optionalValue(request)
        return dto?.page(requested: query.page, size: query.size) { $0.model() }
            ?? Page(items: [], index: query.page, size: query.size, totalPages: 0)
    }

    public func detail(code: String, scope: OrderScope) async throws -> Order {
        let request = APIRequest(.get, .api, "\(scope.path)/detail/\(QueryEncoding.escape(code))")
        let dto: OrderDTO = try await client.value(request)
        guard let order = dto.model() else { throw AppError.invalidResponse }
        return order
    }

    public func create(_ write: OrderWriteRequest, scope: OrderScope) async throws -> CommandReceipt {
        let request = try APIRequest(.post, .api, "\(scope.path)/create").json(OrderWriteDTO(write))
        return try await client.command(request)
    }

    public func update(_ write: OrderWriteRequest, scope: OrderScope) async throws -> CommandReceipt {
        let request = try APIRequest(.put, .api, "\(scope.path)/update").json(OrderWriteDTO(write))
        return try await client.command(request)
    }

    public func changeStatus(_ change: OrderStatusChange, scope: OrderScope) async throws -> CommandReceipt {
        struct Body: Encodable {
            var code: String
            var status: String
            var version: Int
            var floristAccount: String?
        }
        let accounts = scope == .florist ? change.floristAccounts ?? [] : []
        let request = try APIRequest(.put, .api, "\(scope.path)/status").json(Body(
            code: change.code,
            status: change.status.rawValue,
            version: change.version,
            floristAccount: accounts.isEmpty ? nil : AccountList.join(accounts)
        ))
        return try await client.command(request)
    }

    public func notifyZalo(code: String, scope: OrderScope) async throws -> CommandReceipt {
        let request = try APIRequest(.post, .api, "\(scope.path)/\(QueryEncoding.escape(code))/notify")
            .json([String: String]())
        return try await client.command(request)
    }

    public func export(_ filter: OrderFilter) async throws -> Data {
        var query: [URLQueryItem] = []
        query.add("search", filter.search.trimmed)
        // Unlike the list, this endpoint takes whole days and calls the first one `start`.
        query.add("start", filter.startDay.map(DateCoding.daySlash))
        query.add("endDate", filter.endDay.map(DateCoding.daySlash))
        for status in filter.statuses.map(\.rawValue).sorted() {
            query.add("statuses", status)
        }
        query.add("saleAccount", filter.saleAccount)
        query.add("floristAccount", filter.floristAccount)
        let data = try await client.body(APIRequest(.get, .api, "/admin/v1/order/export", query: query))
        guard !data.isEmpty else { throw AppError.invalidResponse }
        return data
    }

    public func customerName(phone: String) async throws -> String? {
        struct DTO: Decodable { var customerName: String? }
        let request = APIRequest(.get, .api, "/sale/v1/order/customer/\(QueryEncoding.escape(phone))")
        let dto: DTO? = try await client.optionalValue(request)
        guard let name = dto?.customerName, !name.isBlank, name.lowercased() != "none" else { return nil }
        return name
    }
}

public struct RemoteImageUploader: ImageUploading {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func upload(_ image: ImageUpload, purpose: UploadPurpose) async throws -> String {
        let path = purpose == .product ? "/file/v1/product/upload" : "/file/v1/upload"
        let request = APIRequest(.post, .api, path).multipart(
            field: "file",
            fileName: image.fileName,
            mimeType: image.mimeType,
            data: image.data
        )
        return try await client.value(request)
    }
}

public struct RemoteStaffDirectory: StaffDirectory {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func accounts(withRoles roles: [Role]) async throws -> [String] {
        struct DTO: Decodable {
            struct Employee: Decodable { var userName: String? }
            var employees: [Employee]?
        }
        let list = roles.map(\.rawValue).joined(separator: ",")
        let dto: DTO? = try await client.optionalValue(APIRequest(.get, .auth, "/admin/v1/employees/role/\(list)"))
        var seen = Set<String>()
        return (dto?.employees ?? []).compactMap(\.userName).filter { seen.insert($0).inserted }
    }
}

public struct RemoteCustomerSearch: CustomerSearching {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func search(_ term: String, page: Int, size: Int) async throws -> Page<CustomerSummary> {
        struct Item: Decodable {
            var id: Int?
            var name: String?
            var phone: [String]?
        }
        var query: [URLQueryItem] = []
        query.add("search", term)
        query.add("page", page)
        query.add("size", size)
        let dto: ListPageDTO<Item>? = try await client.optionalValue(
            APIRequest(.get, .api, "/customer/v1/light/list", query: query)
        )
        return dto?.page(requested: page, size: size) { item in
            guard let id = item.id else { return nil }
            return CustomerSummary(id: id, name: item.name ?? "", phones: item.phone ?? [])
        } ?? Page(items: [], index: page, size: size, totalPages: 0)
    }
}
