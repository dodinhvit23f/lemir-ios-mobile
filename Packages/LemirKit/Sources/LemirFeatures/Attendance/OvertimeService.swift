import Foundation
import LemirCore

public struct OvertimePostResult: Equatable, Sendable {
    /// Entries saved before any failure; they are not rolled back.
    public var posted: Int
    public var failure: AppError?
}

public enum OvertimeFollowUp: Equatable, Sendable {
    /// Chosen at check-in; will be logged after check-out.
    case remembered
    case logged(crossesMidnight: Bool)
    case slotAlreadyTaken
    /// The check-out never appeared, so nothing could be logged.
    case checkOutNotVisible
    case failed(AppError, posted: Int)
}

/// Overtime that is derived from a check-in or check-out.
public struct OvertimeService: Sendable {
    static let attempts = 6
    private static let pendingKey = "pendingOvertime"

    private let repository: any AttendanceRepository
    private let store: any KeyValueStore
    private let account: String
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        repository: any AttendanceRepository,
        store: any KeyValueStore,
        account: String,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.repository = repository
        self.store = store
        self.account = account
        self.sleep = sleep
    }

    public var pending: PendingOvertime? {
        guard let data = store.data(forKey: Self.pendingKey),
              let value = try? JSONDecoder().decode(PendingOvertime.self, from: data),
              value.account == account
        else { return nil }
        return value
    }

    public func remember(reason: String, day: LocalDay) {
        let value = PendingOvertime(day: day, reason: reason, account: account)
        store.set(try? JSONEncoder().encode(value), forKey: Self.pendingKey)
    }

    public func forgetPending() {
        store.set(nil, forKey: Self.pendingKey)
    }

    /// Posts one at a time and stops at the first failure.
    public func post(_ requests: [OvertimeRequest]) async -> OvertimePostResult {
        var posted = 0
        for request in requests {
            do {
                try await repository.add(request)
                posted += 1
            } catch {
                return OvertimePostResult(posted: posted, failure: AppError(error))
            }
        }
        return OvertimePostResult(posted: posted, failure: nil)
    }

    /// The server saves attendance asynchronously, so poll until the record
    /// satisfies `condition`. Returns the last record seen.
    public func waitForRecord(
        on day: LocalDay, until condition: @Sendable (AttendanceRecord) -> Bool
    ) async -> (record: AttendanceRecord?, satisfied: Bool) {
        var last: AttendanceRecord?
        for attempt in 0..<Self.attempts {
            if let record = try? await repository.record(on: day) {
                last = record
                if condition(record) { return (record, true) }
            }
            if attempt < Self.attempts - 1 {
                do { try await sleep(.seconds(1)) } catch { break }
            }
        }
        return (last, false)
    }

    /// Logs the early overtime remembered at check-in and the late overtime chosen
    /// at check-out. Returns nil when there was nothing to log.
    public func afterCheckOut(
        day: LocalDay, shift: Shift, lateReason: String?, submittedAt: Date
    ) async -> [OvertimeFollowUp] {
        var early = pending
        if let value = early, value.day != day {
            // Left over from another day.
            forgetPending()
            early = nil
        }
        guard early != nil || lateReason != nil else { return [] }

        // An older check-out (from a repeated check-out) does not count.
        let notBefore = ShiftTiming.flooredToMinute(submittedAt)
        let (record, found) = await waitForRecord(on: day) { record in
            record.checkOut.map { $0 >= notBefore } ?? false
        }
        defer { if early != nil { forgetPending() } }
        guard found, let record else { return [.checkOutNotVisible] }

        let logged = await recordOvertime(record, shift: shift)
        var requests: [OvertimeRequest] = []
        var slotTaken = false
        var crossesMidnight = false

        if let early, let range = OvertimePlanner.earlyRange(record, shift) {
            if logged.early != nil {
                slotTaken = true
            } else {
                requests += OvertimePlanner.requests([range], reason: early.reason)
            }
        }
        if let lateReason, let range = OvertimePlanner.lateRange(record, shift) {
            if logged.late != nil {
                slotTaken = true
            } else {
                // Only the part before midnight; the rest belongs to the next day's record.
                let parts = OvertimePlanner.splitByDay(range)
                crossesMidnight = parts.count > 1
                requests += OvertimePlanner.requests(Array(parts.prefix(1)), reason: lateReason)
            }
        }

        var outcomes: [OvertimeFollowUp] = slotTaken ? [.slotAlreadyTaken] : []
        guard !requests.isEmpty else { return outcomes }
        let result = await post(requests)
        if let failure = result.failure {
            outcomes.append(.failed(failure, posted: result.posted))
        } else {
            outcomes.append(.logged(crossesMidnight: crossesMidnight))
        }
        return outcomes
    }

    /// Empty when the list cannot be loaded: the server still enforces the limit.
    public func recordOvertime(_ record: AttendanceRecord, shift: Shift?) async -> RecordOvertime {
        guard let entries = try? await repository.overtimes(month: record.day.calendarMonth) else {
            return RecordOvertime()
        }
        let shifts = shift.map { [$0] } ?? []
        return OvertimePlanner.group(entries, records: [record], shifts: shifts)[record.id] ?? RecordOvertime()
    }
}
