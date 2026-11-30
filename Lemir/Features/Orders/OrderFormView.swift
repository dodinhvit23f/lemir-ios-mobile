import LemirCore
import LemirFeatures
import SwiftUI

/// Create, clone and edit. There is no separate read-only detail screen.
struct OrderFormView: View {
    @State private var model: OrderFormModel
    private let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @State private var isConfirmingSave = false
    @State private var isConfirmingDiscard = false

    init(model: OrderFormModel, onSaved: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.loadPhase {
                case .idle, .loading:
                    LoadingView()
                case let .failed(error):
                    ErrorStateView(error: error) { Task { await model.retryLoad() } }
                case .loaded:
                    form
                }
            }
            .screenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Trở về") {
                        if model.isDirty {
                            isConfirmingDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(model.isSubmitting)
                }
            }
        }
        .interactiveDismissDisabled(model.isDirty || model.isSubmitting)
        .overlay { progress }
        .toastOverlay()
        .task { await model.load() }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            let (text, kind) = Messages.toast(message)
            toasts.show(text, kind)
            model.message = nil
        }
        .confirmationDialog("Rời khỏi trang?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button("Rời đi", role: .destructive) { dismiss() }
            Button("Ở lại", role: .cancel) {}
        } message: {
            Text("Các thay đổi chưa lưu sẽ bị mất.")
        }
        .alert(model.draft.isUpdate ? "Sửa đơn hàng này?" : "Tạo đơn hàng này?", isPresented: $isConfirmingSave) {
            Button("Đồng ý") { save() }
            Button("Hủy", role: .cancel) {}
        }
    }

    private var title: String {
        switch model.mode {
        case .create, .clone: String(localized: "Tạo đơn")
        case let .edit(code): code
        }
    }

    private func save() {
        Task {
            if await model.submit() {
                toasts.show(
                    model.draft.isUpdate
                        ? String(localized: "Cập nhật đơn hàng thành công")
                        : String(localized: "Tạo đơn hàng thành công"),
                    .success
                )
                onSaved()
                dismiss()
            }
        }
    }

    // MARK: Sections

    private var form: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                if case let .clone(code) = model.mode {
                    Chip(text: String(localized: "Nhân bản từ đơn \(code)"), tone: .debt, systemImage: "info.circle")
                }
                customerSection
                deliverySection
                SectionCard(title: "Hình ảnh mẫu", systemImage: "photo") {
                    DraftImageGrid(
                        images: model.draft.images,
                        isDisabled: model.isSubmitting,
                        onAdd: { model.addImages($0) },
                        onRemove: { model.removeImage($0) }
                    )
                }
                descriptionSection
                OrderPaymentSection(draft: $model.draft)
                if model.scope == .admin { staffSection }
                actions
            }
            .padding(Theme.Spacing.md)
            .disabled(model.isSubmitting)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var customerSection: some View {
        SectionCard(title: "Thông tin đặt hàng", systemImage: "person") {
            TextInput(title: "Tên người đặt", text: $model.draft.customerName, contentType: .name, capitalization: .words)
            CustomerSuggestions(lookup: model.lookup) { customer, phone in
                model.pick(customer, phone: phone)
            }
            TextInput(
                title: "SĐT người đặt",
                text: $model.draft.customerPhone,
                keyboard: .phonePad,
                onEditingEnded: { Task { await model.phoneEditingEnded() } }
            )
            TextInput(title: "Địa chỉ giao", text: $model.draft.deliveryAddress, isMultiline: true)
            TextInput(title: "Link mạng xã hội", text: $model.draft.socialLink, keyboard: .URL, capitalization: .never)
            TextInput(title: "Tên người nhận", text: $model.draft.receiverName, capitalization: .words)
            TextInput(title: "SĐT người nhận", text: $model.draft.receiverPhone, keyboard: .phonePad)
            MenuField(
                title: "Nguồn khách hàng",
                selection: $model.draft.source,
                // A source set by another channel stays selectable.
                options: CustomerSource.selectable.contains(model.draft.source)
                    ? CustomerSource.selectable
                    : CustomerSource.selectable + [model.draft.source],
                label: { Messages.title($0) }
            )
        }
        // Typing cancels the previous lookup.
        .task(id: model.draft.customerName) {
            guard model.loadPhase == .loaded else { return }
            await model.lookup.nameChanged(model.draft.customerName)
        }
    }

    private var deliverySection: some View {
        SectionCard(title: "Thời gian giao hàng", systemImage: "clock") {
            DatePicker("Sớm nhất", selection: $model.draft.deliveryStart)
                .onChange(of: model.draft.deliveryStart) { old, new in
                    // Keep the window's end from falling behind its start.
                    if model.draft.deliveryEnd < new {
                        model.draft.deliveryEnd = new.addingTimeInterval(max(0, model.draft.deliveryEnd.timeIntervalSince(old)))
                    }
                }
            DatePicker("Muộn nhất", selection: $model.draft.deliveryEnd)
            LabeledField(title: "Hoàn thành trước khi giao (phút)") {
                TextField("", value: $model.draft.prepareMinutes, format: .number)
                    .keyboardType(.numberPad)
                    .modifier(FieldChrome(isFocused: false))
            }
        }
        .font(TextRole.secondary.font)
    }

    private var descriptionSection: some View {
        SectionCard(title: "Thông tin mô tả", systemImage: "text.alignleft") {
            TextInput(title: "Mô tả", text: $model.draft.details, isMultiline: true)
            TextInput(title: "Ghi chú", text: $model.draft.remark, isMultiline: true)
            TextInput(title: "Banner", text: $model.draft.banner, isMultiline: true)
        }
    }

    private var staffSection: some View {
        SectionCard(title: "Thông tin vận hành", systemImage: "person.2") {
            PillSelector(
                title: "Nhân viên sale",
                options: model.saleChoices,
                selection: $model.draft.saleAccounts,
                allowsMultiple: model.draft.isUpdate
            )
            PillSelector(
                title: "Thợ hoa",
                options: model.floristChoices,
                selection: $model.draft.floristAccounts,
                allowsMultiple: model.draft.isUpdate
            )
        }
    }

    private var actions: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Button {
                if let issue = model.firstIssue() {
                    toasts.show(Messages.text(issue), .error)
                } else {
                    isConfirmingSave = true
                }
            } label: {
                BusyLabel(title: model.draft.isUpdate ? "Sửa Đơn" : "Tạo đơn", isBusy: model.isSubmitting)
            }
            .buttonStyle(.lemir(fill: true))
            if case .edit = model.mode {
                Button {
                    Task { await model.notifyZalo() }
                } label: {
                    BusyLabel(title: "Gửi thông báo Zalo", systemImage: "paperplane", isBusy: model.isNotifying)
                }
                .buttonStyle(.lemir(.outlined, fill: true))
                .disabled(model.isNotifying)
            }
        }
    }

    @ViewBuilder
    private var progress: some View {
        if case let .uploading(done, total) = model.submission {
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea()
                VStack(spacing: Theme.Spacing.sm) {
                    ProgressView(value: Double(done), total: Double(max(total, 1)))
                    Text("Đang tải ảnh lên \(done)/\(total)").textRole(.secondary)
                }
                .card()
                .padding(Theme.Spacing.xl)
            }
        }
    }
}

