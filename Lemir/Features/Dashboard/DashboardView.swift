import Charts
import LemirCore
import LemirFeatures
import SwiftUI

/// A staff member's orders in a dashboard month.
private struct StaffOrdersRoute: Hashable {
    let account: String
    let role: Role
    let month: DashboardMonth
}

/// The administrator's home screen.
struct DashboardView: View {
    @State private var model: AdminDashboardModel
    private let scope: SessionScope

    init(scope: SessionScope) {
        self.scope = scope
        _model = State(initialValue: AdminDashboardModel(repository: scope.container.dashboard))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                FinanceCard(model: model)
                if model.range == .year {
                    MonthlyCard(months: model.monthly) { Task { await model.loadMonthly() } }
                }
                MonthPicker(selection: model.month) { month in
                    Task { await model.select(month: month) }
                }
                counts
                staff
            }
            .padding(Theme.Spacing.md)
        }
        .screenBackground()
        .refreshable { await model.refresh() }
        .navigationTitle("Tổng quan")
        .navigationDestination(for: StaffOrdersRoute.self) { route in
            StaffOrdersView(scope: scope, route: route)
        }
        .task { await model.load() }
    }

    @ViewBuilder
    private var counts: some View {
        switch model.counts[model.month] ?? .idle {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 90)
        case let .failed(error):
            ErrorStateView(error: error) { Task { await model.load() } }
        case let .loaded(counts):
            HStack(spacing: Theme.Spacing.xs) {
                StatTile(title: "Đang xử lý", value: "\(counts.inProgress)", systemImage: "clock")
                StatTile(title: "Đơn nợ", value: "\(counts.inDebt)", systemImage: "building.columns")
                StatTile(title: "Hoàn thành", value: "\(counts.done)", systemImage: "checkmark.circle")
            }
        }
    }

    @ViewBuilder
    private var staff: some View {
        switch model.staff[model.month] ?? .idle {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 90)
        case let .failed(error):
            ErrorStateView(error: error) { Task { await model.load() } }
        case let .loaded(section):
            StaffSectionCard(title: "Kinh doanh", role: .sale, rows: section.sales, month: model.month)
            StaffSectionCard(title: "Thợ hoa", role: .florist, rows: section.florists, month: model.month)
        }
    }
}

/// `+12.5%`
private func percentText(_ value: Double) -> String {
    (value >= 0 ? "+" : "") + value.formatted(.number.precision(.fractionLength(1))) + "%"
}

private struct MonthPicker: View {
    let selection: DashboardMonth
    let select: (DashboardMonth) -> Void

    var body: some View {
        Picker("Tháng", selection: Binding(get: { selection }, set: select)) {
            Text("Tháng này").tag(DashboardMonth.current)
            Text("Tháng trước").tag(DashboardMonth.previous)
        }
        .pickerStyle(.segmented)
    }
}

private struct StatTile: View {
    let title: LocalizedStringKey
    let value: String
    let systemImage: String

    var body: some View {
        VStack(spacing: Theme.Spacing.xxs) {
            Image(systemName: systemImage).font(.title2).foregroundStyle(Theme.Colors.primary)
            Text(value).textRole(.title).minimumScaleFactor(0.6).lineLimit(1)
            Text(title).textRole(.caption).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .card(padding: Theme.Spacing.sm)
    }
}

private struct FinanceCard: View {
    let model: AdminDashboardModel

    var body: some View {
        let finance = model.finance[model.range] ?? .idle
        let debt = model.debt[model.range] ?? .idle
        SectionCard(title: "Tài chính", systemImage: "banknote") {
            Picker("Khoảng thời gian", selection: Binding(
                get: { model.range },
                set: { range in Task { await model.select(range: range) } }
            )) {
                Text("Tháng này").tag(FinanceRange.month)
                Text("12 tháng").tag(FinanceRange.year)
                Text("3 năm").tag(FinanceRange.threeYears)
            }
            .pickerStyle(.segmented)

            metric("Doanh thu", finance, \.revenue, isLarge: true)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.xs) {
                metric("Tổng tiền hàng", finance, \.total)
                metric("VAT", finance, \.vat)
                metric("Phí giao hàng", finance, \.deliveryFee)
                switch debt {
                case let .loaded(value):
                    MetricCell(
                        title: "Công nợ",
                        value: value.current,
                        previous: value.previous,
                        showsPrevious: model.range == .month,
                        // More debt is bad news.
                        isGrowthGood: false
                    )
                case .failed:
                    retryCell("Công nợ")
                default:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 70)
                }
            }
        }
    }

    @ViewBuilder
    private func metric(
        _ title: LocalizedStringKey,
        _ state: Loadable<Comparison<FinanceFigures>>,
        _ path: KeyPath<FinanceFigures, Money>,
        isLarge: Bool = false
    ) -> some View {
        switch state {
        case let .loaded(value):
            MetricCell(
                title: title,
                value: value.current[keyPath: path],
                previous: value.previous[keyPath: path],
                showsPrevious: model.range == .month,
                isLarge: isLarge
            )
        case .failed:
            retryCell(title)
        default:
            ProgressView().frame(maxWidth: .infinity, minHeight: 70)
        }
    }

    private func retryCell(_ title: LocalizedStringKey) -> some View {
        VStack {
            Text(title).textRole(.caption)
            Button("Thử lại") { Task { await model.load() } }
                .foregroundStyle(Theme.Colors.error.main)
        }
        .frame(maxWidth: .infinity, minHeight: 70)
    }
}

