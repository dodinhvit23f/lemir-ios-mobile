import LemirCore
import LemirFeatures
import SwiftUI

/// Who changed which order.
struct JournalView: View {
    private static let pageSize = 30

    @State private var list: PagedListModel<String, ChangeLogEntry>
    @State private var search = ""
    @State private var viewing: ChangeLogEntry?
    private let repository: any JournalRepository

    init(scope: SessionScope) {
        let repository = scope.container.journal
        self.repository = repository
        _list = State(initialValue: PagedListModel(query: "") { search, page in
            try await repository.list(search: search, page: page, size: Self.pageSize)
        })
    }

    var body: some View {
        PagedContent(model: list, emptyTitle: "Không có dữ liệu nhật ký", emptyImage: "clock.arrow.circlepath") {
            EmptyView()
        } row: { entry in
            Button {
                viewing = entry
            } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack {
                        Text(entry.orderCode).font(.system(.headline, design: .monospaced))
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Theme.Colors.textHint)
                    }
                    Label(entry.userName, systemImage: "person").textRole(.secondary)
                    if let time = entry.time {
                        Label(
                            "\(DateCoding.displayDay(time)) \(DateCoding.clockSeconds(VNTime.time(of: time)))",
                            systemImage: "clock"
                        )
                        .textRole(.secondary)
                    }
                    FlowLayout(spacing: 4) {
                        ForEach(entry.fields.prefix(3), id: \.self) { Chip(text: Messages.changeLogField($0)) }
                        if entry.fields.count > 3 {
                            Chip(text: "+\(entry.fields.count - 3)")
                        }
                    }
                }
                .card()
            }
            .buttonStyle(.plain)
        }
        .navigationTitle("Nhật ký")
        .searchable(text: $search, prompt: "Tìm theo tên người sửa")
        .onSubmit(of: .search) { Task { await list.apply(search) } }
        .onChange(of: search) { _, value in
            if value.isEmpty, !list.query.isEmpty { Task { await list.apply("") } }
        }
        .sheet(item: $viewing) { entry in
            ChangeDetailView(entry: entry, repository: repository)
        }
    }
}

private struct ChangeDetailView: View {
    let entry: ChangeLogEntry
    let repository: any JournalRepository

    @State private var changes: Loadable<[FieldChange]> = .idle
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.sm) {
                    switch changes {
                    case .idle, .loading:
                        LoadingView()
                    case let .failed(error):
                        ErrorStateView(error: error) { Task { await load() } }
                    case let .loaded(items):
                        if items.isEmpty {
                            EmptyStateView(title: "Không có dữ liệu thay đổi")
                        }
                        ForEach(items) { change in
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text(Messages.changeLogField(change.field)).textRole(.caption)
                                HStack(alignment: .top, spacing: Theme.Spacing.xs) {
                                    side("Cũ", change.oldValue, Theme.Colors.error.main)
                                    side("Mới", change.newValue, Theme.Colors.success.main)
                                }
                            }
                            .card(padding: Theme.Spacing.sm)
                        }
                    }
                }
                .padding(Theme.Spacing.md)
            }
            .screenBackground()
            .navigationTitle("Chi tiết thay đổi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .task { await load() }
    }

    private func side(_ title: LocalizedStringKey, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(title).textRole(.overline)
            Text(value.isEmpty ? "—" : value).textRole(.secondary, color: Theme.Colors.text).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(Theme.Spacing.xs)
        .background(color.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.Radius.input))
    }

    private func load() async {
        changes = .loading
        do {
            changes = .loaded(try await repository.changes(id: entry.id))
        } catch {
            changes = .failed(AppError(error))
        }
    }
}
