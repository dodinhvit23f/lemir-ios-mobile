import LemirCore
import LemirFeatures
import SwiftUI

private struct StaffRoute: Identifiable {
    /// Nil creates a new employee.
    let userName: String?
    var id: String { userName ?? "" }
}

private struct ResetRoute: Identifiable {
    let kind: CredentialResetModel.Kind
    let employee: Employee
    let id = UUID()
}

struct StaffListView: View {
    @State private var model: StaffListModel
    @State private var editing: StaffRoute?
    @State private var resetting: ResetRoute?
    @Environment(ToastCenter.self) private var toasts
    private let repository: any StaffRepository

    init(scope: SessionScope) {
        repository = scope.container.staff
        _model = State(initialValue: StaffListModel(repository: scope.container.staff))
    }

    var body: some View {
        PagedContent(model: model.list, emptyTitle: "Chưa có nhân viên nào", emptyImage: "person.3") {
            Text("Quản lý tài khoản và quyền hạn nhân viên")
                .textRole(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } row: { employee in
            card(employee)
        }
        .navigationTitle("Thông tin nhân sự")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = StaffRoute(userName: nil)
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel(Text("Thêm nhân viên"))
            }
        }
        .fullScreenCover(item: $editing) { route in
            StaffFormView(userName: route.userName, repository: repository) {
                Task { await model.list.refresh() }
            }
        }
        .sheet(item: $resetting) { route in
            CredentialResetView(
                model: CredentialResetModel(kind: route.kind, employee: route.employee, repository: repository)
            ) {
                Task { await model.list.refresh() }
            }
        }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            toasts.show(Messages.text(message), .error)
            model.message = nil
        }
    }

    private func card(_ employee: Employee) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                VStack(alignment: .leading) {
                    Text(employee.fullName).textRole(.headline)
                    Text(employee.userName).font(.system(.caption, design: .monospaced))
                }
                Spacer()
                if model.busy.contains(employee.id) { ProgressView() }
                Toggle(
                    "Đang hoạt động",
                    isOn: Binding(
                        get: { employee.isActive },
                        set: { active in Task { await model.setActive(active, for: employee) } }
                    )
                )
                .labelsHidden()
                .disabled(model.busy.contains(employee.id))
            }
            Label(employee.email, systemImage: "envelope").textRole(.secondary)
            if let role = employee.role {
                Chip(text: Messages.title(role), tone: role == .florist ? .success : .debt)
            }
            Divider()
            FlowLayout {
                Button("Đặt lại MK") { resetting = ResetRoute(kind: .password, employee: employee) }
                Button("Đặt lại 2FA") { resetting = ResetRoute(kind: .authenticator, employee: employee) }
                    // The server refuses to reset an administrator's authenticator.
                    .disabled(employee.role == .admin)
                Button("Sửa") { editing = StaffRoute(userName: employee.userName) }
            }
            .buttonStyle(.lemir(.outlined, small: true))
        }
        .card()
    }
}

private struct StaffFormView: View {
    @State private var model: StaffFormModel
    @State private var isConfirming = false
    private let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts

    init(userName: String?, repository: any StaffRepository, onSaved: @escaping () -> Void) {
        _model = State(initialValue: StaffFormModel(userName: userName, repository: repository))
        self.onSaved = onSaved
    }

