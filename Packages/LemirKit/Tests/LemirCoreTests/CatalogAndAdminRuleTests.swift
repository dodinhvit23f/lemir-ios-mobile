import Foundation
import LemirCore
import Testing

private let today = LocalDay(year: 2026, month: 11, day: 30)

private func month(_ year: Int, _ month: Int) -> LocalMonth { LocalMonth(year: year, month: month) }

@Suite struct DashboardRangeTests {
    @Test(arguments: FinanceRange.allCases)
    func everyRequestFitsTheServersLimit(range: FinanceRange) {
        let spans = DashboardRanges.comparison(range, today: LocalDay(year: 2028, month: 12, day: 31))
        for span in spans.current + spans.previous {
            #expect(span.first.days(to: span.last) < 365)
        }
    }

    @Test func periodsAreContiguousAndEqual() {
        let year = DashboardRanges.comparison(.year, today: today)
        #expect(year.current.first?.first == LocalDay(year: 2025, month: 12, day: 1))
        #expect(year.current.last?.last == today)
        #expect(year.previous.last?.last == LocalDay(year: 2025, month: 11, day: 30))
        #expect(year.previous.first?.first == LocalDay(year: 2024, month: 12, day: 1))
        let covered = year.current.reduce(0) { $0 + $1.first.days(to: $1.last) + 1 }
        #expect(covered == 365)
        let single = DashboardRanges.comparison(.month, today: today)
        #expect(single.current == [.months(month(2026, 11), month(2026, 11))])
        #expect(single.previous == [.months(month(2026, 10), month(2026, 10))])
    }

    @Test func trailingYearAndDelta() {
        let months = DashboardRanges.trailingYear(today: today)
        #expect(months.count == 12 && months.first == month(2025, 12) && months.last == month(2026, 11))
        #expect(DashboardRanges.delta(Money(150), Money(100)) == 50)
        #expect(DashboardRanges.delta(Money(50), Money(-100)) == 150)
        #expect(DashboardRanges.delta(Money(50), .zero) == nil)
    }
}

@Suite struct CatalogRuleTests {
    @Test func customerValidationAndCleanup() {
        #expect(Customer().validate() == [.missingName, .missingPhone, .missingGender])
        var customer = Customer(name: " Hoa ", phones: ["0900", " "], gender: .female, social: [.zalo: " "])
        customer.specialDays = [SpecialDay(), SpecialDay(day: today, title: "Sinh nhật")]
        #expect(customer.validate().isEmpty)
        let clean = customer.normalized()
        #expect(clean.name == "Hoa" && clean.phones == ["0900"] && clean.social.isEmpty)
        #expect(clean.specialDays.count == 1)
        customer.specialDays.append(SpecialDay(title: "Thiếu ngày"))
        #expect(customer.validate() == [.incompleteSpecialDay])
        customer.gender = .other
        #expect(customer.validate().contains(.missingGender))
    }

    @Test func productValidation() {
        #expect(ProductDraft().validate().count == 5)
        #expect(Product.links(from: "a, b,null,") == ["a", "b"])
    }

    @Test func employeeValidation() {
        var draft = EmployeeDraft()
        draft.fullName = "Lan"
        draft.email = "lan@"
        draft.facilityIDs = [1]
        draft.userName = "lan"
        draft.password = "short"
        #expect(draft.validate() == [.invalidEmail, .password(.tooShort(minimum: 8))])
        draft.email = "lan@lemir.vn"
        draft.password = "longenough"
        #expect(draft.validate().isEmpty)
    }
}

@Suite struct AdminAttendanceRuleTests {
    private let night = Shift(id: 2, name: "Đêm", start: TimeOfDay(hour: 22), end: TimeOfDay(hour: 6))
    private let day = LocalDay(year: 2026, month: 11, day: 10)

    private func entry() -> ManualAttendance {
        ManualAttendance(
            employeeID: 1, shiftID: 2, facilityID: 3, day: day,
            checkIn: TimeOfDay(hour: 22), checkOut: TimeOfDay(hour: 6), reason: " quên chấm "
        )
    }

    @Test func manualEntryRollsOvernightCheckOutForward() throws {
        let request = try AdminAttendanceRules.request(entry(), shifts: [night], today: today).get()
        #expect(request.checkOut == VNTime.date(day.adding(days: 1), TimeOfDay(hour: 6)))
        #expect(request.reason == "quên chấm")
    }

    @Test func manualEntryRefusesBadInput() {
        func issue(_ change: (inout ManualAttendance) -> Void) -> AdminAttendanceIssue? {
            var value = entry()
            change(&value)
            guard case let .failure(rejection) = AdminAttendanceRules.request(value, shifts: [], today: today) else {
                return nil
            }
            return rejection.issue
        }
        #expect(issue { $0.employeeID = nil } == .missingEmployee)
        #expect(issue { $0.day = today.adding(days: 1) } == .dayInFuture)
        #expect(issue { $0.reason = "" } == .missingReason)
        #expect(issue { $0.checkOut = TimeOfDay(hour: 6) } == .checkOutNotAfterCheckIn)
    }

    @Test func editSendsOnlyChanges() throws {
        let start = VNTime.date(day, TimeOfDay(hour: 8, minute: 0, second: 42))
        let record = AttendanceRecord(id: 1, day: day, checkIn: start, shiftID: 2)
        let unchanged = AdminAttendanceRules.edit(
            of: record, checkIn: VNTime.date(day, TimeOfDay(hour: 8)), checkOut: nil, shiftID: 2, reason: "x"
        )
        #expect(unchanged == .failure(AdminAttendanceRejection(.nothingChanged)))
        let out = VNTime.date(day, TimeOfDay(hour: 17))
        let edit = try AdminAttendanceRules.edit(
            of: record, checkIn: start, checkOut: out, shiftID: 2, reason: ""
        ).get()
        #expect(edit == AttendanceEdit(checkOut: out))
    }

    @Test func bulkAssignmentMustBeFutureAndShort() {
        func issue(_ from: Int, _ to: Int, count: Int = 1) -> AdminAttendanceIssue? {
            AdminAttendanceRules.bulkIssue(
                first: today.adding(days: from), last: today.adding(days: to), assignmentCount: count, today: today
            )
        }
        #expect(issue(0, 3) == .rangeNotInFuture)
        #expect(issue(1, 31) == nil)
        #expect(issue(1, 32) == .rangeTooLong(days: 31))
        #expect(issue(1, 2, count: 0) == .noAssignments)
    }
}
