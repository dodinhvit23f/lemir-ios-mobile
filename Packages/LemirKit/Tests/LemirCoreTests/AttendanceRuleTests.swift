import Foundation
import LemirCore
import Testing

private let day = LocalDay(year: 2026, month: 11, day: 17)

private func at(_ hour: Int, _ minute: Int = 0, _ second: Int = 0, offset: Int = 0) -> Date {
    VNTime.date(day.adding(days: offset), TimeOfDay(hour: hour, minute: minute, second: second))
}

private let morning = Shift(id: 1, name: "Sáng", start: TimeOfDay(hour: 8), end: TimeOfDay(hour: 17))
private let night = Shift(id: 2, name: "Đêm", start: TimeOfDay(hour: 22), end: TimeOfDay(hour: 6))
private let shop = Facility(id: 5, name: "Lemir 1", latitude: 21.0, longitude: 105.8, allowDistance: 50)
private let far = Facility(id: 6, name: "Lemir 2", latitude: 21.1, longitude: 105.8, allowDistance: 50)
private let here = Coordinate(latitude: 21.0001, longitude: 105.8)  // about 11 m from `shop`
private let qr = #"{"id":"5","name":"Lemir 1","latitude":21.0,"longitude":105.8}"#

private func record(
    checkIn: Date? = at(8), checkOut: Date? = nil, shift: Int? = 1, day recordDay: LocalDay = day
) -> AttendanceRecord {
    AttendanceRecord(id: 100, day: recordDay, checkIn: checkIn, checkOut: checkOut, shiftID: shift)
}

private func token(_ claims: String) -> String {
    let payload = Data(claims.utf8).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
    return "eyJhbGciOiJIUzI1NiJ9.\(payload).signature"
}

@Suite struct GeoTests {
    @Test func theBoundaryIsOutOfRangeAsOnTheServer() {
        #expect(Geo.isInRange(49.99, allowed: 50))
        #expect(!Geo.isInRange(50.0, allowed: 50))
        let metres = Geo.distance(here, latitude: 21.0, longitude: 105.8)
        #expect(abs(metres - 11.12) < 0.05)
        #expect(Geo.text(11.4) == "11 m")
        #expect(Geo.text(1234) == "1.23 km")
        #expect(Geo.text(11_005) == "11.01 km")
    }

    @Test func sortsInRangeFirstThenNearest() {
        let order = FacilityProximity.sorted([far, shop], from: here)
        #expect(order.map(\.id) == [5, 6])
        #expect(order.map(\.isInRange) == [true, false])
        #expect(FacilityProximity.sorted([far, shop], from: nil).allSatisfy { !$0.isInRange })
    }
}

@Suite struct FacilityQRTests {
    private let now = Date(timeIntervalSince1970: 1_000)

    @Test func readsTheWebPoster() throws {
        #expect(try FacilityQR.facilityID(from: qr, now: now) == 5)
        let numeric = #"{"id":7,"name":"x","latitude":1,"longitude":2}"#
        #expect(try FacilityQR.facilityID(from: numeric, now: now) == 7)
    }

    @Test func readsBackTheCodeItShows() throws {
        #expect(try FacilityQR.facilityID(from: shop.posterPayload, now: now) == shop.id)
    }

