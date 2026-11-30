import Foundation
import LemirCore
import LemirData
import LemirFeatures

/// The composition root: the only place that knows concrete implementations.
@MainActor
final class AppContainer {
    let auth: any AuthRepository
    let session: SessionModel
    let orders: any OrderRepository
    let uploader: any ImageUploading
    let staffDirectory: any StaffDirectory
    let customerSearch: any CustomerSearching
    let attendance: any AttendanceRepository
    let customers: any CustomerRepository
    let products: any ProductRepository
    let dashboard: any DashboardRepository
    let staff: any StaffRepository
    let journal: any JournalRepository
    let adminAttendance: any AdminAttendanceRepository
    let location: any LocationProviding = CoreLocationProvider()
    let keyValues: any KeyValueStore = UserDefaultsStore()

    private let configuration: ServerConfiguration
    private let authSession: AuthSession

    init(bundle: Bundle = .main, defaults: UserDefaults = .standard) throws {
        configuration = try ServerConfiguration(
            api: bundle.object(forInfoDictionaryKey: "API_BASE_URL") as? String,
            auth: bundle.object(forInfoDictionaryKey: "AUTH_BASE_URL") as? String
        )
        let tokens = KeychainTokenStore()
        // Keychain items outlive the app, so a reinstall must not stay signed in.
        if !defaults.bool(forKey: "hasLaunched") {
            tokens.clear()
            defaults.set(true, forKey: "hasLaunched")
        }

        let urlConfiguration = URLSessionConfiguration.default
        urlConfiguration.timeoutIntervalForRequest = 30
        urlConfiguration.urlCache = nil
        let sender = RequestSender(
            configuration: configuration,
            transport: URLSessionTransport(session: URLSession(configuration: urlConfiguration))
        )
        authSession = AuthSession(store: tokens, refresher: RemoteAuthRepository.refresher(sender: sender))
        let client = APIClient(sender: sender, session: authSession)

        auth = RemoteAuthRepository(client: client, session: authSession)
        session = SessionModel(auth: auth)
        orders = RemoteOrderRepository(client: client)
        uploader = RemoteImageUploader(client: client)
        staffDirectory = RemoteStaffDirectory(client: client)
        customerSearch = RemoteCustomerSearch(client: client)
        attendance = RemoteAttendanceRepository(client: client)
        customers = RemoteCustomerRepository(client: client)
        products = RemoteProductRepository(client: client)
        dashboard = RemoteDashboardRepository(client: client)
        staff = RemoteStaffRepository(client: client)
        journal = RemoteJournalRepository(client: client)
        adminAttendance = RemoteAdminAttendanceRepository(client: client)
    }

    func makeEventSource() -> any OrderEventSource {
        OrderEventStream(configuration: configuration, session: authSession, transport: URLSessionSSETransport())
    }

    /// Removes what belongs to the signed-out user.
    func forgetSessionData() {
        PrintedOrders(store: keyValues).clear()
    }
}
