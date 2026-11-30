import LemirCore
import Observation

public enum SaveMessage: Equatable, Sendable {
    /// Someone else saved first; the form now shows their version.
    case conflict
    case uploadFailed
    case outcomeUnknown
    case failure(AppError)
}

@MainActor @Observable
public final class CustomerFormModel {
    /// Nil when creating.
    public let customerID: Int?
    public var customer = Customer()
    public private(set) var phase: LoadPhase = .idle
    public private(set) var isSaving = false
    public private(set) var isSaved = false
    /// Shown inline once saving has been attempted.
    public private(set) var issues: [CustomerIssue] = []
    public var message: SaveMessage?

    private var original = Customer()
    private let repository: any CustomerRepository

    public init(customerID: Int? = nil, repository: any CustomerRepository) {
        self.customerID = customerID
        self.repository = repository
    }

    public var isDirty: Bool { customer != original }

    public func load() async {
        guard phase == .idle else { return }
        guard let customerID else {
            phase = .loaded
            return
        }
        phase = .loading
        do {
            var loaded = try await repository.detail(id: customerID)
            if loaded.phones.isEmpty { loaded.phones = [""] }
            customer = loaded
            original = loaded
            phase = .loaded
        } catch {
            phase = .failed(AppError(error))
        }
    }

    public func retryLoad() async {
        phase = .idle
        await load()
    }

    public func save() async {
        guard phase == .loaded, !isSaving, !isSaved else { return }
        issues = customer.validate()
        guard issues.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        message = nil
        do {
            let record = customer.normalized()
            if record.isNew {
                try await repository.create(record)
            } else {
                try await repository.update(record)
            }
            original = customer
            isSaved = true
        } catch {
            switch AppError(error) {
            case .conflict:
                await retryLoad()
                message = .conflict
            case .outcomeUnknown:
                message = .outcomeUnknown
            case let failure:
                message = .failure(failure)
            }
        }
    }
}
