import Foundation
import LemirCore
import Observation

public enum DashboardMonth: CaseIterable, Sendable {
    case current, previous

    public func span(today: LocalDay) -> DateSpan {
        let month = self == .current ? today.calendarMonth : today.calendarMonth.adding(months: -1)
        return .months(month, month)
    }
}

/// This period against the one before it.
public struct Comparison<Value: Equatable & Sendable>: Equatable, Sendable {
    public var current: Value
    public var previous: Value
}

public struct MonthlyFigure: Identifiable, Equatable, Sendable {
    public var month: LocalMonth
    public var figures: Loadable<FinanceFigures>
    public var debt: Loadable<Money>

    public var id: String { DateCoding.monthISO(month) }
}

public struct StaffSection: Equatable, Sendable {
    public var sales: [StaffPerformance]
    public var florists: [StaffPerformance]
}

@MainActor @Observable
public final class AdminDashboardModel {
    /// Simultaneous requests while filling in the year.
    nonisolated static let concurrency = 4

    public private(set) var range = FinanceRange.month
    public private(set) var finance: [FinanceRange: Loadable<Comparison<FinanceFigures>>] = [:]
    public private(set) var debt: [FinanceRange: Loadable<Comparison<Money>>] = [:]
    public private(set) var monthly: [MonthlyFigure] = []
    public private(set) var month = DashboardMonth.current
    public private(set) var counts: [DashboardMonth: Loadable<OrderCounts>] = [:]
    public private(set) var staff: [DashboardMonth: Loadable<StaffSection>] = [:]

    private let repository: any DashboardRepository
    private let now: @Sendable () -> Date

    public init(repository: any DashboardRepository, now: @escaping @Sendable () -> Date = { Date() }) {
        self.repository = repository
        self.now = now
    }

    private var today: LocalDay { VNTime.day(of: now()) }

    /// Loads whatever is visible and not already here. Failed parts are retried.
    public func load() async {
        async let first: Void = loadRange(range)
        async let second: Void = loadMonth(month)
        _ = await (first, second)
    }

    public func refresh() async {
        finance = [:]
        debt = [:]
        counts = [:]
        staff = [:]
        monthly = []
        await load()
    }

    public func select(range: FinanceRange) async {
        self.range = range
        await loadRange(range)
    }

    public func select(month: DashboardMonth) async {
        self.month = month
        await loadMonth(month)
    }

    private func loadRange(_ range: FinanceRange) async {
        async let money: Void = loadFinance(range)
        async let owed: Void = loadDebt(range)
        async let series: Void = range == .year ? loadMonthly() : ()
        _ = await (money, owed, series)
    }

    private func loadFinance(_ range: FinanceRange) async {
        guard needsLoad(finance[range]) else { return }
        finance[range] = .loading
        let spans = DashboardRanges.comparison(range, today: today)
        let repository = repository
        do {
            async let current = Self.sum(spans.current, FinanceFigures(), +) { try await repository.finance($0) }
            async let previous = Self.sum(spans.previous, FinanceFigures(), +) { try await repository.finance($0) }
            finance[range] = .loaded(Comparison(current: try await current, previous: try await previous))
        } catch {
            finance[range] = .failed(AppError(error))
        }
    }

    private func loadDebt(_ range: FinanceRange) async {
        guard needsLoad(debt[range]) else { return }
        debt[range] = .loading
        let spans = DashboardRanges.comparison(range, today: today)
        let repository = repository
        do {
            async let current = Self.sum(spans.current, Money.zero, +) { try await repository.debt($0) }
            async let previous = Self.sum(spans.previous, Money.zero, +) { try await repository.debt($0) }
            debt[range] = .loaded(Comparison(current: try await current, previous: try await previous))
        } catch {
            debt[range] = .failed(AppError(error))
        }
    }

    /// Adds up one figure over several server-sized spans, a few at a time.
    private nonisolated static func sum<Value: Sendable>(
        _ spans: [DateSpan],
        _ zero: Value,
        _ add: @Sendable (Value, Value) -> Value,
        _ fetch: @escaping @Sendable (DateSpan) async throws -> Value
    ) async throws -> Value {
        var total = zero
        var start = 0
        while start < spans.count {
            let batch = spans[start..<min(start + concurrency, spans.count)]
            start += concurrency
            let values = try await withThrowingTaskGroup(of: Value.self) { group in
                for span in batch {
                    group.addTask { try await fetch(span) }
                }
                var values: [Value] = []
                for try await value in group { values.append(value) }
                return values
            }
            for value in values { total = add(total, value) }
        }
        return total
    }

