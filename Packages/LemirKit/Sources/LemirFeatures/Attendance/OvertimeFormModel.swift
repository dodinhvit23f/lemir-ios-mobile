import Foundation
import LemirCore
import Observation

public enum OvertimeFormProblem: Equatable, Sendable {
    case invalid(OvertimeIssue)
    case failed(AppError, posted: Int)
}

/// A range the record itself implies, offered for one-tap filling.
public struct OvertimeSuggestion: Identifiable, Equatable, Sendable {
    public var slot: OvertimeSlot
    public var range: TimeRange

    public var id: OvertimeSlot { slot }
}

/// Logging overtime by hand for one of the last two weeks.
@MainActor @Observable
public final class OvertimeFormModel {
    public var input: OvertimeInput
    public private(set) var record: Loadable<AttendanceRecord?> = .idle
    public private(set) var logged = RecordOvertime()
    public private(set) var isSaving = false
    /// Set once every entry has been saved.
    public private(set) var isSaved = false
    public var problem: OvertimeFormProblem?

    private let shifts: [Shift]
    private let preferred: OvertimeSlot?
    private let repository: any AttendanceRepository
    private let service: OvertimeService
    private let now: @Sendable () -> Date

    public init(
        day: LocalDay? = nil,
        slot: OvertimeSlot? = nil,
        shifts: [Shift],
        repository: any AttendanceRepository,
        service: OvertimeService,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        input = OvertimeInput(day: day ?? VNTime.day(of: now()))
        preferred = slot
        self.shifts = shifts
        self.repository = repository
        self.service = service
        self.now = now
    }

    public var selectableDays: ClosedRange<LocalDay> {
        let today = VNTime.day(of: now())
        return today.adding(days: -OvertimePlanner.backdateDays)...today
    }

    public var shift: Shift? {
        guard let record = record.value ?? nil else { return nil }
        return shifts.first { $0.id == record.shiftID }
    }

    public var canBeOvernight: Bool { shift.map { !$0.isOvernight } ?? false }

    public var suggestions: [OvertimeSuggestion] {
        guard let record = record.value ?? nil, let shift else { return [] }
        var result: [OvertimeSuggestion] = []
        if !logged.isTaken(.early), let range = OvertimePlanner.earlyRange(record, shift) {
            result.append(OvertimeSuggestion(slot: .early, range: range))
        }
        if !logged.isTaken(.late), let range = OvertimePlanner.lateRange(record, shift) {
            result.append(OvertimeSuggestion(slot: .late, range: range))
        }
        return result
    }

    public func apply(_ range: TimeRange) {
        // A range passing midnight is cut there; the rest belongs to the next day.
        let first = OvertimePlanner.splitByDay(range).first ?? range
        input.isOvernight = false
        input.start = VNTime.time(of: first.start)
        input.end = VNTime.time(of: first.end)
        problem = nil
    }

    /// Call from a task keyed on `input.day`.
    public func loadDay() async {
        let day = input.day
        record = .loading
        logged = RecordOvertime()
        do {
            let found = try await repository.record(on: day)
            guard day == input.day else { return }
            record = .loaded(found)
            if !canBeOvernight { input.isOvernight = false }
            if let found {
                let existing = await service.recordOvertime(found, shift: shift)
                guard day == input.day else { return }
                logged = existing
            }
            if let preferred, input.start == nil,
               let suggestion = suggestions.first(where: { $0.slot == preferred }) {
                apply(suggestion.range)
            }
        } catch {
            if day == input.day { record = .failed(AppError(error)) }
        }
    }

    public func save() async {
        guard !isSaving, !isSaved, let found = record.value else { return }
        isSaving = true
        defer { isSaving = false }
        problem = nil

        var nextDayLogged = RecordOvertime()
        if input.isOvernight {
            let next = input.day.adding(days: 1)
            if let nextRecord = try? await repository.record(on: next) {
                let nextShift = shifts.first { $0.id == nextRecord.shiftID }
                nextDayLogged = await service.recordOvertime(nextRecord, shift: nextShift)
            }
        }
        do {
            let requests = try OvertimePlanner.plan(
                input, record: found, shift: shift, logged: logged, nextDayLogged: nextDayLogged, now: now()
            )
            let result = await service.post(requests)
            if let failure = result.failure {
                problem = .failed(failure, posted: result.posted)
            } else {
                isSaved = true
            }
        } catch {
            problem = .invalid(error)
        }
    }
}