    @Test func readsTheServersSignedToken() throws {
        let valid = token(#"{"aud":"FACILITY_QR","sub":"9","exp":2000}"#)
        #expect(try FacilityQR.facilityID(from: valid, now: now) == 9)
        let listed = token(#"{"aud":["FACILITY_QR"],"sub":"9"}"#)
        #expect(try FacilityQR.facilityID(from: listed, now: now) == 9)
        #expect(throws: FacilityQRError.expired) {
            try FacilityQR.facilityID(from: valid, now: Date(timeIntervalSince1970: 3_000))
        }
    }

    @Test(arguments: [
        "", "hello", "{}", #"{"id":"5"}"#, "a.b.c",
        token(#"{"aud":"access","sub":"9"}"#), token(#"{"aud":"FACILITY_QR"}"#),
    ])
    func rejectsOtherCodes(text: String) {
        #expect(throws: FacilityQRError.invalid) { try FacilityQR.facilityID(from: text, now: Date()) }
    }
}

@Suite struct ShiftTimingTests {
    @Test func asksForAReasonOnlyBeyondThirtyMinutes() {
        #expect(ShiftTiming.reasonNeeded(mode: .checkIn, shift: morning, now: at(7, 30)) == nil)
        #expect(ShiftTiming.reasonNeeded(mode: .checkIn, shift: morning, now: at(7, 29, 59)) == .early)
        #expect(ShiftTiming.reasonNeeded(mode: .checkOut, shift: morning, now: at(17, 30)) == nil)
        #expect(ShiftTiming.reasonNeeded(mode: .checkOut, shift: morning, now: at(17, 30, 1)) == .late)
        // An overnight shift ends the morning after the record's day.
        let late = ShiftTiming.reasonNeeded(mode: .checkOut, shift: night, now: at(7, 0, offset: 1), recordDay: day)
        #expect(late == .late)
    }

    @Test func countsLateAndMissingMinutes() {
        let done = ShiftTiming.minutes(of: record(checkIn: at(8, 13, 59), checkOut: at(16, 50)), shift: morning)
        #expect(done == ShiftMinutes(late: 13, worked: 517, lack: 23))
        let open = ShiftTiming.minutes(of: record(checkIn: at(7, 50)), shift: morning)
        #expect(open == ShiftMinutes(late: 0, worked: nil, lack: 0))
        #expect(ShiftTiming.minutes(of: record(), shift: nil).lack == nil)
        #expect([0, 45, 90, 120].map(DurationText.minutes) == ["0m", "45m", "1h 30m", "2h"])
    }
}

@Suite struct CheckInMachineTests {
    private func ready(today: AttendanceRecord? = nil, shifts: [Shift] = [morning]) -> CheckInMachine {
        var machine = CheckInMachine(facilities: [shop, far], shifts: shifts, today: today)
        machine.update(location: here)
        return machine
    }

    @Test func preselectsTheOnlyChoicesAndExplainsWhatIsMissing() {
        var machine = CheckInMachine(facilities: [shop, far], shifts: [morning, night], today: nil)
        #expect(machine.block == .waitingForLocation)
        machine.update(location: Coordinate(latitude: 21, longitude: 105.8, isPrecise: false))
        #expect(machine.block == .impreciseLocation)
        machine.update(location: here)
        #expect(machine.selectedFacilityID == 5)
        #expect(machine.block == .selectShift)
        machine.selectedFacilityID = 6
        #expect(machine.block == .outOfRange)
        machine.startScanning()
        #expect(machine.step == .selecting)
    }

    @Test func locksTheShiftAtCheckOut() {
        let machine = ready(today: record(shift: 2), shifts: [morning, night])
        #expect(machine.mode == .checkOut)
        #expect(machine.lockedShift == night)
        #expect(machine.selectedShiftID == 2)
    }

    @Test func aGoodScanSubmits() {
        var machine = ready()
        machine.startScanning()
        let submission = machine.scanned(qr, now: at(8))
        #expect(submission == CheckInSubmission(facilityID: 5, shiftID: 1, latitude: here.latitude, longitude: here.longitude))
        #expect(machine.step == .submitting)
        #expect(machine.succeeded() == nil)
        #expect(machine.step == .done)
    }

    @Test func rejectsTheWrongPoster() {
        var machine = ready()
        machine.startScanning()
        #expect(machine.scanned(#"{"id":6,"name":"x","latitude":1,"longitude":1}"#, now: at(8)) == nil)
        #expect(machine.problem == .wrongFacility)
        machine.startScanning()
        #expect(machine.scanned(#"{"id":77,"name":"x","latitude":1,"longitude":1}"#, now: at(8)) == nil)
        #expect(machine.problem == .facilityNotAssigned)
        #expect(machine.step == .selecting)
    }

    @Test func rechecksDistanceAtScanTime() {
        var machine = ready()
        machine.startScanning()
        machine.update(location: Coordinate(latitude: 21.01, longitude: 105.8))
        #expect(machine.scanned(qr, now: at(8)) == nil)
        guard case .tooFar = machine.problem else {
            Issue.record("expected too far")
            return
        }
    }

    @Test func anEarlyArrivalNeedsAReasonAndMayLogOvertime() {
        var machine = ready()
        machine.startScanning()
        #expect(machine.scanned(qr, now: at(6)) == nil)
        #expect(machine.step == .reason(.early))
        #expect(machine.submitReason() == nil)
        #expect(machine.problem == .reasonRequired)
        machine.choice = .overtime
        machine.reason = String(repeating: "a", count: 101)
        #expect(machine.submitReason() == nil)
        #expect(machine.problem == .reasonTooLong(maximum: 100))
        machine.reason = "  Cắm hoa sớm  "
        #expect(machine.submitReason()?.reason == "Cắm hoa sớm")
        #expect(machine.succeeded() == "Cắm hoa sớm")
    }

    @Test func theServerMayAskForAReason() {
        var machine = ready()
        machine.startScanning()
        _ = machine.scanned(qr, now: at(8))
        machine.failed(.code("ERROR_ATTENDANCE_021"))
        #expect(machine.step == .reason(.late))
        #expect(machine.problem == nil)
        machine.reason = "bận"
        _ = machine.submitReason()
        machine.failed(.offline)
        #expect(machine.step == .reason(.late))
        #expect(machine.problem == .server(.offline))
        machine.back()
        #expect(machine.step == .selecting)
        #expect(machine.reason.isEmpty)
    }

    @Test func otherFailuresReturnToSelection() {
        var machine = ready()
        machine.startScanning()
        _ = machine.scanned(qr, now: at(8))
        machine.failed(.code("ERROR_ATTENDANCE_002"))
        #expect(machine.step == .selecting)
        #expect(machine.problem == .server(.code("ERROR_ATTENDANCE_002")))
    }
}

@Suite struct OvertimePlannerTests {
    private let now = at(12, 0, offset: 1)
    private let worked = record(checkIn: at(7, 10, 30), checkOut: at(19, 45))

    private func entry(_ id: Int, _ start: Date, _ end: Date) -> OvertimeEntry {
        OvertimeEntry(id: id, attendanceID: 100, range: TimeRange(start: start, end: end))
    }

    @Test func suggestsRangesAroundTheShift() {
        #expect(OvertimePlanner.earlyRange(worked, morning) == TimeRange(start: at(7, 10), end: at(8)))
        #expect(OvertimePlanner.lateRange(worked, morning) == TimeRange(start: at(17), end: at(19, 45)))
        #expect(OvertimePlanner.earlyRange(record(), morning) == nil)
        #expect(OvertimePlanner.lateRange(record(), morning) == nil)
    }

    @Test func splitsAtMidnight() {
        let parts = OvertimePlanner.splitByDay(TimeRange(start: at(17), end: at(2, 0, offset: 1)))
        #expect(parts == [
            TimeRange(start: at(17), end: at(0, 0, offset: 1)),
            TimeRange(start: at(0, 0, offset: 1), end: at(2, 0, offset: 1)),
        ])
        #expect(parts[0].clockText == "17:00 - 24:00")
        #expect(parts.map(\.minutes) == [420, 120])
    }

