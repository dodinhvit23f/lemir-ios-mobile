import LemirCore
import LemirFeatures
import SwiftUI

private struct CustomerRoute: Identifiable {
    /// Nil creates a new customer.
    let customerID: Int?
    var id: Int { customerID ?? 0 }
}

struct CustomerListView: View {
    private static let pageSize = 30

    @State private var list: PagedListModel<String, Customer>
    @State private var search = ""
    @State private var viewing: Customer?
    @State private var editing: CustomerRoute?
    private let repository: any CustomerRepository

    init(scope: SessionScope) {
        let repository = scope.container.customers
        self.repository = repository
        _list = State(initialValue: PagedListModel(query: "") { search, page in
            try await repository.list(search: search, page: page, size: Self.pageSize)
        })
    }

    var body: some View {
        PagedContent(model: list, emptyTitle: "Không tìm thấy khách hàng nào.", emptyImage: "person") {
            EmptyView()
        } row: { customer in
            CustomerCard(
                customer: customer,
                view: { viewing = customer },
                edit: { editing = CustomerRoute(customerID: customer.id) }
            )
        }
        .navigationTitle("Khách hàng")
        .searchable(text: $search, prompt: "Tìm theo tên, số điện thoại hoặc ID")
        .onSubmit(of: .search) { Task { await list.apply(search) } }
        .onChange(of: search) { _, value in
            if value.isEmpty, !list.query.isEmpty { Task { await list.apply("") } }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = CustomerRoute(customerID: nil)
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .accessibilityLabel(Text("Thêm khách hàng"))
            }
        }
        .sheet(item: $viewing) { customer in
            CustomerDetailView(customer: customer) {
                viewing = nil
                editing = CustomerRoute(customerID: customer.id)
            }
        }
        .fullScreenCover(item: $editing) { route in
            CustomerFormView(customerID: route.customerID, repository: repository) {
                Task { await list.refresh() }
            }
        }
    }
}

private struct InitialAvatar: View {
    let name: String

    var body: some View {
        Text(String(name.trimmed.prefix(1)).uppercased())
            .font(.inter(18, .semibold, relativeTo: .title3))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Theme.Colors.primary, in: Circle())
            .accessibilityHidden(true)
    }
}

private struct CustomerCard: View {
    let customer: Customer
    let view: () -> Void
    let edit: () -> Void

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                InitialAvatar(name: customer.name)
                VStack(alignment: .leading) {
                    Text(customer.name).textRole(.headline)
                    Text(verbatim: "ID: \(customer.id)").textRole(.caption)
                }
                Spacer()
                Button(action: view) { Image(systemName: "eye") }
                    .accessibilityLabel(Text("Xem chi tiết"))
                Button(action: edit) { Image(systemName: "pencil") }
                    .accessibilityLabel(Text("Chỉnh sửa"))
                Button {
                    isExpanded.toggle()
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                }
                .accessibilityLabel(isExpanded ? Text("Thu gọn") : Text("Chi tiết"))
            }
            .font(.title3)
            if isExpanded {
                Divider()
                ForEach(customer.phones, id: \.self) { phone in
                    Label(phone, systemImage: "phone").textRole(.secondary)
                }
                FlowLayout {
                    ForEach(customer.social.keys.map(\.rawValue).sorted(), id: \.self) { key in
                        Chip(text: Messages.title(CustomerSource(rawValue: key)), tone: .debt)
                    }
                    if !customer.specialDays.isEmpty {
                        Chip(text: String(localized: "\(customer.specialDays.count) sự kiện"), tone: .warning)
                    }
                }
            }
        }
        .card()
    }
}

