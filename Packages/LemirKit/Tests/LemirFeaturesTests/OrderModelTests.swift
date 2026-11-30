import Foundation
import LemirCore
@testable import LemirFeatures
import LemirTestSupport
import Testing

private let today = LocalDay(year: 2026, month: 11, day: 30)
private let fixedNow = VNTime.date(today, TimeOfDay(hour: 8))

/// Delays never elapse unless a test wants them to.
private let never: @Sendable (Duration) async throws -> Void = { _ in try await Task.sleep(for: .seconds(3600)) }
private let instant: @Sendable (Duration) async throws -> Void = { _ in }

@MainActor @Suite struct OrderListModelTests {
    private func model(
        _ repository: FakeOrderRepository,
        scope: OrderScope = .admin,
        hub: OrderLiveHub? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = never
    ) -> OrderListModel {
        OrderListModel(scope: scope, username: "thu", repository: repository, hub: hub, now: { fixedNow }, sleep: sleep)
    }

    private func event(_ order: Order, trace: String = "") -> OrderEvent {
        OrderEvent(type: .updated, order: order, actor: "mai", traceID: trace)
    }

    @Test func draftEditsDoNotReachRequestsUntilApplied() async {
        let repository = FakeOrderRepository(rows: [.sample("A")])
        await repository.set(rows: [.sample("A")], totalPages: 2)
        let model = model(repository)
        await model.start()
        model.draft.search = "typing"
        #expect(model.hasUnappliedChanges)
        await model.loadMore()
        await model.refresh()
        #expect(await repository.queries.allSatisfy { $0.filter.search.isEmpty })
        await model.applyDraft()
        #expect(await repository.queries.last?.filter.search == "typing")
        #expect(await repository.queries.last?.page == 0)
    }

    @Test func aLateResponseCannotReplaceANewerQuery() async {
        let repository = FakeOrderRepository()
        await repository.set(rows: [.sample("OLD")], forSearch: "old")
        await repository.set(rows: [.sample("NEW")], forSearch: "new")
        let model = model(repository)
        await repository.listGate.close()

        model.draft.search = "old"
        let first = Task { await model.applyDraft() }
        while await repository.listGate.waiting < 1 { await Task.yield() }
        model.draft.search = "new"
        let second = Task { await model.applyDraft() }
        while await repository.listGate.waiting < 2 { await Task.yield() }
        await repository.listGate.open()
        await first.value
        await second.value
        #expect(model.orders.map(\.code) == ["NEW"])
    }

    @Test func pagesAppendWithoutDuplicates() async {
        let repository = FakeOrderRepository()
        await repository.set(rows: [.sample("A"), .sample("B")], totalPages: 2)
        let model = model(repository)
        await model.start()
        await repository.set(rows: [.sample("B"), .sample("C")], totalPages: 2)
        await model.loadMore()
        #expect(model.orders.map(\.code) == ["A", "B", "C"])
        #expect(!model.hasMore)
    }

    @Test func oneWriteAtATimePerOrder() async {
        let repository = FakeOrderRepository(rows: [.sample("A")])
        let model = model(repository, scope: .florist)
        await model.start()
        await repository.writeGate.close()
        let first = Task { await model.perform(.take, on: "A") }
        while await repository.writeGate.waiting < 1 { await Task.yield() }
        #expect(model.busy == ["A"])
        #expect(model.orders[0].status == .pending)
        await model.perform(.take, on: "A")
        await repository.set(rows: [.sample("A", version: 2, status: .inProcess, florists: ["thu"])])
        await repository.writeGate.open()
        await first.value
        #expect(await repository.statusChanges.count == 1)
        #expect(model.orders[0].status == .inProcess)
        #expect(model.orders[0].floristAccounts == ["thu"])
        #expect(model.busy.isEmpty)
    }

    @Test func eventsDuringAWriteAreReplayedAfterwards() async {
        let repository = FakeOrderRepository(rows: [.sample("A")])
        let model = model(repository)
        await model.start()
        await repository.writeGate.close()
        await repository.set(writeFailure: .offline)
        let write = Task { await model.setStatus(.done, on: "A") }
        while await repository.writeGate.waiting < 1 { await Task.yield() }
        let newer = Order.sample("A", version: 9, status: .inDebit)
        model.orderEventsArrived([event(newer)])
        #expect(model.orders[0].version == 1)
        await repository.set(rows: [newer])
        await repository.writeGate.open()
        await write.value
        #expect(model.orders[0].status == .inDebit)
        #expect(model.message == .failure(.offline))
    }

    @Test func aConflictIsReportedAndTheRowReloaded() async {
        let repository = FakeOrderRepository(rows: [.sample("A")])
        let model = model(repository)
        await model.start()
        await repository.set(rows: [.sample("A", version: 4, status: .cancel)])
        await repository.set(writeFailure: .conflict)
        await model.setStatus(.done, on: "A")
        #expect(model.message == .conflict(orderCode: "A"))
        #expect(model.orders[0].status == .cancel)
    }

    @Test func theServersAdjustedStatusWins() async {
        let repository = FakeOrderRepository(rows: [.sample("A")])
        let model = model(repository)
        await model.start()
        await repository.set(detail: .sample("A", version: 2, status: .done))
        await model.setStatus(.inDebit, on: "A")
        #expect(model.orders[0].status == .done)
    }

    @Test func aResyncRefetches() async {
        let repository = FakeOrderRepository(rows: [.sample("A")])
        let model = model(repository, sleep: instant)
        await model.start()
        await repository.set(rows: [.sample("A"), .sample("B")])
        model.ordersNeedResync()
        await eventually { model.orders.count == 2 }
        #expect(model.orders.count == 2)
    }

