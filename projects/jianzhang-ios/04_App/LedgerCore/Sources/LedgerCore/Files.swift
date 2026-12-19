import Foundation

public struct LedgerBackup: Sendable {
    private struct Header: Decodable {
        let format: String
        let schemaVersion: Int
    }

    private struct FileData: Codable {
        let format: String
        let schemaVersion: Int
        let exportedAt: Date
        let currency: String
        let entryCount: Int
        let categoryCount: Int
        let categories: [CategoryData]
        let entries: [EntryData]
        let settings: [String: String]
    }

    private struct CategoryData: Codable {
        let id: String
        let kind: EntryKind
        let name: String
        let isArchived: Bool
    }

    private struct EntryData: Codable {
        let id: String
        let kind: EntryKind
        let amountMinor: String
        let date: String
        let categoryId: String
        let note: String?
        let submittedAt: Int64?
    }

    private static let format = "jianzhang-ledger"
    public static let maximumBytes = 32 * 1024 * 1024
    public let version: Int
    public let exportedAt: Date
    public let snapshot: LedgerSnapshot

    public static func encode(_ snapshot: LedgerSnapshot, exportedAt: Date = .now) throws -> Data {
        let categories = snapshot.categories.map {
            CategoryData(id: $0.id.dbKey, kind: $0.kind, name: $0.name, isArchived: $0.isArchived)
        }
        let entries = snapshot.entries.map {
            EntryData(id: $0.id.dbKey, kind: $0.kind, amountMinor: String($0.amountMinor), date: $0.day.rawValue,
                      categoryId: $0.categoryId.dbKey, note: $0.note, submittedAt: $0.submittedAt)
        }
        let payload = FileData(format: format, schemaVersion: 2, exportedAt: exportedAt, currency: "CNY",
                               entryCount: entries.count, categoryCount: categories.count,
                               categories: categories, entries: entries, settings: [:])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(payload)
        guard data.count <= maximumBytes else { throw LedgerError.backupTooLarge }
        return data
    }

    public static func decode(_ data: Data) throws -> LedgerBackup {
        guard data.count <= maximumBytes else { throw LedgerError.backupTooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data), header.format == format else {
            throw LedgerError.invalidBackup("文件损坏，或这不是简账 JSON 备份。")
        }
        guard [1, 2].contains(header.schemaVersion) else { throw LedgerError.unsupportedBackup(header.schemaVersion) }
        guard let file = try? decoder.decode(FileData.self, from: data), file.currency == "CNY",
              file.settings.isEmpty else { throw LedgerError.invalidBackup("备份字段缺失或格式不正确。") }
        guard file.entryCount == file.entries.count, file.categoryCount == file.categories.count else {
            throw LedgerError.invalidBackup("备份标注的记录数量与实际内容不一致。")
        }
        var categoryMap: [UUID: Category] = [:]
        var names: [EntryKind: Set<String>] = [:]
        for item in file.categories {
            let name = Category.normalizedName(item.name)
            guard let id = UUID(uuidString: item.id), categoryMap[id] == nil,
                  !name.isEmpty, !name.contains("\0") else { throw LedgerError.invalidBackup("分类名称或 ID 无效或重复。") }
            if !item.isArchived && !names[item.kind, default: []].insert(name).inserted {
                throw LedgerError.invalidBackup("同一收支类型包含重复的在用分类名称。")
            }
            categoryMap[id] = Category(id: id, kind: item.kind, name: name, isArchived: item.isArchived)
        }
        var ids: Set<UUID> = []
        let entries = try file.entries.map { item -> Entry in
            guard let day = LedgerDay(item.date), !item.amountMinor.isEmpty,
                  item.amountMinor.utf8.allSatisfy({ (48...57).contains($0) }),
                  let amount = Int64(item.amountMinor), amount > 0 else {
                throw LedgerError.invalidBackup("备份包含无效的账单金额或日期。")
            }
            guard let id = UUID(uuidString: item.id), ids.insert(id).inserted else {
                throw LedgerError.invalidBackup("账单 ID 无效或重复。")
            }
            guard let categoryId = UUID(uuidString: item.categoryId), categoryMap[categoryId]?.kind == item.kind else {
                throw LedgerError.invalidBackup("账单关联的分类不存在，或收支类型不匹配。")
            }
            let submittedAt = file.schemaVersion == 2 ? item.submittedAt : nil
            if let submittedAt, !Entry.submissionTimeRange.contains(submittedAt) {
                throw LedgerError.invalidBackup("备份包含无效的账单提交时间。")
            }
            return Entry(id: id, kind: item.kind, amountMinor: amount, day: day, categoryId: categoryId,
                         note: item.note, submittedAt: submittedAt)
        }
        try LedgerStore.checkAmounts(entries)
        return LedgerBackup(version: file.schemaVersion, exportedAt: file.exportedAt,
                            snapshot: LedgerSnapshot(categories: Array(categoryMap.values), entries: entries))
    }

    public static func read(from url: URL) throws -> LedgerBackup {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while let part = try handle.read(upToCount: 64 * 1024), !part.isEmpty {
            guard data.count <= maximumBytes - part.count else { throw LedgerError.backupTooLarge }
            data.append(part)
        }
        return try decode(data)
    }
}

public enum LedgerCSV {
    public static func encode(_ snapshot: LedgerSnapshot) -> Data {
        let names = Dictionary(uniqueKeysWithValues: snapshot.categories.map { ($0.id, $0.name) })
        var lines = ["日期,类型,分类,备注,金额"]
        for item in snapshot.entries {
            let fields = [item.day.rawValue, item.kind.title, escape(names[item.categoryId] ?? ""),
                          escape(item.note ?? ""), Money.decimal(item.amountMinor)]
            lines.append(fields.joined(separator: ","))
        }
        return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    private static func escape(_ text: String) -> String {
        let firstVisible = text.trimmingCharacters(in: .whitespacesAndNewlines).first
        let startsWithControl = text.first.map { "\t\r\n".contains($0) } ?? false
        let isFormula = firstVisible.map { "=+-@＝＋－＠".contains($0) } ?? false
        let value = startsWithControl || isFormula ? "'" + text : text
        guard value.utf8.contains(where: { [UInt8(34), 44, 10, 13].contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
