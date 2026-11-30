import LemirCore
import LemirFeatures
import SwiftUI
import UIKit

struct SignInView: View {
    @State private var model: SignInModel
    @State private var isResettingPassword = false
    @Environment(ToastCenter.self) private var toasts

    private let auth: any AuthRepository

    init(auth: any AuthRepository, onSignedIn: @escaping (SessionIdentity) -> Void) {
        self.auth = auth
        _model = State(initialValue: SignInModel(auth: auth, onSignedIn: onSignedIn))
    }

    var body: some View {
        AuthCard {
            switch model.step {
            case .credentials:
                credentials
            case let .enrollment(uri):
                enrollment(uri)
            case .code:
                codeEntry
            }
        }
        .onChange(of: model.issue) { _, issue in
            guard let issue else { return }
            toasts.show(Messages.text(issue), .error)
            model.issue = nil
        }
        .sheet(isPresented: $isResettingPassword) {
            ForgotPasswordView(auth: auth)
        }
    }

    private var credentials: some View {
        VStack(spacing: Theme.Spacing.md) {
            Text("Đăng nhập tài khoản của bạn").textRole(.title).multilineTextAlignment(.center)
            if model.didEnroll {
                Text("Đã bật xác thực. Vui lòng đăng nhập lại.")
                    .textRole(.secondary, color: Theme.Colors.success.dark)
                    .multilineTextAlignment(.center)
            }
            TextInput(
                title: "Tên đăng nhập",
                text: $model.username,
                contentType: .username,
                capitalization: .never
            )
            PasswordInput(title: "Mật khẩu", text: $model.password)
                .onSubmit { submitCredentials() }
            Button(action: submitCredentials) {
                BusyLabel(title: "Đăng nhập", isBusy: model.isWorking)
            }
            .buttonStyle(.lemir(fill: true))
            .disabled(model.isWorking)
            Button("Quên mật khẩu?") { isResettingPassword = true }
                .font(TextRole.button.font)
        }
    }

    private func enrollment(_ uri: String) -> some View {
        VStack(spacing: Theme.Spacing.md) {
            Text("Quét mã QR").textRole(.title)
            QRCodeBox(text: uri)
            Text("Quét mã QR bằng ứng dụng xác thực của bạn")
                .textRole(.caption)
                .italic()
                .multilineTextAlignment(.center)
            // The authenticator is usually on this same phone, which cannot scan itself.
            if let url = URL(string: uri) {
                Link(destination: url) {
                    Label("Mở trong ứng dụng xác thực", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.lemir(.outlined, small: true))
            }
            if let secret = secret(in: uri) {
                Button {
                    UIPasteboard.general.setItems(
                        [[UIPasteboard.typeAutomatic: secret]],
                        options: [.expirationDate: Date().addingTimeInterval(120), .localOnly: true]
                    )
                    toasts.show(String(localized: "Đã sao chép mã bí mật"), .success)
                } label: {
                    Label("Sao chép mã bí mật", systemImage: "doc.on.doc")
                }
                .buttonStyle(.lemir(.soft, small: true))
            }
            codeForm
        }
    }

    private var codeEntry: some View {
        VStack(spacing: Theme.Spacing.md) {
            Text("Xác Thực").textRole(.title)
            Text("Mã OTP Tại Google Authenticator").textRole(.secondary)
            codeForm
        }
    }

    private var codeForm: some View {
        VStack(spacing: Theme.Spacing.md) {
            OneTimeCodeField(code: $model.code)
            Button {
                Task { await model.submitCode() }
            } label: {
                BusyLabel(title: "Xác Thực", systemImage: "checkmark.circle", isBusy: model.isWorking)
            }
            .buttonStyle(.lemir(fill: true))
            .disabled(model.isWorking || !OneTimeCode.isComplete(model.code))
            Button("Quay về đăng nhập") { model.back() }
                .font(TextRole.button.font)
        }
    }

    private func submitCredentials() {
        Task { await model.submitCredentials() }
    }

    private func secret(in uri: String) -> String? {
        URLComponents(string: uri)?.queryItems?.first { $0.name == "secret" }?.value
    }
}

/// The centred white card on the brand background.
struct AuthCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    VStack(spacing: Theme.Spacing.lg) {
                        Image("Logo").resizable().scaledToFit().frame(width: 56, height: 56)
                        content
                    }
                    .padding(Theme.Spacing.lg)
                    .frame(maxWidth: 420)
                    .background(Theme.Colors.paper, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                    Text(verbatim: "Lemir De Fleur").textRole(.caption, color: .white)
                }
                .padding(Theme.Spacing.md)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.Colors.secondary.ignoresSafeArea())
    }
}

/// Six boxes backed by one hidden field, so paste and code autofill work.
struct OneTimeCodeField: View {
    @Binding var code: String
    @FocusState var isFocused: Bool

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($isFocused)
                .opacity(0.02)
                .accessibilityLabel(Text("Mã OTP"))
            HStack(spacing: 6) {
                ForEach(0..<OneTimeCode.length, id: \.self) { index in
                    let digits = Array(code)
                    Text(index < digits.count ? String(digits[index]) : " ")
                        .font(.inter(20, .semibold, relativeTo: .title3))
                        .foregroundStyle(Theme.Colors.text)
                        .frame(width: 40, height: 46)
                        .background(Theme.Colors.paper, in: RoundedRectangle(cornerRadius: Theme.Radius.input))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.input).stroke(
                                isFocused && index == digits.count ? Theme.Colors.primary : Theme.Colors.divider,
                                lineWidth: isFocused && index == digits.count ? 2 : 1.5
                            )
                        )
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
            .accessibilityHidden(true)
        }
        .frame(height: 46)
        .onAppear { isFocused = true }
    }
}
