import Foundation
import LemirCore
import Observation

public enum AttendanceNotice: Equatable, Sendable {
    case checkedIn
    case checkedOut
    /// Accepted by the server but not visible in the list yet.
    case stillProcessing
    /// The connection dropped and the record has not appeared.
    case unconfirmed
    case overtime(OvertimeFollowUp)
    case overtimeDeleted
    case failure(AppError)
}

/// The signed-in employee's own attendance screen.
@MainActor @Observable
public final class AttendanceModel {
    public typealias Records = PagedListModel<LocalMonth, AttendanceRecord>
    static let pageSize = 30

    public let records: Records
    public private(set) var facilities: [Facility] = []
    public private(set) var shifts: [Shift] = []
    public private(set) var today: Loadable<AttendanceRecord?> = .idle
    public private(set) var timeLack: Loadable<TimeLack> = .idle
    private var monthEntries: [OvertimeEntry] = []
    /// False for tenants the server does not offer overtime to.
    public private(set) var isOvertimeAvailable = true
    /// Yesterday's overnight shift still has no check-out. The server only looks at
    /// today's record, so checking out now would start a new one.
    public private(set) var hasOpenOvernightShift = false
    public var notices: [AttendanceNotice] = []

    public let overtimeService: OvertimeService
    private let repository: any AttendanceRepository
    private let location: any LocationProviding
    private let now: @Sendable () -> Date
    private var monthGeneration = 0

    public init(
        repository: any AttendanceRepository,
        location: any LocationProviding,
        overtimeService: OvertimeService,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.repository = repository
        self.location = location
        self.overtimeService = overtimeService
        self.now = now
        records = Records(query: VNTime.day(of: now()).calendarMonth) { month, page in
            try await repository.records(from: month.firstDay, to: month.lastDay, page: page, size: Self.pageSize)
        }
    }

    public var month: LocalMonth { records.query }
    public var currentDay: LocalDay { VNTime.day(of: now()) }
    public var mode: AttendanceMode { AttendanceMode(today: today.value ?? nil) }
    /// Checking in needs the facilities, the shifts and today's record.
    public var canRecord: Bool { today.value != nil && !facilities.isEmpty }

    public func shift(_ id: Int?) -> Shift? {
        shifts.first { $0.id == id }
    }

    public func load() async {
        async let list: Void = records.start()
        async let setup: Void = loadSetup()
        async let day: Void = loadToday()
        async let month: Void = loadMonthSummary()
        _ = await (list, setup, day, month)
    }

    public func refresh() async {
        async let list: Void = records.refresh()
        async let setup: Void = loadSetup()
        async let day: Void = loadToday()
        async let month: Void = loadMonthSummary()
        _ = await (list, setup, day, month)
    }

    public func select(month: LocalMonth) async {
        guard month != records.query else { return }
        monthEntries = []
        timeLack = .idle
        async let list: Void = records.apply(month)
        async let summary: Void = loadMonthSummary()
        _ = await (list, summary)
    }

    private func loadSetup() async {
        do {
            async let facilities = repository.facilities()
            async let shifts = repository.shifts()
            let (loadedFacilities, loadedShifts) = try await (facilities, shifts)
            self.facilities = loadedFacilities.filter(\.isActive)
            self.shifts = loadedShifts
        } catch {
            report(error)
        }
    }

    private func loadToday() async {
        if today.value == nil { today = .loading }
        do {
            let day = currentDay
            let record = try await repository.record(on: day)
            today = .loaded(record)
            if record == nil {
                let yesterday = try await repository.record(on: day.adding(days: -1))
                hasOpenOvernightShift = yesterday.map { previous in
                    previous.checkIn != nil && previous.checkOut == nil
                        && shift(previous.shiftID)?.isOvernight != false
                } ?? false
            } else {
                hasOpenOvernightShift = false
            }
        } catch {
            today = .failed(AppError(error))
        }
    }