private struct MetricCell: View {
    let title: LocalizedStringKey
    let value: Money
    let previous: Money
    var showsPrevious = false
    var isGrowthGood = true
    var isLarge = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(title).textRole(.caption)
            Text(value.formatted)
                .font(.inter(isLarge ? 24 : 16, .bold, relativeTo: isLarge ? .title : .headline))
                .foregroundStyle(Theme.Colors.primary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            delta
            if showsPrevious {
                Text("Tháng trước: \(previous.formatted)").textRole(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.xs)
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.input).stroke(Theme.Colors.divider))
    }

    @ViewBuilder
    private var delta: some View {
        if let change = DashboardRanges.delta(value, previous) {
            let isGood = (change >= 0) == isGrowthGood
            Label(
                percentText(change),
                systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right"
            )
            .textRole(.caption, color: isGood ? Theme.Colors.success.dark : Theme.Colors.error.dark)
        } else {
            Text("Mới").textRole(.caption)
        }
    }
}

private struct MonthlyCard: View {
    enum Metric: CaseIterable {
        case revenue, total, vat, deliveryFee, debt

        var title: String {
            switch self {
            case .revenue: String(localized: "Doanh thu")
            case .total: String(localized: "Tổng tiền hàng")
            case .vat: "VAT"
            case .deliveryFee: String(localized: "Phí giao hàng")
            case .debt: String(localized: "Công nợ")
            }
        }
    }

    let months: [MonthlyFigure]
    let retry: () -> Void

    @State private var metric = Metric.revenue
    @State private var showsTable = false

    private func value(_ month: MonthlyFigure) -> Money? {
        switch metric {
        case .revenue: month.figures.value?.revenue
        case .total: month.figures.value?.total
        case .vat: month.figures.value?.vat
        case .deliveryFee: month.figures.value?.deliveryFee
        case .debt: month.debt.value
        }
    }

    private var finished: Int {
        months.count { !$0.figures.isLoading && !$0.debt.isLoading }
    }

    private var hasFailure: Bool {
        months.contains { $0.figures.error != nil || $0.debt.error != nil }
    }

