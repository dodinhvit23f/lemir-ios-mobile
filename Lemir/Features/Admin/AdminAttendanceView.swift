import LemirCore
import LemirFeatures
import SwiftUI

private enum AttendanceTool: String, Identifiable {
    case filter, shifts, manual, bulk, facilities
    var id: String { rawValue }
}

/// Everyone's attendance, with the tools to correct it.
struct AdminAttendanceView: View {
    @State private var model: AdminAttendanceModel
    @State private var tool: AttendanceTool?
    @State private var editing: AttendanceRecord?
    @State private var assigning: AttendanceRecord?
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL

    init(scope: SessionScope) {
        _model = State(initialValue: AdminAttendanceModel(repository: scope.container.adminAttendance))
    }

    var body: some View {
        PagedContent(
            model: model.records,
            emptyTitle: "Chưa có dữ liệu",
            emptyImage: "clock",
            refresh: { await model.refresh() }
        ) {
            Button {
                tool = .filter
            } label: {
                Label(filterSummary, systemImage: "line.3.horizontal.decrease")
            }
            .buttonStyle(.lemir(.outlined, small: true, fill: true))
        } row: { record in
            card(record)
        }
        .navigationTitle("Chấm công")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Ca Làm Việc", systemImage: "clock") { tool = .shifts }
                    Button("Chấm Công Thủ Công", systemImage: "square.and.pencil") { tool = .manual }
                    Button("Phân Ca", systemImage: "calendar.badge.plus") { tool = .bulk }
                    Button("Mã QR", systemImage: "qrcode") { tool = .facilities }
                    Button("Xuất bảng tính", systemImage: "tablecells") { export() }
                        .disabled(model.isWorking)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(Text("Công cụ chấm công"))
            }
        }
        .task { await model.load() }
        .sheet(item: $tool) { tool in
            Group {
                switch tool {
                case .filter: AttendanceFilterSheet(model: model)
                case .shifts: ShiftListSheet(model: model)
                case .manual: ManualAttendanceSheet(model: model)
                case .bulk: BulkAssignSheet(model: model)
                case .facilities: FacilityQRSheet(facilities: model.facilities)
                }
            }
            .toastOverlay()
        }
        .sheet(item: $editing) { record in
            EditAttendanceSheet(model: model, record: record)
                .toastOverlay()
        }
        .confirmationDialog(
            "Phân Ca",
            isPresented: Binding(get: { assigning != nil }, set: { if !$0 { assigning = nil } }),
            titleVisibility: .visible,
            presenting: assigning
        ) { record in
            ForEach(model.activeShifts) { shift in
                Button(shift.name) { Task { await model.assign(shiftID: shift.id, to: record) } }
            }
        }
        .onChange(of: model.message) { _, message in
            guard let message else { return }
            let (text, kind) = Messages.toast(message)
            toasts.show(text, kind)
            model.message = nil
        }
    }

    private var filterSummary: String {
        let query = model.records.query
        let range = "\(DateCoding.daySlash(query.first)) – \(DateCoding.daySlash(query.last))"
        return query.userNames.isEmpty ? range : "\(range) · \(query.userNames.count) NV"
    }

    private func export() {
        Task {
            if let sheet = await model.export() {
                toasts.show(String(localized: "Đã xuất \(sheet.recordCount) dòng"), .success)
                openURL(sheet.url)
            }
        }
    }

    private func card(_ record: AttendanceRecord) -> some View {
        let shift = model.shift(record.shiftID)
        let overtime = model.overtime(for: record)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .top) {
                VStack(alignment: .leading) {
                    Text(record.fullName.isEmpty ? record.userName : record.fullName).textRole(.headline)
                    Text(verbatim: "\(record.userName) · \(DateCoding.daySlash(record.day))").textRole(.caption)
                }
                Spacer()
                Button {
                    editing = record
                } label: {
                    Image(systemName: "pencil")
                }
                .accessibilityLabel(Text("Sửa chấm công"))
            }
            HStack {
                Chip(text: "Vào \(record.checkIn.map(DateCoding.displayTime) ?? "—")", tone: .success)
                Chip(text: "Ra \(record.checkOut.map(DateCoding.displayTime) ?? "—")", tone: .debt)
                if let lack = ShiftTiming.minutes(of: record, shift: shift).lack, lack > 0 {
                    Chip(text: String(localized: "Thiếu \(DurationText.minutes(lack))"), tone: .danger)
                }
            }
            if let shift {
                Text(verbatim: "\(shift.name) · \(DateCoding.clock(shift.start)) - \(DateCoding.clock(shift.end))")
                    .textRole(.secondary)
            } else {
                Button("Phân Ca") { assigning = record }
                    .buttonStyle(.lemir(.outlined, small: true))
            }
            ForEach(overtime.all) { entry in
                Text("OT \(entry.range.clockText) · \(DurationText.minutes(entry.minutes))")
                    .textRole(.secondary, color: Theme.Colors.info.dark)
            }
            if record.insertedBy != nil || record.updatedBy != nil {
                Text("Tạo: \(record.insertedBy ?? "—") · Sửa: \(record.updatedBy ?? "—")").textRole(.caption)
            }
        }
        .card()
    }
}

