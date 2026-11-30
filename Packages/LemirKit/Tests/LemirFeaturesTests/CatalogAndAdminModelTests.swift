import Foundation
import LemirCore
import LemirFeatures
import LemirTestSupport
import Testing

private let today = LocalDay(year: 2026, month: 11, day: 30)
private let fixedNow = VNTime.date(today, TimeOfDay(hour: 9))

private actor FakeCustomers: CustomerRepository {
    var stored = Customer(id: 1, name: "Cũ", phones: ["0900"], gender: .female)
    var failure: AppError?
    private(set) var saves = 0

    func set(stored: Customer, failure: AppError?) {
        self.stored = stored
        self.failure = failure
    }

    func list(search: String, page: Int, size: Int) async throws -> Page<Customer> {
        Page(items: [stored], index: page, size: size, totalPages: 1)
    }

    func detail(id: Int) async throws -> Customer { stored }
    func create(_ customer: Customer) async throws { try save() }
    func update(_ customer: Customer) async throws { try save() }

    private func save() throws {
        saves += 1
        if let failure { throw failure }
    }
}

private actor FakeDashboard: DashboardRepository {
    private(set) var spans: [DateSpan] = []
    var failingMonth: Int?

    func set(failingMonth: Int?) { self.failingMonth = failingMonth }

    func counts(_ span: DateSpan) async throws -> OrderCounts { OrderCounts(inProgress: 1) }

    func finance(_ span: DateSpan) async throws -> FinanceFigures {
        spans.append(span)
        if span.first.month == failingMonth { throw AppError.offline }
        return FinanceFigures(revenue: Money(10))
    }

    func debt(_ span: DateSpan) async throws -> Money { Money(1) }
    func performance(role: Role, _ span: DateSpan) async throws -> [StaffPerformance] { [] }
    func personal(_ span: DateSpan, scope: OrderScope) async throws -> PersonalSummary { PersonalSummary() }
}

@MainActor @Suite struct CatalogModelTests {
    @Test func pagedListRestartsOnANewQueryAndDedupes() async {
        let list = PagedListModel<String, NamedRecord>(query: "a") { query, page in
            let ids = page == 0 ? [1, 2] : [2, 3]
            return Page(items: ids.map { NamedRecord(id: $0, name: query) }, index: page, size: 2, totalPages: 2)
        }
        await list.start()
        await list.loadMore()
        #expect(list.items.map(\.id) == [1, 2, 3])
        await list.refresh()
        #expect(list.items.map(\.id) == [1, 2, 3])
        await list.apply("b")
        #expect(list.items.map(\.name) == ["b", "b"])
        #expect(list.hasMore)
    }

    @Test func aStaleCustomerSaveShowsTheNewerRecord() async {
        let repository = FakeCustomers()
        let model = CustomerFormModel(customerID: 1, repository: repository)
        await model.load()
        model.customer.name = "Của tôi"
        await repository.set(stored: Customer(id: 1, name: "Của họ", phones: ["1"], gender: .male), failure: .conflict)
        await model.save()
        #expect(model.message == .conflict)
        #expect(model.customer.name == "Của họ")
        #expect(!model.isSaved)
    }

    @Test func aCustomerIsCreatedOnlyOnce() async {
        let repository = FakeCustomers()
        let model = CustomerFormModel(repository: repository)
        await model.load()
        await model.save()
        #expect(model.issues.contains(.missingName))
        model.customer = Customer(name: "Hoa", phones: ["0900"], gender: .female)
        await model.save()
        await model.save()
        #expect(model.isSaved)
        #expect(await repository.saves == 1)
    }
}

@MainActor @Suite struct DashboardModelTests {
    @Test func sumsLongRangesFromServerSizedRequests() async {
        let repository = FakeDashboard()
        let model = AdminDashboardModel(repository: repository, now: { fixedNow })
        await model.select(range: .threeYears)
        // 36 months in spans of at most 11: four requests for each period.
        #expect(await repository.spans.count == 8)
        #expect(model.finance[.threeYears]?.value?.current.revenue == Money(40))
        #expect(model.debt[.threeYears]?.value?.previous == Money(4))
    }

    @Test func failedMonthsStayFailedUntilRetried() async {
        let repository = FakeDashboard()
        await repository.set(failingMonth: 3)
        let model = AdminDashboardModel(repository: repository, now: { fixedNow })
        await model.loadMonthly()
        #expect(model.monthly.count == 12)
        #expect(model.monthly.count { $0.figures.error != nil } == 1)
        await repository.set(failingMonth: nil)
        let before = await repository.spans.count
        await model.loadMonthly()
        #expect(await repository.spans.count == before + 1)
        #expect(model.monthly.allSatisfy { $0.figures.value != nil && $0.debt.value != nil })
    }
}