    @Test func groupsOneEntryPerSide() {
        let entries = [
            entry(2, at(17), at(18)), entry(1, at(7), at(8)), entry(3, at(18), at(19)),
        ]
        let grouped = OvertimePlanner.group(entries, records: [worked], shifts: [morning])[100]
        #expect(grouped?.early?.id == 1)
        #expect(grouped?.late?.id == 2)
        #expect(grouped?.extra.map(\.id) == [3])
        let unknownShift = OvertimePlanner.group(entries, records: [worked], shifts: [])[100]
        #expect(unknownShift?.early?.id == 1 && unknownShift?.late?.id == 2)
    }

    private func plan(
        _ input: OvertimeInput,
        record: AttendanceRecord? = nil,
        logged: RecordOvertime = RecordOvertime(),
        next: RecordOvertime = RecordOvertime()
    ) throws(OvertimeIssue) -> [OvertimeRequest] {
        try OvertimePlanner.plan(
            input, record: record ?? worked, shift: morning, logged: logged, nextDayLogged: next, now: now
        )
    }

    private func input(_ start: Int, _ end: Int, reason: String = "") -> OvertimeInput {
        OvertimeInput(day: day, start: TimeOfDay(hour: start), end: TimeOfDay(hour: end), reason: reason)
    }

    @Test func plansASingleEntry() throws {
        #expect(try plan(input(17, 19, reason: " giao hoa ")) == [
            OvertimeRequest(range: TimeRange(start: at(17), end: at(19)), reason: "giao hoa"),
        ])
        // 00:00 as an end means the following midnight.
        #expect(try plan(input(20, 0)).first?.range.end == at(0, 0, offset: 1))
    }

    @Test func plansAnOvernightPairWithOneReason() throws {
        var overnight = OvertimeInput(day: day, end: TimeOfDay(hour: 2), isOvernight: true, reason: "tiệc")
        let requests = try plan(overnight)
        #expect(requests.map(\.range.start) == [at(17), at(0, 0, offset: 1)])
        #expect(requests.map(\.reason) == ["tiệc", nil])
        overnight.end = TimeOfDay(hour: 9)
        #expect(throws: OvertimeIssue.overlapsNextShift) { try plan(overnight) }
        overnight.end = TimeOfDay(hour: 2)
        let taken = RecordOvertime(early: entry(1, at(7), at(8)))
        #expect(throws: OvertimeIssue.slotTaken(.early)) { try plan(overnight, next: taken) }
    }

    @Test func refusesWhatTheServerWould() {
        #expect(throws: OvertimeIssue.endNotAfterStart) { try plan(input(19, 17)) }
        #expect(throws: OvertimeIssue.missingTimes) { try plan(OvertimeInput(day: day)) }
        #expect(throws: OvertimeIssue.noCheckOut) { try plan(input(17, 19), record: record()) }
        #expect(throws: OvertimeIssue.slotTaken(.late)) {
            try plan(input(17, 19), logged: RecordOvertime(late: entry(1, at(17), at(18))))
        }
        #expect(throws: OvertimeIssue.reasonTooLong(maximum: 100)) {
            try plan(input(17, 19, reason: String(repeating: "x", count: 101)))
        }
        var old = input(17, 19)
        old.day = day.adding(days: -14)
        #expect(throws: OvertimeIssue.outsideWindow(days: 14)) { try plan(old) }
        var tomorrow = input(17, 19)
        tomorrow.day = day.adding(days: 1)
        #expect(throws: OvertimeIssue.inFuture) {
            try plan(tomorrow, record: record(checkOut: at(20, 0, offset: 1), day: day.adding(days: 1)))
        }
    }
}
