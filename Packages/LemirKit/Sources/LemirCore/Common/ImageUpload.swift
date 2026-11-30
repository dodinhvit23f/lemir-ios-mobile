import Foundation

/// Encoded image bytes ready to send. The app converts and downscales first.
public struct ImageUpload: Equatable, Sendable {
    public static let maximumBytes = 4 * 1024 * 1024
    public static let maximumPerRecord = 10

    public var data: Data
    public var fileName: String
    public var mimeType: String

    public init(data: Data, fileName: String, mimeType: String = "image/jpeg") {
        self.data = data
        self.fileName = fileName
        self.mimeType = mimeType
    }
}

public enum UploadPurpose: Sendable {
    case orderSample
    case product
}

public protocol ImageUploading: Sendable {
    /// Returns the stored image's link.
    func upload(_ image: ImageUpload, purpose: UploadPurpose) async throws -> String
}

/// One picture of an order or product, in display order. The first is the thumbnail.
public struct DraftImage: Identifiable, Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case remote(String)
        case pending(ImageUpload)
        case failed(ImageUpload)
    }

    public let id: UUID
    public var content: Content

    public init(id: UUID = UUID(), content: Content) {
        self.id = id
        self.content = content
    }

    public var link: String? {
        if case let .remote(link) = content { link } else { nil }
    }

    /// The bytes still to be sent, if any.
    public var upload: ImageUpload? {
        switch content {
        case .remote: nil
        case let .pending(upload), let .failed(upload): upload
        }
    }

    public var hasFailed: Bool {
        if case .failed = content { true } else { false }
    }
}
