import LemirCore
import LemirFeatures
import SwiftUI
import UIKit

/// Logs overtime by hand.
struct OvertimeSheet: View {
    @State private var model: OvertimeFormModel
    private let attendance: AttendanceModel

    @Environment(\.dismiss) private var dismiss
    @Environment(ToastCenter.self) private var toasts

    init(attendance: AttendanceModel, day: LocalDay?, slot: OvertimeSlot?) {
        self.attendance = attendance
        _model = State(initialValue: attendance.makeOvertimeForm(day: day, slot: slot))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    if let problem = model.problem {
                        Text(text(problem)).textRole(.secondary, color: Theme.Colors.error.main)
                    }
                    DatePicker(
                        "Ngày",
                        selection: $model.input.day.asDate,
                        in: VNTime.date(model.selectableDays.lowerBound)...VNTime.date(model.selectableDays.upperBound, .endOfDay),
                        displayedComponents: .date
                    )
                    Text("Ghi được trong 14 ngày gần nhất.").textRole(.caption)
                    recordInfo
                    if model.canBeOvernight {
                        Toggle(isOn: $model.input.isOvernight) {
                            VStack(alignment: .leading) {
                                Text("Làm qua đêm").textRole(.label)
                                Text("Từ lúc hết ca đến sáng hôm sau.").textRole(.caption)
                            }
                        }
                    }
                    times
                    TextInput(title: "Lý do (không bắt buộc)", text: $model.input.reason, isMultiline: true)
                    Text("\(model.input.reason.count)/\(OvertimePlanner.reasonLimit)")
                        .textRole(.caption)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(Theme.Spacing.md)
            }
            .screenBackground()
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await save() }
                } label: {
                    BusyLabel(title: "Ghi làm thêm", isBusy: model.isSaving)
                }
                .buttonStyle(.lemir(fill: true))
                .disabled(model.isSaving || model.record.value == nil)
                .padding(Theme.Spacing.md)
                .background(.thinMaterial)
            }
            .navigationTitle("Ghi Giờ Làm Thêm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }.disabled(model.isSaving)
                }
            }
        }
        .interactiveDismissDisabled(model.isSaving)
        .task(id: model.input.day) { await model.loadDay() }
    }

    @ViewBuilder
    private var recordInfo: some View {
        switch model.record {
        case .idle, .loading:
            ProgressView()
        case let .failed(error):
            ErrorStateView(error: error) { Task { await model.loadDay() } }
        case let .loaded(record):
            if let record {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if let shift = model.shift {
                        Text(verbatim: "\(shift.name) (\(DateCoding.clock(shift.start)) - \(DateCoding.clock(shift.end)))")
                            .textRole(.label)
                    } else {
                        hint(Messages.text(.noShift))
                    }
                    if record.checkOut == nil { hint(Messages.text(.noCheckOut)) }
                    if model.logged.isTaken(.early) { hint(Messages.text(.slotTaken(.early))) }
                    if model.logged.isTaken(.late) { hint(Messages.text(.slotTaken(.late))) }
                    FlowLayout {
                        ForEach(model.suggestions) { suggestion in
                            let label = suggestion.slot == .early
                                ? String(localized: "Sớm \(suggestion.range.clockText)")
                                : String(localized: "Muộn \(suggestion.range.clockText)")
                            FilterPill(title: label, isSelected: false) { model.apply(suggestion.range) }
                        }
                    }
                }
                .card()
            } else {
                hint(Messages.text(.noRecord))
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Label(text, systemImage: "info.circle").textRole(.secondary, color: Theme.Colors.warning.dark)
    }

    private var times: some View {
        VStack(spacing: Theme.Spacing.xs) {
            if !model.input.isOvernight {
                optionalTime("Từ", $model.input.start, fallback: model.shift?.end)
            }
            optionalTime(model.input.isOvernight ? "Đến (sáng hôm sau)" : "Đến", $model.input.end, fallback: model.shift?.end)
        }
        .card()
    }

    @ViewBuilder
    private func optionalTime(_ title: LocalizedStringKey, _ time: Binding<TimeOfDay?>, fallback: TimeOfDay?) -> some View {
        if let value = time.wrappedValue {
            TimeOfDayPicker(title: title, time: Binding(get: { value }, set: { time.wrappedValue = $0 }))
        } else {
            HStack {
                Text(title).textRole(.secondary)
                Spacer()
                Button("Chọn giờ") { time.wrappedValue = fallback ?? TimeOfDay(hour: 18) }
                    .buttonStyle(.lemir(.soft, small: true))
            }
            .frame(minHeight: 40)
        }
    }

    private func text(_ problem: OvertimeFormProblem) -> String {
        switch problem {
        case let .invalid(issue):
            Messages.text(issue)
        case let .failed(error, posted):
            posted > 0
                ? String(localized: "Đã lưu \(posted) phần, phần còn lại lỗi: \(Messages.text(error))")
                : Messages.text(error)
        }
    }

    private func save() async {
        await model.save()
        if model.isSaved {
            toasts.show(String(localized: "Đã ghi giờ làm thêm"), .success)
            await attendance.loadMonthSummary()
            dismiss()
        }
    }
}

/// The facility posters, for reference.
struct FacilityQRSheet: View {
    let facilities: [Facility]
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    if facilities.isEmpty {
                        EmptyStateView(title: "Chưa có cơ sở nào", systemImage: "building.2")
                    }
                    ForEach(facilities) { facility in
                        VStack(spacing: Theme.Spacing.xs) {
                            QRCodeBox(text: facility.posterPayload, size: 150)
                            Text(facility.name).textRole(.headline)
                            Text(facility.address).textRole(.caption).multilineTextAlignment(.center)
                            Text("Mã cơ sở: \(facility.id)").textRole(.caption)
                            if let image = QRImage.make(facility.posterPayload) {
                                ShareLink(
                                    item: Image(uiImage: image),
                                    preview: SharePreview(facility.name, image: Image(uiImage: image))
                                ) {
                                    Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                }
                                .buttonStyle(.lemir(.outlined, small: true))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .card()
                    }
                }
                .padding(Theme.Spacing.md)
            }
            .screenBackground()
            .navigationTitle("Mã QR cơ sở")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}
