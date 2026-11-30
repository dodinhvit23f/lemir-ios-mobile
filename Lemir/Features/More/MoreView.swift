import LemirCore
import SwiftUI

/// What does not fit in the tab bar.
struct MoreView: View {
    @Environment(SessionScope.self) private var scope
    @State private var isConfirmingSignOut = false
    @State private var isShowingInbox = false
    @State private var isSigningOut = false

    var body: some View {
        List {
            Section {
                HStack(spacing: Theme.Spacing.sm) {
                    Image("Logo").resizable().scaledToFit().frame(width: 44, height: 44)
                    VStack(alignment: .leading) {
                        Text(scope.identity.username).textRole(.headline)
                        Text(roles).textRole(.caption)
                    }
                }
            }
            if scope.capabilities.orderScope != nil {
                Section {
                    Button {
                        isShowingInbox = true
                    } label: {
                        Label("Thông báo", systemImage: "bell")
                    }
                    .badge(scope.hub.inbox.unreadCount)
                    // The admin dashboard has its own tab.
                    if scope.capabilities.orderScope != .admin {
                        NavigationLink {
                            PersonalDashboardView(scope: scope)
                        } label: {
                            Label("Tổng quan", systemImage: "chart.bar")
                        }
                    }
                }
            }
            if scope.capabilities.canAdminister {
                Section("Quản lý") {
                    NavigationLink {
                        CustomerListView(scope: scope)
                    } label: {
                        Label("Khách hàng", systemImage: "person.2")
                    }
                    NavigationLink {
                        ProductListView(scope: scope)
                    } label: {
                        Label("Sản phẩm", systemImage: "leaf")
                    }
                    NavigationLink {
                        CategoryListView(scope: scope)
                    } label: {
                        Label("Danh mục", systemImage: "tag")
                    }
                    NavigationLink {
                        StaffListView(scope: scope)
                    } label: {
                        Label("Nhân viên", systemImage: "person.badge.key")
                    }
                    NavigationLink {
                        JournalView(scope: scope)
                    } label: {
                        Label("Nhật ký", systemImage: "clock.arrow.circlepath")
                    }
                }
            }
            Section {
                Button(role: .destructive) {
                    isConfirmingSignOut = true
                } label: {
                    Label("Đăng xuất", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .disabled(isSigningOut)
            } footer: {
                Text(verbatim: "Lemir \(version)")
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Thêm")
        .sheet(isPresented: $isShowingInbox) {
            NotificationInboxView()
        }
        .confirmationDialog("Đăng xuất?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("Đăng xuất", role: .destructive) {
                isSigningOut = true
                Task { await scope.container.session.signOut() }
            }
        }
    }

    private var roles: String {
        scope.identity.roles.map(Messages.title).sorted().joined(separator: ", ")
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