    /// Time lack and overtime of the selected month.
    public func loadMonthSummary() async {
        monthGeneration += 1
        let current = monthGeneration
        let month = records.query
        if timeLack.value == nil { timeLack = .loading }
        do {
            let value = try await repository.timeLack(month: month)
            if current == monthGeneration { timeLack = .loaded(value) }
        } catch {
            if current == monthGeneration { timeLack = .failed(AppError(error)) }
        }
        guard isOvertimeAvailable else { return }
        do {
            let entries = try await repository.overtimes(month: month)
            if current == monthGeneration { monthEntries = entries }
        } catch {
            if AppError(error).has("ERROR_ATTENDANCE_022") { isOvertimeAvailable = false }
        }
    }

    /// A record's overtime. Computed on demand because rows and entries load separately.
    public func overtime(for record: AttendanceRecord) -> RecordOvertime {
        OvertimePlanner.group(monthEntries, records: [record], shifts: shifts)[record.id] ?? RecordOvertime()
    }

    /// Whether the row may offer to add overtime on `slot`.
    public func canAddOvertime(_ record: AttendanceRecord, slot: OvertimeSlot) -> Bool {
        guard isOvertimeAvailable, let shift = shift(record.shiftID), record.checkOut != nil,
              OvertimePlanner.isLoggable(record.day, today: currentDay),
              !overtime(for: record).isTaken(slot)
        else { return false }
        return slot == .early
            ? OvertimePlanner.earlyRange(record, shift) != nil
            : OvertimePlanner.lateRange(record, shift) != nil
    }

    public func makeCheckIn(onSuccess: @escaping (CheckInOutcome) -> Void) -> CheckInModel {
        CheckInModel(
            machine: CheckInMachine(facilities: facilities, shifts: shifts, today: today.value ?? nil),
            repository: repository,
            location: location,
            now: now,
            onSuccess: onSuccess
        )
    }

    public func makeOvertimeForm(day: LocalDay?, slot: OvertimeSlot?) -> OvertimeFormModel {
        OvertimeFormModel(
            day: day,
            slot: slot,
            shifts: shifts,
            repository: repository,
            service: overtimeService,
            now: now
        )
    }

    /// Follows up on an accepted check-in or check-out. Keeps running after the
    /// sheet closes, so it belongs here rather than in the sheet's model.
    public func finish(_ outcome: CheckInOutcome) async {
        if !outcome.isConfirmed {
            let since = ShiftTiming.flooredToMinute(outcome.submittedAt)
            let mode = outcome.mode
            let (_, visible) = await overtimeService.waitForRecord(on: outcome.day) { record in
                let stamp = mode == .checkIn ? record.checkIn : record.checkOut
                return stamp.map { $0 >= since } ?? false
            }
            guard visible else {
                notices.append(.unconfirmed)
                await refresh()
                return
            }
        }
        notices.append(outcome.mode == .checkIn ? .checkedIn : .checkedOut)
        if outcome.mode == .checkIn {
            if let reason = outcome.overtimeReason {
                overtimeService.remember(reason: reason, day: outcome.day)
                notices.append(.overtime(.remembered))
            }
            let since = ShiftTiming.flooredToMinute(outcome.submittedAt)
            let (_, visible) = await overtimeService.waitForRecord(on: outcome.day) { record in
                record.checkIn.map { $0 >= since } ?? false
            }
            if !visible { notices.append(.stillProcessing) }
        } else {
            let results = await overtimeService.afterCheckOut(
                day: outcome.day,
                shift: outcome.shift,
                lateReason: outcome.overtimeReason,
                submittedAt: outcome.submittedAt
            )
            if results.isEmpty {
                let since = ShiftTiming.flooredToMinute(outcome.submittedAt)
                let (_, visible) = await overtimeService.waitForRecord(on: outcome.day) { record in
                    record.checkOut.map { $0 >= since } ?? false
                }
                if !visible { notices.append(.stillProcessing) }
            }
            notices += results.map(AttendanceNotice.overtime)
        }
        await refresh()
    }

    public func deleteOvertime(_ entry: OvertimeEntry) async {
        do {
            try await repository.deleteOvertime(id: entry.id)
            notices.append(.overtimeDeleted)
        } catch {
            report(error)
        }
        await loadMonthSummary()
    }

    private func report(_ error: any Error) {
        let failure = AppError(error)
        if failure != .cancelled { notices.append(.failure(failure)) }
    }
}
