import Foundation
import LemirCore
import Observation

public struct CheckInOutcome: Equatable, Sendable {
    public var mode: AttendanceMode
    public var day: LocalDay
    public var shift: Shift
    public var overtimeReason: String?
    public var submittedAt: Date
    /// False when the connection dropped, so the server may or may not have it.
    public var isConfirmed = true
}

/// Runs the side effects around `CheckInMachine`: location, submission, result.
@MainActor @Observable
public final class CheckInModel: Identifiable {
    public var machine: CheckInMachine
    public private(set) var locationProblem: LocationUpdate?

    private let repository: any AttendanceRepository
    private let location: any LocationProviding
    private let now: @Sendable () -> Date
    private let onSuccess: (CheckInOutcome) -> Void

    public init(
        machine: CheckInMachine,
        repository: any AttendanceRepository,
        location: any LocationProviding,
        now: @escaping @Sendable () -> Date = { Date() },
        onSuccess: @escaping (CheckInOutcome) -> Void
    ) {
        self.machine = machine
        self.repository = repository
        self.location = location
        self.now = now
        self.onSuccess = onSuccess
    }

    /// Follows the user's position until cancelled.
    public func trackLocation() async {
        for await update in location.updates() {
            if case let .fix(coordinate) = update {
                machine.update(location: coordinate)
                locationProblem = nil
            } else {
                locationProblem = update
            }
        }
    }

    public func scanned(_ text: String) async {
        if let submission = machine.scanned(text, now: now()) {
            await send(submission)
        }
    }

    public func submitReason() async {
        if let submission = machine.submitReason() {
            await send(submission)
        }
    }

    private func send(_ submission: CheckInSubmission) async {
        let submittedAt = now()
        var isConfirmed = true
        do {
            try await repository.submit(submission)
        } catch {
            let failure = AppError(error)
            guard failure == .outcomeUnknown else {
                machine.failed(failure)
                return
            }
            // Sending again could turn a recorded check-in into a check-out, so
            // end the flow and look at the history instead.
            isConfirmed = false
        }
        let overtimeReason = machine.succeeded()
        guard let shift = machine.shifts.first(where: { $0.id == submission.shiftID }) else { return }
        onSuccess(CheckInOutcome(
            mode: machine.mode,
            day: VNTime.day(of: submittedAt),
            shift: shift,
            overtimeReason: overtimeReason,
            submittedAt: submittedAt,
            isConfirmed: isConfirmed
        ))
    }
}
