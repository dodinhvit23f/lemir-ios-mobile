import Foundation

public struct CheckInSubmission: Equatable, Sendable {
    public var facilityID: Int
    public var shiftID: Int
    public var latitude: Double
    public var longitude: Double
    public var reason: String?

    public init(facilityID: Int, shiftID: Int, latitude: Double, longitude: Double, reason: String? = nil) {
        self.facilityID = facilityID
        self.shiftID = shiftID
        self.latitude = latitude
        self.longitude = longitude
        self.reason = reason
    }
}

public enum ReasonChoice: Equatable, Sendable {
    case reasonOnly
    /// The reason also logs the extra time as overtime.
    case overtime
}

/// What stops the user from moving on to the scanner.
public enum CheckInBlock: Equatable, Sendable {
    case waitingForLocation
    case impreciseLocation
    case noFacility
    case selectFacility
    case outOfRange
    case noShift
    case selectShift
}

public enum CheckInProblem: Equatable, Sendable {
    case invalidQR
    case expiredQR
    case facilityNotAssigned
    case wrongFacility
    case tooFar(metres: Int)
    case reasonRequired
    case reasonTooLong(maximum: Int)
    case server(AppError)
}

/// The check-in / check-out flow: choose, scan, give a reason if needed, submit.
public struct CheckInMachine: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case selecting
        case scanning
        case reason(ReasonKind)
        case submitting
        case done
    }

    public static let reasonLimit = 500
    public static let overtimeReasonLimit = 100

    public let mode: AttendanceMode
    public let facilities: [Facility]
    public let shifts: [Shift]
    public let today: AttendanceRecord?
    public private(set) var step = Step.selecting
    public private(set) var problem: CheckInProblem?
    public private(set) var location: Coordinate?
    public var selectedFacilityID: Int?
    public var selectedShiftID: Int?
    public var reason = ""
    public var choice = ReasonChoice.reasonOnly

    private var pending: CheckInSubmission?
    private var reasonKind: ReasonKind?

    public init(facilities: [Facility], shifts: [Shift], today: AttendanceRecord?) {
        mode = AttendanceMode(today: today)
        self.facilities = facilities
        self.shifts = shifts
        self.today = today
        preselect()
    }

    /// At check-out the shift must be the one used at check-in, if still offered.
    public var lockedShift: Shift? {
        guard mode == .checkOut, let id = today?.shiftID else { return nil }
        return shifts.first { $0.id == id }
    }

    public var selectedShift: Shift? { shifts.first { $0.id == selectedShiftID } }
    public var selectedFacility: Facility? { facilities.first { $0.id == selectedFacilityID } }
    public var proximities: [FacilityProximity] { FacilityProximity.sorted(facilities, from: location) }

    public var block: CheckInBlock? {
        if facilities.isEmpty { return .noFacility }
        guard let location else { return .waitingForLocation }
        if !location.isPrecise { return .impreciseLocation }
        guard let facility = selectedFacility else { return .selectFacility }
        if !isInRange(facility, from: location) { return .outOfRange }
        if shifts.isEmpty { return .noShift }
        if selectedShift == nil { return .selectShift }
        return nil
    }

    public mutating func update(location: Coordinate) {
        self.location = location
        preselect()
    }

    private mutating func preselect() {
        if selectedFacilityID == nil {
            if facilities.count == 1 {
                selectedFacilityID = facilities[0].id
            } else {
                let near = proximities.filter(\.isInRange)
                if near.count == 1 { selectedFacilityID = near[0].id }
            }
        }
        if let lockedShift {
            selectedShiftID = lockedShift.id
        } else if selectedShiftID == nil {
            if let id = today?.shiftID, shifts.contains(where: { $0.id == id }) {
                selectedShiftID = id
            } else if shifts.count == 1 {
                selectedShiftID = shifts[0].id
            }
        }
    }

    public mutating func startScanning() {
        guard step == .selecting, block == nil else { return }
        problem = nil
        step = .scanning
    }

    /// - Returns: what to submit, or nil when the flow stops here.
    public mutating func scanned(_ text: String, now: Date) -> CheckInSubmission? {
        guard step == .scanning else { return nil }
        let id: Int
        do {
            id = try FacilityQR.facilityID(from: text, now: now)
        } catch {
            return reject(error == .expired ? .expiredQR : .invalidQR)
        }
        guard let facility = facilities.first(where: { $0.id == id }) else { return reject(.facilityNotAssigned) }
        guard facility.id == selectedFacilityID else { return reject(.wrongFacility) }
        guard let location, let shift = selectedShift else { return reject(nil) }
        // The user may have walked away since choosing.
        guard isInRange(facility, from: location) else {
            let metres = Geo.distance(location, latitude: facility.latitude, longitude: facility.longitude)
            return reject(.tooFar(metres: Int(metres)))
        }
        let submission = CheckInSubmission(
            facilityID: facility.id,
            shiftID: shift.id,
            latitude: location.latitude,
            longitude: location.longitude
        )
        pending = submission
        if let kind = ShiftTiming.reasonNeeded(mode: mode, shift: shift, now: now, recordDay: today?.day) {
            reasonKind = kind
            step = .reason(kind)
            return nil
        }
        step = .submitting
        return submission
    }

    public var reasonMaximum: Int {
        choice == .overtime ? Self.overtimeReasonLimit : Self.reasonLimit
    }

    public mutating func submitReason() -> CheckInSubmission? {
        guard case .reason = step, var submission = pending else { return nil }
        let text = reason.trimmed
        if text.isEmpty {
            problem = .reasonRequired
            return nil
        }
        if text.count > reasonMaximum {
            problem = .reasonTooLong(maximum: reasonMaximum)
            return nil
        }
        problem = nil
        submission.reason = text
        pending = submission
        step = .submitting
        return submission
    }

    public mutating func failed(_ error: AppError) {
        guard step == .submitting else { return }
        // The server's clock decides; it may ask for a reason the pre-check did not.
        let asked: ReasonKind? = error.has("ERROR_ATTENDANCE_020") ? .early
            : error.has("ERROR_ATTENDANCE_021") ? .late : nil
        if let asked {
            reasonKind = asked
            step = .reason(asked)
            problem = pending?.reason == nil ? nil : .server(error)
        } else if let reasonKind, pending?.reason != nil {
            step = .reason(reasonKind)
            problem = .server(error)
        } else {
            _ = reject(.server(error))
        }
    }

    /// - Returns: the overtime reason when the user chose to log overtime.
    public mutating func succeeded() -> String? {
        guard step == .submitting else { return nil }
        step = .done
        return choice == .overtime ? pending?.reason : nil
    }

    public mutating func back() {
        switch step {
        case .scanning:
            step = .selecting
        case .reason:
            _ = reject(nil)
        default:
            return
        }
        problem = nil
    }

    private mutating func reject(_ problem: CheckInProblem?) -> CheckInSubmission? {
        self.problem = problem
        pending = nil
        reasonKind = nil
        reason = ""
        choice = .reasonOnly
        step = .selecting
        return nil
    }

    private func isInRange(_ facility: Facility, from location: Coordinate) -> Bool {
        let metres = Geo.distance(location, latitude: facility.latitude, longitude: facility.longitude)
        return Geo.isInRange(metres, allowed: facility.allowDistance)
    }
}
