import LemirCore
import LemirFeatures
import SwiftUI

/// A list of pictures to show full screen.
struct ImageSet: Identifiable {
    let id = UUID()
    let links: [String]
}

/// Orders chosen for printing.
struct PrintSelection: Identifiable {
    let id = UUID()
    let orders: [Order]
}

/// The order screen of every role.
struct OrderListView: View {
    @Bindable var model: OrderListModel

    @Environment(SessionScope.self) var scope
    @Environment(ToastCenter.self) var toasts
    @State var isShowingFilter = false
    @State var isShowingInbox = false
    @State var form: OrderFormMode?
    @State var viewer: ImageSet?
    @State var printing: PrintSelection?
    @State var exported: SharedFile?
    /// Non-nil while choosing orders to print together.
    @State var selected: Set<String>?

    var canEdit: Bool { scope.capabilities.canCreateOrders }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: Theme.Spacing.sm) {
                toolbarCard
                content
            }
            .padding(Theme.Spacing.md)
        }
        .scrollDismissesKeyboard(.immediately)
        .screenBackground()
        .refreshable { await model.refresh() }
        .navigationTitle("Đơn Hàng")
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom) { printBar }
        .task { await model.start() }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            let (text, kind) = Messages.toast(message)
            toasts.show(text, kind)
            model.message = nil
        }
        .sheet(isPresented: $isShowingFilter) {
            OrderFilterSheet(model: model)
        }
        .sheet(isPresented: $isShowingInbox) {
            NotificationInboxView()
        }
        .sheet(item: $printing) { selection in
            BillPreviewView(orders: selection.orders)
        }
        .fullScreenCover(item: $form) { mode in
            OrderFormView(model: scope.makeOrderForm(mode)) {
                Task { await model.refresh() }
            }
        }
        .fullScreenCover(item: $viewer) { set in
            ImageViewer(links: set.links)
        }
        .sheet(item: $exported) { file in
            ShareSheet(url: file.url)
        }
    }

    private func export() {
        Task {
            guard let data = await model.export() else { return }
            let name = "don-hang-\(DateCoding.dayISO(model.today)).xlsx"
            if let file = SharedFile(data: data, name: name) {
                exported = file
            } else {
                toasts.show(String(localized: "Không lưu được tệp"), .error)
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            NotificationBell(unread: scope.hub.inbox.unreadCount) { isShowingInbox = true }
        }
        if canEdit {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if model.scope == .admin {
                    Button(action: export) {
                        if model.isExporting {
                            ProgressView()
                        } else {
                            Image(systemName: "tablecells")
                        }
                    }
                    .disabled(model.isExporting)
                    .accessibilityLabel(Text("Xuất Excel"))
                }
                Button {
                    selected = selected == nil ? [] : nil
                } label: {
                    Image(systemName: selected == nil ? "printer" : "xmark.circle")
                }
                .accessibilityLabel(selected == nil ? Text("In nhiều đơn") : Text("Hủy chọn"))
                Button {
                    form = .create
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .accessibilityLabel(Text("Đơn mới"))
            }
        }
    }

    private var toolbarCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.Colors.textHint)
                TextField("Tìm theo tên, số điện thoại, mã đơn", text: $model.draft.search)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { apply() }
                if !model.draft.search.isEmpty {
                    Button {
                        model.draft.search = ""
                        apply()
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.Colors.textHint)
                    }
                    .accessibilityLabel(Text("Xóa tìm kiếm"))
                }
            }
            .modifier(FieldChrome(isFocused: false))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(QuickRange.choices(for: model.scope), id: \.self) { range in
                        FilterPill(
                            title: pillTitle(range),
                            isSelected: model.draft.matches(range, today: model.today)
                        ) {
                            Task { await model.toggle(range) }
                        }
                    }
                }
            }

            HStack {
                if model.scope != .florist {
                    Button {
                        isShowingFilter = true
                    } label: {
                        HStack {
                            Image(systemName: "line.3.horizontal.decrease")
                            Text("Bộ lọc")
                            if model.applied.activeCount > 0 {
                                Text("\(model.applied.activeCount)")
                                    .textRole(.overline, color: .white)
                                    .padding(.horizontal, 6)
                                    .background(Theme.Colors.primary, in: Capsule())
                            }
                        }
                    }
                    .buttonStyle(.lemir(.outlined, small: true, fill: true))
                }
                if model.hasUnappliedChanges {
                    Button("Tìm Kiếm") { apply() }
                        .buttonStyle(.lemir(small: true, fill: true))
                }
            }
        }
        .card(padding: Theme.Spacing.sm)
    }

    private func pillTitle(_ range: QuickRange) -> String {
        let title = Messages.title(range)
        guard !range.isMultiDay else { return title }
        return "\(title) · \(DateCoding.dayMonth(range.days(today: model.today).lowerBound))"
    }

    private func apply() {
        Task { await model.applyDraft() }
    }

    // MARK: Rows

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .idle, .loading:
            LoadingView()
        case let .failed(error):
            ErrorStateView(error: error) { Task { await model.reload() } }
        case .loaded:
            if model.orders.isEmpty {
                EmptyStateView(
                    title: "Không có đơn hàng nào",
                    actionTitle: "Xóa tất cả bộ lọc"
                ) {
                    Task { await model.resetFilter() }
                }
            }
            ForEach(model.orders) { order in
                row(order)
            }
            if model.hasMore {
                ProgressView()
                    .padding()
                    .id(model.orders.count)
                    .task { await model.loadMore() }
            }
        }
    }

    private func row(_ order: Order) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            if let selected {
                Image(systemName: selected.contains(order.code) ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(Theme.Colors.primary)
                    .accessibilityLabel(Text(order.code))
            }
            OrderCard(
                order: order,
                scope: model.scope,
                actions: model.actions(for: order),
                isBusy: model.busy.contains(order.code),
                isPrinted: scope.printed.contains(order.code),
                events: OrderCard.Events(
                    open: { form = .edit(code: order.code) },
                    clone: { form = .clone(code: order.code) },
                    showImages: { viewer = ImageSet(links: order.imageLinks) },
                    print: { printing = PrintSelection(orders: [order]) },
                    setStatus: { status in Task { await model.setStatus(status, on: order.code) } },
                    perform: { action in Task { await model.perform(action, on: order.code) } }
                )
            )
            .allowsHitTesting(selected == nil)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard var chosen = selected else { return }
            if chosen.remove(order.code) == nil { chosen.insert(order.code) }
            selected = chosen
        }
    }

    @ViewBuilder
    private var printBar: some View {
        if let selected {
            Button {
                let orders = model.orders.filter { selected.contains($0.code) }
                printing = PrintSelection(orders: orders)
                self.selected = nil
            } label: {
                Label("In \(selected.count) đơn", systemImage: "printer")
            }
            .buttonStyle(.lemir(fill: true))
            .disabled(selected.isEmpty)
            .padding(Theme.Spacing.md)
            .background(.thinMaterial)
        }
    }
}
