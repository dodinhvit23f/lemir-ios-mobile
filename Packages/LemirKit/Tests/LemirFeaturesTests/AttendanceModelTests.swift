import Foundation
import LemirCore
import LemirFeatures
import LemirTestSupport
import Testing

private let day = LocalDay(year: 2026, month: 11, day: 17)

private func at(_ hour: Int, _ minute: Int = 0, offset: Int = 0) -> Date {
    VNTime.date(day.adding(days: offset), TimeOfDay(hour: hour, minute: minute))
}

private let morning = Shift(id: 1, name: "Sáng", start: TimeOfDay(hour: 8), end: TimeOfDay(hour: 17))
private let shop = Facility(id: 5, name: "Lemir 1", latitude: 21.0, longitude: 105.8, allowDistance: 50)

private func record(checkIn: Date? = at(7), checkOut: Date? = nil) -> AttendanceRecord {
    AttendanceRecord(id: 100, day: day, checkIn: checkIn, checkOut: checkOut, shiftID: 1)
}

private func service(
    _ repository: FakeAttendanceRepository, store: InMemoryKeyValueStore = InMemoryKeyValueStore(), account: String = "thu"
) -> OvertimeService {
    OvertimeService(repository: repository, store: store, account: account, sleep: { _ in })
}

@Suite struct OvertimeServiceTests {
    @Test func waitsForTheCheckOutThenLogsEarlyAndLateOvertime() async {
        let repository = FakeAttendanceRepository()
        await repository.set(records: [record(), nil, record(checkOut: at(18))], on: day)
        let overtime = service(repository)
        overtime.remember(reason: "sớm", day: day)
        let results = await overtime.afterCheckOut(day: day, shift: morning, lateReason: "muộn", submittedAt: at(18))
        #expect(results == [.logged(crossesMidnight: false)])
        #expect(await repository.posted == [
            OvertimeRequest(range: TimeRange(start: at(7), end: at(8)), reason: "sớm"),
            OvertimeRequest(range: TimeRange(start: at(17), end: at(18)), reason: "muộn"),
        ])
        #expect(overtime.pending == nil)
    }

    @Test func anOldCheckOutDoesNotCount() async {
        let repository = FakeAttendanceRepository()
        await repository.set(records: [record(checkOut: at(12))], on: day)
        let results = await service(repository)
            .afterCheckOut(day: day, shift: morning, lateReason: "muộn", submittedAt: at(18))
        #expect(results == [.checkOutNotVisible])
        #expect(await repository.recordCalls == 6)
        #expect(await repository.posted.isEmpty)
    }

    @Test func skipsASideThatIsAlreadyLogged() async {
        let repository = FakeAttendanceRepository()
        await repository.set(records: [record(checkOut: at(18))], on: day)
        await repository.set(overtimes: [
            OvertimeEntry(id: 1, attendanceID: 100, range: TimeRange(start: at(17), end: at(17, 30))),
        ])
        let results = await service(repository)
            .afterCheckOut(day: day, shift: morning, lateReason: "muộn", submittedAt: at(18))
        #expect(results == [.slotAlreadyTaken])
    }

    @Test func reportsPartialSuccess() async {
        let repository = FakeAttendanceRepository()
        await repository.set(records: [record(checkOut: at(18))], on: day)
        await repository.set(failingPost: 1)
        let overtime = service(repository)
        overtime.remember(reason: "sớm", day: day)
        let results = await overtime.afterCheckOut(day: day, shift: morning, lateReason: "muộn", submittedAt: at(18))
        #expect(results == [.failed(.code("ERROR_ATTENDANCE_031"), posted: 1)])
    }

    @Test func pendingOvertimeBelongsToOneAccountAndDay() async {
        let store = InMemoryKeyValueStore()
        let repository = FakeAttendanceRepository()
        service(repository, store: store).remember(reason: "sớm", day: day)
        #expect(service(repository, store: store, account: "mai").pending == nil)
        let results = await service(repository, store: store)
            .afterCheckOut(day: day.adding(days: 1), shift: morning, lateReason: nil, submittedAt: at(18))
        #expect(results.isEmpty)
        #expect(service(repository, store: store).pending == nil)
    }
}

