import SwiftUI
import LedgerCore

@main
struct JianZhangApp: App {
    @State private var model = LedgerModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.light)
                .tint(Palette.accent)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .environment(\.calendar, Calendar(identifier: .gregorian))
        }
    }
}

enum Palette {
    static let surface = Color.white
    static let groupedBackground = color(0xF5F5F7)
    static let ink = color(0x24262B)
    static let secondary = color(0x666C76)
    static let separator = color(0xE5E7EB)
    static let accent = color(0x365D99)
    static let income = color(0x168047)
    static let expense = color(0xC0393D)
    static let error = Color.red
    static let trendBalance = color(0x936B31)
    static let categoryColors: [Color] = [
        color(0x365D99), color(0xB1874B), color(0x66889B), color(0x82709A),
        color(0x6C7970), color(0xB16D67), color(0x8E9BB2), color(0x76664D),
        color(0x9C7890), color(0x52666A)
    ]

    static let pageInset: CGFloat = 20
    static let sectionSpacing: CGFloat = 20
    static let controlSpacing: CGFloat = 12

    static func amount(_ kind: EntryKind) -> Color {
        kind == .income ? income : expense
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255,
              green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }
}

private struct RootView: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var tab: AppTab = .ledger

    enum AppTab { case ledger, statistics, settings }

    var body: some View {
        ZStack {
            Palette.surface.ignoresSafeArea()
            if model.isReady {
                TabView(selection: $tab) {
                    Tab("账单", systemImage: "list.bullet.rectangle", value: AppTab.ledger) {
                        NavigationStack { LedgerView() }
                    }
                    Tab("统计", systemImage: "chart.bar.xaxis", value: AppTab.statistics) {
                        NavigationStack { StatisticsView() }
                    }
                    Tab("数据/设置", systemImage: "gearshape", value: AppTab.settings) {
                        NavigationStack { SettingsView() }
                    }
                }
            } else if let error = model.openError {
                ContentUnavailableView {
                    Label("无法打开账本", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("重试") { Task { await model.open() } }.buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView("正在打开账本")
            }
        }
        .task { await model.open() }
        .onChange(of: phase) { _, phase in
            if phase == .active { model.refreshCurrentDay() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            model.refreshCurrentDay()
        }
    }
}

@MainActor
@Observable
final class LedgerModel {
    private(set) var ledger = LedgerSnapshot()
    private(set) var openError: String?
    private(set) var revision = 0
    private(set) var today = LedgerDay(date: .now)
    private(set) var pendingUndo: LedgerStore.Deletion?
    private(set) var isWorking = false
    private(set) var store: LedgerStore?
    @ObservationIgnored private var undoTask: Task<Void, Never>?

    var isReady: Bool { store != nil }

    func refreshCurrentDay() { today = LedgerDay(date: .now) }

    func open() async {
        guard store == nil, !isWorking else { return }
        isWorking = true
        openError = nil
        defer { isWorking = false }
        do {
            let database = try await openStore()
            publish(try await database.snapshot())
            store = database
        } catch {
            openError = error.localizedDescription
        }
    }

    func save(_ entry: Entry, editing: Bool) async throws {
        try await change { try await $0.save(entry, editing: editing) }
    }

    func saveCategory(id: UUID?, kind: EntryKind, name: String) async throws {
        try await change { try await $0.saveCategory(id: id, kind: kind, name: name) }
    }

    func archive(_ id: UUID) async throws {
        try await change { try await $0.archiveCategory(id) }
    }

    func delete(_ id: UUID) async throws {
        try await change { database in
            let (result, deletion) = try await database.delete(id)
            scheduleUndo(deletion)
            return result
        }
    }

    func undo(_ id: UUID) async throws {
        try await change { database in
            let (result, _) = try await database.undo(id)
            scheduleUndo(await database.latestDeletion())
            return result
        }
    }

    func restore(_ backup: LedgerBackup) async throws {
        try await change { database in
            let result = try await database.restore(backup)
            scheduleUndo(nil)
            return result
        }
    }

    private func publish(_ snapshot: LedgerSnapshot) {
        ledger = snapshot
        revision += 1
    }

    private func change(_ operation: (LedgerStore) async throws -> LedgerSnapshot) async throws {
        guard let store, !isWorking else { throw LedgerError.storage }
        isWorking = true
        defer { isWorking = false }
        publish(try await operation(store))
    }

    private func scheduleUndo(_ deletion: LedgerStore.Deletion?) {
        undoTask?.cancel()
        pendingUndo = deletion
        guard let deletion, let store else { return }
        undoTask = Task { [weak self] in
            try? await ContinuousClock().sleep(until: deletion.deadline)
            guard !Task.isCancelled else { return }
            let next = await store.latestDeletion()
            guard !Task.isCancelled else { return }
            self?.scheduleUndo(next)
        }
    }

    private func openStore() async throws -> LedgerStore {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if let id = environment["JIANZHANG_TEST_LEDGER"].flatMap(UUID.init(uuidString:)) {
            return try await Task.detached {
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(id.uuidString)")
                let url = directory.appendingPathComponent("ledger.sqlite")
                let isNew = !FileManager.default.fileExists(atPath: url.path)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let store = try LedgerStore(url: url)
                if isNew && environment["JIANZHANG_TEST_LONG_LIST"] == "1" {
                    let snapshot = try await store.snapshot()
                    guard let category = snapshot.categories.first(where: { $0.name == "正餐" }) else { throw LedgerError.storage }
                    let entries = try (1...60).map { number in
                        let month = (number - 1) / 20 + 1
                        let day = (number - 1) % 20 + 1
                        guard let date = LedgerDay(String(format: "2026-%02d-%02d", month, day)) else { throw LedgerError.invalidDate }
                        return Entry(kind: .expense, amountMinor: 100, day: date, categoryId: category.id, note: "测试账单 \(number)")
                    }
                    let backup = try LedgerBackup.decode(LedgerBackup.encode(.init(categories: snapshot.categories, entries: entries)))
                    _ = try await store.restore(backup)
                }
                if isNew && environment["JIANZHANG_TEST_VISUAL"] == "1" {
                    let snapshot = try await store.snapshot()
                    let today = LedgerDay(date: .now)
                    let monthStart = TimePeriod.month.bounds(around: today).lowerBound
                    let calendar = Calendar(identifier: .gregorian)
                    let examples: [(EntryKind, String, Int64, String, Int)] = [
                        (.expense, "正餐", 3650, "午餐", 0),
                        (.expense, "交通", 800, "地铁", 1),
                        (.expense, "零食", 1250, "咖啡", 2),
                        (.expense, "购物", 12800, "生活用品", 3),
                        (.expense, "娱乐", 6800, "电影", 4),
                        (.expense, "居住", 95000, "房租", 5),
                        (.expense, "学习", 8900, "书籍", 6),
                        (.income, "工资", 580000, "本月工资", 7),
                        (.income, "红包", 20000, "生日红包", 1)
                    ]
                    let entries = try examples.enumerated().map { index, example in
                        let (kind, name, amount, note, offset) = example
                        guard let category = snapshot.categories.first(where: { $0.name == name && $0.kind == kind }),
                              let date = calendar.date(byAdding: .day, value: -offset, to: today.date()) else { throw LedgerError.storage }
                        return Entry(kind: kind, amountMinor: amount, day: max(monthStart, LedgerDay(date: date)),
                                     categoryId: category.id, note: note, submittedAt: Int64(Date.now.timeIntervalSince1970) - Int64(index))
                    }
                    let backup = try LedgerBackup.decode(LedgerBackup.encode(.init(categories: snapshot.categories, entries: entries)))
                    _ = try await store.restore(backup)
                }
                return store
            }.value
        }
        #endif
        return try await LedgerStore.openLocal()
    }
}
