import LemirCore
import SwiftUI
import UIKit

/// Builds the A5 bill (and optional sample photos) as a PDF and sends it to AirPrint.
@MainActor
enum BillRenderer {
    /// A5 in PDF points.
    static let pageSize = CGSize(width: 419.5, height: 595.3)

    static func pdf(orders: [Order], includingPhotos: Bool, cashier: String, today: Date = Date()) async -> Data? {
        let plan = BillPlan.pages(for: orders, includingPhotos: includingPhotos)
        let byCode = Dictionary(orders.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })

        // Pictures must be in memory before the pages are drawn.
        var photos: [String: UIImage] = [:]
        for case let .photo(_, link) in plan {
            if let url = ImageLink.url(link, size: 1600), let image = await ImageStore.shared.image(url) {
                photos[link] = image
            }
        }

        let output = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: output as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { return nil }

        for page in plan {
            context.beginPDFPage(nil)
            switch page {
            case let .bill(code):
                if let order = byCode[code] {
                    draw(BillPageView(order: order, cashier: cashier, today: today), in: context)
                }
            case let .photo(_, link):
                draw(PhotoPageView(image: photos[link]), in: context)
            case .blank:
                break
            }
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    private static func draw(_ view: some View, in context: CGContext) {
        let renderer = ImageRenderer(
            content: view.frame(width: pageSize.width, height: pageSize.height).background(.white)
        )
        renderer.proposedSize = ProposedViewSize(pageSize)
        renderer.render { _, render in
            render(context)
        }
    }

    /// - Parameter finished: called when the system print sheet closes.
    static func print(_ data: Data, jobName: String, finished: @escaping () -> Void) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = jobName
        info.outputType = .general
        // Keeps each order's bill and photo on one sheet.
        info.duplex = .longEdge
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true) { _, _, _ in
            finished()
        }
    }
}

private struct PhotoPageView: View {
    let image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Text("Không tải được ảnh").font(.system(size: 14))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One order's bill, in black on white.
struct BillPageView: View {
    let order: Order
    let cashier: String
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 2) {
                Text("LEMIR DE FLEUR").font(.system(size: 14, weight: .bold))
                Text("HÓA ĐƠN BÁN HÀNG").font(.system(size: 13, weight: .bold))
                Text("Số: \(order.code)")
                if !order.banner.isBlank {
                    Text(verbatim: "Banner: \(BillPlan.banner(order.banner))").italic()
                }
            }
            .frame(maxWidth: .infinity)
            Text("Ngày: \(DateCoding.displayDay(today))")
                .frame(maxWidth: .infinity, alignment: .trailing)

            pair(("Tên khách hàng", order.customerName), ("Số điện thoại", order.customerPhone ?? ""))
            line("Nội dung đơn", order.details, italic: true)
            line("Ghi chú", order.remark)

            heading("Thông tin giao hàng")
            pair(("Tên người nhận", order.receiverName ?? ""), ("SĐT", order.receiverPhone ?? ""))
            line("Địa chỉ", order.deliveryAddress ?? "")
            pair(
                ("Ngày giao", order.deliveryStart.map(DateCoding.displayDay) ?? ""),
                ("Giờ giao", deliveryHours)
            )

            heading("Thông tin thanh toán")
            pair(("Giá đơn hàng", money(order.listPrice)), ("Giảm giá", money(order.discount)))
            pair(("Phí giao hàng", money(order.deliveryFee)), ("Thuế", money(order.vatFee)))
            pair(
                ("Tổng giá trị", money(order.total)),
                ("Đã cọc", "\(money(order.deposit)) (\(order.depositPercentText))")
            )
            pair(("Còn lại", money(order.remaining)), ("Mã NV sale", AccountList.join(order.saleAccounts)))

            HStack(alignment: .top) {
                ForEach(["Khách hàng", "Nhân viên giao hàng", "Nhân viên thu ngân"], id: \.self) { title in
                    Text(LocalizedStringKey(title)).bold().frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 12)
            Spacer(minLength: 0)
            Text(verbatim: cashier).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 10))
        .foregroundStyle(.black)
        .padding(24)
    }

    private var deliveryHours: String {
        let start = order.deliveryStart.map(DateCoding.displayTime) ?? ""
        let end = order.deliveryEnd.map(DateCoding.displayTime) ?? ""
        return end.isEmpty || end == start ? start : "\(start) - \(end)"
    }

    private func money(_ value: Money?) -> String {
        (value ?? .zero).formatted
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider().overlay(.black)
            Text(title).font(.system(size: 11, weight: .bold))
        }
    }

    private func line(_ label: LocalizedStringKey, _ value: String, italic: Bool = false) -> some View {
        (Text(label).bold() + Text(verbatim: ": ") + (italic ? Text(verbatim: value).italic() : Text(verbatim: value)))
            .frame(maxWidth: .infinity, alignment: .leading)
            .lineLimit(6)
    }

    private func pair(_ left: (String, String), _ right: (String, String)) -> some View {
        HStack(alignment: .top, spacing: 12) {
            line(LocalizedStringKey(left.0), left.1)
            line(LocalizedStringKey(right.0), right.1)
        }
    }
}
