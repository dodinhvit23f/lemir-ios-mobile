import Foundation
import LemirCore

/// Holds back calls until the test opens it.
public actor Gate {
    private var isOpen: Bool
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(open: Bool = true) { isOpen = open }

    public func close() { isOpen = false }

    public func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }

    public var waiting: Int { waiters.count }

    public func pass() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

public actor FakeOrderRepository: OrderRepository {
    public var rows: [Order] = []
    public var totalPages = 1
    public var detailRow: Order?
    public var writeFailure: AppError?
    public private(set) var queries: [OrderQuery] = []
    public private(set) var statusChanges: [OrderStatusChange] = []
    public private(set) var writes: [OrderWriteRequest] = []
    public let listGate = Gate()
    public let writeGate = Gate()
    /// Overrides `rows` for a given search text.
    private var rowsBySearch: [String: [Order]] = [:]

    public init(rows: [Order] = []) {
        self.rows = rows
    }

    public func set(rows: [Order], totalPages: Int = 1) {
        self.rows = rows
        self.totalPages = totalPages
    }

    public func set(rows: [Order], forSearch search: String) { rowsBySearch[search] = rows }
    public func set(detail: Order?) { detailRow = detail }
    public func set(writeFailure: AppError?) { self.writeFailure = writeFailure }

    public func list(_ query: OrderQuery) async throws -> Page<Order> {
        queries.append(query)
        let result = rowsBySearch[query.filter.search] ?? rows
        await listGate.pass()
        return Page(items: result, index: query.page, size: query.size, totalPages: totalPages)
    }

    public func detail(code: String, scope: OrderScope) async throws -> Order {
        if let detailRow, detailRow.code == code { return detailRow }
        if let row = rows.first(where: { $0.code == code }) { return row }
        throw AppError.notFound(code: "order_not_exist")
    }

    public func create(_ request: OrderWriteRequest, scope: OrderScope) async throws -> CommandReceipt {
        try await write { writes.append(request) }
    }

    public func update(_ request: OrderWriteRequest, scope: OrderScope) async throws -> CommandReceipt {
        try await write { writes.append(request) }
    }

    public func changeStatus(_ change: OrderStatusChange, scope: OrderScope) async throws -> CommandReceipt {
        try await write { statusChanges.append(change) }
    }

    public func notifyZalo(code: String, scope: OrderScope) async throws -> CommandReceipt {
        try await write {}
    }

    public func export(_ filter: OrderFilter) async throws -> Data { Data("xlsx".utf8) }

    public func customerName(phone: String) async throws -> String? { "Chị Hoa" }

    private func write(_ record: () -> Void) async throws -> CommandReceipt {
        record()
        await writeGate.pass()
        if let writeFailure { throw writeFailure }
        return CommandReceipt(traceID: "trace-\(writes.count + statusChanges.count)")
    }
}

public actor FakeImageUploader: ImageUploading {
    /// File names that fail until removed from the set.
    public var failing: Set<String> = []
    public private(set) var uploaded: [String] = []

    public init() {}

    public func set(failing: Set<String>) { self.failing = failing }

    public func upload(_ image: ImageUpload, purpose: UploadPurpose) async throws -> String {
        if failing.contains(image.fileName) { throw AppError.offline }
        uploaded.append(image.fileName)
        return "https://img.test/\(image.fileName)"
    }
}

public struct FakeStaffDirectory: StaffDirectory {
    public init() {}

    public func accounts(withRoles roles: [Role]) async throws -> [String] {
        roles.contains(.florist) ? ["thu", "mai"] : ["admin", "lan"]
    }
}

public actor FakeCustomerSearch: CustomerSearching {
    public private(set) var terms: [String] = []

    public init() {}

    public func search(_ term: String, page: Int, size: Int) async throws -> Page<CustomerSummary> {
        terms.append("\(term)#\(page)")
        let item = CustomerSummary(id: page + 1, name: "\(term) \(page)", phones: ["09\(page)"])
        return Page(items: [item], index: page, size: size, totalPages: 2)
    }
}

public final class FakeEventSource: OrderEventSource, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<OrderStreamSignal>.Continuation?

    public init() {}

    public func signals() -> AsyncStream<OrderStreamSignal> {
        let (stream, continuation) = AsyncStream.makeStream(of: OrderStreamSignal.self)
        lock.withLock { self.continuation = continuation }
        return stream
    }

    public var isListening: Bool { lock.withLock { continuation != nil } }

    public func send(_ signal: OrderStreamSignal) {
        lock.withLock { _ = continuation?.yield(signal) }
    }
}

extension Order {
    /// A row delivering at `hour` on `day`.
    public static func sample(
        _ code: String,
        version: Int = 1,
        status: OrderStatus = .pending,
        day: LocalDay = LocalDay(year: 2026, month: 11, day: 30),
        hour: Int = 10,
        florists: [String] = [],
        customer: String = "Hoa"
    ) -> Order {
        let start = VNTime.date(day, TimeOfDay(hour: hour))
        return Order(
            code: code,
            version: version,
            status: status,
            customerName: customer,
            customerPhone: "0900000001",
            deliveryAddress: "1 Phố Huế",
            deliveryStart: start,
            deliveryEnd: start.addingTimeInterval(3600),
            imageLinks: ["https://img.test/\(code)"],
            listPrice: Money(500_000),
            discount: .zero,
            deliveryFee: Money(30_000),
            deliveryFeeOption: 1,
            vatFee: Money(40_000),
            vatPercent: 8,
            salePrice: Money(500_000),
            total: Money(570_000),
            deposit: Money(100_000),
            remaining: Money(470_000),
            saleAccounts: ["lan"],
            floristAccounts: florists
        )
    }
}