@MainActor @Suite struct AttendanceModelTests {
    private func model(
        _ repository: FakeAttendanceRepository, now: Date = at(12)
    ) -> AttendanceModel {
        AttendanceModel(
            repository: repository,
            location: FakeLocationProvider([.fix(Coordinate(latitude: 21.0001, longitude: 105.8))]),
            overtimeService: service(repository),
            now: { now }
        )
    }

    @Test func loadsAndOffersOvertimeOnlyWhereItFits() async {
        let repository = FakeAttendanceRepository()
        await repository.set(facilities: [shop], shifts: [morning])
        await repository.set(records: [record(checkOut: at(17))], on: day)
        let model = model(repository)
        await model.load()
        #expect(model.mode == .checkOut)
        #expect(model.canRecord)
        #expect(model.timeLack.value?.remainingMissing == 13)
        let row = model.records.items[0]
        #expect(model.canAddOvertime(row, slot: .early))
        #expect(!model.canAddOvertime(row, slot: .late))
    }

    @Test func hidesOvertimeForOtherTenants() async {
        let repository = FakeAttendanceRepository()
        await repository.set(overtimeListFailure: .code("ERROR_ATTENDANCE_022"))
        let model = model(repository)
        await model.load()
        #expect(!model.isOvertimeAvailable)
    }

    @Test func warnsAboutAnUnfinishedOvernightShift() async {
        let night = Shift(id: 1, name: "Đêm", start: TimeOfDay(hour: 22), end: TimeOfDay(hour: 6))
        let repository = FakeAttendanceRepository()
        await repository.set(facilities: [shop], shifts: [night])
        await repository.set(records: [record(checkIn: at(22))], on: day)
        let model = model(repository, now: at(6, 10, offset: 1))
        await model.load()
        #expect(model.hasOpenOvernightShift)
    }

    @Test func checkInFlowSubmitsAndRemembersOvertime() async {
        let repository = FakeAttendanceRepository()
        await repository.set(facilities: [shop], shifts: [morning])
        await repository.set(records: [nil, record(checkIn: at(6))], on: day)
        let attendance = model(repository, now: at(6))
        await attendance.load()
        var outcome: CheckInOutcome?
        let checkIn = attendance.makeCheckIn { outcome = $0 }
        await checkIn.trackLocation()
        checkIn.machine.startScanning()
        await checkIn.scanned(#"{"id":5,"name":"Lemir 1","latitude":21,"longitude":105.8}"#)
        checkIn.machine.choice = .overtime
        checkIn.machine.reason = "cắm hoa"
        await checkIn.submitReason()
        #expect(await repository.submissions.map(\.reason) == ["cắm hoa"])
        let accepted = try! #require(outcome)
        await attendance.finish(accepted)
        #expect(attendance.overtimeService.pending?.reason == "cắm hoa")
        #expect(attendance.notices == [.checkedIn, .overtime(.remembered)])
    }

    @Test(arguments: [true, false])
    func aDroppedConnectionNeverInvitesASecondSubmit(reachedServer: Bool) async {
        let repository = FakeAttendanceRepository()
        await repository.set(facilities: [shop], shifts: [morning])
        await repository.set(records: [nil, reachedServer ? record(checkIn: at(8)) : nil], on: day)
        let attendance = model(repository, now: at(8))
        await attendance.load()
        await repository.set(submitFailure: .outcomeUnknown)
        var outcome: CheckInOutcome?
        let checkIn = attendance.makeCheckIn { outcome = $0 }
        await checkIn.trackLocation()
        checkIn.machine.startScanning()
        await checkIn.scanned(#"{"id":5,"name":"Lemir 1","latitude":21,"longitude":105.8}"#)
        #expect(checkIn.machine.step == .done)
        #expect(outcome?.isConfirmed == false)
        await attendance.finish(try! #require(outcome))
        #expect(attendance.notices == [reachedServer ? .checkedIn : .unconfirmed])
    }

    @Test func manualOvertimeSavesTheSuggestedRange() async {
        let repository = FakeAttendanceRepository()
        await repository.set(records: [record(checkOut: at(19))], on: day)
        let form = OvertimeFormModel(
            day: day, slot: .late, shifts: [morning], repository: repository,
            service: service(repository), now: { at(20) }
        )
        await form.loadDay()
        #expect(form.input.start == TimeOfDay(hour: 17))
        #expect(form.input.end == TimeOfDay(hour: 19))
        await form.save()
        #expect(form.isSaved)
        #expect(await repository.posted.count == 1)
    }
}
