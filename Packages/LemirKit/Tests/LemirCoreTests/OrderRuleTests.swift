import Foundation
import LemirCore
import LemirTestSupport
import Testing

private let today = LocalDay(year: 2026, month: 11, day: 30)
private let now = VNTime.date(today, TimeOfDay(hour: 8, minute: 15, second: 42))

private func amount(_ text: String) -> Decimal { Decimal(string: text)! }

private func isClose(_ money: Money, _ text: String) -> Bool {
    abs((money.amount - amount(text)).doubleValue) < 0.00001
}

@Suite struct PriceTests {
    @Test(arguments: forwardPriceVectors)
    func forwardMatchesTheWebClient(row: [String]) {
        let result = PriceCalculator.totals(PriceInput(
            listPrice: Money(amount(row[0])),
            discount: Money(amount(row[1])),
            deliveryFee: Money(amount(row[2])),
            deposit: Money(amount(row[3])),
            deliveryFeeOption: Int(row[4])!,
            vatPercent: Int(row[5])!
        ))
        #expect(isClose(result.salePrice, row[6]))
        #expect(isClose(result.vatFee, row[7]))
        #expect(isClose(result.total, row[8]))
        #expect(isClose(result.remaining, row[9]))
    }

    @Test(arguments: reversePriceVectors)
    func reverseMatchesTheWebClient(row: [String]) {
        let total = Money(amount(row[0]))
        let result = PriceCalculator.fromTotal(total, PriceInput(
            discount: Money(amount(row[1])),
            deliveryFee: Money(amount(row[2])),
            deposit: Money(amount(row[3])),
            deliveryFeeOption: Int(row[4])!,
            vatPercent: Int(row[5])!
        ))
        #expect(isClose(result.salePrice, row[6]))
        #expect(isClose(result.vatFee, row[7]))
        #expect(isClose(result.listPrice, row[8]))
        #expect(isClose(result.remaining, row[9]))
        #expect(result.total == total)
    }
}

@Suite struct FloristActionTests {
    private func actions(_ status: OrderStatus, _ florists: [String]) -> [FloristAction] {
        FloristAction.available(for: .sample("A", status: status, florists: florists), me: "thu")
    }

    @Test func offersOnlyWhatTheServerAccepts() {
        #expect(actions(.pending, []) == [.take])
        #expect(actions(.inProcess, ["thu"]) == [.drop, .done])
        #expect(actions(.inProcess, ["thu", "mai"]) == [.drop, .done])
        #expect(actions(.doneProcess, ["thu"]).isEmpty)
        #expect(actions(.doneProcess, ["thu", "mai"]) == [.drop])
        #expect(actions(.inProcess, ["mai"]) == [.support])
        #expect(actions(.doneProcess, ["mai"]) == [.support])
        for status in [OrderStatus.done, .cancel, .inDelivery, .doneDelivery, .inDebit] {
            #expect(actions(status, []).isEmpty)
            #expect(actions(status, ["thu", "mai"]).isEmpty)
        }
    }

    @Test func sendsTheCompleteAccountList() {
        let shared = Order.sample("A", version: 4, status: .inProcess, florists: ["mai", "thu"])
        #expect(
            FloristAction.drop.change(for: shared, me: "thu")
                == OrderStatusChange(code: "A", status: .inProcess, version: 4, floristAccounts: ["mai"])
        )
        #expect(FloristAction.done.change(for: shared, me: "thu").floristAccounts == ["mai", "thu"])

        let mine = Order.sample("B", status: .inProcess, florists: ["thu"])
        let dropped = FloristAction.drop.change(for: mine, me: "thu")
        #expect(dropped.status == .pending)
        #expect(dropped.floristAccounts == [])

        let theirs = Order.sample("C", status: .doneProcess, florists: ["mai"])
        let support = FloristAction.support.change(for: theirs, me: "thu")
        #expect(support.status == .doneProcess)
        #expect(support.floristAccounts == ["mai", "thu"])
    }
}

@Suite struct OrderDraftTests {
    private var filled: OrderDraft {
        var draft = OrderDraft(now: now)
        draft.customerName = "Hoa"
        draft.customerPhone = "0900"
        draft.deliveryAddress = "1 Phố Huế"
        draft.listPrice = Money(500_000)
        draft.images = [DraftImage(content: .remote("https://img.test/1"))]
        return draft
    }

