import LemirCore
import SwiftUI
import UIKit

struct OrderCard: View {
    struct Events {
        var open: () -> Void
        var clone: () -> Void
        var showImages: () -> Void
        var print: () -> Void
        var setStatus: (OrderStatus) -> Void
        var perform: (FloristAction) -> Void
    }

    let order: Order
    let scope: OrderScope
    let actions: [FloristAction]
    let isBusy: Bool
    let isPrinted: Bool
    let events: Events

    @Environment(\.openURL) var openURL
    @Environment(ToastCenter.self) var toasts

    var isEditor: Bool { scope != .florist }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            header
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                if let first = order.imageLinks.first {
                    Button(action: events.showImages) {
                        Thumbnail(link: first)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Xem ảnh mẫu"))
                }
                if isEditor {
                    priceAndTime
                } else {
                    floristSummary
                }
            }
            if isEditor { customer }
            notes
            if isEditor {
                editorActions
                staffChips
            } else {
                Text("Người làm đơn: \(order.floristAccounts.isEmpty ? "—" : order.floristAccounts.joined(separator: ", "))")
                    .textRole(.secondary)
                floristActions
            }
        }
        .card()
    }

    private var header: some View {
        HStack {
            if isEditor {
                statusMenu
            } else {
                Chip(text: Messages.title(order.status), tone: order.status.tone)
            }
            if isBusy {
                ProgressView().controlSize(.small).accessibilityLabel(Text("Đang cập nhật trạng thái"))
            }
            Spacer()
            if isPrinted {
                Chip(text: String(localized: "Đã in"), tone: .neutral, systemImage: "printer")
            }
            if isEditor {
                Button(action: events.open) {
                    Text(order.code).textRole(.headline, color: Theme.Colors.primary)
                }
            } else {
                Text(order.code).textRole(.caption)
            }
        }
    }

    private var statusMenu: some View {
        Menu {
            ForEach(OrderStatus.selectable, id: \.self) { status in
                Button {
                    events.setStatus(status)
                } label: {
                    if status == order.status {
                        Label(Messages.title(status), systemImage: "checkmark")
                    } else {
                        Text(Messages.title(status))
                    }
                }
            }
        } label: {
            Chip(text: Messages.title(order.status), tone: order.status.tone, systemImage: "chevron.down")
        }
        .disabled(isBusy)
    }

    private var priceAndTime: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(order.listPrice?.formatted ?? "—").textRole(.headline)
            LabeledLine(label: "Cọc", value: order.depositPercentText)
            if let start = order.deliveryStart {
                Label(DateCoding.displayDay(start), systemImage: "calendar").textRole(.secondary)
                Label(hours(from: start), systemImage: "clock").textRole(.secondary)
            }
        }
    }

    private var floristSummary: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            LabeledLine(label: "Tên người đặt", value: order.customerName)
            if let start = order.deliveryStart {
                LabeledLine(label: "Ngày giao", value: DateCoding.displayDay(start))
                LabeledLine(label: "Giờ giao", value: hours(from: start))
            }
            if let estimate = order.estimateStart {
                LabeledLine(label: "Hoàn thành trước", value: DateCoding.displayTime(estimate))
            }
            LabeledLine(label: "Giá niêm yết", value: order.listPrice?.formatted ?? "—")
        }
    }

    private func hours(from start: Date) -> String {
        let first = DateCoding.displayTime(start)
        guard let end = order.deliveryEnd, end != start else { return first }
        return "\(first) - \(DateCoding.displayTime(end))"
    }

    private var customer: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text("Thông tin khách hàng").textRole(.label)
            Label(person(order.customerName, order.customerPhone), systemImage: "person").textRole(.secondary)
            Label(person(order.receiverName, order.receiverPhone), systemImage: "mappin.and.ellipse")
                .textRole(.secondary)
            if let address = order.deliveryAddress, !address.isBlank {
                Text("Địa chỉ: \(address)").textRole(.caption).textSelection(.enabled)
            }
        }
    }

    private func person(_ name: String?, _ phone: String?) -> String {
        [name, phone].compactMap { $0 }.filter { !$0.isBlank }.joined(separator: " - ")
    }

    @ViewBuilder
    private var notes: some View {
        if !order.details.isBlank {
            Text("Mô tả đơn: \(order.details)").textRole(.secondary).lineLimit(isEditor ? 3 : nil)
        }
        if !order.remark.isBlank, !isEditor {
            Text("Ghi chú: \(order.remark)").textRole(.secondary)
        }
        if !order.banner.isBlank {
            Text(verbatim: "Banner: \(order.banner)").textRole(.secondary)
        }
    }

    private var editorActions: some View {
        FlowLayout {
            Button("Hóa đơn", action: events.print)
                .buttonStyle(.lemir(.outlined, small: true))
            Button {
                UIPasteboard.general.string = order.code
                toasts.show(String(localized: "Đã sao chép \(order.code)"), .success)
            } label: {
                Label("Mã đơn", systemImage: "doc.on.doc")
            }
            .buttonStyle(.lemir(.outlined, small: true))
            Button(action: events.clone) {
                Label("Nhân bản đơn", systemImage: "plus.square.on.square")
            }
            .buttonStyle(.lemir(.outlined, small: true))
            if let url = SocialLink.url(from: order.socialLink) {
                Button("Social") { openURL(url) }
                    .buttonStyle(.lemir(.outlined, small: true))
            }
        }
    }

    private var staffChips: some View {
        FlowLayout {
            if !order.saleAccounts.isEmpty {
                Chip(text: order.saleAccounts.joined(separator: ", "), systemImage: "briefcase")
            }
            if !order.floristAccounts.isEmpty {
                Chip(text: order.floristAccounts.joined(separator: ", "), systemImage: "camera.macro")
            }
        }
    }

    @ViewBuilder
    private var floristActions: some View {
        if !actions.isEmpty {
            HStack {
                ForEach(actions, id: \.self) { action in
                    Button(Messages.title(action)) { events.perform(action) }
                        .buttonStyle(.lemir(action == .drop ? .outlined : .primary, small: true, fill: true))
                        .disabled(isBusy)
                }
            }
        }
    }
}
