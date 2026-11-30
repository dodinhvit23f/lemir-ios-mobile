import LemirCore
import LemirFeatures
import MapKit
import PhotosUI
import SwiftUI
import UIKit

/// Choose facility and shift, scan the poster, add a reason when asked.
struct CheckInView: View {
    @Bindable var model: CheckInModel

    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    @State var now = Date()
    @State var isShowingMap = false

    var machine: CheckInMachine { model.machine }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    stepIndicator
                    if let problem = machine.problem {
                        banner(Messages.text(problem), tone: .danger)
                    }
                    switch machine.step {
                    case .selecting: selection
                    case .scanning: ScanStep(model: model)
                    case let .reason(kind): reasonStep(kind)
                    case .submitting:
                        VStack(spacing: Theme.Spacing.sm) {
                            ProgressView().controlSize(.large)
                            Text("Đang gửi...").textRole(.secondary)
                        }
                        .frame(minHeight: 240)
                    case .done: EmptyView()
                    }
                }
                .padding(Theme.Spacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .safeAreaInset(edge: .bottom) { footer }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                        .disabled(machine.step == .submitting)
                }
            }
        }
        .interactiveDismissDisabled(machine.step == .submitting)
        .task { await model.trackLocation() }
        .task {
            // The clock in the summary banner.
            while !Task.isCancelled {
                now = Date()
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .onChange(of: machine.step) { _, step in
            if step == .done { dismiss() }
        }
    }

    private var title: String {
        switch machine.step {
        case .scanning: String(localized: "Quét Mã QR")
        case .reason(.early): String(localized: "Chấm công vào sớm")
        case .reason(.late): String(localized: "Chấm công ra muộn")
        default:
            machine.mode == .checkIn ? String(localized: "Chấm công") : String(localized: "Chấm công ra")
        }
    }

    private var stepIndicator: some View {
        HStack {
            stepLabel(1, "Chọn cơ sở & ca", isActive: machine.step == .selecting)
            stepLabel(2, "Quét mã QR", isActive: machine.step == .scanning)
            if case .reason = machine.step {
                stepLabel(3, "Lý do", isActive: true)
            }
        }
    }

    private func stepLabel(_ number: Int, _ title: LocalizedStringKey, isActive: Bool) -> some View {
        VStack(spacing: Theme.Spacing.xxs) {
            Text("\(number)")
                .textRole(.overline, color: .white)
                .frame(width: 24, height: 24)
                .background(isActive ? Theme.Colors.primary : Theme.Colors.textDisabled, in: Circle())
            Text(title).textRole(.caption).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private func banner(_ text: String, tone: StatusTone) -> some View {
        Text(text)
            .textRole(.secondary, color: tone.colors.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.sm)
            .background(tone.colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.input))
    }

    // MARK: Step 1

    @ViewBuilder
    private var selection: some View {
        HStack {
            Image(systemName: machine.mode == .checkIn ? "arrow.right.to.line" : "arrow.left.to.line")
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Theme.Colors.primary, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
            VStack(alignment: .leading) {
                Text(DateCoding.displayTime(now)).textRole(.title)
                Text(DateCoding.daySlash(VNTime.day(of: now))).textRole(.caption)
            }
            Spacer()
        }
        .padding(Theme.Spacing.sm)
        .background(Theme.Colors.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Radius.card))

        if machine.mode == .checkOut, machine.today?.checkOut != nil {
            banner(String(localized: "Bạn đã chấm công ra hôm nay. Lần này sẽ ghi đè giờ ra."), tone: .warning)
        }
        locationStatus

        ForEach(machine.proximities) { proximity in
            RadioCard(isSelected: machine.selectedFacilityID == proximity.id) {
                model.machine.selectedFacilityID = proximity.id
            } content: {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(proximity.facility.name).textRole(.label)
                    Text(proximity.facility.address).textRole(.caption)
                    if let distance = proximity.distance {
                        HStack {
                            Chip(
                                text: proximity.isInRange
                                    ? String(localized: "Trong phạm vi")
                                    : String(localized: "Ngoài phạm vi"),
                                tone: proximity.isInRange ? .success : .danger
                            )
                            Text(Geo.text(distance)).textRole(.caption)
                        }
                    }
                }
            }
        }
        map
        shiftSelection
    }

    @ViewBuilder
    private var locationStatus: some View {
        switch model.locationProblem {
        case .denied:
            VStack(spacing: Theme.Spacing.xs) {
                banner(String(localized: "Lemir chưa được phép dùng vị trí."), tone: .danger)
                Button("Mở Cài đặt") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.lemir(.outlined, small: true))
            }
        case .unavailable:
            banner(String(localized: "Không xác định được vị trí"), tone: .danger)
        default:
            if machine.location == nil {
                HStack {
                    ProgressView()
                    Text("Đang chờ quyền truy cập vị trí...").textRole(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var map: some View {
        if let facility = machine.selectedFacility ?? machine.proximities.first?.facility {
            Button(isShowingMap ? "Ẩn bản đồ" : "Xem bản đồ") { isShowingMap.toggle() }
                .buttonStyle(.lemir(.soft, small: true))
            if isShowingMap {
                let center = CLLocationCoordinate2D(latitude: facility.latitude, longitude: facility.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: center,
                    latitudinalMeters: 400,
                    longitudinalMeters: 400
                ))) {
                    Marker(facility.name, coordinate: center)
                    MapCircle(center: center, radius: CLLocationDistance(facility.allowDistance))
                        .foregroundStyle(Theme.Colors.primary.opacity(0.18))
                    UserAnnotation()
                }
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
                .id(facility.id)
            }
        }
    }

    @ViewBuilder
    private var shiftSelection: some View {
        if let locked = machine.lockedShift {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Label(shiftText(locked), systemImage: "lock").textRole(.label)
                Text("Ca đã chọn khi chấm công vào.").textRole(.caption)
            }
            .card()
        } else if machine.shifts.isEmpty {
            banner(String(localized: "Chưa có ca làm việc"), tone: .danger)
        } else if machine.shifts.count <= 3 {
            ForEach(machine.shifts) { shift in
                RadioCard(isSelected: machine.selectedShiftID == shift.id) {
                    model.machine.selectedShiftID = shift.id
                } content: {
                    Text(shiftText(shift)).textRole(.label)
                }
            }
        } else {
            MenuField(
                title: "Ca làm việc",
                selection: $model.machine.selectedShiftID,
                options: [nil] + machine.shifts.map { Optional($0.id) },
                label: { (id: Int?) -> String in
                    machine.shifts.first { $0.id == id }.map(shiftText) ?? String(localized: "Chọn ca làm việc")
                }
            )
        }
    }

    private func shiftText(_ shift: Shift) -> String {
        "\(shift.name) (\(DateCoding.clock(shift.start)) - \(DateCoding.clock(shift.end)))"
    }

    // MARK: Step 3

    private func reasonStep(_ kind: ReasonKind) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            banner(
                kind == .early
                    ? String(localized: "Bạn chấm công vào sớm hơn 30 phút so với ca.")
                    : String(localized: "Bạn chấm công ra muộn hơn 30 phút so với ca."),
                tone: .warning
            )
            if let shift = machine.selectedShift {
                Chip(text: shiftText(shift), systemImage: "clock")
            }
            RadioCard(isSelected: machine.choice == .reasonOnly) {
                model.machine.choice = .reasonOnly
            } content: {
                Text("Chỉ ghi lý do").textRole(.label)
            }
            RadioCard(isSelected: machine.choice == .overtime) {
                model.machine.choice = .overtime
            } content: {
                Text("Làm thêm (OT)").textRole(.label)
            }
            TextInput(title: "Lý do", text: $model.machine.reason, isMultiline: true)
            Text("\(machine.reason.count)/\(machine.reasonMaximum)")
                .textRole(.caption)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: Theme.Spacing.xs) {
            switch machine.step {
            case .selecting:
                if let block = machine.block {
                    Label(Messages.text(block), systemImage: "exclamationmark.circle").textRole(.caption)
                }
                Button {
                    model.machine.startScanning()
                } label: {
                    Label(
                        machine.mode == .checkIn ? "Xác nhận chấm công" : "Xác nhận chấm công ra",
                        systemImage: "qrcode.viewfinder"
                    )
                }
                .buttonStyle(.lemir(fill: true))
                .disabled(machine.block != nil)
            case .scanning:
                Button("Quay lại") { model.machine.back() }
                    .buttonStyle(.lemir(.outlined, fill: true))
            case .reason:
                HStack {
                    Button("Quay lại") { model.machine.back() }
                        .buttonStyle(.lemir(.outlined, fill: true))
                    Button("Gửi") { Task { await model.submitReason() } }
                        .buttonStyle(.lemir(fill: true))
                }
            case .submitting, .done:
                EmptyView()
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.xs)
        .frame(maxWidth: .infinity)
        .background(.thinMaterial)
    }
}

