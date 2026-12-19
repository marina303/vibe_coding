import CSQLite
import Foundation

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class Connection {
    enum Value { case text(String), integer(Int64), null }
    private let handle: OpaquePointer

    init(path: String) throws {
        var pointer: OpaquePointer?
        let result = sqlite3_open_v2(path, &pointer, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard result == SQLITE_OK, let pointer else {
            if let pointer { sqlite3_close(pointer) }
            throw LedgerError.storage
        }
        handle = pointer
        sqlite3_busy_timeout(handle, 1_500)
    }

    deinit { sqlite3_close(handle) }

    func script(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw LedgerError.storage }
    }

    func statement(_ sql: String, _ values: [Value] = [], rows: (OpaquePointer) throws -> Void = { _ in }) throws {
        var pointer: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &pointer, nil) == SQLITE_OK, let pointer else { throw LedgerError.storage }
        defer { sqlite3_finalize(pointer) }
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let result: Int32
            switch value {
            case .text(let text):
                guard text.utf8.count <= Int32.max else { throw LedgerError.storage }
                result = text.withCString { sqlite3_bind_text(pointer, index, $0, Int32(text.utf8.count), transient) }
            case .integer(let integer): result = sqlite3_bind_int64(pointer, index, integer)
            case .null: result = sqlite3_bind_null(pointer, index)
            }
            guard result == SQLITE_OK else { throw LedgerError.storage }
        }
        while true {
            switch sqlite3_step(pointer) {
            case SQLITE_DONE: return
            case SQLITE_ROW: try rows(pointer)
            default: throw LedgerError.storage
            }
        }
    }

    static func text(_ row: OpaquePointer, _ index: Int32) -> String? {
        guard let bytes = sqlite3_column_text(row, index) else { return nil }
        return String(bytes: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(row, index))), encoding: .utf8)
    }

    func transaction<T>(_ operation: () throws -> T) throws -> T {
        try script("BEGIN IMMEDIATE;")
        do {
            let result = try operation()
            try script("COMMIT;")
            return result
        } catch {
            try? script("ROLLBACK;")
            throw error
        }
    }

    func initialize() throws {
        try script("PRAGMA foreign_keys = ON; PRAGMA journal_mode = DELETE; PRAGMA synchronous = EXTRA;")
        var version = 0
        try statement("PRAGMA user_version;") { version = Int(sqlite3_column_int($0, 0)) }
        switch version {
        case 0:
            try transaction {
                try script(Self.schema)
                for kind in EntryKind.allCases {
                    for name in kind.defaults { try insert(Category(kind: kind, name: name)) }
                }
                try script("PRAGMA user_version = 2;")
            }
        case 1:
            try transaction {
                try script("ALTER TABLE entries ADD COLUMN \(Self.submissionTimeColumn); PRAGMA user_version = 2;")
            }
        case 2: break
        default: throw LedgerError.unsupportedDatabase
        }
    }

    func insert(_ category: Category) throws {
        try statement("INSERT INTO categories VALUES (?, ?, ?, ?)", [
            .text(category.id.dbKey), .text(category.kind.rawValue), .text(category.name), .integer(category.isArchived ? 1 : 0)
        ])
    }

    func write(_ entry: Entry, update: Bool = false) throws {
        let values: [Value] = [.text(entry.kind.rawValue), .integer(entry.amountMinor), .text(entry.day.rawValue),
                               .text(entry.categoryId.dbKey), entry.note.map(Value.text) ?? .null, .text(entry.id.dbKey)]
        if update {
            try statement("UPDATE entries SET kind=?, amount_minor=?, entry_date=?, category_id=?, note=? WHERE id=?", values)
        } else {
            try statement("INSERT INTO entries (kind, amount_minor, entry_date, category_id, note, id, submitted_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
                          values + [entry.submittedAt.map(Value.integer) ?? .null])
        }
    }

    func snapshot() throws -> LedgerSnapshot {
        var categories: [Category] = []
        try statement("SELECT id, kind, name, is_archived FROM categories") { row in
            guard let id = Self.text(row, 0).flatMap(UUID.init(uuidString:)),
                  let kind = Self.text(row, 1).flatMap(EntryKind.init(rawValue:)),
                  let name = Self.text(row, 2) else { throw LedgerError.storage }
            categories.append(Category(id: id, kind: kind, name: name, isArchived: sqlite3_column_int(row, 3) == 1))
        }
        var entries: [Entry] = []
        try statement("SELECT id, kind, amount_minor, entry_date, category_id, note, submitted_at FROM entries") { row in
            guard let id = Self.text(row, 0).flatMap(UUID.init(uuidString:)),
                  let kind = Self.text(row, 1).flatMap(EntryKind.init(rawValue:)),
                  let day = Self.text(row, 3).flatMap(LedgerDay.init),
                  let category = Self.text(row, 4).flatMap(UUID.init(uuidString:)) else { throw LedgerError.storage }
            entries.append(Entry(id: id, kind: kind, amountMinor: sqlite3_column_int64(row, 2), day: day,
                                 categoryId: category, note: Self.text(row, 5),
                                 submittedAt: sqlite3_column_type(row, 6) == SQLITE_NULL ? nil : sqlite3_column_int64(row, 6)))
        }
        return LedgerSnapshot(categories: categories, entries: entries)
    }

    static let submissionTimeColumn = "submitted_at INTEGER CHECK(submitted_at IS NULL OR (typeof(submitted_at)='integer' AND submitted_at BETWEEN \(Entry.submissionTimeRange.lowerBound) AND \(Entry.submissionTimeRange.upperBound)))"

    static let schema = """
        CREATE TABLE categories (id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL CHECK(kind IN ('income','expense')),
            name TEXT NOT NULL CHECK(length(name)>0), is_archived INTEGER NOT NULL CHECK(is_archived IN (0,1)), UNIQUE(id, kind));
        CREATE UNIQUE INDEX categories_active_name ON categories(kind, name) WHERE is_archived=0;
        CREATE TABLE entries (id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL CHECK(kind IN ('income','expense')),
            amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor>0),
            entry_date TEXT NOT NULL CHECK(length(entry_date)=10), category_id TEXT NOT NULL, note TEXT,
            \(submissionTimeColumn),
            FOREIGN KEY(category_id,kind) REFERENCES categories(id,kind) ON DELETE RESTRICT);
        CREATE INDEX entries_date ON entries(entry_date DESC, id);
        CREATE INDEX entries_category_date ON entries(category_id, entry_date DESC, id);
        """
}

