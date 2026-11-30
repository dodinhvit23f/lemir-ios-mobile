import LemirCore
import LemirFeatures
import SwiftUI

private struct ProductRoute: Identifiable {
    /// Nil creates a new product.
    let productID: Int?
    var id: Int { productID ?? 0 }
}

struct ProductListView: View {
    @State private var model: ProductListModel
    @State private var search = ""
    @State private var editing: ProductRoute?
    @State private var toggling: Product?
    @Environment(ToastCenter.self) private var toasts
    private let scope: SessionScope

    init(scope: SessionScope) {
        self.scope = scope
        _model = State(initialValue: ProductListModel(
            repository: scope.container.products,
            scope: scope.capabilities.orderScope ?? .sale
        ))
    }

    var body: some View {
        PagedContent(
            model: model.list,
            emptyTitle: "Không tìm thấy sản phẩm nào. Hãy tạo sản phẩm đầu tiên của bạn.",
            emptyImage: "leaf"
        ) {
            EmptyView()
        } row: { product in
            ProductCard(
                product: product,
                isAdmin: scope.capabilities.canDeleteProducts,
                isBusy: model.busy.contains(product.id),
                edit: { editing = ProductRoute(productID: product.id) },
                toggle: { toggling = product }
            )
        }
        .navigationTitle("Sản phẩm")
        .searchable(text: $search, prompt: "Tên hoặc mã sản phẩm")
        .onSubmit(of: .search) { Task { await model.list.apply(search) } }
        .onChange(of: search) { _, value in
            if value.isEmpty, !model.list.query.isEmpty { Task { await model.list.apply("") } }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = ProductRoute(productID: nil)
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .accessibilityLabel(Text("Sản phẩm mới"))
            }
        }
        .fullScreenCover(item: $editing) { route in
            ProductFormView(
                model: ProductFormModel(
                    productID: route.productID,
                    scope: scope.capabilities.orderScope ?? .sale,
                    repository: scope.container.products,
                    uploader: scope.container.uploader
                )
            ) {
                Task { await model.list.refresh() }
            }
        }
        .confirmationDialog(
            "Xác nhận",
            isPresented: Binding(get: { toggling != nil }, set: { if !$0 { toggling = nil } }),
            titleVisibility: .visible,
            presenting: toggling
        ) { product in
            Button(product.isDeleted ? "Khôi phục" : "Xóa", role: product.isDeleted ? nil : .destructive) {
                Task { await model.toggleDeleted(product) }
            }
        } message: { product in
            Text(product.name)
        }
        .onChange(of: model.failure) { _, failure in
            guard let failure else { return }
            toasts.show(Messages.text(failure), .error)
            model.failure = nil
        }
    }
}

private struct ProductCard: View {
    let product: Product
    let isAdmin: Bool
    let isBusy: Bool
    let edit: () -> Void
    let toggle: () -> Void

