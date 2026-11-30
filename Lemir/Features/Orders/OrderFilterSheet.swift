import LemirCore
import LemirFeatures
import SwiftUI

/// Edits the draft filter; nothing changes until "apply".
struct OrderFilterSheet: View {
    @Bindable var model: OrderListModel

    @Environment(SessionScope.self) var scope
    @Environment(\.dismiss) var dismiss
    @State var sales: [String] = []
    @State var florists: [String] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    dates
                    statuses
                    SectionCard(title: "Sắp xếp theo") {
                        MenuField(
                            title: "Sắp xếp",
                            selection: $model.draft.sort,
                            options: OrderSort.selectable,
                            label: { Messages.title($0) }
                        )
                    }
                    if model.scope == .admin { staff }
                }
                .padding(Theme.Spacing.md)
            }
            .screenBackground()
            .safeAreaInset(edge: .bottom) {
                Button("Áp dụng bộ lọc") {
                    Task { await model.applyDraft() }
                    dismiss()
                }
                .buttonStyle(.lemir(fill: true))
                .padding(Theme.Spacing.md)
                .background(.thinMaterial)
            }
            .navigationTitle("Bộ lọc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        // Discard edits that were not applied.
                        model.draft = model.applied
                        dismiss()
                    }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Đặt lại") {
                        Task { await model.resetFilter() }
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(model.hasUnappliedChanges)
        .task {
            guard model.scope == .admin else { return }
            let directory = scope.container.staffDirectory
            sales = (try? await directory.accounts(withRoles: [.admin, .sale])) ?? []
            florists = (try? await directory.accounts(withRoles: [.florist])) ?? []
        }
    }

    private var dates: some View {
        SectionCard(title: "Khoảng ngày giao", systemImage: "calendar") {
            OptionalDayPicker(title: "Từ ngày", day: $model.draft.startDay)
            if model.draft.startDay != nil {
                TimeOfDayPicker(title: "Từ giờ", time: $model.draft.startTime)
            }
            OptionalDayPicker(title: "Đến ngày", day: $model.draft.endDay)
            if model.draft.endDay != nil {
                TimeOfDayPicker(title: "Đến giờ", time: $model.draft.endTime)
                Text("00:00 nghĩa là không chọn giờ (cả ngày).").textRole(.caption)
            }
        }
        .onChange(of: model.draft.startDay) { _, day in
            if day == nil { model.draft.startTime = .startOfDay }
        }
        .onChange(of: model.draft.endDay) { _, day in
            if day == nil { model.draft.endTime = .startOfDay }
        }
    }

    private var statuses: some View {
        SectionCard(title: "Trạng thái đơn") {
            FlowLayout {
                ForEach(OrderStatus.selectable, id: \.self) { status in
                    FilterPill(title: Messages.title(status), isSelected: model.draft.statuses.contains(status)) {
                        if model.draft.statuses.remove(status) == nil {
                            model.draft.statuses.insert(status)
                        }
                    }
                }
            }
        }
    }

    private var staff: some View {
        SectionCard(title: "Nhân viên", systemImage: "person.2") {
            MenuField(
                title: "Nhân viên sale",
                selection: $model.draft.saleAccount,
                options: [nil] + sales.map(Optional.some),
                label: { $0 ?? String(localized: "Tất cả") }
            )
            MenuField(
                title: "Thợ hoa",
                selection: $model.draft.floristAccount,
                options: [nil, OrderFilter.unassigned] + florists.map(Optional.some),
                label: { (value: String?) -> String in
                    guard let value else { return String(localized: "Tất cả") }
                    return value == OrderFilter.unassigned ? String(localized: "Chưa phân công") : value
                }
            )
        }
    }
}
