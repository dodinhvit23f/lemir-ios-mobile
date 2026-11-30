import LemirCore
import LemirFeatures
import SwiftUI

/// Sets a new password, confirmed with the authenticator code.
struct ForgotPasswordView: View {
    @State private var model: ForgotPasswordModel
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    init(auth: any AuthRepository) {
        _model = State(initialValue: ForgotPasswordModel(auth: auth))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    switch model.step {
                    case .form: form
                    case .code: codeStep
                    case .done: done
                    }
                    if let message {
                        Text(message).textRole(.secondary, color: Theme.Colors.error.main)
                    }
                }
                .padding(Theme.Spacing.lg)
            }
            .screenBackground()
            .navigationTitle("Đổi Mật Khẩu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .onChange(of: model.issue) { _, issue in
            message = issue.map { Messages.text($0) }
        }
    }

    private var form: some View {
        VStack(spacing: Theme.Spacing.md) {
            TextInput(title: "Tên đăng nhập", text: $model.username, contentType: .username, capitalization: .never)
            PasswordInput(title: "Mật khẩu mới", text: $model.password, contentType: .newPassword)
            PasswordInput(title: "Xác nhận mật khẩu", text: $model.confirmation, contentType: .newPassword)
            Text("8–16 ký tự, bắt đầu bằng chữ hoa, có chữ thường, chữ số và ký tự đặc biệt.")
                .textRole(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Đổi Mật Khẩu") { model.submitForm() }
                .buttonStyle(.lemir(fill: true))
        }
    }

    private var codeStep: some View {
        VStack(spacing: Theme.Spacing.md) {
            Text("Xác nhận OTP").textRole(.title)
            Text("Mã OTP Tại Google Authenticator").textRole(.secondary)
            OneTimeCodeField(code: $model.code)
            Button {
                Task { await model.submitCode() }
            } label: {
                BusyLabel(title: "Xác Thực", isBusy: model.isWorking)
            }
            .buttonStyle(.lemir(fill: true))
            .disabled(model.isWorking || !OneTimeCode.isComplete(model.code))
            Button("Quay lại") { model.backToForm() }
        }
    }

    private var done: some View {
        EmptyStateView(
            title: "Đã đổi mật khẩu",
            message: "Hãy đăng nhập bằng mật khẩu mới.",
            systemImage: "checkmark.seal",
            actionTitle: "Đăng nhập"
        ) {
            dismiss()
        }
    }
}
