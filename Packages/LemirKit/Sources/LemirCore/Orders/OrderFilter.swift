import Foundation

public enum OrderSort: String, CaseIterable, Sendable {
    /// Delivery window, earliest first.
    case deliveryEarliest
    /// Delivery window, latest first.
    case deliveryLatest
    /// Latest start first, then shortest window (the web's week and month views).
    case deliveryDayDescending
    /// Newest created first. The server then filters dates by creation date.
    case newestCreated

    public static let selectable: [OrderSort] = [.deliveryEarliest, .deliveryLatest, .newestCreated]
}

/// What the user is asking for. Screens edit a draft and apply it as a whole.
public struct OrderFilter: Equatable, Sendable {
    public var search: String
    public var startDay: LocalDay?
    /// Midnight means "no hour chosen".
    public var startTime: TimeOfDay
    public var endDay: LocalDay?
    public var endTime: TimeOfDay
    public var statuses: Set<OrderStatus>
    public var sort: OrderSort
    /// Admin only.
    public var saleAccount: String?
    /// Admin only; `unassigned` selects orders without a florist.
    public var floristAccount: String?

    public static let unassigned = "NONE"

    public init(
        search: String = "",
        startDay: LocalDay? = nil,
        startTime: TimeOfDay = .startOfDay,
        endDay: LocalDay? = nil,
        endTime: TimeOfDay = .startOfDay,
        statuses: Set<OrderStatus> = [],
        sort: OrderSort = .deliveryEarliest,
        saleAccount: String? = nil,
        floristAccount: String? = nil
    ) {
        self.search = search
        self.startDay = startDay
        self.startTime = startTime
        self.endDay = endDay
        self.endTime = endTime
        self.statuses = statuses
        self.sort = sort
        self.saleAccount = saleAccount
        self.floristAccount = floristAccount
    }

    /// The starting view and the target of "reset": from today onwards.
    public static func standard(scope: OrderScope, today: LocalDay) -> OrderFilter {
        scope == .florist
            ? OrderFilter(startDay: today, endDay: today)
            : OrderFilter(startDay: today)
    }

    /// The first second the server includes.
    public var resolvedStart: (day: LocalDay, time: TimeOfDay)? {
        startDay.map { ($0, TimeOfDay(hour: startTime.hour, minute: startTime.minute)) }
    }

    /// The last second the server includes.
    public var resolvedEnd: (day: LocalDay, time: TimeOfDay)? {
        endDay.map { day in
            endTime == .startOfDay
                ? (day, .endOfDay)
                : (day, TimeOfDay(hour: endTime.hour, minute: endTime.minute, second: 59))
        }
    }

    /// How many filter-sheet criteria differ from "no restriction".
    public var activeCount: Int {
        var count = 0
        if startDay != nil || endDay != nil { count += 1 }
        if !statuses.isEmpty { count += 1 }
        if sort != .deliveryEarliest { count += 1 }
        if saleAccount != nil { count += 1 }
        if floristAccount != nil { count += 1 }
        return count
    }
}

public struct OrderQuery: Equatable, Sendable {
    public var scope: OrderScope
    public var filter: OrderFilter
    /// 0-based.
    public var page: Int
    public var size: Int

    public init(scope: OrderScope, filter: OrderFilter, page: Int = 0, size: Int? = nil) {
        self.scope = scope
        self.filter = filter
        self.page = page
        self.size = size ?? (scope == .florist ? 30 : 50)
    }
}

public enum QuickRange: String, CaseIterable, Sendable {
    case today, tomorrow, dayAfterTomorrow, thisWeek, thisMonth

    public static func choices(for scope: OrderScope) -> [QuickRange] {
        scope == .florist ? allCases : [.today, .tomorrow, .dayAfterTomorrow]
    }

    public func days(today: LocalDay) -> ClosedRange<LocalDay> {
        switch self {
        case .today: return today...today
        case .tomorrow:
            let day = today.adding(days: 1)
            return day...day
        case .dayAfterTomorrow:
            let day = today.adding(days: 2)
            return day...day
        case .thisWeek:
            let monday = today.startOfWeek
            return monday...monday.adding(days: 6)
        case .thisMonth:
            return today.calendarMonth.firstDay...today.calendarMonth.lastDay
        }
    }

    public var isMultiDay: Bool { self == .thisWeek || self == .thisMonth }
}

extension OrderFilter {
    public func matches(_ range: QuickRange, today: LocalDay) -> Bool {
        let days = range.days(today: today)
        return startDay == days.lowerBound && endDay == days.upperBound
    }

    /// Selects a quick range, keeping any chosen hours; selecting the active one clears the dates.
    public func toggling(_ range: QuickRange, today: LocalDay, scope: OrderScope) -> OrderFilter {
        var copy = self
        if matches(range, today: today) {
            // The florist screen always shows some range.
            if scope == .florist { return copy }
            copy.startDay = nil
            copy.endDay = nil
            copy.startTime = .startOfDay
            copy.endTime = .startOfDay
        } else {
            let days = range.days(today: today)
            copy.startDay = days.lowerBound
            copy.endDay = days.upperBound
            if scope == .florist {
                copy.sort = range.isMultiDay ? .deliveryDayDescending : .deliveryEarliest
            }
        }
        return copy
    }
}
