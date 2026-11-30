import LemirCore
import Observation

@MainActor @Observable
public final class ProductListModel {
    public typealias List = PagedListModel<String, Product>
    static let pageSize = 30

    public let list: List
    public private(set) var busy: Set<Int> = []
    public var failure: AppError?

    private let repository: any ProductRepository

    public init(repository: any ProductRepository, scope: OrderScope) {
        self.repository = repository
        list = List(query: "") { search, page in
            try await repository.list(search: search, page: page, size: Self.pageSize, scope: scope)
        }
    }

    public func toggleDeleted(_ product: Product) async {
        guard busy.insert(product.id).inserted else { return }
        defer { busy.remove(product.id) }
        do {
            try await repository.toggleDeleted(id: product.id)
            await list.refresh()
        } catch {
            failure = AppError(error)
        }
    }
}

@MainActor @Observable
public final class ProductFormModel {
    /// Nil when creating.
    public let productID: Int?
    public var draft = ProductDraft()
    public private(set) var code = ""
    public private(set) var categories: [LemirCore.Category] = []
    public private(set) var phase: LoadPhase = .idle
    public private(set) var isSaving = false
    public private(set) var isSaved = false
    public private(set) var issues: [ProductIssue] = []
    public private(set) var skippedImages = 0
    public var message: SaveMessage?

    private var original = ProductDraft()
    private let scope: OrderScope
    private let repository: any ProductRepository
    private let uploader: any ImageUploading

    public init(
        productID: Int? = nil,
        scope: OrderScope,
        repository: any ProductRepository,
        uploader: any ImageUploading
    ) {
        self.productID = productID
        self.scope = scope
        self.repository = repository
        self.uploader = uploader
    }

    public var isDirty: Bool { draft != original }

    public func load() async {
        guard phase == .idle else { return }
        phase = .loading
        do {
            categories = try await repository.categories(scope: scope)
            if let productID {
                let product = try await repository.detail(id: productID, scope: scope)
                code = product.code
                draft = ProductDraft(product)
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

    public func addImages(_ uploads: [ImageUpload]) {
        skippedImages = draft.images.append(uploads: uploads)
    }

    public func removeImage(_ id: DraftImage.ID) {
        guard !isSaving else { return }
        draft.images.removeAll { $0.id == id }
    }

    public func save() async {
        guard phase == .loaded, !isSaving, !isSaved else { return }
        issues = draft.validate()
        guard issues.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        message = nil

        let queue = ImageUploadQueue(uploader: uploader, purpose: .product)
        let stored = await queue.uploadPending(draft.images) { image, _, _ in
            draft.images.replace(image)
        }
        guard stored else {
            message = .uploadFailed
            return
        }
        do {
            try await repository.save(draft)
            original = draft
            isSaved = true
        } catch {
            let failure = AppError(error)
            message = failure == .outcomeUnknown ? .outcomeUnknown : .failure(failure)
        }
    }
}

@MainActor @Observable
public final class CategoryListModel {
    public private(set) var categories: Loadable<[LemirCore.Category]> = .idle
    public private(set) var isSaving = false
    public var message: SaveMessage?

    private let repository: any ProductRepository

    public init(repository: any ProductRepository) {
        self.repository = repository
    }

    public func load() async {
        if categories.value == nil { categories = .loading }
        do {
            categories = .loaded(try await repository.categories(scope: .admin))
        } catch {
            categories = .failed(AppError(error))
        }
    }

    /// Creates when `category` is nil. Returns true on success.
    public func save(_ category: LemirCore.Category?, name: String) async -> Bool {
        guard !isSaving, !name.isBlank else { return false }
        isSaving = true
        defer { isSaving = false }
        message = nil
        do {
            try await repository.saveCategory(id: category?.id, name: name, version: category?.version ?? 0)
            await load()
            return true
        } catch {
            let failure = AppError(error)
            if failure == .conflict {
                await load()
                message = .conflict
            } else {
                message = .failure(failure)
            }
            return false
        }
    }
}
