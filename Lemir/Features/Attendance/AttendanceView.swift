import LemirCore
import LemirFeatures
import SwiftUI

struct OvertimeRoute: Identifiable {
    let id = UUID()
    var day: LocalDay?
    var slot: OvertimeSlot?
}

/// The signed-in employee's attendance: month summary, history, check-in and overtime.
struct AttendanceView: View {
    let model: AttendanceModel

    @Environment(ToastCenter.self) var toasts
    @Environment(\.scenePhase) var scenePhase
    @State var checkIn: CheckInModel?
    @State var overtime: OvertimeRoute?
    @State var deleting: OvertimeEntry?
    @State var isShowingFacilities = false

    var body: some View {
        PagedContent(
            model: model.records,
            emptyTitle: "Chưa có dữ liệu",
            emptyImage: "clock",
            refresh: { await model.refresh() }
        ) {
            header
        } row: { record in
            AttendanceRecordCard(
                record: record,
                shift: model.shift(record.shiftID),
                overtime: model.overtime(for: record),
                canAdd: { model.canAddOvertime(record, slot: $0) },
                add: { overtime = OvertimeRoute(day: record.day, slot: $0) },
                delete: { deleting = $0 }
            )
        }
        .navigationTitle("Chấm công")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingFacilities = true
                } label: {
                    Image(systemName: "qrcode")
                }
                .accessibilityLabel(Text("Mã QR cơ sở"))
            }
        }
        .safeAreaInset(edge: .bottom) { actionBar }
        .task { await model.load() }
        // The day may have changed while the app was in the background.
        .onChange(of: scenePhase) { old, new in
            if old == .background, new != .background {
                Task { await model.refresh() }
            }
        }
        .onChange(of: model.notices) { _, notices in
            guard !notices.isEmpty else { return }
            for notice in notices {
                let (text, kind) = Messages.toast(notice)
                toasts.show(text, kind)
            }
            model.notices = []
        }
        .fullScreenCover(item: $checkIn) { flow in
            CheckInView(model: flow)
        }
        .sheet(item: $overtime) { route in
            OvertimeSheet(attendance: model, day: route.day, slot: route.slot)
        }
        .sheet(isPresented: $isShowingFacilities) {
            FacilityQRSheet(facilities: model.facilities)
        }
        .confirmationDialog(
            "Xóa giờ làm thêm này?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { entry in
            Button("Xóa", role: .destructive) {
                Task { await model.deleteOvertime(entry) }
            }
        } message: { entry in
            Text(verbatim: "\(entry.range.clockText) · \(DateCoding.daySlash(VNTime.day(of: entry.range.start)))")
        }
    }

    private var header: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if model.hasOpenOvernightShift {
                Label(
                    "Ca đêm hôm qua chưa chấm công ra. Máy chủ sẽ tính lần chấm này là một lần chấm vào mới — hãy báo quản lý.",
                    systemImage: "exclamationmark.triangle"
                )
                .textRole(.secondary, color: Theme.Colors.warning.dark)
                .card()
            }
            TimeLackCard(
                month: model.month,
                state: model.timeLack,
                select: { month in Task { await model.select(month: month) } },
                retry: { Task { await model.loadMonthSummary() } },
                latest: model.currentDay.calendarMonth
            )
        }
    }

    private var actionBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if model.isOvertimeAvailable {
                Button {
                    overtime = OvertimeRoute()
                } label: {
                    Label("Làm Thêm", systemImage: "clock.badge.plus")
                }
                .buttonStyle(.lemir(.outlined))
            }
            if model.today.error != nil {
                Button("Thử lại") { Task { await model.refresh() } }
                    .buttonStyle(.lemir(fill: true))
            } else {
                Button {
                    checkIn = model.makeCheckIn { outcome in
                        Task { await model.finish(outcome) }
                    }
                } label: {
                    Label(
                        model.mode == .checkIn ? "Chấm công" : "Chấm công ra",
                        systemImage: model.mode == .checkIn ? "arrow.right.to.line" : "arrow.left.to.line"
                    )
                }
                .buttonStyle(.lemir(fill: true))
                .disabled(!model.canRecord)
            }
        }
        .padding(Theme.Spacing.md)
        .background(.thinMaterial)
    }
}

