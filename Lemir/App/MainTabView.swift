import LemirCore
import LemirFeatures
import SwiftUI

/// The tabs replace the web app's side drawer; which ones appear depends on the role.
struct MainTabView: View {
    let scope: SessionScope
    @State var selection: AppTab?

    var body: some View {
        if scope.capabilities.tabs.isEmpty {
            UnsupportedAccountView()
        } else {
            TabView(selection: Binding(
                get: { selection ?? scope.capabilities.tabs[0] },
                set: { selection = $0 }
            )) {
                ForEach(scope.capabilities.tabs, id: \.self) { tab in
                    NavigationStack {
                        content(tab)
                    }
                    .tabItem { Label(title(tab), systemImage: icon(tab)) }
                    .tag(tab)
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ tab: AppTab) -> some View {
        switch tab {
        case .dashboard:
            DashboardView(scope: scope)
        case .orders:
            if let orders = scope.orders {
                OrderListView(model: orders)
            }
        case .attendance:
            if scope.capabilities.canAdminister {
                AdminAttendanceView(scope: scope)
            } else if let attendance = scope.attendance {
                AttendanceView(model: attendance)
            }
        case .customers:
            CustomerListView(scope: scope)
        case .products:
            ProductListView(scope: scope)
        case .more:
            MoreView()
        }
    }

    private func title(_ tab: AppTab) -> LocalizedStringKey {
        switch tab {
        case .dashboard: "Trang Chủ"
        case .orders: "Đơn Hàng"
        case .attendance: "Chấm công"
        case .customers: "Khách hàng"
        case .products: "Sản phẩm"
        case .more: "Thêm"
        }
    }

    private func icon(_ tab: AppTab) -> String {
        switch tab {
        case .dashboard: "chart.bar"
        case .orders: "cart"
        case .attendance: "calendar.badge.clock"
        case .customers: "person.2"
        case .products: "leaf"
        case .more: "ellipsis.circle"
        }
    }
}

private struct UnsupportedAccountView: View {
    @Environment(SessionScope.self) private var scope

    var body: some View {
        EmptyStateView(
            title: "Tài khoản chưa được hỗ trợ",
            message: "Vai trò của tài khoản này không dùng được trên ứng dụng.",
            systemImage: "person.crop.circle.badge.exclamationmark",
            actionTitle: "Đăng xuất"
        ) {
            Task { await scope.container.session.signOut() }
        }
        .frame(maxHeight: .infinity)
        .screenBackground()
    }
}
