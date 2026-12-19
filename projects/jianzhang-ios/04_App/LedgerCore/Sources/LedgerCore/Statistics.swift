import Foundation

public enum TimePeriod: String, CaseIterable, Identifiable, Sendable {
    case day = "日", week = "周", month = "月", year = "年", custom = "自定义"
    public var id: Self { self }

    public func bounds(around day: LedgerDay) -> ClosedRange<LedgerDay> {
        let component: Calendar.Component
        switch self {
        case .day, .custom: return day...day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        }
        let calendar = LedgerStatistics.calendar
        guard let interval = calendar.dateInterval(of: component, for: day.date(in: calendar.timeZone)),
              let last = calendar.date(byAdding: .day, value: -1, to: interval.end) else { return day...day }
        return LedgerDay(date: interval.start, timeZone: calendar.timeZone)...LedgerDay(date: last, timeZone: calendar.timeZone)
    }
}

public enum TrendUnit: String, CaseIterable, Identifiable, Sendable {
    case day = "日", month = "月", year = "年"
    public var id: Self { self }
    var component: Calendar.Component { self == .day ? .day : self == .month ? .month : .year }
    var period: TimePeriod { self == .day ? .day : self == .month ? .month : .year }
}

public struct Totals: Equatable, Sendable {
    public private(set) var income: Int64 = 0
    public private(set) var expense: Int64 = 0
    public var balance: Int64 { income - expense }
    public init() {}

    mutating func add(_ entry: Entry) throws {
        let (sum, overflow) = (entry.kind == .income ? income : expense).addingReportingOverflow(entry.amountMinor)
        guard !overflow, entry.amountMinor > 0 else { throw LedgerError.amountOverflow }
        if entry.kind == .income { income = sum } else { expense = sum }
    }
}

public struct CategoryTotal: Identifiable, Sendable {
    public var id: UUID { category.id }
    public let category: Category
    public let amount: Int64
    public let share: Double
}

public struct TrendPoint: Identifiable, Sendable {
    public var id: LedgerDay { day }
    public let day: LedgerDay
    public let totals: Totals
}

public struct Stats: Sendable {
    public let totals: Totals
    public let categories: [CategoryTotal]
    public let trend: [TrendPoint]
    public let hasEntries: Bool
}

public enum LedgerStatistics {
    static var calendar: Calendar {
        var result = Calendar(identifier: .iso8601)
        result.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        result.firstWeekday = 2
        return result
    }

    public static func totals(_ snapshot: LedgerSnapshot, in range: ClosedRange<LedgerDay>) throws -> Totals {
        try snapshot.entries.reduce(into: Totals()) { sum, entry in
            if range.contains(entry.day) { try sum.add(entry) }
        }
    }

    public static func compute(_ snapshot: LedgerSnapshot, in range: ClosedRange<LedgerDay>, unit: TrendUnit) throws -> Stats {
        let calendar = calendar
        func bucketStart(_ day: LedgerDay) -> LedgerDay {
            let date = day.date(in: calendar.timeZone)
            guard let start = calendar.dateInterval(of: unit.component, for: date)?.start else { return day }
            return LedgerDay(date: start, timeZone: calendar.timeZone)
        }
        var totals = Totals()
        var categories: [UUID: Int64] = [:]
        var buckets: [LedgerDay: Totals] = [:]
        for entry in snapshot.entries where range.contains(entry.day) {
            try totals.add(entry)
            // Each category is a subset of the validated total for its kind.
            categories[entry.categoryId, default: 0] += entry.amountMinor
            try buckets[bucketStart(entry.day), default: Totals()].add(entry)
        }
        guard !buckets.isEmpty else { return Stats(totals: totals, categories: [], trend: [], hasEntries: false) }
        let groups = snapshot.categories.compactMap { category -> CategoryTotal? in
            guard let value = categories[category.id] else { return nil }
            let denominator = category.kind == .income ? totals.income : totals.expense
            guard denominator > 0 else { return nil }
            return CategoryTotal(category: category, amount: value, share: Double(value) / Double(denominator))
        }.sorted { $0.amount > $1.amount }

        let end = bucketStart(range.upperBound)
        var current = bucketStart(range.lowerBound)
        var points: [TrendPoint] = []
        while current <= end {
            if points.count.isMultiple(of: 256) { try Task.checkCancellation() }
            points.append(TrendPoint(day: current, totals: buckets[current, default: Totals()]))
            if current == end { break }
            guard let nextDate = calendar.date(byAdding: unit.component, value: 1, to: current.date(in: calendar.timeZone)) else { break }
            let next = LedgerDay(date: nextDate, timeZone: calendar.timeZone)
            guard next > current else { break }
            current = next
        }
        return Stats(totals: totals, categories: groups, trend: points, hasEntries: true)
    }
}
