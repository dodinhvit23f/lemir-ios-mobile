import SwiftUI
import UIKit

/// A temporary file offered to the share sheet.
struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }

    init?(data: Data, name: String) {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            // Reports contain customer data: keep them unreadable while locked.
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            return nil
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        let file = url
        controller.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: file)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