private struct CustomerDetailView: View {
    let customer: Customer
    let edit: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    VStack(spacing: Theme.Spacing.xs) {
                        InitialAvatar(name: customer.name)
                        Text(customer.name).textRole(.title)
                        Text("Mã khách hàng: #\(customer.id)").textRole(.caption)
                    }
                    SectionCard(title: "Liên hệ", systemImage: "phone") {
                        ForEach(customer.phones, id: \.self) { phone in
                            Button {
                                let digits = phone.filter { $0.isNumber || $0 == "+" }
                                if let url = URL(string: "tel:\(digits)") { openURL(url) }
                            } label: {
                                Label(phone, systemImage: "phone.arrow.up.right")
                            }
                        }
                        LabeledLine(label: "Giới tính", value: customer.gender.map(Messages.title) ?? "—")
                        LabeledLine(label: "Chi tiêu", value: customer.moneySpent.formatted)
                        if customer.debt.isPositive {
                            LabeledLine(label: "Công nợ", value: customer.debt.formatted)
                        }
                    }
                    if !customer.social.isEmpty {
                        SectionCard(title: "Mạng xã hội", systemImage: "link") {
                            ForEach(customer.social.keys.map(\.rawValue).sorted(), id: \.self) { key in
                                let source = CustomerSource(rawValue: key)
                                let value = customer.social[source] ?? ""
                                if let url = SocialLink.url(from: value) {
                                    Button(Messages.title(source)) { openURL(url) }
                                        .buttonStyle(.lemir(.outlined, small: true))
                                } else {
                                    LabeledLine(label: LocalizedStringKey(Messages.title(source)), value: value)
                                }
                            }
                        }
                    }
                    if !customer.specialDays.isEmpty {
                        SectionCard(title: "Ngày đặc biệt", systemImage: "gift") {
                            ForEach(customer.specialDays) { day in
                                Text(verbatim: "\(day.title) — \(day.day.map(DateCoding.daySlash) ?? "—")")
                                    .textRole(.secondary)
                            }
                        }
                    }
                }
                .padding(Theme.Spacing.md)
            }
            .screenBackground()
            .safeAreaInset(edge: .bottom) {
                Button("Cập nhật thông tin", action: edit)
                    .buttonStyle(.lemir(fill: true))
                    .padding(Theme.Spacing.md)
                    .background(.thinMaterial)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

private struct CustomerFormView: View {
    @State private var model: CustomerFormModel
    private let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts
    @State private var isConfirmingDiscard = false

    init(customerID: Int?, repository: any CustomerRepository, onSaved: @escaping () -> Void) {
        _model = State(initialValue: CustomerFormModel(customerID: customerID, repository: repository))
        self.onSaved = onSaved
    }

    var body: some View {
        FormScaffold(
            title: model.customerID == nil ? "Khách hàng mới" : "Cập nhật khách hàng",
            phase: model.phase,
            isDirty: model.isDirty,
            isSaving: model.isSaving,
            saveTitle: model.customerID == nil ? "Lưu khách hàng" : "Cập nhật thông tin",
            retry: { Task { await model.retryLoad() } },
            save: { Task { await model.save() } }
        ) {
            basics
            phones
            social
            specialDays
        }
        .task { await model.load() }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            toasts.show(Messages.text(message), .error)
            model.message = nil
        }
        .onChange(of: model.isSaved) { _, saved in
            guard saved else { return }
            toasts.show(String(localized: "Đã lưu khách hàng"), .success)
            onSaved()
            dismiss()
        }
    }

    private func error(_ issue: CustomerIssue) -> String? {
        model.issues.contains(issue) ? Messages.text(issue) : nil
    }

    private var basics: some View {
        SectionCard(title: "Thông tin cơ bản", systemImage: "person") {
            TextInput(title: "Họ và tên", text: $model.customer.name, capitalization: .words, error: error(.missingName))
            MenuField(
                title: "Giới tính",
                selection: $model.customer.gender,
                options: [nil] + Gender.customerChoices.map(Optional.some),
                label: { (gender: Gender?) -> String in gender.map(Messages.title) ?? "—" },
                error: error(.missingGender)
            )
        }
    }

    private var phones: some View {
        SectionCard(title: "Số điện thoại", systemImage: "phone") {
            ForEach(model.customer.phones.indices, id: \.self) { index in
                HStack(alignment: .bottom) {
                    TextInput(title: "SĐT \(index + 1)", text: phoneBinding(index), keyboard: .phonePad)
                    Button(role: .destructive) {
                        model.customer.phones.remove(at: index)
                    } label: {
                        Image(systemName: "trash").frame(height: 44)
                    }
                    .disabled(model.customer.phones.count <= 1)
                    .accessibilityLabel(Text("Xóa số điện thoại"))
                }
            }
            if let message = error(.missingPhone) {
                Text(message).textRole(.caption, color: Theme.Colors.error.main)
            }
            Button("Thêm SĐT") { model.customer.phones.append("") }
                .buttonStyle(.lemir(.outlined, small: true))
        }
    }

    /// Safe while a row is being removed.
    private func phoneBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { model.customer.phones.indices.contains(index) ? model.customer.phones[index] : "" },
            set: { if model.customer.phones.indices.contains(index) { model.customer.phones[index] = $0 } }
        )
    }

    private var social: some View {
        SectionCard(title: "Mạng xã hội", systemImage: "link") {
            ForEach(Customer.socialNetworks, id: \.self) { network in
                TextInput(
                    title: LocalizedStringKey(network == .email ? "Email" : Messages.title(network)),
                    text: Binding(
                        get: { model.customer.social[network] ?? "" },
                        set: { model.customer.social[network] = $0.isEmpty ? nil : $0 }
                    ),
                    keyboard: network == .email ? .emailAddress : .default,
                    capitalization: .never
                )
            }
        }
    }

    private var specialDays: some View {
        SectionCard(title: "Ngày đặc biệt", systemImage: "gift") {
            if model.customer.specialDays.isEmpty {
                Text("Chưa có ngày đặc biệt nào.").textRole(.secondary)
            }
            ForEach($model.customer.specialDays) { $day in
                VStack(spacing: Theme.Spacing.xs) {
                    OptionalDayPicker(title: "Ngày", day: $day.day)
                    HStack(alignment: .bottom) {
                        TextInput(title: "Nội dung", text: $day.title)
                        Button(role: .destructive) {
                            let id = day.id
                            model.customer.specialDays.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash").frame(height: 44)
                        }
                        .accessibilityLabel(Text("Xóa ngày đặc biệt"))
                    }
                }
            }
            if let message = error(.incompleteSpecialDay) {
                Text(message).textRole(.caption, color: Theme.Colors.error.main)
            }
            Button("Thêm ngày") { model.customer.specialDays.append(SpecialDay()) }
                .buttonStyle(.lemir(.outlined, small: true))
        }
    }
}
