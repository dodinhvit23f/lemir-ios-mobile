import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LemirCore
@testable import LemirData
import LemirTestSupport
import Testing

private let today = LocalDay(year: 2026, month: 11, day: 30)

private let orderJSON = """
{"orderCode":"LEMIR-12","version":3,"status":"in_process","customerName":"Hoa","customerPhone":"0900",
"deliveryDateStart":"30-11-2026T09:00:00+07:00","deliveryDateEnd":"30-11-2026T10:00:00+07:00",
"customerSource":"facebook","samplePictureLink":["https://drive.google.com/thumbnail?id=1","null"],
"actualPrice":500000,"vatFee":40000.4,"floristAccount":"thu, mai","saleAccount":"lan","customerId":9}
"""

@Suite struct OrderRepositoryTests {
    private func lastQuery(_ filter: OrderFilter, scope: OrderScope) async throws -> String {
        let backend = TestBackend { _ in .ok(#"{"traceId":"t"}"#) }
        let page = try await RemoteOrderRepository(client: backend.client)
            .list(OrderQuery(scope: scope, filter: filter))
        #expect(page.items.isEmpty && !page.hasNext)
        let url = await backend.transport.requests[0].url!
        return url.path + "?" + (URLComponents(url: url, resolvingAgainstBaseURL: false)?.query ?? "")
    }

    @Test func buildsTheAdminQuery() async throws {
        let filter = OrderFilter(
            search: " LEMIR-1 ", startDay: today, statuses: [.done, .cancel],
            saleAccount: "lan", floristAccount: "NONE"
        )
        #expect(try await lastQuery(filter, scope: .admin) == "/admin/v1/order/list?search=LEMIR-1"
            + "&startDate=30-11-2026 00:00:00&statuses=cancel&statuses=done&saleAccount=lan&floristAccount=NONE"
            + "&page=0&size=50&sort=deliveryStartRange,asc&sort=deliveryEndRange,asc")
    }

    @Test func otherScopesOmitStaffFilters() async throws {
        let filter = OrderFilter(
            startDay: today, endDay: today, endTime: TimeOfDay(hour: 14), sort: .newestCreated, saleAccount: "x"
        )
        #expect(try await lastQuery(filter, scope: .sale) == "/sale/v1/order/list?startDate=30-11-2026 00:00:00"
            + "&endDate=30-11-2026 14:00:59&page=0&size=50&sort=orderDate,desc")
        #expect(try await lastQuery(OrderFilter(), scope: .florist).contains("size=30"))
    }

