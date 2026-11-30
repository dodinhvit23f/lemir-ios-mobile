import LemirCore
import PDFKit
import SwiftUI
import UIKit

/// Previews the A5 bill and sends it to AirPrint.
struct BillPreviewView: View {
    let orders: [Order]

    @Environment(SessionScope.self) var scope
    @Environment(\.dismiss) var dismiss
    @State var includesPhotos = false
    @State var pdf: Data?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Kiểu in", selection: $includesPhotos) {
                    Text("In đơn hàng").tag(false)
                    Text("In kèm ảnh").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(Theme.Spacing.md)
                if let pdf {
                    PDFPreview(data: pdf)
                } else {
                    LoadingView()
                    Spacer()
                }
            }
            .screenBackground()
            .navigationTitle("Hóa đơn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        print()
                    } label: {
                        Label("In đơn", systemImage: "printer")
                    }
                    .disabled(pdf == nil)
                }
            }
        }
        .task(id: includesPhotos) {
            pdf = nil
            let data = await BillRenderer.pdf(
                orders: orders,
                includingPhotos: includesPhotos,
                cashier: scope.identity.username
            )
            guard !Task.isCancelled else { return }
            pdf = data
        }
    }

    private func print() {
        guard let pdf else { return }
        let codes = orders.map(\.code)
        let printed = scope.printed
        BillRenderer.print(pdf, jobName: codes.joined(separator: ", ")) {
            // As on the web, closing the print dialog marks the orders printed.
            printed.mark(codes)
            dismiss()
        }
    }
}

private struct PDFPreview: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = UIColor(Theme.Colors.background)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        view.document = PDFDocument(data: data)
    }
}
