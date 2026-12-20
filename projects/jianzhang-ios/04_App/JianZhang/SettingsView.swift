import LedgerCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(LedgerModel.self) private var model
    @State private var file: ExportFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var working = false
    @State private var backup: LedgerBackup?
    @State private var feedback: Feedback?

    private struct Feedback: Identifiable {
        var id: String { title }
        let title: String
        let detail: String
    }

    var body: some View {
        List {
            Section("账本") {
                NavigationLink { CategoriesView() } label: { settingsLabel("分类管理", icon: "tag") }
            }
            Section("文件") {
                Button { prepareExport(isBackup: false) } label: { item("导出账单明细", "CSV", "tablecells") }
                Button { prepareExport(isBackup: true) } label: { item("创建备份", "JSON", "archivebox") }
                Button { importing = true } label: { item("恢复备份", "JSON", "arrow.counterclockwise") }
                if working { ProgressView("正在处理文件") }
            }
            .disabled(working || model.isWorking)
            Section {
                LabeledContent("App 版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.groupedBackground.ignoresSafeArea())
        .navigationTitle("数据/设置")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: file, contentType: file?.type ?? .json,
                      defaultFilename: file?.name) { result in
            switch result {
            case .success: feedback = Feedback(title: "文件已保存", detail: "可在你选择的位置找到。")
            case .failure(let error): report(error, title: "无法保存文件")
            }
            file = nil
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error): report(error, title: "无法打开备份")
            }
        }
        .alert("覆盖当前账本？", isPresented: Binding(get: { backup != nil }, set: { if !$0 { backup = nil } }), presenting: backup) { value in
            Button("取消", role: .cancel) { backup = nil }
            Button("覆盖恢复", role: .destructive) { restore(value) }
        } message: { value in
            Text("备份日期 \(value.exportedAt.formatted(date: .abbreviated, time: .shortened))\n账单 \(value.snapshot.entries.count) 条 · 数据版本 \(value.version)\n\n恢复后，当前账本中的数据将被备份文件替换。此操作不可自动撤销，请确认已备份当前数据。")
        }
        .alert(item: $feedback) { message in
            Alert(title: Text(message.title), message: Text(message.detail), dismissButton: .default(Text("好")))
        }
    }

    private func item(_ title: String, _ format: String, _ icon: String) -> some View {
        HStack {
            settingsLabel(title, icon: icon)
            Spacer()
            Text(format).font(.caption).foregroundStyle(Palette.secondary)
        }
    }

    private func settingsLabel(_ title: String, icon: String) -> some View {
        Label {
            Text(title).foregroundStyle(Palette.ink)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(Palette.secondary)
                .frame(width: 24)
        }
    }

    private func prepareExport(isBackup: Bool) {
        let snapshot = model.ledger
        let date = model.today.rawValue
        working = true
        Task {
            defer { working = false }
            do {
                file = try await Task.detached(priority: .userInitiated) {
                    if isBackup {
                        return try ExportFile(data: LedgerBackup.encode(snapshot), name: "简账备份-\(date)", type: .json)
                    }
                    return ExportFile(data: LedgerCSV.encode(snapshot), name: "简账账单-\(date)", type: .commaSeparatedText)
                }.value
                exporting = true
            } catch { report(error, title: "无法生成文件") }
        }
    }

    private func read(_ url: URL) {
        working = true
        Task {
            defer { working = false }
            do { backup = try await Task.detached(priority: .userInitiated) { try LedgerBackup.read(from: url) }.value }
            catch { report(error, title: "无法读取备份") }
        }
    }

    private func restore(_ value: LedgerBackup) {
        backup = nil
        working = true
        Task {
            defer { working = false }
            do {
                try await model.restore(value)
                feedback = Feedback(title: "恢复完成", detail: "已恢复 \(value.snapshot.entries.count) 条账单。")
            } catch { report(error, title: "恢复失败") }
        }
    }

    private func report(_ error: Error, title: String) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        feedback = Feedback(title: title, detail: error.localizedDescription)
    }
}

private struct ExportFile: FileDocument, Sendable {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    let data: Data
    let name: String
    let type: UTType

    init(data: Data, name: String, type: UTType) { self.data = data; self.name = name; self.type = type }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.init(data: data, name: "简账", type: configuration.contentType)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private struct CategoriesView: View {
    @Environment(LedgerModel.self) private var model
    @State private var kind: EntryKind = .expense
    @State private var editor: CategoryEditorRoute?
    @State private var removing: LedgerCore.Category?
    @State private var error: String?

    var body: some View {
        List {
            Picker("收支分类", selection: $kind) {
                ForEach(EntryKind.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            let categories = model.ledger.categories.filter { !$0.isArchived && $0.kind == kind }
            if categories.isEmpty { ContentUnavailableView("暂无\(kind.title)分类", systemImage: "tag") }
            ForEach(categories) { category in
                Button { editor = CategoryEditorRoute(kind: category.kind, category: category) } label: {
                    HStack {
                        Text(category.name).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("删除", role: .destructive) { removing = category }
                }
                .accessibilityAction(named: Text("删除分类")) { removing = category }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.groupedBackground.ignoresSafeArea())
        .navigationTitle("分类管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("新增分类", systemImage: "plus") { editor = CategoryEditorRoute(kind: kind, category: nil) }
            }
        }
        .sheet(item: $editor) { CategoryEditor(route: $0) }
        .alert("删除分类？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { category in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task { do { try await model.archive(category.id) } catch { self.error = error.localizedDescription } }
            }
        } message: { Text("历史账单会保留「\($0.name)」。") }
        .alert("无法删除分类", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(error ?? "") }
    }
}

private struct CategoryEditorRoute: Identifiable {
    var id: String { category?.id.uuidString ?? kind.rawValue }
    let kind: EntryKind
    let category: LedgerCore.Category?
}

private struct CategoryEditor: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var error: String?
    @State private var saving = false
    let route: CategoryEditorRoute

    init(route: CategoryEditorRoute) {
        self.route = route
        _name = State(initialValue: route.category?.name ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("分类名称", text: $name)
                if let error { Text(error).foregroundStyle(Palette.error) }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.groupedBackground.ignoresSafeArea())
            .navigationTitle(route.category == nil ? "新增\(route.kind.title)分类" : "重命名分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saving = true
                        Task {
                            defer { saving = false }
                            do { try await model.saveCategory(id: route.category?.id, kind: route.kind, name: name); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    }.disabled(saving)
                }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled(saving)
    }
}
