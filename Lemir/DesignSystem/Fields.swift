import LemirCore
import SwiftUI
import UIKit

/// The bordered, white input of the web design.
struct FieldChrome: ViewModifier {
    var isFocused: Bool
    var isEnabled = true

    func body(content: Content) -> some View {
        content
            .font(TextRole.body.font)
            .foregroundStyle(isEnabled ? Theme.Colors.text : Theme.Colors.textSecondary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(
                isEnabled ? Theme.Colors.paper : Theme.Colors.surface,
                in: RoundedRectangle(cornerRadius: Theme.Radius.input)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.input)
                    .stroke(isFocused ? Theme.Colors.primary : Theme.Colors.divider, lineWidth: isFocused ? 2 : 1.5)
            )
    }
}

struct LabeledField<Content: View>: View {
    let title: LocalizedStringKey
    var error: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(title).textRole(.caption)
            content
            if let error {
                Text(error).textRole(.caption, color: Theme.Colors.error.main)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum InputCapitalization {
    case sentences, words, never

    var value: TextInputAutocapitalization {
        switch self {
        case .sentences: .sentences
        case .words: .words
        case .never: .never
        }
    }
}

struct TextInput: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType?
    var capitalization: InputCapitalization = .sentences
    var isMultiline = false
    var error: String?
    var onEditingEnded: (() -> Void)?

    @FocusState var isFocused: Bool
    @Environment(\.isEnabled) var isEnabled

    var body: some View {
        LabeledField(title: title, error: error) {
            TextField("", text: $text, axis: isMultiline ? .vertical : .horizontal)
                .lineLimit(isMultiline ? 2...6 : 1...1)
                .keyboardType(keyboard)
                .textContentType(contentType)
                .textInputAutocapitalization(capitalization.value)
                .autocorrectionDisabled(capitalization == .never)
                .focused($isFocused)
                .padding(.vertical, isMultiline ? 8 : 0)
                .modifier(FieldChrome(isFocused: isFocused, isEnabled: isEnabled))
                .accessibilityLabel(Text(title))
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { onEditingEnded?() }
        }
    }
}

struct PasswordInput: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var contentType: UITextContentType = .password
    var error: String?

    @State var isRevealed = false
    @FocusState var isFocused: Bool

    var body: some View {
        LabeledField(title: title, error: error) {
            HStack {
                Group {
                    if isRevealed {
                        TextField("", text: $text)
                    } else {
                        SecureField("", text: $text)
                    }
                }
                .textContentType(contentType)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isFocused)
                .accessibilityLabel(Text(title))
                Button {
                    isRevealed.toggle()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .accessibilityLabel(isRevealed ? Text("Ẩn mật khẩu") : Text("Hiện mật khẩu"))
            }
            .modifier(FieldChrome(isFocused: isFocused))
        }
    }
}

/// An amount that is grouped with commas as it is typed.
struct MoneyInput: View {
    let title: LocalizedStringKey
    @Binding var value: Money?
    var error: String?

    @State var text = ""
    @FocusState var isFocused: Bool
    @Environment(\.isEnabled) var isEnabled

    var body: some View {
        LabeledField(title: title, error: error) {
            TextField("0", text: $text)
                .keyboardType(.numberPad)
                .focused($isFocused)
                .modifier(FieldChrome(isFocused: isFocused, isEnabled: isEnabled))
                .accessibilityLabel(Text(title))
        }
        .onAppear { text = value?.formatted ?? "" }
        .onChange(of: value) { _, newValue in
            // Follow outside changes without fighting the user's typing.
            if !isFocused || Money(userInput: text) != newValue {
                text = newValue?.formatted ?? ""
            }
        }
        .onChange(of: text) { _, typed in
            guard isFocused else { return }
            let parsed = Money(userInput: typed)
            if parsed != value { value = parsed }
            let grouped = parsed?.formatted ?? ""
            if grouped != typed { text = grouped }
        }
    }
}

/// A read-only figure shown in the same shape as an input.
struct ReadOnlyValue: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        LabeledField(title: title) {
            Text(value)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(FieldChrome(isFocused: false, isEnabled: false))
        }
    }
}

/// A drop-down styled like the other inputs.
struct MenuField<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String
    var error: String?

    var body: some View {
        LabeledField(title: title, error: error) {
            Menu {
                Picker(selection: $selection) {
                    ForEach(options, id: \.self) { Text(label($0)).tag($0) }
                } label: {
                    Text(title)
                }
            } label: {
                HStack {
                    Text(label(selection)).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(Theme.Colors.textHint)
                }
                .modifier(FieldChrome(isFocused: false))
            }
        }
    }
}

/// Multiple selection from a short list, as toggleable pills.
struct PillSelector: View {
    let title: LocalizedStringKey
    let options: [String]
    @Binding var selection: [String]
    /// When false, picking an option replaces the previous one.
    var allowsMultiple = true

    var body: some View {
        LabeledField(title: title) {
            // Keep values that are selected but no longer offered visible.
            let all = options + selection.filter { !options.contains($0) }
            if all.isEmpty {
                Text("Không có lựa chọn").textRole(.secondary)
            }
            FlowLayout {
                ForEach(all, id: \.self) { option in
                    FilterPill(title: option, isSelected: selection.contains(option)) {
                        toggle(option)
                    }
                }
            }
        }
    }

    private func toggle(_ option: String) {
        if let index = selection.firstIndex(of: option) {
            selection.remove(at: index)
        } else if allowsMultiple {
            selection.append(option)
        } else {
            selection = [option]
        }
    }
}

/// An optional day, with a clear button once chosen.
struct OptionalDayPicker: View {
    let title: LocalizedStringKey
    @Binding var day: LocalDay?

    var body: some View {
        HStack {
            Text(title).textRole(.secondary)
            Spacer()
            if let day {
                DatePicker(
                    "",
                    selection: Binding(get: { VNTime.date(day) }, set: { self.day = VNTime.day(of: $0) }),
                    displayedComponents: .date
                )
                .labelsHidden()
                Button {
                    self.day = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.Colors.textHint)
                }
                .accessibilityLabel(Text("Xóa ngày"))
            } else {
                Button("Chọn ngày") { day = VNTime.day(of: Date()) }
                    .buttonStyle(.lemir(.soft, small: true))
            }
        }
        .frame(minHeight: 40)
    }
}

/// Edits a wall-clock time.
struct TimeOfDayPicker: View {
    let title: LocalizedStringKey
    @Binding var time: TimeOfDay

    var body: some View {
        DatePicker(
            selection: Binding(
                get: { VNTime.date(LocalDay(year: 2000, month: 1, day: 1), time) },
                set: { time = VNTime.time(of: $0) }
            ),
            displayedComponents: .hourAndMinute
        ) {
            Text(title).textRole(.secondary)
        }
        .frame(minHeight: 40)
    }
}

extension View {
    /// Makes every date and time control inside read and write Vietnam time.
    func vietnamTime() -> some View {
        environment(\.timeZone, VNTime.timeZone)
            .environment(\.calendar, VNTime.calendar)
            .environment(\.locale, Locale(identifier: "vi_VN"))
    }
}

extension Binding where Value == LocalDay {
    var asDate: Binding<Date> {
        Binding<Date>(
            get: { VNTime.date(wrappedValue) },
            set: { wrappedValue = VNTime.day(of: $0) }
        )
    }
}
