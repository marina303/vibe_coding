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
    static let background = Color(red: 0.97, green: 0.97, blue: 0.95)
    static let accent = Color(red: 0.16, green: 0.34, blue: 0.27)
    static let expense = Color(red: 0.60, green: 0.29, blue: 0.22)
    static let balance = Color(red: 0.26, green: 0.38, blue: 0.56)
}

private struct RootView: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var tab: AppTab = .ledger

    enum AppTab { case ledger, statistics, settings }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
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
                return store
            }.value
        }
        #endif
        return try await LedgerStore.openLocal()
    }
}
