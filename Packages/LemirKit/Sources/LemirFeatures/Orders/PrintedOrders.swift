import Foundation
import LemirCore
import Observation

/// Which orders this phone has sent to the printer.
@MainActor @Observable
public final class PrintedOrders {
    private static let key = "printedOrders"

    public private(set) var codes: Set<String>
    private let store: any KeyValueStore

    public init(store: any KeyValueStore) {
        self.store = store
        let saved = store.data(forKey: Self.key)
        codes = saved.flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } ?? []
    }

    public func contains(_ code: String) -> Bool { codes.contains(code) }

    public func mark(_ new: some Sequence<String>) {
        codes.formUnion(new)
        store.set(try? JSONEncoder().encode(codes), forKey: Self.key)
    }

    /// Called on sign-out.
    public func clear() {
        codes = []
        store.set(nil, forKey: Self.key)
    }
}
