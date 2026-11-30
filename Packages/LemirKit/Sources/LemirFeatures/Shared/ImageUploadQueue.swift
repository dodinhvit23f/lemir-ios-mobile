import LemirCore

/// Sends the images that are not on the server yet, a few at a time. Each result
/// is written back to its own slot, so order is preserved and nothing is lost
/// when some of them fail.
@MainActor
public struct ImageUploadQueue {
    static let concurrency = 4

    private let uploader: any ImageUploading
    private let purpose: UploadPurpose

    public init(uploader: any ImageUploading, purpose: UploadPurpose) {
        self.uploader = uploader
        self.purpose = purpose
    }

    /// - Parameter update: called with each finished image and the count so far.
    /// - Returns: true when every image is now stored.
    public func uploadPending(
        _ images: [DraftImage],
        update: (DraftImage, _ done: Int, _ total: Int) -> Void
    ) async -> Bool {
        let jobs = images.compactMap { image in image.upload.map { (image.id, $0) } }
        guard !jobs.isEmpty else { return true }
        var allStored = true
        var done = 0

        await withTaskGroup(of: DraftImage.self) { group in
            var next = 0
            func addNext() {
                guard next < jobs.count else { return }
                let (id, upload) = jobs[next]
                next += 1
                group.addTask { [uploader, purpose] in
                    do {
                        let link = try await uploader.upload(upload, purpose: purpose)
                        return DraftImage(id: id, content: .remote(link))
                    } catch {
                        return DraftImage(id: id, content: .failed(upload))
                    }
                }
            }
            for _ in 0..<Self.concurrency { addNext() }
            for await result in group {
                done += 1
                if result.hasFailed { allStored = false }
                update(result, done, jobs.count)
                addNext()
            }
        }
        return allStored
    }
}

extension Array where Element == DraftImage {
    public mutating func replace(_ image: DraftImage) {
        if let index = firstIndex(where: { $0.id == image.id }) { self[index] = image }
    }

    /// Adds up to the per-record limit; returns how many were left out.
    public mutating func append(uploads: [ImageUpload]) -> Int {
        let room = Swift.max(0, ImageUpload.maximumPerRecord - count)
        let accepted = uploads.filter { $0.data.count <= ImageUpload.maximumBytes }
        self += accepted.prefix(room).map { DraftImage(content: .pending($0)) }
        return uploads.count - Swift.min(room, accepted.count)
    }
}
