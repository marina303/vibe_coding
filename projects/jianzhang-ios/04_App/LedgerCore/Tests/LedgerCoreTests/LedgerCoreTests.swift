import Foundation
import Testing
import CSQLite
@testable import LedgerCore

private func day(_ text: String) throws -> LedgerDay { try #require(LedgerDay(text)) }

private func fixture() throws -> LedgerSnapshot {
    let food = Category(kind: .expense, name: "正餐")
    let transit = Category(kind: .expense, name: "交通")
    let wages = Category(kind: .income, name: "工资")
    let gift = Category(kind: .income, name: "红包")
    return try LedgerSnapshot(categories: [food, transit, wages, gift], entries: [
        Entry(kind: .expense, amountMinor: 1_250, day: day("2026-12-28"), categoryId: food.id, note: "午餐"),
        Entry(kind: .income, amountMinor: 20_000, day: day("2026-12-31"), categoryId: wages.id),
        Entry(kind: .expense, amountMinor: 750, day: day("2026-12-31"), categoryId: transit.id),
        Entry(kind: .expense, amountMinor: 1_000, day: day("2027-01-01"), categoryId: food.id),
        Entry(kind: .income, amountMinor: 5_000, day: day("2027-01-03"), categoryId: gift.id),
        Entry(kind: .expense, amountMinor: 500, day: day("2027-01-04"), categoryId: food.id)
    ])
}

@Test func moneyAndDateValidation() throws {
    #expect(try Money.parse("12.50") == 1_250)
    #expect(try Money.parse("0.1") + Money.parse("0.20") == 30)
    #expect(try Money.parse("92233720368547758.07") == Int64.max)
    for value in ["", "0", "-1", "abc", "1.001", "1..2", "92233720368547758.08"] {
        #expect(throws: LedgerError.self) { try Money.parse(value) }
    }
    #expect(Money.decimal(Int64.min) == "-92233720368547758.08")
    #expect(LedgerDay("2024-02-29") != nil)
    #expect(LedgerDay("2026-02-29") == nil)
    #expect(LedgerDay("2026-12-00") == nil)
}

@Test func weekAndChartBuckets() throws {
    let source = try fixture()
    let anchor = try day("2027-01-01")
    let week = TimePeriod.week.bounds(around: anchor)
    #expect(week.lowerBound.rawValue == "2026-12-28")
    #expect(week.upperBound.rawValue == "2027-01-03")
    let daily = try LedgerStatistics.compute(source, in: week, unit: .day)
    #expect(daily.totals.income == 25_000)
    #expect(daily.totals.expense == 3_000)
    #expect(daily.totals.balance == 22_000)
    #expect(daily.trend.map(\.totals.balance) == [-1_250, 0, 0, 19_250, -1_000, 0, 5_000])
    #expect(daily.categories.first(where: { $0.category.name == "正餐" })?.share == 0.75)
    for unit in [TrendUnit.month, .year] {
        #expect(try LedgerStatistics.compute(source, in: week, unit: unit).trend.map(\.totals.balance) == [18_000, 4_000])
    }
    #expect(!((try LedgerStatistics.compute(source, in: TimePeriod.day.bounds(around: day("2027-01-05")), unit: .day)).hasEntries))
}

@Test func scopedHistoryFiltersAndOrdersByDayThenSubmissionTime() throws {
    let food = Category(kind: .expense, name: "正餐")
    let transit = Category(kind: .expense, name: "交通", isArchived: true)
    let wages = Category(kind: .income, name: "工资")
    let today = try day("2026-12-19")
    let yesterday = try day("2026-12-18")
    let old = Entry(kind: .expense, amountMinor: 100, day: today, categoryId: food.id, note: "午餐")
    let earlier = Entry(kind: .expense, amountMinor: 200, day: today, categoryId: transit.id, note: "午餐出行", submittedAt: 100)
    let latest = Entry(id: try #require(UUID(uuidString: "10000000-0000-0000-0000-000000000001")), kind: .expense,
                       amountMinor: 300, day: today, categoryId: food.id, note: "午餐", submittedAt: 200)
    let tied = Entry(id: try #require(UUID(uuidString: "20000000-0000-0000-0000-000000000001")), kind: .expense,
                     amountMinor: 400, day: today, categoryId: food.id, note: "晚餐", submittedAt: 200)
    let previousDay = Entry(kind: .expense, amountMinor: 500, day: yesterday, categoryId: food.id, submittedAt: 300)
    let income = Entry(kind: .income, amountMinor: 1000, day: today, categoryId: wages.id, note: "午餐补贴", submittedAt: 400)
    let source = LedgerSnapshot(categories: [food, transit, wages], entries: [old, earlier, latest, tied, previousDay, income])

    #expect(source.filtered(query: "", categoryId: nil, kind: .expense) == [latest, tied, earlier, old, previousDay])
    #expect(source.filtered(query: "", categoryId: nil, kind: .income) == [income])
    #expect(source.filtered(query: " 午餐 ", categoryId: nil, kind: .expense) == [latest, earlier, old])
    #expect(source.filtered(query: "午餐", categoryId: transit.id, kind: .expense) == [earlier])
    #expect(source.filtered(query: "", categoryId: wages.id, kind: .expense).isEmpty)
    let totals = try LedgerStatistics.totals(source, in: yesterday...today)
    #expect(totals.income == 1000 && totals.expense == 1500 && totals.balance == -500)
    #expect(source.entries.count == 6)
}

@Test func persistEditArchiveAndFilter() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("test.sqlite")
    let store = try LedgerStore(url: url)
    let first = try await store.snapshot()
    #expect(first.categories.filter { $0.kind == .expense }.count == 10)
    #expect(first.categories.filter { $0.kind == .income }.count == 5)
    let food = try #require(first.categories.first { $0.name == "正餐" })
    var entry = try Entry(kind: .expense, amountMinor: 300, day: day("2026-12-14"), categoryId: food.id, note: "午餐 100%")
    let saved = try await store.save(entry, editing: false)
    entry = try #require(saved.entries.first { $0.id == entry.id })
    let renamed = try await store.saveCategory(id: food.id, kind: .expense, name: "餐饮")
    #expect(renamed.categories.first { $0.id == food.id }?.name == "餐饮")
    let archived = try await store.archiveCategory(food.id)
    #expect(archived.filtered(query: "100%", categoryId: food.id) == [entry])
    #expect(archived.categories.first { $0.id == food.id }?.isArchived == true)
    entry.amountMinor = 500
    _ = try await store.save(entry, editing: true)
    let recreated = try await store.saveCategory(kind: .expense, name: "餐饮")
    #expect(recreated.categories.filter { $0.name == "餐饮" }.count == 2)
    await #expect(throws: LedgerError.self) { try await store.saveCategory(kind: .expense, name: " 餐饮 ") }
    let reopened = try LedgerStore(url: url)
    #expect(try await reopened.snapshot() == recreated)
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant = ContinuousClock.now
    func now() -> ContinuousClock.Instant { lock.withLock { instant } }
    func advance(_ duration: Duration) { lock.withLock { instant = instant.advanced(by: duration) } }
}