    var body: some View {
        SectionCard(title: "So sánh theo tháng", systemImage: "chart.bar") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(Metric.allCases, id: \.self) { item in
                        FilterPill(title: item.title, isSelected: metric == item) { metric = item }
                    }
                }
            }
            if finished < months.count {
                ProgressView(value: Double(finished), total: Double(max(months.count, 1)))
            }
            Chart(months) { month in
                if let money = value(month) {
                    BarMark(
                        x: .value("Tháng", shortLabel(month.month)),
                        y: .value(metric.title, money.amount.doubleValue)
                    )
                    .foregroundStyle(metric == .debt ? Theme.Colors.error.main : Theme.Colors.primary)
                }
            }
            // Keep every month on the axis, including those still loading.
            .chartXScale(domain: months.map { shortLabel($0.month) })
            .chartYAxis {
                AxisMarks { mark in
                    AxisGridLine()
                    AxisValueLabel {
                        if let number = mark.as(Double.self) {
                            Text(number.formatted(.number.notation(.compactName)))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel(orientation: .verticalReversed)
                }
            }
            .frame(height: 240)
            if hasFailure {
                Button("Thử lại các tháng lỗi", action: retry)
                    .buttonStyle(.lemir(.outlined, small: true))
            }
            Button(showsTable ? "Ẩn bảng" : "Xem bảng") { showsTable.toggle() }
                .buttonStyle(.lemir(.soft, small: true))
            if showsTable {
                ForEach(Array(months.enumerated()), id: \.element.id) { index, month in
                    HStack {
                        Text(DateCoding.monthSlash(month.month)).textRole(.secondary)
                        Spacer()
                        Text(value(month)?.formatted ?? "—").textRole(.label)
                        Text(change(at: index)).textRole(.caption).frame(width: 64, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func shortLabel(_ month: LocalMonth) -> String {
        String(DateCoding.monthSlash(month).prefix(3)) + String(format: "%02d", month.year % 100)
    }

    private func change(at index: Int) -> String {
        guard index > 0, let current = value(months[index]), let previous = value(months[index - 1]),
              let delta = DashboardRanges.delta(current, previous)
        else { return "—" }
        return percentText(delta)
    }
}

private struct StaffSectionCard: View {
    let title: LocalizedStringKey
    let role: Role
    let rows: [StaffPerformance]
    let month: DashboardMonth

    var body: some View {
        SectionCard(title: title, systemImage: "person.2") {
            if rows.isEmpty {
                Text("Chưa có dữ liệu").textRole(.secondary)
            } else {
                Text("Doanh thu (triệu đồng)").textRole(.caption)
                Chart(rows) { row in
                    BarMark(
                        x: .value("Doanh thu", row.revenue.amount.doubleValue / 1_000_000),
                        y: .value("Nhân viên", name(row))
                    )
                    .foregroundStyle(Theme.Colors.primary)
                    .annotation(position: .trailing) {
                        Text("\(row.orders) đơn").font(.caption2)
                    }
                }
                .frame(height: CGFloat(rows.count) * 36 + 30)
                ForEach(rows) { row in
                    if let route = route(row) {
                        NavigationLink(value: route) { tile(row, showsArrow: true) }
                            .buttonStyle(.plain)
                    } else {
                        tile(row, showsArrow: false)
                    }
                }
            }
        }
    }

    private func name(_ row: StaffPerformance) -> String {
        row.names.isEmpty ? String(localized: "Nặc danh") : row.names.joined(separator: ", ")
    }

    /// Shared work and unnamed sales cannot be expressed as one list filter.
    private func route(_ row: StaffPerformance) -> StaffOrdersRoute? {
        if row.names.count == 1 {
            return StaffOrdersRoute(account: row.names[0], role: role, month: month)
        }
        guard row.names.isEmpty, role == .florist else { return nil }
        return StaffOrdersRoute(account: OrderFilter.unassigned, role: role, month: month)
    }

    private func tile(_ row: StaffPerformance, showsArrow: Bool) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(name(row)).textRole(.label)
                Text("\(row.orders) đơn hàng").textRole(.caption)
            }
            Spacer()
            Text(row.revenue.formatted).textRole(.label, color: Theme.Colors.primary)
            if showsArrow {
                Image(systemName: "chevron.right").foregroundStyle(Theme.Colors.textHint)
            }
        }
        .frame(minHeight: 44)
    }
}

private struct StaffOrdersView: View {
    @State private var model: OrderListModel

    init(scope: SessionScope, route: StaffOrdersRoute) {
        let today = VNTime.day(of: Date())
        let span = route.month.span(today: today)
        var filter = OrderFilter(startDay: span.first, endDay: span.last)
        if route.role == .sale {
            filter.saleAccount = route.account
        } else {
            filter.floristAccount = route.account
        }
        _model = State(initialValue: OrderListModel(
            scope: .admin,
            username: scope.identity.username,
            repository: scope.container.orders,
            hub: scope.hub,
            initialFilter: filter
        ))
    }

    var body: some View {
        OrderListView(model: model)
    }
}

/// A sale's or florist's own month.
struct PersonalDashboardView: View {
    @State private var model: PersonalDashboardModel

    init(scope: SessionScope) {
        _model = State(initialValue: PersonalDashboardModel(
            scope: scope.capabilities.orderScope ?? .sale,
            repository: scope.container.dashboard
        ))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                MonthPicker(selection: model.month) { month in
                    Task { await model.select(month) }
                }
                switch model.summary {
                case .idle, .loading:
                    LoadingView()
                case let .failed(error):
                    ErrorStateView(error: error) { Task { await model.refresh() } }
                case let .loaded(summary):
                    if model.scope == .florist {
                        florist(summary)
                    } else {
                        sale(summary)
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
        .screenBackground()
        .refreshable { await model.refresh() }
        .navigationTitle("Tổng quan")
        .task { await model.refresh() }
    }

    private func sale(_ summary: PersonalSummary) -> some View {
        VStack(spacing: Theme.Spacing.sm) {
            StatTile(title: "Đơn hàng đang xử lý", value: "\(summary.inProgress)", systemImage: "clock")
            StatTile(title: "Đơn hàng nợ", value: "\(summary.inDebt)", systemImage: "building.columns")
            StatTile(title: "Tổng đơn hàng", value: "\(summary.orders)", systemImage: "list.bullet")
            StatTile(title: "Đơn hàng hoàn thành", value: "\(summary.done)", systemImage: "checkmark.circle")
            StatTile(
                title: model.month == .current ? "Doanh thu tháng này" : "Doanh thu tháng trước",
                value: summary.revenue.formatted,
                systemImage: "chart.line.uptrend.xyaxis"
            )
        }
    }

    private func florist(_ summary: PersonalSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Đơn hàng cá nhân").textRole(.section)
            StatTile(title: "Đang xử lý", value: "\(summary.inProgress)", systemImage: "clock")
            StatTile(title: "Hoàn thành", value: "\(summary.done)", systemImage: "checkmark.circle")
            StatTile(title: "Tổng đơn hàng", value: "\(summary.orders)", systemImage: "list.bullet")
            StatTile(title: "Doanh thu", value: summary.revenue.formatted, systemImage: "chart.line.uptrend.xyaxis")
            Text("Đơn hàng chung").textRole(.section)
            StatTile(title: "Số đơn chung", value: "\(summary.sharedOrders)", systemImage: "person.2")
            StatTile(title: "Doanh thu chung", value: summary.sharedRevenue.formatted, systemImage: "square.and.arrow.up")
        }
    }
}
