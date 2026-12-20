import Foundation

public enum LedgerError: LocalizedError, Sendable {
    case invalidAmount, invalidDate, invalidCategory, duplicateCategory, missingEntry, amountOverflow
    case storage, unsupportedDatabase, invalidBackup(String), unsupportedBackup(Int), backupTooLarge

    public var errorDescription: String? {
        switch self {
        case .invalidAmount: "请输入大于 0 的金额，最多两位小数。"
        case .invalidDate: "请选择有效的账单日期。"
        case .invalidCategory: "请选择对应收支类型的有效分类，分类名称不能为空。"
        case .duplicateCategory: "这个收支类型里已经有同名分类。"
        case .missingEntry: "这笔账单已不存在，请返回列表重试。"
        case .amountOverflow: "金额超出账本可保存的范围。"
        case .storage: "暂时无法读取或保存账本，请重试。"
        case .unsupportedDatabase: "账本版本较新，请使用支持该版本的简账。"
        case .invalidBackup(let reason): "无法读取备份。\(reason)"
        case .unsupportedBackup(let version): "当前版本不支持数据版本 \(version) 的备份。"
        case .backupTooLarge: "备份超过此版本可读取的 32 MB。"
        }
    }
}

public enum EntryKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case expense, income
    public var id: Self { self }
    public var title: String { self == .income ? "收入" : "支出" }
    public var defaults: [String] {
        switch self {
        case .expense: ["正餐", "零食", "交通", "购物", "娱乐", "居住", "医疗", "学习", "人情", "其他"]
        case .income: ["工资", "奖学金", "助学金", "红包", "其他收入"]
        }
    }
}

public enum Money {
    public static func parse(_ value: String) throws -> Int64 {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(pieces.count), !pieces[0].isEmpty,
              pieces.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            throw LedgerError.invalidAmount
        }
        let fraction = pieces.count == 2 ? String(pieces[1]) : ""
        guard fraction.count <= 2 else { throw LedgerError.invalidAmount }
        guard let minor = Int64(String(pieces[0]) + fraction + String(repeating: "0", count: 2 - fraction.count)) else {
            throw LedgerError.amountOverflow
        }
        guard minor > 0 else { throw LedgerError.invalidAmount }
        return minor
    }

    public static func decimal(_ minor: Int64) -> String {
        let fraction = minor.magnitude % 100
        return "\(minor < 0 ? "-" : "")\(minor.magnitude / 100).\(fraction < 10 ? "0" : "")\(fraction)"
    }

    public static func display(_ minor: Int64) -> String {
        minor < 0 ? "−¥\(decimal(minor).dropFirst())" : "¥\(decimal(minor))"
    }
}

public struct LedgerDay: Hashable, Comparable, Sendable {
    public let rawValue: String

    public init?(_ text: String) {
        let fields = text.split(separator: "-", omittingEmptySubsequences: false)
        guard fields.map(\.utf8.count) == [4, 2, 2],
              fields.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(fields[0]), (1...9999).contains(year),
              let month = Int(fields[1]), (1...12).contains(month),
              let day = Int(fields[2]), (1...31).contains(day) else { return nil }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard day <= lengths[month - 1] else { return nil }
        rawValue = text
    }

    public init(date: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.era, .year, .month, .day], from: date)
        let year = parts.era == 0 ? 1 : min(9999, parts.year ?? 1)
        rawValue = String(format: "%04d-%02d-%02d", year, parts.month ?? 1, parts.day ?? 1)
    }

    public func date(in timeZone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        let parts = rawValue.split(separator: "-").compactMap { Int($0) }
        // The initializer guarantees three valid components. Noon avoids most DST transitions.
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? .distantPast
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct Category: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var kind: EntryKind
    public var name: String
    public var isArchived: Bool

    public init(id: UUID = UUID(), kind: EntryKind, name: String, isArchived: Bool = false) {
        self.id = id
        self.kind = kind
        self.name = name
        self.isArchived = isArchived
    }

    public var filterTitle: String { isArchived ? "\(name)（已删除）" : name }

    static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }
}

public struct Entry: Hashable, Identifiable, Sendable {
    public let id: UUID
    public var kind: EntryKind
    public var amountMinor: Int64
    public var day: LedgerDay
    public var categoryId: UUID
    public var note: String?
    /// Seconds since the Unix epoch. Nil indicates a legacy entry with no recorded submission time.
    public internal(set) var submittedAt: Int64?

    public init(id: UUID = UUID(), kind: EntryKind, amountMinor: Int64, day: LedgerDay, categoryId: UUID,
                note: String? = nil, submittedAt: Int64? = nil) {
        self.id = id
        self.kind = kind
        self.amountMinor = amountMinor
        self.day = day
        self.categoryId = categoryId
        self.note = note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : note
        self.submittedAt = submittedAt
    }

    static let submissionTimeRange: ClosedRange<Int64> = -62_135_596_800...253_402_300_799
}

public struct LedgerSnapshot: Equatable, Sendable {
    public let categories: [Category]
    public let entries: [Entry]

    public init(categories: [Category] = [], entries: [Entry] = []) {
        let locale = Locale(identifier: "zh_CN")
        self.categories = categories.sorted {
            let order = $0.name.compare($1.name, locale: locale)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
        self.entries = entries.sorted {
            $0.day == $1.day ? $0.id.uuidString < $1.id.uuidString : $0.day > $1.day
        }
    }

    public func filtered(query: String, categoryId: UUID?, kind: EntryKind? = nil) -> [Entry] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            (kind == nil || entry.kind == kind) &&
                (categoryId == nil || entry.categoryId == categoryId) &&
                (keyword.isEmpty || entry.note?.range(of: keyword, options: [.caseInsensitive, .literal]) != nil)
        }.sorted { left, right in
            if left.day != right.day { return left.day > right.day }
            switch (left.submittedAt, right.submittedAt) {
            case let (lhs?, rhs?) where lhs != rhs: return lhs > rhs
            case (_?, nil): return true
            case (nil, _?): return false
            default: return left.id.uuidString < right.id.uuidString
            }
        }
    }
}
