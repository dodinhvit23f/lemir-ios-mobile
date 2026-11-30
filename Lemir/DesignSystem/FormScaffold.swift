import LemirFeatures
import SwiftUI

/// The shared frame of full-screen edit forms: load states, a pinned save button
/// and a warning before unsaved changes are lost.
struct FormScaffold<Content: View>: View {
    let title: LocalizedStringKey
    let phase: LoadPhase
    let isDirty: Bool
    let isSaving: Bool
    let saveTitle: LocalizedStringKey
    let retry: () -> Void
    let save: () -> Void
    @ViewBuilder var content: Content

    @Environment(\.dismiss) var dismiss
    @State var isConfirmingDiscard = false

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .idle, .loading:
                    LoadingView()
                case let .failed(error):
                    ErrorStateView(error: error, retry: retry)
                case .loaded:
                    ScrollView {
                        VStack(spacing: Theme.Spacing.md) {
                            content
                        }
                        .padding(Theme.Spacing.md)
                        .disabled(isSaving)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .safeAreaInset(edge: .bottom) {
                        Button(action: save) {
                            BusyLabel(title: saveTitle, isBusy: isSaving)
                        }
                        .buttonStyle(.lemir(fill: true))
                        .disabled(isSaving)
                        .padding(Theme.Spacing.md)
                        .background(.thinMaterial)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .screenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Trở về") {
                        if isDirty {
                            isConfirmingDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
        .interactiveDismissDisabled(isDirty || isSaving)
        .toastOverlay()
        .confirmationDialog("Rời khỏi trang?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
            Button("Rời đi", role: .destructive) { dismiss() }
            Button("Ở lại", role: .cancel) {}
        } message: {
            Text("Các thay đổi chưa lưu sẽ bị mất.")
        }
    }
}
