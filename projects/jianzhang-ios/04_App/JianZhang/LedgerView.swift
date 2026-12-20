import SwiftUI
import LedgerCore

struct LedgerView: View {
    @Environment(LedgerModel.self) private var model
    @State private var selectedKind: EntryKind = .expense
    @State private var query = ""
    @State private var categoryId: UUID?
    @State private var visible: [Entry] = []
    @State private var loadedKey: Query?
    @State private var totals = Totals()
    @State private var editor: EditorRoute?
    @State private var jump: UUID?
    @State private var failure: String?

    private struct Query: Equatable {
        let kind: EntryKind
        let query: String
        let categoryId: UUID?
        let revision: Int
        let today: LedgerDay
    }

    private var key: Query { Query(kind: selectedKind, query: query, categoryId: categoryId, revision: model.revision, today: model.today) }
    private var isFiltered: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || categoryId != nil }

    var body: some View {
        VStack(spacing: 0) {
            LedgerHeader(totals: totals) { editor = .new }
                .padding(.horizontal, Palette.pageInset)
                .padding(.top, 8)
                .padding(.bottom, 16)
            kindPicker
                .padding(.horizontal, Palette.pageInset)
                .padding(.bottom, Palette.controlSpacing)
            filterBar
                .padding(.horizontal, Palette.pageInset)
                .padding(.bottom, Palette.controlSpacing)
            Divider().overlay(Palette.separator)
                .padding(.horizontal, Palette.pageInset)
            history
        }
        .background(Palette.surface.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: key) { await reload(key) }
        .onChange(of: model.revision) {
            if let categoryId, !model.ledger.categories.contains(where: { $0.id == categoryId && $0.kind == selectedKind }) { self.categoryId = nil }
        }
        .sheet(item: $editor) { route in EntryEditor(route: route, onSaved: showSaved) }
        .alert("账单操作失败", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    private var kindPicker: some View {
        let selection = Binding<EntryKind>(get: { selectedKind }, set: { kind in selectKind(kind) })
        return Picker("账单类型", selection: selection) {
            ForEach(EntryKind.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("ledger.kind")
    }

    private var filterBar: some View {
        HStack(spacing: Palette.controlSpacing) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary).accessibilityHidden(true)
                TextField("搜索备注", text: $query)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("ledger.search")
                if !query.isEmpty {
                    Button("清除关键词", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
                }
            }
            .padding(.horizontal, Palette.controlSpacing)
            .frame(minHeight: 44)
            .background(Palette.groupedBackground, in: RoundedRectangle(cornerRadius: 10))

            Menu {
                Button("所有分类") { categoryId = nil }
                ForEach(model.ledger.categories.filter { $0.kind == selectedKind }) { category in
                    Button(category.filterTitle) { categoryId = category.id }
                }
            } label: {
                Label(model.ledger.categories.first { $0.id == categoryId }?.filterTitle ?? "分类",
                      systemImage: "line.3.horizontal.decrease")
                    .font(.subheadline)
                    .lineLimit(1)
                    .frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(Palette.ink)
            }
            .accessibilityIdentifier("ledger.filter")
        }
    }

    private var history: some View {
        let categories = Dictionary(uniqueKeysWithValues: model.ledger.categories.map { ($0.id, $0.name) })
        return ScrollViewReader { proxy in
            List {
                if loadedKey?.kind != selectedKind {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else if visible.isEmpty {
                    emptyState
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                ForEach(loadedKey?.kind == selectedKind ? visible : []) { entry in
                    Button { editor = .edit(entry) } label: {
                        EntryRow(entry: entry, name: categories[entry.categoryId] ?? "")
                    }
                    .buttonStyle(.plain)
                    .id(entry.id)
                    .listRowBackground(Palette.surface)
                    .listRowInsets(.init(top: 10, leading: Palette.pageInset, bottom: 10, trailing: Palette.pageInset))
                    .listRowSeparatorTint(Palette.separator)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("删除", role: .destructive) { delete(entry.id) }
                            .disabled(model.isWorking)
                            .accessibilityIdentifier("ledger.delete")
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.surface)
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("ledger.history")
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let deletion = model.pendingUndo {
                    HStack {
                        Text("已删除")
                        Spacer()
                        Button("撤销") {
                            Task { do { try await model.undo(deletion.id) } catch { failure = error.localizedDescription } }
                        }
                        .disabled(model.isWorking)
                    }
                    .padding(.horizontal, Palette.pageInset)
                    .padding(.vertical, 8)
                    .background(.regularMaterial)
                }
            }
            .onChange(of: loadedKey, initial: true) {
                if loadedKey == key, let jump, visible.contains(where: { $0.id == jump }) {
                    self.jump = nil
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(jump, anchor: .center) }
                }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if isFiltered {
            ContentUnavailableView {
                Label("无匹配账单", systemImage: "magnifyingglass")
            } actions: {
                Button("清除搜索和筛选") { query = ""; categoryId = nil }
            }
        } else {
            ContentUnavailableView {
                Label(model.ledger.entries.isEmpty ? "暂无账单" : "暂无\(selectedKind.title)账单", systemImage: "list.bullet.rectangle")
            } actions: {
                Button("记第一笔") { editor = .new }.buttonStyle(.bordered)
            }
        }
    }

    private func selectKind(_ kind: EntryKind) {
        guard selectedKind != kind else { return }
        selectedKind = kind
        query = ""
        categoryId = nil
        jump = nil
    }

    private func showSaved(_ entry: Entry) {
        selectKind(entry.kind)
        if !model.ledger.filtered(query: query, categoryId: categoryId, kind: selectedKind).contains(where: { $0.id == entry.id }) {
            query = ""
            categoryId = nil
        }
        jump = entry.id
    }

    private func delete(_ id: UUID) {
        guard !model.isWorking else { return }
        Task {
            do { try await model.delete(id) }
            catch { failure = error.localizedDescription }
        }
    }

    private func reload(_ key: Query) async {
        let snapshot = model.ledger
        let worker = Task.detached(priority: .userInitiated) {
            (snapshot.filtered(query: key.query, categoryId: key.categoryId, kind: key.kind),
             try LedgerStatistics.totals(snapshot, in: TimePeriod.month.bounds(around: key.today)))
        }
        do {
            let (rows, monthlyTotals) = try await worker.value
            guard !Task.isCancelled, key == self.key else { return }
            visible = rows
            totals = monthlyTotals
            loadedKey = key
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

private struct LedgerHeader: View {
    let totals: Totals
    let add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本月结余").font(.subheadline).foregroundStyle(Palette.secondary)
                        .accessibilityIdentifier("ledger.summary")
                    Text(Money.display(totals.balance))
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .accessibilityIdentifier("ledger.balance")
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.48)
                }
                Spacer(minLength: 8)
                Button(action: add) {
                    Label("记一笔", systemImage: "plus")
                        .padding(.horizontal, 4)
                        .frame(minHeight: 32)
                }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.ink)
                    .accessibilityIdentifier("ledger.add")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { amount(.income); amount(.expense) }
                VStack(alignment: .leading, spacing: 4) { amount(.income); amount(.expense) }
            }
        }
    }

    private func amount(_ kind: EntryKind) -> some View {
        HStack(spacing: 5) {
            Text(kind.title).foregroundStyle(Palette.secondary)
            Text(Money.display(kind == .income ? totals.income : totals.expense))
                .monospacedDigit().foregroundStyle(Palette.amount(kind))
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private struct EntryRow: View {
    let entry: Entry
    let name: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                if let note = entry.note { Text(note).font(.subheadline).foregroundStyle(Palette.secondary).lineLimit(2) }
                Text(entry.day.rawValue).font(.caption).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 4)
            Text((entry.kind == .income ? "+" : "−") + Money.display(entry.amountMinor))
                .font(.body.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(Palette.amount(entry.kind))
                .layoutPriority(1)
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(entry.kind.title)
    }
}

enum EditorRoute: Identifiable {
    case new, edit(Entry)
    var id: String { entry?.id.uuidString ?? "new" }
    var entry: Entry? { if case .edit(let entry) = self { return entry }; return nil }
}

struct EntryEditor: View {
    @Environment(LedgerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var kind: EntryKind
    @State private var amount: String
    @State private var categoryId: UUID?
    @State private var date: Date
    @State private var note: String
    @State private var validation: Validation?
    @State private var working = false
    @FocusState private var keyboard: Field?
    let route: EditorRoute
    let onSaved: (Entry) -> Void

    private enum Field { case amount, note }
    private enum Validation { case amount(String), category, other(String) }

    init(route: EditorRoute, onSaved: @escaping (Entry) -> Void) {
        self.route = route
        self.onSaved = onSaved
        let entry = route.entry
        _kind = State(initialValue: entry?.kind ?? .expense)
        _amount = State(initialValue: entry.map { Money.decimal($0.amountMinor) } ?? "")
        _categoryId = State(initialValue: entry?.categoryId)
        _date = State(initialValue: entry?.day.date() ?? .now)
        _note = State(initialValue: entry?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("收支", selection: $kind) { ForEach(EntryKind.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("entry.kind")
                        .onChange(of: kind) { categoryId = nil; validation = nil }
                    HStack {
                        Text("¥").accessibilityHidden(true)
                        TextField("金额", text: $amount)
                            .keyboardType(.decimalPad)
                            .focused($keyboard, equals: .amount)
                            .accessibilityIdentifier("entry.amount")
                    }
                    .font(.title2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(Palette.amount(kind))
                    if case .amount(let message) = validation { errorText(message) }
                }
                Section {
                    Picker("分类", selection: $categoryId) {
                        Text("请选择").tag(UUID?.none)
                        ForEach(model.ledger.categories.filter { $0.kind == kind && (!$0.isArchived || $0.id == route.entry?.categoryId) }) { category in
                            Text(category.filterTitle).tag(Optional(category.id))
                        }
                    }
                    .accessibilityIdentifier("entry.category")
                    if case .category = validation { errorText("请选择分类。") }
                    DatePicker("日期", selection: $date, displayedComponents: .date)
                    TextField("备注（选填）", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($keyboard, equals: .note)
                        .accessibilityIdentifier("entry.note")
                } footer: {
                    if let entry = route.entry {
                        Text("提交时间  \(submissionTime(for: entry))")
                            .font(.footnote)
                            .foregroundStyle(Palette.secondary)
                            .accessibilityIdentifier("entry.submittedAt")
                    }
                }
                if case .other(let message) = validation { errorText(message) }
                if route.entry != nil {
                    Section {
                        Button("删除账单", role: .destructive) { delete() }
                            .disabled(working || model.isWorking)
                            .accessibilityIdentifier("entry.delete")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Palette.groupedBackground.ignoresSafeArea())
            .navigationTitle(route.entry == nil ? "新增账单" : "编辑账单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(working) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }.disabled(working).accessibilityIdentifier("entry.save")
                }
            }
        }
        .interactiveDismissDisabled(working)
        .presentationDetents([.large])
    }

    private func errorText(_ message: String) -> some View { Text(message).font(.footnote).foregroundStyle(Palette.error) }

    private func submissionTime(for entry: Entry) -> String {
        guard let seconds = entry.submittedAt else { return "未记录" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    private func save() {
        let value: Int64
        do { value = try Money.parse(amount) } catch {
            validation = .amount(error.localizedDescription)
            keyboard = .amount
            return
        }
        guard let categoryId else { validation = .category; keyboard = nil; return }
        let entry = Entry(id: route.entry?.id ?? UUID(), kind: kind, amountMinor: value,
                          day: LedgerDay(date: date), categoryId: categoryId, note: note)
        working = true
        Task {
            defer { working = false }
            do { try await model.save(entry, editing: route.entry != nil); onSaved(entry); dismiss() }
            catch { validation = .other(error.localizedDescription) }
        }
    }

    private func delete() {
        guard !working, !model.isWorking, let entry = route.entry else { return }
        working = true
        Task {
            defer { working = false }
            do { try await model.delete(entry.id); dismiss() }
            catch { validation = .other(error.localizedDescription) }
        }
    }
}
