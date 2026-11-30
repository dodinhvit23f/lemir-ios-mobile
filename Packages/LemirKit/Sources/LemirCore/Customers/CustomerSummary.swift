/// The light customer record used by the order form's autocomplete.
public struct CustomerSummary: Identifiable, Equatable, Sendable {
    public var id: Int
    public var name: String
    public var phones: [String]

    public init(id: Int, name: String, phones: [String]) {
        self.id = id
        self.name = name
        self.phones = phones
    }
}

public protocol CustomerSearching: Sendable {
    /// `page` is 0-based.
    func search(_ term: String, page: Int, size: Int) async throws -> Page<CustomerSummary>
}