/// The frame of the small admin sheets.
private struct ToolSheet<Content: View>: View {
    let title: LocalizedStringKey
    var actionTitle: LocalizedStringKey?
    var isWorking = false
    var action: () -> Void = {}
    @ViewBuilder var content: Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) { content }
                    .padding(Theme.Spacing.md)
                    .disabled(isWorking)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .safeAreaInset(edge: .bottom) {
                if let actionTitle {
                    Button(action: action) {
                        BusyLabel(title: actionTitle, isBusy: isWorking)
                    }
                    .buttonStyle(.lemir(fill: true))
                    .disabled(isWorking)
                    .padding(Theme.Spacing.md)
                    .background(.thinMaterial)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }.disabled(isWorking)
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
    }
}

private struct AttendanceFilterSheet: View {
    @Bindable var model: AdminAttendanceModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ToolSheet(title: "Bộ lọc", actionTitle: "Áp dụng bộ lọc", action: apply) {
            DatePicker("Từ ngày", selection: $model.draft.first.asDate, displayedComponents: .date)
            DatePicker("Đến ngày", selection: $model.draft.last.asDate, displayedComponents: .date)
            PillSelector(
                title: "Nhân viên (bỏ trống = tất cả)",
                options: model.employees.map(\.name),
                selection: $model.draft.userNames
            )
        }
        .onDisappear { model.draft = model.records.query }
    }

    private func apply() {
        let query = model.draft
        Task {
            model.draft = query
            await model.applyDraft()
        }
        dismiss()
    }
}

private struct ShiftListSheet: View {
    let model: AdminAttendanceModel

    @State private var isEditing = false
    @State private var target: Shift?
    @State private var name = ""
    @State private var start = TimeOfDay(hour: 8)
    @State private var end = TimeOfDay(hour: 17)

    var body: some View {
        ToolSheet(title: "Ca Làm Việc", isWorking: model.isWorking) {
            if isEditing {
                SectionCard(title: target == nil ? "Thêm ca" : "Sửa ca") {
                    TextInput(title: "Tên ca", text: $name)
                    TimeOfDayPicker(title: "Bắt đầu", time: $start)
                    TimeOfDayPicker(title: "Kết thúc", time: $end)
                    HStack {
                        Button("Hủy") { isEditing = false }.buttonStyle(.lemir(.outlined, fill: true))
                        Button("Lưu") {
                            Task {
                                if await model.saveShift(target, name: name, start: start, end: end) {
                                    isEditing = false
                                }
                            }
                        }
                        .buttonStyle(.lemir(fill: true))
                    }
                }
            } else {
                Button("Thêm ca") { edit(nil) }.buttonStyle(.lemir(fill: true))
                ForEach(model.shifts) { shift in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(shift.name).textRole(.headline)
                            Text(verbatim: "\(DateCoding.clock(shift.start)) - \(DateCoding.clock(shift.end))")
                                .textRole(.caption)
                        }
                        Spacer()
                        Button {
                            edit(shift)
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .accessibilityLabel(Text("Sửa ca"))
                        Toggle(
                            "Đang hoạt động",
                            isOn: Binding(get: { shift.isActive }, set: { _ in Task { await model.toggle(shift) } })
                        )
                        .labelsHidden()
                    }
                    .card()
                }
            }
        }
    }

    private func edit(_ shift: Shift?) {
        target = shift
        name = shift?.name ?? ""
        start = shift?.start ?? TimeOfDay(hour: 8)
        end = shift?.end ?? TimeOfDay(hour: 17)
        isEditing = true
    }
}

private struct ManualAttendanceSheet: View {
    let model: AdminAttendanceModel