extension UUID { var dbKey: String { uuidString.lowercased() } }

public actor LedgerStore {
    private let database: Connection
    private let now: @Sendable () -> ContinuousClock.Instant
    private var deletions: [Deletion] = []

    public struct Deletion: Equatable, Sendable {
        public let id: UUID
        public let deadline: ContinuousClock.Instant
        fileprivate let entry: Entry
    }

    public init(url: URL? = nil, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }) throws {
        let connection = try Connection(path: url?.path ?? ":memory:")
        try connection.initialize()
        database = connection
        self.now = now
    }

    public static func openLocal() async throws -> LedgerStore {
        try await Task.detached(priority: .userInitiated) {
            let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                   appropriateFor: nil, create: true)
            var folder = base.appendingPathComponent("JianZhangLedger", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            return try LedgerStore(url: folder.appendingPathComponent("ledger.sqlite"))
        }.value
    }

    public func snapshot() throws -> LedgerSnapshot { try database.snapshot() }

    public func save(_ entry: Entry, editing: Bool) throws -> LedgerSnapshot {
        try database.transaction {
            let before = try database.snapshot()
            let previous = before.entries.first { $0.id == entry.id }
            guard (editing && previous != nil) || (!editing && previous == nil) else { throw LedgerError.missingEntry }
            guard let category = before.categories.first(where: { $0.id == entry.categoryId }),
                  category.kind == entry.kind,
                  !category.isArchived || previous?.categoryId == category.id else { throw LedgerError.invalidCategory }
            try Self.checkAmounts(before.entries.filter { $0.id != entry.id } + [entry])
            var saved = entry
            if !editing {
                saved.submittedAt = Int64(Date.now.timeIntervalSince1970.rounded(.down))
            }
            try database.write(saved, update: editing)
            return try database.snapshot()
        }
    }

    public func saveCategory(id: UUID? = nil, kind: EntryKind, name: String) throws -> LedgerSnapshot {
        try database.transaction {
            let name = Category.normalizedName(name)
            guard !name.isEmpty, !name.contains("\0") else { throw LedgerError.invalidCategory }
            let categories = try database.snapshot().categories
            guard !categories.contains(where: { !$0.isArchived && $0.kind == kind && $0.name == name && $0.id != id }) else {
                throw LedgerError.duplicateCategory
            }
            if let id {
                guard categories.contains(where: { $0.id == id && $0.kind == kind && !$0.isArchived }) else {
                    throw LedgerError.invalidCategory
                }
                try database.statement("UPDATE categories SET name=? WHERE id=?", [.text(name), .text(id.dbKey)])
            } else {
                try database.insert(Category(kind: kind, name: name))
            }
            return try database.snapshot()
        }
    }

    public func archiveCategory(_ id: UUID) throws -> LedgerSnapshot {
        try database.transaction {
            try database.statement("UPDATE categories SET is_archived=1 WHERE id=?", [.text(id.dbKey)])
            return try database.snapshot()
        }
    }

    public func delete(_ id: UUID) throws -> (LedgerSnapshot, Deletion) {
        let (snapshot, entry) = try database.transaction {
            guard let entry = try database.snapshot().entries.first(where: { $0.id == id }) else {
                throw LedgerError.missingEntry
            }
            try database.statement("DELETE FROM entries WHERE id=?", [.text(id.dbKey)])
            return (try database.snapshot(), entry)
        }
        let instant = now()
        deletions.removeAll { $0.deadline <= instant }
        let deletion = Deletion(id: id, deadline: instant.advanced(by: .seconds(5)), entry: entry)
        deletions.append(deletion)
        return (snapshot, deletion)
    }

    public func latestDeletion() -> Deletion? {
        let instant = now()
        deletions.removeAll { $0.deadline <= instant }
        return deletions.last
    }

    public func undo(_ id: UUID) throws -> (LedgerSnapshot, Bool) {
        _ = latestDeletion()
        guard let deletion = deletions.first(where: { $0.id == id }) else { return (try snapshot(), false) }
        let result = try database.transaction {
            try Self.checkAmounts(database.snapshot().entries + [deletion.entry])
            try database.write(deletion.entry)
            return try database.snapshot()
        }
        deletions.removeAll { $0.id == id }
        return (result, true)
    }

    public enum RestoreStage: Sendable { case afterClear, afterEntry, beforeCommit }

    public func restore(_ backup: LedgerBackup) throws -> LedgerSnapshot { try restore(backup, checkpoint: { _ in }) }

    func restore(_ backup: LedgerBackup, checkpoint: (RestoreStage) throws -> Void) throws -> LedgerSnapshot {
        let replacement = backup.snapshot
        let result = try database.transaction {
            try database.script("DELETE FROM entries; DELETE FROM categories;")
            try checkpoint(.afterClear)
            for category in replacement.categories { try database.insert(category) }
            for entry in replacement.entries {
                try database.write(entry)
                try checkpoint(.afterEntry)
            }
            let snapshot = try database.snapshot()
            try checkpoint(.beforeCommit)
            return snapshot
        }
        deletions.removeAll()
        return result
    }

    static func checkAmounts(_ entries: [Entry]) throws {
        var totals: [EntryKind: Int64] = [:]
        for entry in entries {
            guard entry.amountMinor > 0 else { throw LedgerError.invalidAmount }
            let (sum, overflow) = totals[entry.kind, default: 0].addingReportingOverflow(entry.amountMinor)
            guard !overflow else { throw LedgerError.amountOverflow }
            totals[entry.kind] = sum
        }
    }
}
