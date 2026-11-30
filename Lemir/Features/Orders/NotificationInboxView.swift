import LemirCore
import SwiftUI

struct NotificationBell: View {
    let unread: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "bell")
                .overlay(alignment: .topTrailing) {
                    if unread > 0 {
                        Text(unread > 99 ? "99+" : "\(unread)")
                            .font(.inter(10, .bold, relativeTo: .caption2))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .background(Theme.Colors.error.main, in: Capsule())
                            .fixedSize()
                            .offset(x: 10, y: -8)
                    }
                }
        }
        .accessibilityLabel(Text("Thông báo, \(unread) chưa đọc"))
    }
}

/// Order events received during this session, kept for 24 hours.
struct NotificationInboxView: View {
    @Environment(SessionScope.self) private var scope
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if scope.hub.inbox.items.isEmpty {
                    EmptyStateView(title: "Chưa có thông báo", systemImage: "bell.slash")
                        .frame(maxHeight: .infinity)
                } else {
                    List(scope.hub.inbox.items) { item in
                        Button {
                            scope.hub.markRead(item.id)
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                                Text(Messages.title(item.type))
                                    .textRole(item.isRead ? .secondary : .label, color: Theme.Colors.text)
                                Text(verbatim: "\(Messages.body(item)) · \(time(item.receivedAt))")
                                    .textRole(.caption)
                            }
                        }
                        .listRowBackground(item.isRead ? Theme.Colors.paper : Theme.Colors.surface)
                    }
                    .listStyle(.plain)
                }
            }
            .screenBackground()
            .navigationTitle("Thông báo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Đã đọc tất cả") { scope.hub.markAllRead() }
                    Button("Xóa") { scope.hub.clearInbox() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func time(_ date: Date) -> String {
        "\(DateCoding.displayTime(date)) \(DateCoding.dayMonth(VNTime.day(of: date)))"
    }
}