    @Test func reportsProblemsInTheOrderTheFormShowsThem() {
        let empty = OrderDraft(now: now)
        #expect(empty.validate(scope: .admin, actor: "boss").prefix(3) == [
            .missingCustomerName, .missingCustomerPhone, .missingListPrice,
        ])
        var draft = filled
        #expect(draft.validate(scope: .admin, actor: "boss") == [.missingSaleAccount])
        #expect(draft.validate(scope: .sale, actor: "lan").isEmpty)
        draft.deliveryEnd = draft.deliveryStart.addingTimeInterval(-60)
        #expect(draft.validate(scope: .sale, actor: "lan") == [.deliveryEndsBeforeStart])
    }

    @Test func createRequestFollowsTheScope() throws {
        var draft = filled
        draft.prepareMinutes = 30
        let sale = try draft.request(scope: .sale, actor: "lan")
        #expect(sale.saleAccounts == ["lan"])
        #expect(sale.floristAccounts == nil)
        #expect(sale.socialLink == "none")
        #expect(sale.update == nil)
        #expect(sale.estimateStart == sale.deliveryStart.addingTimeInterval(-1800))

        draft.saleAccounts = ["lan", "admin"]
        draft.floristAccounts = ["thu"]
        let admin = try draft.request(scope: .admin, actor: "boss")
        #expect(admin.saleAccounts == ["lan", "admin"])
        #expect(admin.floristAccounts == ["thu"])
    }

    @Test func updateEchoesWhatTheServerWouldOtherwiseClear() throws {
        var order = Order.sample("LEMIR-1", version: 7, florists: ["thu"])
        order.customerID = 11
        order.productID = 22
        // An estimate after the delivery start cannot be shown as "minutes before".
        order.estimateStart = order.deliveryStart!.addingTimeInterval(600)
        var draft = OrderDraft.editing(order, now: now)
        let unchanged = try draft.request(scope: .admin, actor: "boss")
        #expect(unchanged.customerID == 11)
        #expect(unchanged.productID == 22)
        #expect(unchanged.estimateStart == order.estimateStart)
        #expect(unchanged.floristAccounts == ["thu"])
        #expect(unchanged.update?.version == 7)
        #expect(unchanged.update?.editor == "boss")

        draft.customerPhone = "0911111111"
        #expect(try draft.request(scope: .admin, actor: "boss").customerID == nil)
    }

    @Test func cloneStartsDatesDepositAndFloristsOver() {
        var order = Order.sample("LEMIR-1", florists: ["thu"])
        order.socialLink = "none"
        order.estimateStart = order.deliveryStart!.addingTimeInterval(-600)
        let draft = OrderDraft.cloning(order, now: now)
        #expect(draft.mode == .clone(sourceCode: "LEMIR-1"))
        #expect(draft.deposit == nil)
        #expect(draft.floristAccounts.isEmpty)
        #expect(draft.prepareMinutes == nil)
        #expect(draft.socialLink.isEmpty)
        #expect(draft.deliveryStart == VNTime.date(today, TimeOfDay(hour: 8, minute: 15)))
        #expect(draft.listPrice == order.listPrice)
        #expect(draft.images.count == 1)
    }

    @Test func switchingToTotalEntryKeepsTheFigures() {
        var draft = filled
        draft.deliveryFee = Money(30_000)
        let before = draft.price
        draft.setTotalDriven(true)
        #expect(draft.price.total == before.total)
        #expect(draft.price.salePrice == before.salePrice)
        draft.enterTotal(Money(1_000_000))
        let derived = draft.price
        draft.setTotalDriven(false)
        #expect(draft.listPrice == derived.listPrice)
    }
}

@Suite struct SocialLinkTests {
    @Test(arguments: [
        ("https://fb.com/lan", "https://fb.com/lan"),
        ("fb.com/lan", "https://fb.com/lan"),
        ("HTTP://zalo.me/1", "HTTP://zalo.me/1"),
    ])
    func opensWebLinks(input: String, expected: String) {
        #expect(SocialLink.url(from: input)?.absoluteString == expected)
    }