    @Test func hubBatchesAlertsAndSuppressesOurOwnEcho() async {
        let source = FakeEventSource()
        let hub = OrderLiveHub(source: source, window: .milliseconds(20), now: { fixedNow })
        let repository = FakeOrderRepository(rows: [.sample("A")])
        let model = model(repository, hub: hub)
        await model.start()
        let listening = Task { await hub.run() }
        await eventually { source.isListening }

        hub.claim(CommandReceipt(traceID: "mine"))
        source.send(.event(event(.sample("A", version: 2, status: .done), trace: "mine")))
        await eventually { model.orders[0].status == .done }
        #expect(hub.alert == nil)
        #expect(hub.inbox.items.isEmpty)

        for (index, code) in ["B", "C", "D", "E"].enumerated() {
            source.send(.event(event(.sample(code), trace: "t\(index)")))
        }
        await eventually { hub.inbox.items.count == 4 }
        guard case let .summary(_, created, updated, cancelled) = hub.alert else {
            Issue.record("expected a summary")
            return
        }
        #expect((created, updated, cancelled) == (0, 4, 0))
        #expect(model.orders.count == 5)
        listening.cancel()
    }
}

@MainActor @Suite struct OrderFormModelTests {
    private func form(
        _ repository: FakeOrderRepository,
        uploader: FakeImageUploader = FakeImageUploader(),
        mode: OrderFormMode = .create
    ) async -> OrderFormModel {
        let model = OrderFormModel(
            mode: mode, scope: .sale, username: "lan", repository: repository, uploader: uploader,
            staff: FakeStaffDirectory(), customers: FakeCustomerSearch(), now: { fixedNow }
        )
        await model.load()
        return model
    }

    private func fill(_ model: OrderFormModel, images: [String] = ["a.jpg", "b.jpg", "c.jpg"]) {
        model.draft.customerName = "Hoa"
        model.draft.customerPhone = "0900"
        model.draft.deliveryAddress = "1 Phố Huế"
        model.draft.listPrice = Money(500_000)
        model.addImages(images.map { ImageUpload(data: Data($0.utf8), fileName: $0) })
    }

    @Test func aFailedUploadKeepsEveryImageAndRetrySendsOnlyTheRest() async {
        let repository = FakeOrderRepository()
        let uploader = FakeImageUploader()
        let model = await form(repository, uploader: uploader)
        fill(model)
        await uploader.set(failing: ["b.jpg"])
        #expect(await !model.submit())
        #expect(model.message == .uploadFailed)
        #expect(model.draft.images.count == 3)
        #expect(model.draft.images.map(\.hasFailed) == [false, true, false])
        #expect(await repository.writes.isEmpty)

        await uploader.set(failing: [])
        #expect(await model.submit())
        #expect(await uploader.uploaded.count == 3)
        #expect(await repository.writes.first?.imageLinks == [
            "https://img.test/a.jpg", "https://img.test/b.jpg", "https://img.test/c.jpg",
        ])
    }

    @Test func aSecondSubmitIsIgnored() async {
        let repository = FakeOrderRepository()
        let model = await form(repository)
        fill(model)
        await repository.writeGate.close()
        let first = Task { await model.submit() }
        while await repository.writeGate.waiting < 1 { await Task.yield() }
        #expect(await !model.submit())
        await repository.writeGate.open()
        #expect(await first.value)
        #expect(await !model.submit())
        #expect(await repository.writes.count == 1)
        #expect(!model.isDirty)
    }

    @Test func aFailedSaveKeepsTheDraft() async {
        let repository = FakeOrderRepository()
        let model = await form(repository)
        fill(model)
        await repository.set(writeFailure: .outcomeUnknown)
        #expect(await !model.submit())
        #expect(model.message == .outcomeUnknown)
        #expect(model.draft.images.count == 3)
        #expect(model.draft.images.allSatisfy { $0.link != nil })
        #expect(model.isDirty)
    }

    @Test func aConflictReloadsTheServersVersion() async {
        let repository = FakeOrderRepository(rows: [.sample("A", version: 1)])
        let model = await form(repository, mode: .edit(code: "A"))
        model.draft.customerName = "My edit"
        await repository.set(rows: [.sample("A", version: 2, customer: "Theirs")])
        await repository.set(writeFailure: .conflict)
        #expect(await !model.submit())
        #expect(model.message == .conflict)
        #expect(model.draft.customerName == "Theirs")
    }

    @Test func imagesBeyondTheLimitAreReported() async {
        let model = await form(FakeOrderRepository())
        fill(model, images: (0..<12).map { "\($0).jpg" })
        #expect(model.draft.images.count == 10)
        #expect(model.message == .imagesSkipped(count: 2))
    }

    @Test func thePhoneLookupNeverOverwritesATypedName() async {
        let model = await form(FakeOrderRepository())
        model.draft.customerPhone = "0900"
        await model.phoneEditingEnded()
        #expect(model.draft.customerName == "Chị Hoa")
        model.draft.customerName = "Typed"
        await model.phoneEditingEnded()
        #expect(model.draft.customerName == "Typed")
    }

    @Test func suggestionsApplyOnlyWhenPicked() async {
        let search = FakeCustomerSearch()
        let lookup = CustomerLookup(search: search, sleep: instant)
        await lookup.nameChanged("H")
        #expect(await search.terms.isEmpty)
        await lookup.nameChanged("Hoa")
        #expect(lookup.suggestions.count == 1 && lookup.hasMore)
        await lookup.loadMore()
        #expect(lookup.suggestions.count == 2 && !lookup.hasMore)
        lookup.remember(chosen: "Hoa")
        await lookup.nameChanged("Hoa")
        #expect(lookup.suggestions.isEmpty)
    }
}
