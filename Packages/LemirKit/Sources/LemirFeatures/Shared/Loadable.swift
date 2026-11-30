import LemirCore

/// A value that is fetched: absent, arriving, here, or failed. Never silently zero.
public enum Loadable<Value: Sendable>: Sendable {
    case idle
    case loading
    case loaded(Value)
    case failed(AppError)

    public var value: Value? {
        if case let .loaded(value) = self { value } else { nil }
    }

    public var error: AppError? {
        if case let .failed(error) = self { error } else { nil }
    }

    public var isLoading: Bool {
        if case .loading = self { true } else { false }
    }
}

extension Loadable: Equatable where Value: Equatable {}
