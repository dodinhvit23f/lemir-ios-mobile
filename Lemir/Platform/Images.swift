import LemirCore
import PhotosUI
import SwiftUI
import UIKit

/// Turns any picked photo (HEIC included) into a JPEG the server accepts.
enum ImagePreparer {
    private static let maximumDimension: CGFloat = 2048

    static func upload(from data: Data) async -> ImageUpload? {
        await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: data) else { return nil }
            return upload(from: image)
        }.value
    }

    static func upload(from image: UIImage) -> ImageUpload? {
        var dimension = maximumDimension
        while dimension >= 512 {
            let resized = resize(image, maximumDimension: dimension)
            for quality in [0.85, 0.7, 0.55] {
                if let data = resized.jpegData(compressionQuality: quality), data.count <= ImageUpload.maximumBytes {
                    return ImageUpload(data: data, fileName: "\(UUID().uuidString).jpg")
                }
            }
            dimension *= 0.75
        }
        return nil
    }

    private static func resize(_ image: UIImage, maximumDimension: CGFloat) -> UIImage {
        let largest = max(image.size.width, image.size.height)
        let ratio = min(1, maximumDimension / largest)
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        // Drawing also applies the photo's orientation.
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func uploads(from items: [PhotosPickerItem]) async -> [ImageUpload] {
        var result: [ImageUpload] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let upload = await upload(from: data) {
                result.append(upload)
            }
        }
        return result
    }
}

/// Remote pictures, cached in memory and on disk.
actor ImageStore {
    static let shared = ImageStore()

    private let memory = NSCache<NSURL, UIImage>()
    private var pending: [URL: Task<UIImage?, Never>] = [:]
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 20_000_000, diskCapacity: 200_000_000)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: configuration)
    }()

    private init() {
        memory.totalCostLimit = 80_000_000
    }

    func image(_ url: URL) async -> UIImage? {
        if let cached = memory.object(forKey: url as NSURL) { return cached }
        if let task = pending[url] { return await task.value }
        let session = session
        let task = Task<UIImage?, Never> {
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
            else { return nil }
            return UIImage(data: data)
        }
        pending[url] = task
        let image = await task.value
        pending[url] = nil
        if let image {
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            memory.setObject(image, forKey: url as NSURL, cost: cost)
        }
        return image
    }
}

struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var didFail = false

    var body: some View {
        ZStack {
            Theme.Colors.surface
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else if didFail || url == nil {
                Image(systemName: "photo").foregroundStyle(Theme.Colors.textHint)
            } else {
                ProgressView()
            }
        }
        .task(id: url) {
            image = nil
            didFail = false
            guard let url else { return }
            let loaded = await ImageStore.shared.image(url)
            guard !Task.isCancelled else { return }
            image = loaded
            didFail = loaded == nil
        }
    }
}

/// A square order or product picture.
struct Thumbnail: View {
    let link: String?
    var size: CGFloat = 80

    var body: some View {
        RemoteImage(url: link.flatMap { ImageLink.url($0, size: 330) })
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
    }
}

/// Full-screen swipeable pictures.
struct ImageViewer: View {
    let links: [String]
    @Environment(\.dismiss) var dismiss
    @State var page = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $page) {
                ForEach(Array(links.enumerated()), id: \.offset) { index, link in
                    RemoteImage(url: ImageLink.url(link, size: 1024), contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.black)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(.black.opacity(0.5), in: Circle())
            }
            .padding()
            .accessibilityLabel(Text("Đóng"))
        }
    }
}

/// The camera, for photographing a sample bouquet.
struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    @MainActor static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(_ parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCapture(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// The editable picture strip of the order and product forms.
struct DraftImageGrid: View {
    let images: [DraftImage]
    let isDisabled: Bool
    let onAdd: ([ImageUpload]) -> Void
    let onRemove: (DraftImage.ID) -> Void

    @State var picked: [PhotosPickerItem] = []
    @State var isShowingCamera = false
    @State var isPreparing = false

    var room: Int { max(0, ImageUpload.maximumPerRecord - images.count) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if !images.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                    ForEach(Array(images.enumerated()), id: \.element.id) { index, image in
                        tile(image, number: index + 1)
                    }
                }
            }
            HStack {
                PhotosPicker(
                    selection: $picked,
                    maxSelectionCount: max(room, 1),
                    selectionBehavior: .ordered,
                    matching: .images
                ) {
                    BusyLabel(title: "Chọn ảnh", systemImage: "photo.on.rectangle", isBusy: isPreparing)
                }
                .buttonStyle(.lemir(.outlined, small: true))
                if CameraPicker.isAvailable {
                    Button {
                        Task {
                            if await CameraAccess.request() { isShowingCamera = true }
                        }
                    } label: {
                        Label("Chụp ảnh", systemImage: "camera")
                    }
                    .buttonStyle(.lemir(.outlined, small: true))
                }
                Spacer()
                Text("\(images.count)/\(ImageUpload.maximumPerRecord)").textRole(.caption)
            }
            .disabled(isDisabled || room == 0 || isPreparing)
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            isPreparing = true
            Task {
                let uploads = await ImagePreparer.uploads(from: items)
                picked = []
                isPreparing = false
                onAdd(uploads)
            }
        }
        .fullScreenCover(isPresented: $isShowingCamera) {
            CameraPicker { image in
                if let upload = ImagePreparer.upload(from: image) { onAdd([upload]) }
            }
            .ignoresSafeArea()
        }
    }

    private func tile(_ image: DraftImage, number: Int) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                switch image.content {
                case let .remote(link):
                    RemoteImage(url: ImageLink.url(link, size: 330))
                case let .pending(upload), let .failed(upload):
                    if let preview = UIImage(data: upload.data) {
                        Image(uiImage: preview).resizable().scaledToFill()
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.tile)
                    .stroke(image.hasFailed ? Theme.Colors.error.main : Theme.Colors.divider, lineWidth: 1.5)
            }
            .overlay(alignment: .topLeading) {
                Text("\(number)")
                    .textRole(.overline, color: .white)
                    .padding(.horizontal, 6)
                    .background(Theme.Colors.primary, in: Capsule())
                    .padding(4)
            }
            .overlay(alignment: .topTrailing) {
                if !isDisabled {
                    Button {
                        onRemove(image.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .padding(4)
                    .accessibilityLabel(Text("Xóa ảnh \(number)"))
                }
            }
            .overlay(alignment: .bottom) {
                if image.hasFailed {
                    Chip(text: String(localized: "Lỗi tải lên"), tone: .danger).padding(4)
                }
            }
    }
}