    @Test(arguments: ["none", "None", "", "javascript:alert(1)", "javascript:a.b()", "tel:0900", "chị Hoa", "abc", "a b.com"])
    func refusesEverythingElse(input: String) {
        #expect(SocialLink.url(from: input) == nil)
    }
}

@Suite struct ReducerTests {
    private func event(_ order: Order, _ type: OrderEventType = .updated, trace: String = "") -> OrderEvent {
        OrderEvent(type: type, order: order, actor: "mai", traceID: trace)
    }

    private func apply(
        _ events: [OrderEvent],
        to rows: [Order],
        scope: OrderScope = .admin,
        filter: OrderFilter = OrderFilter(startDay: today),
        allLoaded: Bool = true,
        locked: Set<String> = []
    ) -> MergeOutcome {
        OrderEventReducer.apply(
            events,
            to: rows,
            matcher: OrderMatcher(scope: scope, filter: filter, today: today),
            allPagesLoaded: allLoaded,
            locked: locked
        )
    }

    @Test func insertsInSortOrder() {
        let rows = [Order.sample("A", hour: 9), .sample("C", hour: 15)]
        let outcome = apply([event(.sample("B", hour: 11), .created)], to: rows)
        #expect(outcome.orders.map(\.code) == ["A", "B", "C"])
        #expect(outcome.needsReconcile)
    }

    @Test func leavesRowsForLaterPagesToPaging() {
        let rows = [Order.sample("A", hour: 9)]
        let outcome = apply([event(.sample("Z", hour: 20), .created)], to: rows, allLoaded: false)
        #expect(outcome.orders.map(\.code) == ["A"])
        #expect(outcome.needsReconcile)
    }

    @Test func ignoresStaleAndLockedEvents() {
        let rows = [Order.sample("A", version: 3)]
        let stale = apply([event(.sample("A", version: 3, status: .done))], to: rows)
        #expect(stale.orders == rows)
        #expect(!stale.needsReconcile)
        let locked = apply([event(.sample("A", version: 4, status: .done))], to: rows, locked: ["A"])
        #expect(locked.orders == rows)
    }

    @Test func replacesInPlaceOrMoves() {
        let rows = [Order.sample("A", hour: 9), .sample("B", hour: 10)]
        let replaced = apply([event(.sample("A", version: 2, status: .done, hour: 9))], to: rows)
        #expect(replaced.orders.map(\.status) == [.done, .pending])
        #expect(!replaced.needsReconcile)
        let moved = apply([event(.sample("A", version: 2, hour: 18))], to: rows)
        #expect(moved.orders.map(\.code) == ["B", "A"])
        #expect(moved.needsReconcile)
    }

    @Test func evictsRowsThatStopMatchingButNotBecauseOfSearch() {
        let rows = [Order.sample("A", customer: "Hoa")]
        let filter = OrderFilter(search: "Hoa", startDay: today, statuses: [.pending])
        let renamed = apply([event(.sample("A", version: 2, customer: "Lan"))], to: rows, filter: filter)
        #expect(renamed.orders.map(\.customerName) == ["Lan"])
        let finished = apply([event(.sample("A", version: 2, status: .done))], to: rows, filter: filter)
        #expect(finished.orders.isEmpty)
    }

    @Test func projectsEventsToWhatTheScopeMaySee() {
        let outcome = apply(
            [event(.sample("A", florists: ["thu"]), .created)],
            to: [],
            scope: .florist,
            filter: OrderFilter(startDay: today, endDay: today)
        )
        #expect(outcome.orders.first?.customerPhone == nil)
        #expect(outcome.orders.first?.deposit == nil)
        let hidden = apply([event(.sample("B", status: .cancel), .created)], to: [], scope: .florist)
        #expect(hidden.orders.isEmpty)
    }

    @Test func dateFilteringFollowsTheScope() {
        // Starts the evening before and ends inside the filtered day.
        var order = Order.sample("A", day: today.adding(days: -1), hour: 23)
        order.deliveryEnd = VNTime.date(today, TimeOfDay(hour: 1))
        let filter = OrderFilter(startDay: today, endDay: today)
        #expect(OrderMatcher(scope: .admin, filter: filter, today: today).matches(order))
        #expect(!OrderMatcher(scope: .sale, filter: filter, today: today).matches(order))
        // Creation-date sorting filters on a field events do not carry.
        let created = OrderFilter(startDay: today, sort: .newestCreated)
        #expect(OrderMatcher(scope: .sale, filter: created, today: today).matches(order))
    }

