import Foundation
import LemirCore
import Testing

@Suite struct DateCodingTests {
    @Test(arguments: [
        "17-11-2026T09:30:00+07:00",
        "17-11-2026T02:30:00Z",
        "17-11-2026 09:30:00",
        "17-11-2026 09:30",
        "2026-11-17T09:30:00+07:00",
        "2026-11-17T09:30:00",
        "2026-11-17T02:30:00.000+00:00",
    ])
    func everyWireShapeReadsAsTheSameInstant(_ text: String) {
        let expected = VNTime.date(LocalDay(year: 2026, month: 11, day: 17), TimeOfDay(hour: 9, minute: 30))
        #expect(DateCoding.date(from: text) == expected)
    }

    @Test(arguments: ["", "17-11-2026", "31-02-2026T10:00:00Z", "17-11-2026T25:00:00Z", "null", "17-11-2026T09:30:00+07:00x"])
    func rejectsInvalidStamps(_ text: String) {
        #expect(DateCoding.date(from: text) == nil)
    }

    @Test func formatsEachWireShape() {
        let date = VNTime.date(LocalDay(year: 2026, month: 1, day: 5), TimeOfDay(hour: 7, minute: 8, second: 9))
        #expect(DateCoding.zonedStamp(date) == "05-01-2026T07:08:09+07:00")
        #expect(DateCoding.localISOStamp(date) == "2026-01-05T07:08:09")
        #expect(DateCoding.millisecondISOStamp(date) == "2026-01-05T07:08:09.000+07:00")
        #expect(DateCoding.spacedISOStamp(date) == "2026-01-05 07:08:09")
        #expect(DateCoding.displayDayTime(date) == "05-01-2026 07:08")
    }

    @Test func readsTheDayOfAnOffsetDate() {
        #expect(DateCoding.day(from: "2026-11-17+07:00") == LocalDay(year: 2026, month: 11, day: 17))
        #expect(DateCoding.day(from: "05-01-2026") == LocalDay(year: 2026, month: 1, day: 5))
    }

    @Test func calendarArithmetic() {
        let day = LocalDay(year: 2026, month: 12, day: 31)
        #expect(day.adding(days: 1) == LocalDay(year: 2027, month: 1, day: 1))
        #expect(day.days(to: LocalDay(year: 2027, month: 1, day: 3)) == 3)
        // 30 November 2026 is a Monday; 29 November a Sunday.
        #expect(LocalDay(year: 2026, month: 11, day: 29).startOfWeek == LocalDay(year: 2026, month: 11, day: 23))
        #expect(LocalDay(year: 2026, month: 11, day: 30).startOfWeek == LocalDay(year: 2026, month: 11, day: 30))
        #expect(LocalMonth(year: 2026, month: 1).adding(months: -1) == LocalMonth(year: 2025, month: 12))
        #expect(LocalMonth(year: 2028, month: 2).lastDay.day == 29)
    }
}

@Suite struct MoneyTests {
    @Test func groupsThousands() {
        #expect(Money(0).formatted == "0")
        #expect(Money(999).formatted == "999")
        #expect(Money(1_250_000).formatted == "1,250,000")
        #expect(Money(-45_000).formatted == "-45,000")
        #expect(Money(Decimal(string: "1234.5")!).formatted == "1,234.5")
    }

    @Test func parsesTypedAmounts() {
        #expect(Money(userInput: "1,250,000") == Money(1_250_000))
        #expect(Money(userInput: "") == nil)
        #expect(Money(userInput: "abc") == nil)
        #expect(Money(userInput: "1.2.3") == nil)
    }

    @Test func survivesJSON() throws {
        let values = try JSONDecoder().decode([Money].self, from: Data("[1.5E7, 129600000000, 0.4]".utf8))
        #expect(values == [Money(15_000_000), Money(129_600_000_000), Money(Decimal(string: "0.4")!)])
        let encoded = try JSONEncoder().encode([Money(Decimal(string: "86400.4")!)])
        #expect(String(decoding: encoded, as: UTF8.self) == "[86400.4]")
    }
}

@Suite struct SessionTests {
    @Test func capabilitiesFollowRoles() {
        let florist = RoleCapabilities(roles: [.florist])
        #expect(florist.orderScope == .florist)
        #expect(!florist.canCreateOrders)
        #expect(florist.tabs == [.orders, .attendance, .more])

        let admin = RoleCapabilities(roles: [.admin])
        #expect(!admin.canSelfAttend)
        #expect(admin.tabs.contains(.dashboard))

        #expect(RoleCapabilities(roles: [.manager]).tabs.isEmpty)
        #expect(Role(wire: "role_sale") == .sale)
    }

    @Test func passwordPolicy() {
        #expect(PasswordPolicy.validate("Abcdef1!", confirmation: "Abcdef1!") == nil)
        #expect(PasswordPolicy.validate("abcdef1!", confirmation: "abcdef1!") == .mustStartUppercase)
        #expect(PasswordPolicy.validate("Abcde1!", confirmation: "Abcde1!") == .tooShort(minimum: 8))
        #expect(PasswordPolicy.validate("Abcdefg1", confirmation: "Abcdefg1") == .needsSymbol)
        #expect(PasswordPolicy.validate("Abcdef1!", confirmation: "Abcdef1?") == .mismatch)
        #expect(OneTimeCode.sanitize("12 34-5678") == "123456")
    }
}
