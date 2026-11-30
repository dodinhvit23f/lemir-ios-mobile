import Foundation
import LemirCore

public struct RemoteDashboardRepository: DashboardRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    private func request(_ path: String, _ span: DateSpan, _ extra: [URLQueryItem] = []) -> APIRequest {
        APIRequest(.get, .api, path, query: extra + [
            URLQueryItem(name: "startDate", value: DateCoding.dayDMY(span.first)),
            URLQueryItem(name: "endDate", value: DateCoding.dayDMY(span.last)),
        ])
    }

    public func counts(_ span: DateSpan) async throws -> OrderCounts {
        struct DTO: Decodable { var inProgress, inDebit, done: Int? }
        let dto: DTO = try await client.value(request("/admin/v1/dashboard/summary", span))
        return OrderCounts(inProgress: dto.inProgress ?? 0, inDebt: dto.inDebit ?? 0, done: dto.done ?? 0)
    }

    public func finance(_ span: DateSpan) async throws -> FinanceFigures {
        struct DTO: Decodable { var revenue, totalAmount, vatFee, deliveryFee: Money? }
        let dto: DTO = try await client.value(request("/admin/v1/dashboard/revenue", span))
        return FinanceFigures(
            revenue: dto.revenue ?? .zero,
            total: dto.totalAmount ?? .zero,
            vat: dto.vatFee ?? .zero,
            deliveryFee: dto.deliveryFee ?? .zero
        )
    }

    public func debt(_ span: DateSpan) async throws -> Money {
        struct DTO: Decodable { var totalDebit: Money? }
        let dto: DTO = try await client.value(request("/admin/v1/dashboard/debit", span))
        return dto.totalDebit ?? .zero
    }

    public func performance(role: Role, _ span: DateSpan) async throws -> [StaffPerformance] {
        struct DTO: Decodable {
            var name: [String]?
            var orders: Int?
            var revenue: Money?
        }
        let list: [DTO] = try await client.list(request(
            "/admin/v1/dashboard/performance", span,
            [URLQueryItem(name: "role", value: role.rawValue.lowercased())]
        ))
        return list.map {
            StaffPerformance(
                names: ($0.name ?? []).filter { !$0.isBlank }.sorted(),
                orders: $0.orders ?? 0,
                revenue: $0.revenue ?? .zero
            )
        }
    }

    public func personal(_ span: DateSpan, scope: OrderScope) async throws -> PersonalSummary {
        struct DTO: Decodable {
            var inProgress, inDebit, done, orders, sharedOrders: Int?
            var revenue, sharedRevenue: Money?
        }
        let path = scope == .florist ? "/florist/v1/dashboard/summary" : "/sale/v1/dashboard/summary"
        let dto: DTO = try await client.value(request(path, span))
        return PersonalSummary(
            inProgress: dto.inProgress ?? 0,
            inDebt: dto.inDebit ?? 0,
            done: dto.done ?? 0,
            orders: dto.orders ?? 0,
            revenue: dto.revenue ?? .zero,
            sharedOrders: dto.sharedOrders ?? 0,
            sharedRevenue: dto.sharedRevenue ?? .zero
        )
    }
}