    @Test func adminStaffFilters() {
        let filter = OrderFilter(floristAccount: OrderFilter.unassigned)
        let matcher = OrderMatcher(scope: .admin, filter: filter, today: today)
        #expect(matcher.matches(.sample("A")))
        #expect(!matcher.matches(.sample("B", florists: ["thu"])))
    }

    @Test func coalescesToTheNewestAndKeepsTheCreatedLabel() {
        let groups = OrderEventCoalescer.coalesce([
            event(.sample("A", version: 1), .created, trace: "1"),
            event(.sample("A", version: 3), .paid, trace: "3"),
            event(.sample("A", version: 2), .updated, trace: "2"),
            event(.sample("B", version: 1), .created, trace: "4"),
            event(.sample("B", version: 2), .cancelled, trace: "5"),
        ])
        #expect(groups.map(\.event.order.version) == [3, 2])
        #expect(groups.map(\.event.type) == [.created, .cancelled])
        #expect(groups[0].traceIDs == ["1", "3", "2"])
    }

    @Test func inboxKeepsRecentUniqueEntries() {
        var inbox = NotificationInbox()
        func note(_ id: String, age: TimeInterval = 0) -> OrderNotification {
            OrderNotification(id: id, type: .updated, orderCode: "A", actor: "mai", receivedAt: now - age)
        }
        inbox.add([note("old", age: 90_000), note("1"), note("2")], now: now)
        inbox.add([note("2"), note("3")], now: now)
        #expect(inbox.items.map(\.id) == ["3", "2", "1"])
        inbox.markRead("2")
        #expect(inbox.unreadCount == 2)
        inbox.add((0..<300).map { note("n\($0)") }, now: now)
        #expect(inbox.items.count == NotificationInbox.capacity)
    }

    @Test func traceIdsAreClaimedOnceUntilTheyExpire() {
        var registry = TraceRegistry()
        let claims = [("a", 0.0), ("a", 14), ("a", 31), ("", 31), ("", 31)]
            .map { id, delay in registry.claim(id, now: now + delay) }
        #expect(claims == [true, false, true, true, true])
    }
}

@Suite struct FilterAndBillTests {
    @Test func quickRangesToggleAndKeepHours() {
        let start = OrderFilter(startTime: TimeOfDay(hour: 9))
        let selected = start.toggling(.tomorrow, today: today, scope: .sale)
        #expect(selected.startDay == today.adding(days: 1))
        #expect(selected.endDay == today.adding(days: 1))
        #expect(selected.startTime == TimeOfDay(hour: 9))
        let cleared = selected.toggling(.tomorrow, today: today, scope: .sale)
        #expect(cleared.startDay == nil && cleared.endDay == nil && cleared.startTime == .startOfDay)

        let week = OrderFilter.standard(scope: .florist, today: today)
            .toggling(.thisWeek, today: today, scope: .florist)
        #expect(week.sort == .deliveryDayDescending)
        #expect(week.toggling(.thisWeek, today: today, scope: .florist) == week)
    }

    @Test func midnightMeansWholeDay() {
        let filter = OrderFilter(startDay: today, endDay: today)
        #expect(filter.resolvedEnd?.time == .endOfDay)
        let timed = OrderFilter(endDay: today, endTime: TimeOfDay(hour: 14, minute: 30))
        #expect(timed.resolvedEnd?.time == TimeOfDay(hour: 14, minute: 30, second: 59))
    }

    @Test func eachOrderTakesAnEvenNumberOfPhotoPages() {
        var two = Order.sample("A")
        two.imageLinks = ["1", "2"]
        let pages = BillPlan.pages(for: [two, .sample("B")], includingPhotos: true)
        #expect(pages == [
            .bill(orderCode: "A"), .photo(orderCode: "A", link: "1"), .photo(orderCode: "A", link: "2"), .blank,
            .bill(orderCode: "B"), .photo(orderCode: "B", link: "https://img.test/B"),
        ])
        #expect(BillPlan.pages(for: [two], includingPhotos: false) == [.bill(orderCode: "A")])
        #expect(BillPlan.banner(String(repeating: "x", count: 60)).count == 53)
    }
}