@Test func undoAtDeadline() async throws {
    let clock = TestClock()
    let store = try LedgerStore(now: { clock.now() })
    let original = try fixture()
    _ = try await store.restore(LedgerBackup.decode(LedgerBackup.encode(original)))
    let id = try #require(original.entries.first?.id)
    _ = try await store.delete(id)
    clock.advance(.milliseconds(4_900))
    let restored = try await store.undo(id)
    #expect(restored.1)
    #expect(restored.0 == original)
    _ = try await store.delete(id)
    clock.advance(.seconds(5))
    #expect(try await store.undo(id).1 == false)
}

@Test func restoreRollsBackEveryCheckpoint() async throws {
    struct Injected: Error {}
    let store = try LedgerStore()
    let before = try await store.snapshot()
    let sample = try fixture()
    let backup = try LedgerBackup.decode(LedgerBackup.encode(sample))
    #expect(backup.snapshot == sample)
    for failure in [LedgerStore.RestoreStage.afterClear, .afterEntry, .beforeCommit] {
        await #expect(throws: Injected.self) {
            try await store.restore(backup) { if $0 == failure { throw Injected() } }
        }
        #expect(try await store.snapshot() == before)
    }
    #expect(try await store.restore(backup) == sample)
    let empty = try LedgerBackup.decode(LedgerBackup.encode(LedgerSnapshot()))
    #expect(try await store.restore(empty) == LedgerSnapshot())
}

@Test func backupRejectsBadFilesAndPreservesText() throws {
    let category = Category(kind: .expense, name: "中文，分类")
    let note = "带逗号,引号\"和\n换行"
    let snapshot = try LedgerSnapshot(categories: [category], entries: [
        Entry(kind: .expense, amountMinor: 30, day: day("2026-12-14"), categoryId: category.id, note: note),
        Entry(kind: .expense, amountMinor: 1, day: day("2026-12-15"), categoryId: category.id, note: "  =1+1")
    ])
    let file = try LedgerBackup.encode(snapshot)
    #expect(try LedgerBackup.decode(file).snapshot == snapshot)
    let text = String(decoding: file, as: UTF8.self)
    for mutation in [text.replacingOccurrences(of: "\"schemaVersion\" : 2", with: "\"schemaVersion\" : 3"),
                     text.replacingOccurrences(of: "\"entryCount\" : 2", with: "\"entryCount\" : 4"),
                     text.replacingOccurrences(of: "2026-12-14", with: "2026-02-30"),
                     String(text.dropLast())] {
        #expect(throws: LedgerError.self) { try LedgerBackup.decode(Data(mutation.utf8)) }
    }
    let csv = LedgerCSV.encode(snapshot)
    let csvText = String(decoding: csv, as: UTF8.self)
    #expect(csv.starts(with: [0xEF, 0xBB, 0xBF]))
    #expect(csvText.contains("\"带逗号,引号\"\"和\n换行\",0.30\r\n"))
    #expect(csvText.contains("'  =1+1,0.01"))
    #expect(throws: LedgerError.self) { try LedgerBackup.decode(csv) }
}