    @Test func decodesAPage() async throws {
        let backend = TestBackend { _ in
            .ok(#"{"data":{"page":1,"totalPage":4,"pageSize":50,"list":["# + orderJSON + ",{}]}}")
        }
        let page = try await RemoteOrderRepository(client: backend.client)
            .list(OrderQuery(scope: .admin, filter: OrderFilter()))
        #expect(page.index == 0 && page.hasNext)
        let order = try #require(page.items.first)
        #expect(page.items.count == 1)
        #expect(order.floristAccounts == ["thu", "mai"])
        #expect(order.source == .facebook)
        #expect(order.imageLinks == ["https://drive.google.com/thumbnail?id=1"])
        #expect(order.deliveryStart == VNTime.date(today, TimeOfDay(hour: 9)))
        #expect(order.vatFee == Money(Decimal(string: "40000.4")!))
    }

    @Test func statusBodyCarriesFloristsOnlyForFlorists() async throws {
        let backend = TestBackend { _ in .ok(#"{"traceId":"abc"}"#) }
        let repository = RemoteOrderRepository(client: backend.client)
        let change = OrderStatusChange(code: "A", status: .inProcess, version: 2, floristAccounts: ["thu", "mai"])
        let receipt = try await repository.changeStatus(change, scope: .florist)
        #expect(receipt.traceID == "abc")
        #expect(await backend.transport.lastBody
            == #"{"code":"A","floristAccount":"thu,mai","status":"in_process","version":2}"#)
        _ = try await repository.changeStatus(change, scope: .admin)
        #expect(await backend.transport.lastBody == #"{"code":"A","status":"in_process","version":2}"#)
    }

    @Test func writesDatesWithTheVietnamOffset() async throws {
        let backend = TestBackend { _ in .ok(#"{"traceId":"t"}"#) }
        var draft = OrderDraft.editing(.sample("LEMIR-1", version: 5), now: Date())
        draft.prepareMinutes = 60
        let request = try draft.request(scope: .sale, actor: "lan")
        _ = try await RemoteOrderRepository(client: backend.client).update(request, scope: .sale)
        let body = await backend.transport.lastBody
        #expect(body.contains(#""deliveryDateStart":"30-11-2026T10:00:00+07:00""#))
        #expect(body.contains(#""estimateStart":"30-11-2026T09:00:00+07:00""#))
        #expect(body.contains(#""orderCode":"LEMIR-1""#))
        #expect(body.contains(#""version":5"#))
        #expect(body.contains(#""editor":"lan""#))
        #expect(!body.contains("floristAccount"))
    }

    @Test func lightCustomerSearchCountsPagesItself() async throws {
        let backend = TestBackend { _ in
            .ok(#"{"data":{"page":3,"totalPage":3,"list":[{"id":1,"name":"Hoa"}]}}"#)
        }
        let page = try await RemoteCustomerSearch(client: backend.client).search("Ho", page: 2, size: 10)
        #expect(page.index == 2 && !page.hasNext)
        #expect(page.items == [CustomerSummary(id: 1, name: "Hoa", phones: [])])
    }
}

@Suite struct SSEParserTests {
    private let stream = ": subscribed\r\n\r\nevent: ORDER_UPDATED\ndata: {\"a\":\ndata: 1}\n\nevent:X\rdata:tiếng Việt\r\r"

    @Test(arguments: [1, 2, 3, 7, 1000])
    func chunkBoundariesDoNotMatter(size: Int) {
        var parser = SSEParser()
        let bytes = Array(stream.utf8)
        var messages: [SSEMessage] = []
        var index = 0
        while index < bytes.count {
            messages += parser.consume(Data(bytes[index..<min(index + size, bytes.count)]))
            index += size
        }
        #expect(messages == [
            SSEMessage(event: "ORDER_UPDATED", data: "{\"a\":\n1}"),
            SSEMessage(event: "X", data: "tiếng Việt"),
        ])
    }

    @Test func dropsUnknownOrCodelessEvents() {
        func message(_ data: String, event: String = "ORDER_CREATED") -> SSEMessage {
            SSEMessage(event: event, data: data)
        }
        #expect(OrderEventStream.event(from: message("{\"order\":\(orderJSON.replacingOccurrences(of: "\n", with: "")),\"actor\":\"mai\"}"))?.order.code == "LEMIR-12")
        #expect(OrderEventStream.event(from: message("{\"order\":{}}")) == nil)
        #expect(OrderEventStream.event(from: message("{\"eventType\":\"NEW_KIND\",\"order\":{\"orderCode\":\"A\"}}")) == nil)
        #expect(OrderEventStream.event(from: message("not json")) == nil)
    }
}

/// Plays one scripted connection per call.
private final class ScriptedSSE: SSETransport, @unchecked Sendable {
    enum Step: Sendable {
        case chunks([SSEChunk])
        case fail(AppError)
    }

    private let lock = NSLock()
    private var script: [Step]
    private(set) var tokens: [String] = []

    init(_ script: [Step]) { self.script = script }

    var seenTokens: [String] { lock.withLock { tokens } }

    func open(_ request: URLRequest) -> AsyncThrowingStream<SSEChunk, any Error> {
        let step: Step = lock.withLock {
            tokens.append(request.bearer ?? "")
            return script.isEmpty ? .fail(.forbidden) : script.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            switch step {
            case let .chunks(chunks):
                chunks.forEach { continuation.yield($0) }
                continuation.finish()
            case let .fail(error):
                continuation.finish(throwing: error)
            }
        }
    }
}

@Suite struct OrderEventStreamTests {
    private let event = SSEChunk.data(Data("event: ORDER_CREATED\ndata: {\"order\":{\"orderCode\":\"A\"}}\n\n".utf8))

    private func collect(_ sse: ScriptedSSE, backend: TestBackend) async -> [OrderStreamSignal] {
        let stream = OrderEventStream(
            configuration: TestBackend.configuration,
            session: backend.session,
            transport: sse,
            sleep: { _ in }
        )
        var signals: [OrderStreamSignal] = []
        for await signal in stream.signals() { signals.append(signal) }
        return signals
    }

    @Test func reconnectsAfterACleanCloseAndAsksForAResync() async {
        let backend = TestBackend { _ in .ok("{}") }
        let sse = ScriptedSSE([.chunks([.opened, event]), .fail(.offline), .chunks([.opened, event])])
        let signals = await collect(sse, backend: backend)
        #expect(signals.count == 3)
        #expect(signals[1] == .resync)
        #expect(sse.seenTokens.count == 4)
    }

    @Test func refreshesTheTokenAfterARefusal() async {
        let backend = TestBackend { _ in .ok(TestBackend.refreshedTokens) }
        let sse = ScriptedSSE([.fail(.unauthorized), .chunks([.opened])])
        let signals = await collect(sse, backend: backend)
        #expect(sse.seenTokens.prefix(2) == ["old", "new"])
        #expect(signals == [.resync])
    }

    @Test func stopsWhenSignedOut() async {
        let backend = TestBackend(signedIn: false) { _ in .ok("{}") }
        let sse = ScriptedSSE([])
        #expect(await collect(sse, backend: backend).isEmpty)
        #expect(sse.seenTokens.isEmpty)
    }
}