    /// Fills the month-by-month series progressively; only missing or failed
    /// months are requested.
    public func loadMonthly() async {
        if monthly.isEmpty {
            monthly = DashboardRanges.trailingYear(today: today)
                .map { MonthlyFigure(month: $0, figures: .idle, debt: .idle) }
        }
        enum Job: Sendable {
            case figures(Int, LocalMonth)
            case debt(Int, LocalMonth)
        }
        enum Outcome: Sendable {
            case figures(Int, Loadable<FinanceFigures>)
            case debt(Int, Loadable<Money>)
        }
        var jobs: [Job] = []
        for index in monthly.indices {
            if needsLoad(monthly[index].figures) {
                monthly[index].figures = .loading
                jobs.append(.figures(index, monthly[index].month))
            }
            if needsLoad(monthly[index].debt) {
                monthly[index].debt = .loading
                jobs.append(.debt(index, monthly[index].month))
            }
        }
        let repository = repository
        await withTaskGroup(of: Outcome.self) { group in
            var next = 0
            func addNext() {
                guard next < jobs.count else { return }
                let job = jobs[next]
                next += 1
                group.addTask {
                    switch job {
                    case let .figures(index, month):
                        do {
                            return .figures(index, .loaded(try await repository.finance(.months(month, month))))
                        } catch {
                            return .figures(index, .failed(AppError(error)))
                        }
                    case let .debt(index, month):
                        do {
                            return .debt(index, .loaded(try await repository.debt(.months(month, month))))
                        } catch {
                            return .debt(index, .failed(AppError(error)))
                        }
                    }
                }
            }
            for _ in 0..<Self.concurrency { addNext() }
            for await outcome in group {
                switch outcome {
                case let .figures(index, value):
                    if monthly.indices.contains(index) { monthly[index].figures = value }
                case let .debt(index, value):
                    if monthly.indices.contains(index) { monthly[index].debt = value }
                }
                addNext()
            }
        }
    }

    private func loadMonth(_ month: DashboardMonth) async {
        let span = month.span(today: today)
        let repository = repository
        if needsLoad(counts[month]) {
            counts[month] = .loading
            do {
                counts[month] = .loaded(try await repository.counts(span))
            } catch {
                counts[month] = .failed(AppError(error))
            }
        }
        if needsLoad(staff[month]) {
            staff[month] = .loading
            do {
                async let sales = repository.performance(role: .sale, span)
                async let florists = repository.performance(role: .florist, span)
                staff[month] = .loaded(StaffSection(sales: try await sales, florists: try await florists))
            } catch {
                staff[month] = .failed(AppError(error))
            }
        }
    }

    private func needsLoad<Value>(_ state: Loadable<Value>?) -> Bool {
        switch state {
        case nil, .idle, .failed: true
        case .loading, .loaded: false
        }
    }
}

@MainActor @Observable
public final class PersonalDashboardModel {
    public let scope: OrderScope
    public private(set) var month = DashboardMonth.current
    public private(set) var summaries: [DashboardMonth: Loadable<PersonalSummary>] = [:]

    private let repository: any DashboardRepository
    private let now: @Sendable () -> Date

    public init(
        scope: OrderScope,
        repository: any DashboardRepository,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.scope = scope
        self.repository = repository
        self.now = now
    }

    public var summary: Loadable<PersonalSummary> { summaries[month] ?? .idle }

    public func select(_ month: DashboardMonth) async {
        self.month = month
        if summaries[month]?.value == nil { await refresh() }
    }

    public func refresh() async {
        let month = month
        if summaries[month]?.value == nil { summaries[month] = .loading }
        do {
            let value = try await repository.personal(month.span(today: VNTime.day(of: now())), scope: scope)
            summaries[month] = .loaded(value)
        } catch {
            summaries[month] = .failed(AppError(error))
        }
    }
}
