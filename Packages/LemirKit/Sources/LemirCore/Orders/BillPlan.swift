import Foundation

/// One A5 sheet side of a printout.
public enum BillPage: Equatable, Sendable {
    case bill(orderCode: String)
    case photo(orderCode: String, link: String)
    case blank
}

public enum BillPlan {
    public static let bannerLimit = 50

    /// With photos each order takes an even number of pages, so that double-sided
    /// printing never puts two orders on one sheet.
    public static func pages(for orders: [Order], includingPhotos: Bool) -> [BillPage] {
        orders.flatMap { order -> [BillPage] in
            var pages: [BillPage] = [.bill(orderCode: order.code)]
            guard includingPhotos else { return pages }
            pages += order.imageLinks
                .filter { !$0.isBlank && $0 != "null" }
                .map { .photo(orderCode: order.code, link: $0) }
            if pages.count % 2 != 0 { pages.append(.blank) }
            return pages
        }
    }

    public static func banner(_ text: String) -> String {
        text.count > bannerLimit ? String(text.prefix(bannerLimit)) + "..." : text
    }
}