    var body: some View {
        FormScaffold(
            title: model.userName == nil ? "Tạo nhân viên mới" : "Cập nhật nhân viên",
            phase: model.phase,
            isDirty: model.isDirty,
            isSaving: model.isSaving,
            saveTitle: "Lưu",
            retry: { Task { await model.retryLoad() } },
            save: { if model.validate() { isConfirming = true } }
        ) {
            personal
            account
        }
        .task { await model.load() }
        .alert("Lưu thông tin nhân viên?", isPresented: $isConfirming) {
            Button("Đồng ý") { Task { await model.save() } }
            Button("Hủy", role: .cancel) {}
        }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            toasts.show(Messages.text(message), .error)
            model.message = nil
        }
        .onChange(of: model.isSaved) { _, saved in
            guard saved else { return }
            toasts.show(String(localized: "Đã lưu nhân viên"), .success)
            onSaved()
            dismiss()
        }
    }

    private func error(_ issue: EmployeeIssue) -> String? {
        model.issues.contains(issue) ? Messages.text(issue) : nil
    }

    private var passwordError: String? {
        model.issues.lazy.compactMap { issue -> String? in
            if case let .password(problem) = issue { Messages.text(problem) } else { nil }
        }.first
    }

    private var personal: some View {
        SectionCard(title: "Thông tin cá nhân", systemImage: "person") {
            TextInput(
                title: "Họ và tên", text: $model.draft.fullName,
                capitalization: .words, error: error(.missingFullName)
            )
            TextInput(title: "Số điện thoại", text: $model.draft.phone, keyboard: .phonePad)
            TextInput(title: "Địa chỉ", text: $model.draft.address)
            TextInput(
                title: "Email", text: $model.draft.email, keyboard: .emailAddress, capitalization: .never,
                error: error(.missingEmail) ?? error(.invalidEmail)
            )
            MenuField(
                title: "Giới tính",
                selection: $model.draft.gender,
                options: Gender.allCases,
                label: { Messages.title($0) }
            )
            LabeledField(title: "Chi nhánh", error: error(.missingFacility)) {
                FlowLayout {
                    ForEach(model.facilities) { facility in
                        FilterPill(title: facility.name, isSelected: model.draft.facilityIDs.contains(facility.id)) {
                            if model.draft.facilityIDs.remove(facility.id) == nil {
                                model.draft.facilityIDs.insert(facility.id)
                            }
                        }
                    }
                }
            }
            OptionalDayPicker(title: "Ngày sinh", day: $model.draft.birthDate)
        }
    }

    private var account: some View {
        SectionCard(title: "Tài khoản", systemImage: "key") {
            if model.draft.isNew {
                TextInput(
                    title: "Tên tài khoản", text: $model.draft.userName,
                    capitalization: .never, error: error(.missingUserName)
                )
                PasswordInput(
                    title: "Mật khẩu mặc định", text: $model.draft.password,
                    contentType: .newPassword, error: passwordError
                )
            } else {
                ReadOnlyValue(title: "Tên tài khoản", value: model.draft.userName)
            }
            MenuField(
                title: "Vai trò",
                selection: $model.draft.role,
                options: EmployeeDraft.roleChoices.contains(model.draft.role)
                    ? EmployeeDraft.roleChoices
                    : EmployeeDraft.roleChoices + [model.draft.role],
                label: { Messages.title($0) }
            )
        }
    }
}

private struct CredentialResetView: View {
    @State private var model: CredentialResetModel
    private let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    init(model: CredentialResetModel, onDone: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onDone = onDone
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    Text(verbatim: "\(model.employee.fullName) (\(model.employee.userName))").textRole(.headline)
                    switch model.step {
                    case .password:
                        PasswordInput(title: "Mật khẩu mới", text: $model.password, contentType: .newPassword)
                        PasswordInput(title: "Xác nhận mật khẩu", text: $model.confirmation, contentType: .newPassword)
                        Button("Tiếp tục") { model.continueToCode() }
                            .buttonStyle(.lemir(fill: true))
                    case .code:
                        Text("Nhập mã OTP của chính bạn (quản trị viên) để xác nhận.")
                            .textRole(.secondary)
                            .multilineTextAlignment(.center)
                        OneTimeCodeField(code: $model.code)
                        Button {
                            Task { await model.confirm() }
                        } label: {
                            BusyLabel(title: "Xác nhận", isBusy: model.isWorking)
                        }
                        .buttonStyle(.lemir(model.kind == .authenticator ? .destructive : .primary, fill: true))
                        .disabled(model.isWorking || !OneTimeCode.isComplete(model.code))
                    case .done:
                        EmptyStateView(
                            title: model.kind == .password ? "Đã đặt lại mật khẩu" : "Đã đặt lại 2FA",
                            systemImage: "checkmark.seal",
                            actionTitle: "Đóng"
                        ) {
                            onDone()
                            dismiss()
                        }
                    }
                    if let issue = model.issue {
                        Text(Messages.text(issue)).textRole(.secondary, color: Theme.Colors.error.main)
                    }
                }
                .padding(Theme.Spacing.lg)
            }
            .screenBackground()
            .navigationTitle(model.kind == .password ? "Đặt lại mật khẩu" : "Đặt lại 2FA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }.disabled(model.isWorking)
                }
            }
        }
        .interactiveDismissDisabled(model.isWorking)
    }
}
