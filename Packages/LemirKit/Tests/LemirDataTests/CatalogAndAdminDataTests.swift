import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LemirCore
@testable import LemirData
import Testing

private let day = LocalDay(year: 2026, month: 11, day: 17)

@Suite struct CatalogRepositoryTests {
    @Test func createReadsTheBareRecord() async throws {
        let backend = TestBackend { _ in .ok(#"{"id":4,"name":"Hoa"}"#) }
        var customer = Customer(name: "Hoa", phones: ["0900"], gender: .female, social: [.facebook: "fb.com/hoa"])
        customer.specialDays = [SpecialDay(day: day, title: "Sinh nhật")]
        try await RemoteCustomerRepository(client: backend.client).create(customer)
        let body = await backend.transport.lastBody
        #expect(body.contains(#""social":{"FACEBOOK":"fb.com\/hoa"}"#))
        #expect(body.contains(#""date":"17-11-2026""#))
        #expect(!body.contains(#""id""#))
    }

    @Test func readsACustomer() async throws {
        let backend = TestBackend { _ in
            .ok(#"{"data":{"id":4,"name":"Hoa","gender":"FEMALE","moneySpend":12000000,"social":{"ZALO":"z"},"specialDays":[{"date":"01-03-2000","title":"SN"}]}}"#)
        }
        let customer = try await RemoteCustomerRepository(client: backend.client).detail(id: 4)
        #expect(customer.moneySpent == Money(12_000_000))
        #expect(customer.social == [.zalo: "z"])
        #expect(customer.specialDays.first?.day == LocalDay(year: 2000, month: 3, day: 1))
        #expect(customer.phones.isEmpty)
    }

    @Test func deletingAProductAcceptsAnEmptyReply() async throws {
        let backend = TestBackend { _ in .status(204) }
        try await RemoteProductRepository(client: backend.client).toggleDeleted(id: 9)
        let request = await backend.transport.requests[0]
        #expect(request.httpMethod == "DELETE" && request.url!.path == "/sale/v1/product/9")
    }

    @Test func savesAProductWithJoinedImages() async throws {
        let backend = TestBackend { _ in .ok(#"{"traceId":"t"}"#) }
        var draft = ProductDraft()
        draft.name = "Bó hồng"
        draft.price = Money(500_000)
        draft.ceremonyPrice = Money(700_000)
        draft.categoryIDs = [3, 1]
        draft.images = [DraftImage(content: .remote("a")), DraftImage(content: .remote("b"))]
        try await RemoteProductRepository(client: backend.client).save(draft)
        let body = await backend.transport.lastBody
        #expect(body.contains(#""imgUrl":"a,b""#))
        #expect(body.contains(#""categoryIDs":[1,3]"#))
        #expect(!body.contains("code"))
    }
}

@Suite struct AdminRepositoryTests {
    @Test func employeePagesAreZeroBasedAndUseTotalPages() async throws {
        let backend = TestBackend { _ in
            .ok(#"{"data":{"employees":[{"id":1,"employeeId":"lan","role":"SALE","active":false,"version":2,"dateOfBirth":"2000-01-31"}],"page":0,"totalPages":3}}"#)
        }
        let page = try await RemoteStaffRepository(client: backend.client).list(page: 0, size: 15)
        #expect(page.index == 0 && page.hasNext)
        #expect(page.items.first?.userName == "lan")
        #expect(page.items.first?.isActive == false)
        #expect(page.items.first?.birthDate == LocalDay(year: 2000, month: 1, day: 31))
    }

    @Test func updatingAnEmployeeKeepsTheShiftAndOmitsCredentials() async throws {
        let backend = TestBackend { _ in .ok(#"{"traceId":"t"}"#) }
        let employee = Employee(id: 7, userName: "lan", fullName: "Lan", email: "l@x.vn", role: .sale, shiftID: 3)
        try await RemoteStaffRepository(client: backend.client).update(EmployeeDraft(employee))
        let body = await backend.transport.lastBody
        #expect(body.contains(#""shiftId":3"#))
        #expect(!body.contains("password") && !body.contains("userName") && !body.contains("active"))
    }

    @Test func exportUsesTheServersParameterNames() async throws {
        let backend = TestBackend { _ in .ok("PK-binary") }
        let filter = OrderFilter(startDay: day, endDay: day, statuses: [.done])
        let data = try await RemoteOrderRepository(client: backend.client).export(filter)
        #expect(data == Data("PK-binary".utf8))
        let query = await backend.transport.requests[0].url!.absoluteString
        #expect(query.hasSuffix("export?start=17%2F11%2F2026&endDate=17%2F11%2F2026&statuses=done"))
    }

    @Test func dashboardDatesAreWholeDays() async throws {
        let backend = TestBackend { _ in .ok(#"{"data":{"totalDebit":1500}}"#) }
        let debt = try await RemoteDashboardRepository(client: backend.client).debt(DateSpan(day, day))
        #expect(debt == Money(1500))
        let url = await backend.transport.requests[0].url!.absoluteString
        #expect(url.hasSuffix("debit?startDate=17-11-2026&endDate=17-11-2026"))
    }

    @Test func journalValuesOfAnyTypeBecomeText() async throws {
        let backend = TestBackend { _ in
            .ok(#"{"data":{"fields":[{"fieldName":"salePrice","change":{"oldValue":1000,"newValue":"x"}},{"fieldName":"images","change":{"newValue":["a","b"]}}]}}"#)
        }
        let changes = try await RemoteJournalRepository(client: backend.client).changes(id: 1)
        #expect(changes == [
            FieldChange(field: "salePrice", oldValue: "1,000", newValue: "x"),
            FieldChange(field: "images", oldValue: "", newValue: "a\nb"),
        ])
    }
}

@Suite struct AttendanceRepositoryTests {
    @Test func decodesRecordsAndEncodesOffsets() async throws {
        let backend = TestBackend { _ in
            .ok(#"{"data":{"attendances":[{"id":1,"checkInDate":"2026-11-17+07:00","checkIn":"17-11-2026T08:05:00+07:00","shiftId":2}],"page":1,"totalPages":1}}"#)
        }
        let page = try await RemoteAttendanceRepository(client: backend.client)
            .records(from: day, to: day, page: 0, size: 1)
        let record = try #require(page.items.first)
        #expect(record.day == day)
        #expect(record.checkIn == VNTime.date(day, TimeOfDay(hour: 8, minute: 5)))
        let url = await backend.transport.requests[0].url!.absoluteString
        #expect(url.contains("startDate=17-11-2026T00:00:00%2B07:00"))
        #expect(url.contains("endDate=17-11-2026T23:59:59%2B07:00"))
    }

    @Test func sendsOvertimeAsLocalTimeAndReadsISOBack() async throws {
        let backend = TestBackend { request in
            request.httpMethod == "POST"
                ? .ok(#"{"traceId":"t"}"#)
                : .ok(#"{"data":{"overtimes":[{"id":5,"attendanceId":1,"startAt":"2026-11-17T17:00:00+07:00","endAt":"2026-11-18T00:00:00+07:00","minutes":420}]}}"#)
        }
        let repository = RemoteAttendanceRepository(client: backend.client)
        let entries = try await repository.overtimes(month: day.calendarMonth)
        #expect(entries.first?.range.clockText == "17:00 - 24:00")
        try await repository.add(OvertimeRequest(range: entries[0].range, reason: "r"))
        #expect(await backend.transport.lastBody
            == #"{"endAt":"2026-11-18T00:00:00","reason":"r","startAt":"2026-11-17T17:00:00"}"#)
    }

    @Test func readsShiftTimes() async throws {
        let backend = TestBackend { _ in
            .ok(#"{"data":{"shifts":[{"id":1,"name":"Tối","startTime":"18:00:00","endTime":"02:00:00","isActive":true},{"id":2}]}}"#)
        }
        let shifts = try await RemoteAttendanceRepository(client: backend.client).shifts()
        #expect(shifts.count == 1 && shifts[0].isOvernight)
    }
}