private struct ScanStep: View {
    let model: CheckInModel

    @State private var isCameraReady: Bool?
    @State private var picked: PhotosPickerItem?
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            HStack {
                if let facility = model.machine.selectedFacility {
                    Chip(text: facility.name, systemImage: "building.2")
                }
                if let shift = model.machine.selectedShift {
                    Chip(text: shift.name, systemImage: "clock")
                }
            }
            Group {
                switch isCameraReady {
                case true?:
                    QRScannerView { text in
                        Task { await model.scanned(text) }
                    }
                case false?:
                    Text("Không thể mở camera. Hãy cấp quyền camera trong Cài đặt hoặc tải ảnh mã QR.")
                        .textRole(.secondary, color: .white)
                        .multilineTextAlignment(.center)
                        .padding()
                case nil:
                    ProgressView().tint(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
            Text("Đưa mã QR của cơ sở vào khung hình").textRole(.caption)
            PhotosPicker(selection: $picked, matching: .images) {
                Label("Tải ảnh mã QR", systemImage: "photo")
            }
            .buttonStyle(.lemir(.outlined, small: true))
        }
        .task {
            let granted = await CameraAccess.request()
            isCameraReady = granted && QRScannerView.isAvailable
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let text = await QRImage.decode(data)
                else {
                    toasts.show(String(localized: "Không đọc được mã QR trong ảnh"), .error)
                    return
                }
                await model.scanned(text)
            }
        }
        // A cover is above the root, so it needs its own toast layer.
        .toastOverlay()
    }
}

/// A selectable card with a check mark.
struct RadioCard<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top) {
                content.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Theme.Colors.primary : Theme.Colors.textDisabled)
            }
            .padding(Theme.Spacing.sm)
            .background(
                isSelected ? Theme.Colors.primary.opacity(0.06) : Theme.Colors.paper,
                in: RoundedRectangle(cornerRadius: Theme.Radius.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card)
                    .stroke(isSelected ? Theme.Colors.primary : Theme.Colors.divider, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