private struct TimeLackCard: View {
    let month: LocalMonth
    let state: Loadable<TimeLack>
    let select: (LocalMonth) -> Void
    let retry: () -> Void
    let latest: LocalMonth

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            HStack {
                Label("Tổng Quan", systemImage: "hourglass").textRole(.section)
                Spacer()
                MonthStepper(month: month, latest: latest, select: select)
            }
            switch state {
            case .idle, .loading:
                ProgressView().frame(maxWidth: .infinity, minHeight: 90)
            case let .failed(error):
                VStack {
                    Text(Messages.text(error)).textRole(.secondary)
                    Button("Thử lại", action: retry).buttonStyle(.lemir(.outlined, small: true))
                }
            case let .loaded(lack):
                HStack(spacing: Theme.Spacing.sm) {
                    tile("Còn thiếu", lack.remainingMissing, lack.remainingMissing > 0 ? .danger : .success)
                    tile("OT dư", lack.extraOvertime, lack.extraOvertime > 0 ? .debt : .neutral)
                }
                HStack(alignment: .top) {
                    column("Thiếu trước khi bù OT", lack.totalMissing)
                    column("OT đã ghi nhận", lack.overtime)
                    column("OT đã bù", lack.covered)
                }
            }
        }
        .card(padding: Theme.Spacing.sm)
    }

    private func tile(_ title: LocalizedStringKey, _ minutes: Int, _ tone: StatusTone) -> some View {
        VStack(spacing: Theme.Spacing.xxs) {
            Text(title).textRole(.caption)
            Text(DurationText.minutes(minutes))
                .font(.inter(22, .bold, relativeTo: .title2))
                .foregroundStyle(tone.colors.text)
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.sm)
        .background(tone.colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    private func column(_ title: LocalizedStringKey, _ minutes: Int) -> some View {
        VStack(spacing: Theme.Spacing.xxs) {
            Text(DurationText.minutes(minutes)).textRole(.label)
            Text(title).textRole(.caption).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Moves between months, never past the current one.
struct MonthStepper: View {
    let month: LocalMonth
    let latest: LocalMonth
    let select: (LocalMonth) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Button {
                select(month.adding(months: -1))
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel(Text("Tháng trước"))
            Text(DateCoding.monthSlash(month)).textRole(.label).monospacedDigit()
            Button {
                select(month.adding(months: 1))
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(month >= latest)
            .accessibilityLabel(Text("Tháng sau"))
        }
        .frame(minHeight: 34)
    }
}

private struct AttendanceRecordCard: View {
    let record: AttendanceRecord
    let shift: Shift?
    let overtime: RecordOvertime
    let canAdd: (OvertimeSlot) -> Bool
    let add: (OvertimeSlot) -> Void
    let delete: (OvertimeEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                VStack(alignment: .leading) {
                    Text(DateCoding.daySlash(record.day)).textRole(.headline)
                    Text(shiftText).textRole(.caption)
                }
                Spacer()
                if let lack = ShiftTiming.minutes(of: record, shift: shift).lack, lack > 0 {
                    Chip(text: String(localized: "Thiếu giờ: \(DurationText.minutes(lack))"), tone: .danger)
                }
            }
            HStack {
                time("Vào", record.checkIn)
                time("Ra", record.checkOut)
            }
            if !overtime.all.isEmpty || canAdd(.early) || canAdd(.late) {
                Divider()
                ForEach(overtime.all) { entry in
                    HStack {
                        Text(verbatim: "\(entry.range.clockText) · \(DurationText.minutes(entry.minutes))")
                            .textRole(.secondary, color: Theme.Colors.info.dark)
                        Spacer()
                        Button {
                            delete(entry)
                        } label: {
                            Image(systemName: "trash").foregroundStyle(Theme.Colors.error.main)
                        }
                        .accessibilityLabel(Text("Xóa giờ làm thêm"))
                    }
                    .frame(minHeight: 32)
                }
                HStack {
                    if canAdd(.early) {
                        Button("+ OT sớm") { add(.early) }.buttonStyle(.lemir(.outlined, small: true))
                    }
                    if canAdd(.late) {
                        Button("+ OT muộn") { add(.late) }.buttonStyle(.lemir(.outlined, small: true))
                    }
                }
            }
        }
        .card()
    }

    private var shiftText: String {
        guard let shift else { return "—" }
        return "\(shift.name) · \(DateCoding.clock(shift.start)) - \(DateCoding.clock(shift.end))"
    }

    private func time(_ title: LocalizedStringKey, _ date: Date?) -> some View {
        VStack(alignment: .leading) {
            Text(title).textRole(.caption)
            Text(date.map(DateCoding.displayTime) ?? "—").textRole(.headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