@Test func submissionTimeIsRecordedOnceAndPreserved() async throws {
    let store = try LedgerStore()
    let original = try await store.snapshot()
    let category = try #require(original.categories.first { $0.name == "正餐" })
    var entry = try Entry(kind: .expense, amountMinor: 300, day: day("2026-12-14"), categoryId: category.id,
                          submittedAt: 0)
    let before = Int64(Date.now.timeIntervalSince1970.rounded(.down))
    let saved = try await store.save(entry, editing: false)
    let after = Int64(Date.now.timeIntervalSince1970.rounded(.down))
    let timestamp = try #require(saved.entries.first?.submittedAt)
    #expect((before...after).contains(timestamp))
    entry.day = try day("2026-12-15")
    entry.note = "修改备注"
    let edited = try await store.save(entry, editing: true)
    #expect(edited.entries.first?.submittedAt == timestamp)
    #expect(edited.entries.first?.day == entry.day)
    #expect(edited.entries.first?.note == entry.note)
    _ = try await store.delete(entry.id)
    #expect(try await store.undo(entry.id).0 == edited)
    let backup = try LedgerBackup.decode(LedgerBackup.encode(edited))
    #expect(backup.version == 2)
    #expect(backup.snapshot == edited)
    #expect(try await store.restore(backup) == edited)
    let corrupt = String(decoding: try LedgerBackup.encode(edited), as: UTF8.self)
        .replacingOccurrences(of: "\"submittedAt\" : \(timestamp)", with: "\"submittedAt\" : 9223372036854775807")
    #expect(throws: LedgerError.self) { try LedgerBackup.decode(Data(corrupt.utf8)) }
}

@Test func legacyDatabaseAndBackupPreserveUnknownSubmissionTime() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("v1.sqlite")
    let category = Category(kind: .expense, name: "正餐")
    let entry = try Entry(kind: .expense, amountMinor: 1250, day: day("2026-12-14"), categoryId: category.id, note: "旧账单")
    let legacy = LedgerSnapshot(categories: [category], entries: [entry])
    // Recreate the shipped v1 schema without the submission-time column.
    do {
        var connection: OpaquePointer?
        let result = sqlite3_open(url.path, &connection)
        defer { sqlite3_close(connection) }
        try #require(result == SQLITE_OK)
        let schema = """
            CREATE TABLE categories (id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL CHECK(kind IN ('income','expense')),
                name TEXT NOT NULL CHECK(length(name)>0), is_archived INTEGER NOT NULL CHECK(is_archived IN (0,1)), UNIQUE(id, kind));
            CREATE UNIQUE INDEX categories_active_name ON categories(kind, name) WHERE is_archived=0;
            CREATE TABLE entries (id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL CHECK(kind IN ('income','expense')),
                amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor>0),
                entry_date TEXT NOT NULL CHECK(length(entry_date)=10), category_id TEXT NOT NULL, note TEXT,
                FOREIGN KEY(category_id,kind) REFERENCES categories(id,kind) ON DELETE RESTRICT);
            CREATE INDEX entries_date ON entries(entry_date DESC, id);
            CREATE INDEX entries_category_date ON entries(category_id, entry_date DESC, id);
            INSERT INTO categories VALUES ('\(category.id.dbKey)', 'expense', '正餐', 0);
            INSERT INTO entries VALUES ('\(entry.id.dbKey)', 'expense', 1250, '2026-12-14', '\(category.id.dbKey)', '旧账单');
            PRAGMA user_version = 1;
            """
        try #require(sqlite3_exec(connection, schema, nil, nil, nil) == SQLITE_OK)
    }
    let store = try LedgerStore(url: url)
    #expect(try await store.snapshot() == legacy)
    var edit = entry
    edit.note = "修改旧账单"
    edit.submittedAt = 123
    let updated = try await store.save(edit, editing: true)
    #expect(updated.entries.first?.submittedAt == nil)
    #expect(updated.entries.first?.note == "修改旧账单")
    let reopened = try LedgerStore(url: url)
    #expect(try await reopened.snapshot() == updated)

    // For records with no timestamp, the v2 payload differs from v1 only by its version.
    let v1 = String(decoding: try LedgerBackup.encode(legacy), as: UTF8.self)
        .replacingOccurrences(of: "\"schemaVersion\" : 2", with: "\"schemaVersion\" : 1")
    let backup = try LedgerBackup.decode(Data(v1.utf8))
    #expect(backup.version == 1)
    #expect(backup.snapshot == legacy)
    #expect(try await reopened.restore(backup) == legacy)
}
