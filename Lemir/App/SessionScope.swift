import LemirCore
import LemirFeatures
import Observation

/// Everything that lives exactly as long as one signed-in user. Signing out
/// releases it, so no state can leak into the next session.
@MainActor @Observable
final class SessionScope {
    let container: AppContainer
    let identity: SessionIdentity
    let capabilities: RoleCapabilities
    let toasts = ToastCenter()
    let hub: OrderLiveHub
    let printed: PrintedOrders
    /// Nil when the account has no order list.
    let orders: OrderListModel?
    /// Nil for accounts that do not record their own attendance.
    let attendance: AttendanceModel?

    init(container: AppContainer, identity: SessionIdentity) {
        self.container = container
        self.identity = identity
        capabilities = identity.capabilities
        let hub = OrderLiveHub(source: container.makeEventSource())
        self.hub = hub
        printed = PrintedOrders(store: container.keyValues)
        orders = capabilities.orderScope.map { scope in
            OrderListModel(scope: scope, username: identity.username, repository: container.orders, hub: hub)
        }
        attendance = capabilities.canSelfAttend
            ? AttendanceModel(
                repository: container.attendance,
                location: container.location,
                overtimeService: OvertimeService(
                    repository: container.attendance,
                    store: container.keyValues,
                    account: identity.username
                )
            )
            : nil
    }

    func makeOrderForm(_ mode: OrderFormMode) -> OrderFormModel {
        OrderFormModel(
            mode: mode,
            scope: capabilities.orderScope ?? .sale,
            username: identity.username,
            repository: container.orders,
            uploader: container.uploader,
            staff: container.staffDirectory,
            customers: container.customerSearch,
            hub: hub
        )
    }
}