private struct CustomerSuggestions: View {
    let lookup: CustomerLookup
    let pick: (CustomerSummary, String?) -> Void

    var body: some View {
        if !lookup.suggestions.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack {
                    Text("Chọn khách hàng").textRole(.overline)
                    Spacer()
                    Button("Ẩn") { lookup.clear() }.font(TextRole.caption.font)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        ForEach(lookup.suggestions) { customer in
                            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                                Text(customer.name).textRole(.label)
                                if customer.phones.isEmpty {
                                    Button("Không có số điện thoại") { pick(customer, nil) }
                                        .font(TextRole.caption.font)
                                } else {
                                    FlowLayout {
                                        ForEach(customer.phones, id: \.self) { phone in
                                            FilterPill(title: phone, isSelected: false) { pick(customer, phone) }
                                        }
                                    }
                                }
                            }
                        }
                        if lookup.hasMore {
                            Button("Xem thêm") { Task { await lookup.loadMore() } }
                                .font(TextRole.button.font)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
            }
            .padding(Theme.Spacing.sm)
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.input))
        }
    }
}

struct OrderPaymentSection: View {
    @Binding var draft: OrderDraft

    var body: some View {
        let price = draft.price
        SectionCard(title: "Thông tin thanh toán", systemImage: "banknote") {
            Toggle(isOn: Binding(get: { draft.isTotalDriven }, set: { draft.setTotalDriven($0) })) {
                VStack(alignment: .leading) {
                    Text("Tính ngược VAT").textRole(.label)
                    Text("Nhập tổng khách trả, giá niêm yết được tính ngược.").textRole(.caption)
                }
            }
            .tint(Theme.Colors.primaryLight)

            if draft.isTotalDriven {
                MoneyInput(
                    title: "Tổng giá trị",
                    value: Binding(get: { draft.enteredTotal }, set: { draft.enterTotal($0 ?? .zero) })
                )
                ReadOnlyValue(title: "Giá niêm yết", value: price.listPrice.formatted)
            } else {
                MoneyInput(title: "Giá niêm yết", value: $draft.listPrice)
            }
            MoneyInput(title: "Chiết khấu", value: $draft.discount)
            MoneyInput(title: "Phí giao hàng", value: $draft.deliveryFee)
            MenuField(
                title: "% VAT",
                selection: $draft.vatPercent,
                options: VATOption.all.contains(draft.vatPercent) ? VATOption.all : VATOption.all + [draft.vatPercent],
                label: { $0 == 0 ? String(localized: "Không VAT") : "\($0)%" }
            )
            ReadOnlyValue(title: "Phí VAT", value: price.vatFee.formatted)
            MoneyInput(title: "Cọc", value: $draft.deposit)
            ReadOnlyValue(title: "Giá bán ra", value: price.salePrice.formatted)
            if !draft.isTotalDriven {
                ReadOnlyValue(title: "Tổng giá trị", value: price.total.formatted)
            }
            ReadOnlyValue(title: "Còn lại", value: price.remaining.formatted)
        }
    }
}
