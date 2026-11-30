import LemirCore
import Observation

@MainActor @Observable
public final class StaffListModel {
    public typealias List = PagedListModel<Int, Employee>
    static let pageSize = 15

    public let list: List
    public private(set) var busy: Set<Int> = []
    public var message: SaveMessage?

    private let repository: any StaffRepository

    public init(repository: any StaffRepository) {
        self.repository = repository
        list = List(query: 0) { _, page in
            try await repository.list(page: page, size: Self.pageSize)
        }
    }

    public func setActive(_ active: Bool, for employee: Employee) async {
        guard busy.insert(employee.id).inserted else { return }
        defer { busy.remove(employee.id) }
        do {
            try await repository.setActive(active, employeeID: employee.id, version: employee.version)
        } catch {
            let failure = AppError(error)
            message = failure == .conflict ? .conflict : .failure(failure)
        }
        // The version has moved on either way.
        await list.refresh()
    }
}

@MainActor @Observable
public final class StaffFormModel {
    /// Nil when creating.
    public let userName: String?
    public var draft = EmployeeDraft()
    public private(set) var facilities: [NamedRecord] = []
    public private(set) var phase: LoadPhase = .idle
    public private(set) var isSaving = false
    public private(set) var isSaved = false
    public private(set) var issues: [EmployeeIssue] = []
    public var message: SaveMessage?

    private var original = EmployeeDraft()
    private let repository: any StaffRepository

    public init(userName: String? = nil, repository: any StaffRepository) {
        self.userName = userName
        self.repository = repository
    }

    public var isDirty: Bool { draft != original }

    public func load() async {
        guard phase == .idle else { return }
        phase = .loading
        do {
            facilities = try await repository.facilityChoices()
            if let userName {
                draft = EmployeeDraft(try await repository.detail(userName: userName))
                original = draft
            }
            phase = .loaded
        } catch {
            phase = .failed(AppError(error))
        }
    }

    public func retryLoad() async {
        phase = .idle
        await load()
    }

    /// Returns true when the form is complete, so the screen may ask to confirm.
    public func validate() -> Bool {
        issues = draft.validate()
        return issues.isEmpty
    }

    public func save() async {
        guard phase == .loaded, !isSaving, !isSaved, validate() else { return }
        isSaving = true
        defer { isSaving = false }
        message = nil
        do {
            if draft.isNew {
                try await repository.create(draft)
            } else {
                try await repository.update(draft)
            }
            original = draft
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

public enum CredentialResetIssue: Equatable, Sendable {
    case password(PasswordIssue)
    case incompleteCode
    case wrongCode
    case failure(AppError)
}

/// Resets an employee's password or authenticator, confirmed with the
/// administrator's own one-time code.
@MainActor @Observable
public final class CredentialResetModel {
    public enum Kind: Sendable { case password, authenticator }
    public enum Step: Sendable { case password, code, done }

    public let kind: Kind
    public let employee: Employee
    public var password = ""
    public var confirmation = ""
    public var code = "" {
        didSet {
            let clean = OneTimeCode.sanitize(code)
            if clean != code { code = clean }
        }
    }
    public private(set) var step: Step
    public private(set) var isWorking = false
    public var issue: CredentialResetIssue?

    private let repository: any StaffRepository

    public init(kind: Kind, employee: Employee, repository: any StaffRepository) {
        self.kind = kind
        self.employee = employee
        self.repository = repository
        step = kind == .password ? .password : .code
    }

    public func continueToCode() {
        if let problem = PasswordPolicy.validateAssigned(password) {
            issue = .password(problem)
        } else if password != confirmation {
            issue = .password(.mismatch)
        } else {
            issue = nil
            step = .code
        }
    }

    public func confirm() async {
        guard !isWorking, step == .code else { return }
        guard OneTimeCode.isComplete(code) else {
            issue = .incompleteCode
            return
        }
        isWorking = true
        defer { isWorking = false }
        issue = nil
        do {
            // Another change may have bumped the version since the list loaded.
            let version = (try? await repository.detail(userName: employee.userName))?.version ?? employee.version
            switch kind {
            case .password:
                try await repository.resetPassword(
                    employeeID: employee.id, version: version, newPassword: password, code: code
                )
            case .authenticator:
                try await repository.resetMFA(employeeID: employee.id, version: version, code: code)
            }
            password = ""
            confirmation = ""
            step = .done
        } catch {
            let failure = AppError(error)
            if failure.has("ERROR_AUTH_015") {
                code = ""
                issue = .wrongCode
            } else {
                issue = .failure(failure)
            }
        }
    }
}