    @State private var entry = ManualAttendance(
        day: VNTime.day(of: Date()),
        checkIn: TimeOfDay(hour: 8)
    )
    @State private var hasCheckOut = false
    @State private var checkOut = TimeOfDay(hour: 17)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ToolSheet(title: "Chấm Công Thủ Công", actionTitle: "Lưu", isWorking: model.isWorking, action: save) {
            picker("Nhân viên", $entry.employeeID, model.employees.map { ($0.id, $0.name) })
            picker("Ca làm việc", $entry.shiftID, model.activeShifts.map { ($0.id, $0.name) })
            picker("Cơ sở", $entry.facilityID, model.facilities.map { ($0.id, $0.name) })
            DatePicker(
                "Ngày",
                selection: $entry.day.asDate,
                in: ...VNTime.date(model.today, .endOfDay),
                displayedComponents: .date
            )
            TimeOfDayPicker(
                title: "Giờ vào",
                time: Binding(get: { entry.checkIn ?? TimeOfDay(hour: 8) }, set: { entry.checkIn = $0 })
            )
            Toggle("Có giờ ra", isOn: $hasCheckOut)
            if hasCheckOut {
                TimeOfDayPicker(title: "Giờ ra", time: $checkOut)
            }
            TextInput(title: "Lý do", text: $entry.reason, isMultiline: true)
        }
    }

    private func picker(
        _ title: LocalizedStringKey, _ selection: Binding<Int?>, _ options: [(id: Int, name: String)]
    ) -> some View {
        MenuField(
            title: title,
            selection: selection,
            options: [nil] + options.map { Optional($0.id) },
            label: { (id: Int?) -> String in options.first { $0.id == id }?.name ?? "—" }
        )
    }

    private func save() {
        var value = entry
        value.checkOut = hasCheckOut ? checkOut : nil
        Task {
            if await model.recordManually(value) { dismiss() }
        }
    }
}

private struct EditAttendanceSheet: View {
    let model: AdminAttendanceModel
    let record: AttendanceRecord

    @State private var checkIn: Date?
    @State private var checkOut: Date?
    @State private var shiftID: Int?
    @State private var reason: String
    @Environment(\.dismiss) private var dismiss

    init(model: AdminAttendanceModel, record: AttendanceRecord) {
        self.model = model
        self.record = record
        _checkIn = State(initialValue: record.checkIn)
        _checkOut = State(initialValue: record.checkOut)
        _shiftID = State(initialValue: record.shiftID)
        _reason = State(initialValue: "")
    }

    var body: some View {
        ToolSheet(title: "Sửa chấm công", actionTitle: "Lưu", isWorking: model.isWorking, action: save) {
            Text(verbatim: "\(record.fullName) · \(DateCoding.daySlash(record.day))").textRole(.headline)
            time("Giờ vào", $checkIn, fallback: TimeOfDay(hour: 8))
            time("Giờ ra", $checkOut, fallback: TimeOfDay(hour: 17))
            MenuField(
                title: "Ca làm việc",
                selection: $shiftID,
                options: [nil] + model.shifts.filter { $0.isActive || $0.id == record.shiftID }.map { Optional($0.id) },
                label: { (id: Int?) -> String in model.shift(id)?.name ?? "—" }
            )
            TextInput(title: "Lý do", text: $reason, isMultiline: true)
        }
    }

    @ViewBuilder
    private func time(_ title: LocalizedStringKey, _ value: Binding<Date?>, fallback: TimeOfDay) -> some View {
        if let date = value.wrappedValue {
            DatePicker(title, selection: Binding(get: { date }, set: { value.wrappedValue = $0 }))
        } else {
            HStack {
                Text(title).textRole(.secondary)
                Spacer()
                Button("Thêm") { value.wrappedValue = VNTime.date(record.day, fallback) }
                    .buttonStyle(.lemir(.soft, small: true))
            }
        }
    }

    private func save() {
        Task {
            if await model.edit(record, checkIn: checkIn, checkOut: checkOut, shiftID: shiftID, reason: reason) {
                dismiss()
            }
        }
    }
}

private struct BulkAssignSheet: View {
    let model: AdminAttendanceModel

    @State private var first: LocalDay
    @State private var last: LocalDay
    /// Employee id to shift id.
    @State private var assignments: [Int: Int] = [:]
    @Environment(\.dismiss) private var dismiss

    init(model: AdminAttendanceModel) {
        self.model = model
        let tomorrow = model.today.adding(days: 1)
        _first = State(initialValue: tomorrow)
        _last = State(initialValue: tomorrow.adding(days: 6))
    }

    var body: some View {
        ToolSheet(title: "Phân Ca", actionTitle: "Phân ca", isWorking: model.isWorking, action: save) {
            DatePicker("Từ ngày", selection: $first.asDate, displayedComponents: .date)
            DatePicker("Đến ngày", selection: $last.asDate, displayedComponents: .date)
            Text("Ca được chọn sẽ áp dụng cho mọi ngày trong khoảng. Nhân viên để trống không thay đổi.")
                .textRole(.caption)
            ForEach(model.employees) { employee in
                MenuField(
                    title: LocalizedStringKey(employee.name),
                    selection: Binding(
                        get: { assignments[employee.id] },
                        set: { assignments[employee.id] = $0 }
                    ),
                    options: [nil] + model.activeShifts.map { Optional($0.id) },
                    label: { (id: Int?) -> String in model.shift(id)?.name ?? "—" }
                )
            }
        }
    }

    private func save() {
        Task {
            if await model.bulkAssign(first: first, last: last, assignments: assignments) { dismiss() }
        }
    }
}
