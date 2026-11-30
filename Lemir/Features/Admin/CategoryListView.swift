import LemirCore
import LemirFeatures
import SwiftUI

/// Product categories: list, add and rename. (The server cannot delete them.)
struct CategoryListView: View {
    @State private var model: CategoryListModel
    @State private var isEditing = false
    /// Nil while adding a new one.
    @State private var target: LemirCore.Category?
    @State private var name = ""
    @Environment(ToastCenter.self) private var toasts

    init(scope: SessionScope) {
        _model = State(initialValue: CategoryListModel(repository: scope.container.products))
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: Theme.Spacing.sm) {
                switch model.categories {
                case .idle, .loading:
                    LoadingView()
                case let .failed(error):
                    ErrorStateView(error: error) { Task { await model.load() } }
                case let .loaded(categories):
                    if categories.isEmpty {
                        EmptyStateView(title: "Chưa có danh mục", systemImage: "tag")
                    }
                    ForEach(categories) { category in
                        HStack {
                            Text(verbatim: "#\(category.id)").textRole(.caption)
                            Text(category.name).textRole(.headline)
                            Spacer()
                            Button {
                                edit(category)
                            } label: {
                                Image(systemName: "pencil")
                            }
                            .accessibilityLabel(Text("Chỉnh sửa danh mục"))
                        }
                        .card()
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
        .screenBackground()
        .refreshable { await model.load() }
        .navigationTitle("Quản lý danh mục")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    edit(nil)
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .accessibilityLabel(Text("Thêm danh mục"))
            }
        }
        .alert(target == nil ? "Tạo danh mục" : "Chỉnh sửa danh mục", isPresented: $isEditing) {
            TextField("Tên danh mục", text: $name)
            Button(target == nil ? "Tạo" : "Cập nhật") {
                let category = target
                let value = name
                Task {
                    if await model.save(category, name: value) {
                        toasts.show(String(localized: "Đã lưu danh mục"), .success)
                    }
                }
            }
            Button("Hủy", role: .cancel) {}
        }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            toasts.show(Messages.text(message), .error)
            model.message = nil
        }
        .task { await model.load() }
    }

    private func edit(_ category: LemirCore.Category?) {
        target = category
        name = category?.name ?? ""
        isEditing = true
    }
}
