import Foundation
import LemirCore
import Observation

public enum OrderFormMode: Hashable, Sendable, Identifiable {
    case create
    case clone(code: String)
    case edit(code: String)

    public var id: Self { self }
}

public enum OrderFormMessage: Equatable, Sendable {
    case invalid(OrderValidationIssue)
    case imagesSkipped(count: Int)
    case uploadFailed
    /// Someone else saved first; the form now shows their version.
    case conflict
    /// The save may or may not have reached the server.
    case outcomeUnknown
    case zaloSent
    case zaloMissingFlorist
    case failure(AppError)
}

@MainActor @Observable
public final class OrderFormModel {
    public enum Submission: Equatable, Sendable {
        case idle
        case uploading(done: Int, total: Int)
        case saving
        case saved
    }

    public let mode: OrderFormMode
    public let scope: OrderScope
    public var draft: OrderDraft
    public private(set) var loadPhase: LoadPhase = .idle
    public private(set) var submission: Submission = .idle
    public private(set) var isNotifying = false
    public private(set) var saleChoices: [String] = []
    public private(set) var floristChoices: [String] = []
    public var message: OrderFormMessage?
    public let lookup: CustomerLookup

    private var original: OrderDraft
    private let username: String
    private let repository: any OrderRepository
    private let uploader: any ImageUploading
    private let staff: any StaffDirectory
    private weak var hub: OrderLiveHub?
    private let now: @Sendable () -> Date

    public init(
        mode: OrderFormMode,
        scope: OrderScope,
        username: String,
        repository: any OrderRepository,
        uploader: any ImageUploading,
        staff: any StaffDirectory,
        customers: any CustomerSearching,
        hub: OrderLiveHub? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.mode = mode
        self.scope = scope
        self.username = username
        self.repository = repository
        self.uploader = uploader
        self.staff = staff
        self.hub = hub
        self.now = now
        lookup = CustomerLookup(search: customers)
        let empty = OrderDraft(now: now())
        draft = empty
        original = empty
    }

    public var isDirty: Bool { draft != original }
    public var isSubmitting: Bool {
        switch submission {
        case .uploading, .saving: true
        case .idle, .saved: false
        }
    }
    public var canEdit: Bool { loadPhase == .loaded && !isSubmitting }

    public func load() async {
        guard loadPhase == .idle else { return }
        loadPhase = .loading
        if scope == .admin {
            // Pickers are optional: the form still works if they fail.
            async let sales = staff.accounts(withRoles: [.admin, .sale])
            async let florists = staff.accounts(withRoles: [.florist])
            saleChoices = (try? await sales) ?? []
            floristChoices = (try? await florists) ?? []
        }
        do {
            switch mode {
            case .create:
                break
            case let .clone(code):
                draft = .cloning(try await repository.detail(code: code, scope: scope), now: now())
                lookup.remember(chosen: draft.customerName)
            case let .edit(code):
                draft = .editing(try await repository.detail(code: code, scope: scope), now: now())
                lookup.remember(chosen: draft.customerName)
            }
            original = draft
            loadPhase = .loaded
        } catch {
            loadPhase = .failed(AppError(error))
        }
    }

    public func retryLoad() async {
        loadPhase = .idle
        await load()
    }

    public func pick(_ customer: CustomerSummary, phone: String? = nil) {
        draft.customerName = customer.name
        if let phone = phone ?? customer.phones.first {
            draft.customerPhone = phone
        }
        lookup.remember(chosen: customer.name)
    }

    /// Fills in the name from the phone number, but never overwrites typed text.
    public func phoneEditingEnded() async {
        let phone = draft.customerPhone.trimmed
        guard !phone.isEmpty, draft.customerName.isBlank,
              let name = try? await repository.customerName(phone: phone),
              draft.customerName.isBlank, draft.customerPhone.trimmed == phone
        else { return }
        draft.customerName = name
        lookup.remember(chosen: name)
    }

    public func addImages(_ uploads: [ImageUpload]) {
        let skipped = draft.images.append(uploads: uploads)
        if skipped > 0 { message = .imagesSkipped(count: skipped) }
    }

    public func removeImage(_ id: DraftImage.ID) {
        guard !isSubmitting else { return }
        draft.images.removeAll { $0.id == id }
    }

    /// Problems that would stop saving, for checking before asking the user to confirm.
    public func firstIssue() -> OrderValidationIssue? {
        draft.validate(scope: scope, actor: username).first
    }

    /// Uploads outstanding images, then creates or updates. Returns true on success.
    @discardableResult
    public func submit() async -> Bool {
        // Guards against a second tap creating a duplicate order.
        guard loadPhase == .loaded, !isSubmitting, submission != .saved else { return false }
        message = nil
        if let issue = firstIssue() {
            message = .invalid(issue)
            return false
        }

        let total = draft.images.count { $0.upload != nil }
        if total > 0 {
            submission = .uploading(done: 0, total: total)
            let queue = ImageUploadQueue(uploader: uploader, purpose: .orderSample)
            let stored = await queue.uploadPending(draft.images) { image, done, total in
                draft.images.replace(image)
                submission = .uploading(done: done, total: total)
            }
            guard stored else {
                // Uploaded images stay uploaded; a retry sends only the rest.
                submission = .idle
                message = .uploadFailed
                return false
            }
        }

        submission = .saving
        do {
            let request = try draft.request(scope: scope, actor: username)
            let receipt = request.update == nil
                ? try await repository.create(request, scope: scope)
                : try await repository.update(request, scope: scope)
            hub?.claim(receipt)
            original = draft
            submission = .saved
            return true
        } catch let error as OrderDraftError {
            submission = .idle
            message = .invalid(error.issue)
        } catch {
            submission = .idle
            await handleSaveFailure(AppError(error))
        }
        return false
    }

    private func handleSaveFailure(_ error: AppError) async {
        switch error {
        case .conflict:
            if case .edit = mode {
                await retryLoad()
            }
            message = .conflict
        case .outcomeUnknown:
            message = .outcomeUnknown
        case .cancelled:
            break
        default:
            message = .failure(error)
        }
    }

    public func notifyZalo() async {
        guard case let .edit(code) = mode, !isNotifying else { return }
        isNotifying = true
        defer { isNotifying = false }
        do {
            hub?.claim(try await repository.notifyZalo(code: code, scope: scope))
            message = .zaloSent
        } catch {
            let failure = AppError(error)
            message = failure.has("order_florist_not_assigned") ? .zaloMissingFlorist : .failure(failure)
        }
    }
}