    @State private var isExpanded = false
    @State private var viewer: ImageSet?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                Button {
                    viewer = ImageSet(links: product.imageLinks)
                } label: {
                    Thumbnail(link: product.imageLinks.first, size: 112)
                }
                .buttonStyle(.plain)
                .disabled(product.imageLinks.isEmpty)
                .accessibilityLabel(Text("Xem ảnh"))
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(product.name).textRole(.headline)
                    Text("Mã: \(product.code)").textRole(.caption)
                    Text(verbatim: "\(product.price.formatted) ₫").textRole(.label, color: Theme.Colors.primary)
                    FlowLayout(spacing: 4) {
                        ForEach(product.categories.prefix(2)) { Chip(text: $0.name) }
                        if product.categories.count > 2 {
                            Chip(text: "+\(product.categories.count - 2)")
                        }
                    }
                    if product.isDeleted {
                        Chip(text: String(localized: "Đã xóa"), tone: .danger)
                    }
                }
            }
            if isExpanded {
                LabeledLine(label: "Giá ngày lễ", value: "\(product.ceremonyPrice.formatted) ₫")
                LabeledLine(label: "Lượt bán", value: "\(product.soldCount)")
                if isAdmin {
                    LabeledLine(label: "Tạo bởi", value: product.createdBy ?? "—")
                    LabeledLine(label: "Cập nhật bởi", value: product.updatedBy ?? "—")
                }
                if !product.details.isBlank {
                    Text(product.details).textRole(.secondary)
                }
            }
            HStack {
                Button(isExpanded ? "Thu gọn" : "Chi tiết") { isExpanded.toggle() }
                    .buttonStyle(.lemir(.soft, small: true))
                Spacer()
                if isAdmin {
                    Button(action: toggle) {
                        BusyLabel(
                            title: product.isDeleted ? "Khôi phục" : "Xóa",
                            systemImage: product.isDeleted ? "arrow.uturn.backward" : "trash",
                            isBusy: isBusy
                        )
                    }
                    .buttonStyle(.lemir(.outlined, small: true))
                    .disabled(isBusy)
                }
                Button(action: edit) { Label("Sửa", systemImage: "pencil") }
                    .buttonStyle(.lemir(small: true))
            }
        }
        .card()
        .opacity(product.isDeleted ? 0.65 : 1)
        .fullScreenCover(item: $viewer) { ImageViewer(links: $0.links) }
    }
}

private struct ProductFormView: View {
    @State private var model: ProductFormModel
    private let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts

    init(model: ProductFormModel, onSaved: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onSaved = onSaved
    }

    var body: some View {
        FormScaffold(
            title: model.productID == nil ? "Sản phẩm mới" : "Chỉnh sửa sản phẩm",
            phase: model.phase,
            isDirty: model.isDirty,
            isSaving: model.isSaving,
            saveTitle: model.productID == nil ? "Tạo sản phẩm" : "Cập nhật",
            retry: { Task { await model.retryLoad() } },
            save: { Task { await model.save() } }
        ) {
            SectionCard(title: "Thông tin sản phẩm", systemImage: "leaf") {
                TextInput(title: "Tên", text: $model.draft.name, error: error(.missingName))
                if !model.code.isEmpty {
                    ReadOnlyValue(title: "Mã code", value: model.code)
                }
                MoneyInput(title: "Giá", value: $model.draft.price, error: error(.missingPrice))
                MoneyInput(
                    title: "Giá ngày lễ",
                    value: $model.draft.ceremonyPrice,
                    error: error(.missingCeremonyPrice)
                )
                categories
                TextInput(title: "Mô tả", text: $model.draft.details, isMultiline: true)
            }
            SectionCard(title: "Ảnh sản phẩm", systemImage: "photo") {
                DraftImageGrid(
                    images: model.draft.images,
                    isDisabled: model.isSaving,
                    onAdd: { model.addImages($0) },
                    onRemove: { model.removeImage($0) }
                )
                if let message = error(.missingImage) {
                    Text(message).textRole(.caption, color: Theme.Colors.error.main)
                }
                if model.skippedImages > 0 {
                    Text("Đã bỏ qua \(model.skippedImages) ảnh (quá giới hạn số lượng hoặc dung lượng)")
                        .textRole(.caption, color: Theme.Colors.warning.dark)
                }
            }
        }
        .task { await model.load() }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            toasts.show(Messages.text(message), .error)
            model.message = nil
        }
        .onChange(of: model.isSaved) { _, saved in
            guard saved else { return }
            toasts.show(String(localized: "Đã lưu sản phẩm"), .success)
            onSaved()
            dismiss()
        }
    }

    private var categories: some View {
        LabeledField(title: "Danh mục", error: error(.missingCategory)) {
            FlowLayout {
                ForEach(model.categories) { category in
                    FilterPill(title: category.name, isSelected: model.draft.categoryIDs.contains(category.id)) {
                        if model.draft.categoryIDs.remove(category.id) == nil {
                            model.draft.categoryIDs.insert(category.id)
                        }
                    }
                }
            }
        }
    }

    private func error(_ issue: ProductIssue) -> String? {
        model.issues.contains(issue) ? Messages.text(issue) : nil
    }
}
