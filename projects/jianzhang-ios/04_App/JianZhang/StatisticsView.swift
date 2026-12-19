import Charts
import LedgerCore
import SwiftUI

struct StatisticsView: View {
    @Environment(LedgerModel.self) private var model
    @State private var period = TimePeriod.month
    @State private var unit = TrendUnit.day
    @State private var browsingDay: LedgerDay?
    @State private var start = Date.now
    @State private var end = Date.now
    @State private var kind = EntryKind.expense
    @State private var result: Result<Stats, Error>?
    @State private var resultKey: Query?

    private struct Query: Equatable {
        let range: ClosedRange<LedgerDay>?
        let unit: TrendUnit
        let revision: Int
    }

    private var range: ClosedRange<LedgerDay>? {
        if period != .custom { return period.bounds(around: browsingDay ?? model.today) }
        let first = LedgerDay(date: start)
        let last = LedgerDay(date: end)
        return first <= last ? first...last : nil
    }

    private var key: Query { Query(range: range, unit: unit, revision: model.revision) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                controls
                statistics
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("统计")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: key) { await load(key) }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            Picker("统计范围", selection: $period) {
                ForEach(TimePeriod.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if period == .custom {
                DatePicker("开始日期", selection: $start, displayedComponents: .date)
                DatePicker("结束日期", selection: $end, displayedComponents: .date)
            } else {
                HStack(spacing: 8) {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel("上一周期")
                    Spacer(minLength: 0)
                    if let range {
                        Text(range.lowerBound == range.upperBound ? range.lowerBound.rawValue : "\(range.lowerBound.rawValue) 至 \(range.upperBound.rawValue)")
                            .font(.subheadline.monospacedDigit())
                            .multilineTextAlignment(.center)
                    }
                    Spacer(minLength: 0)
                    Button { shift(1) } label: { Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel("下一周期")
                }
                if browsingDay != nil {
                    Button("回到当前") { browsingDay = nil }.font(.subheadline)
                }
            }
        }
        .padding(12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var statistics: some View {
        if range == nil {
            Label("结束日期不能早于开始日期", systemImage: "calendar.badge.exclamationmark")
                .foregroundStyle(Palette.expense)
        } else if resultKey == key, let result {
            switch result {
            case .success(let stats):
                if stats.hasEntries {
                    StatsSummaryView(totals: stats.totals)
                    CategoryChart(groups: stats.categories.filter { $0.category.kind == kind }, kind: $kind)
                    TrendChart(points: stats.trend, unit: $unit)
                } else {
                    ContentUnavailableView("所选时间范围内暂无账单", systemImage: "chart.bar.xaxis")
                }
            case .failure(let error):
                ContentUnavailableView("无法计算统计", systemImage: "exclamationmark.circle", description: Text(error.localizedDescription))
            }
        } else {
            ProgressView("正在计算").frame(maxWidth: .infinity)
        }
    }

    private func shift(_ step: Int) {
        let component: Calendar.Component
        switch period {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        case .custom: return
        }
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(byAdding: component, value: step, to: (browsingDay ?? model.today).date()) else { return }
        browsingDay = LedgerDay(date: date)
    }

    private func load(_ key: Query) async {
        guard let range = key.range else { return }
        let ledger = model.ledger
        let worker = Task.detached(priority: .userInitiated) {
            try LedgerStatistics.compute(ledger, in: range, unit: key.unit)
        }
        let value = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
        guard !Task.isCancelled, key == self.key else { return }
        result = value
        resultKey = key
    }
}

private struct StatsSummaryView: View {
    let totals: Totals

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow { Text("总收入"); Text(Money.display(totals.income)).foregroundStyle(Palette.accent) }
            GridRow { Text("总支出"); Text(Money.display(totals.expense)).foregroundStyle(Palette.expense) }
            GridRow { Text("结余").fontWeight(.semibold); Text(Money.display(totals.balance)).fontWeight(.semibold) }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityIdentifier("stats.totals")
    }
}

private struct CategoryChart: View {
    let groups: [CategoryTotal]
    @Binding var kind: EntryKind
    private let colors: [Color] = [Palette.accent, Palette.balance, Palette.expense, .orange, .cyan, .purple, .indigo, .brown, .mint, .pink]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分类占比").font(.headline)
            Picker("收支分类", selection: $kind) {
                ForEach(EntryKind.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            if groups.isEmpty {
                Text("这个范围内暂无\(kind.title)记录").foregroundStyle(.secondary)
            } else {
                Chart(Array(groups.enumerated()), id: \.element.id) { index, group in
                    SectorMark(angle: .value("金额", Double(group.amount)), innerRadius: .ratio(0.61), angularInset: 1)
                        .foregroundStyle(color(index))
                        .accessibilityLabel(group.category.filterTitle)
                        .accessibilityValue(Money.display(group.amount))
                }
                .frame(height: 165)
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    HStack(spacing: 6) {
                        Circle().fill(color(index)).frame(width: 9, height: 9).accessibilityHidden(true)
                        Text(group.category.filterTitle)
                        Spacer()
                        Text(Money.display(group.amount)).monospacedDigit()
                        Text(group.share, format: .percent.precision(.fractionLength(0...1))).foregroundStyle(.secondary)
                    }.font(.subheadline)
                }
            }
        }.card()
    }

    private func color(_ index: Int) -> Color { colors[index % colors.count] }
}

private struct TrendChart: View {
    let points: [TrendPoint]
    @Binding var unit: TrendUnit

    private enum Series: String, CaseIterable, Identifiable {
        case income = "收入", expense = "支出", balance = "结余"
        var id: Self { self }
        func amount(_ totals: Totals) -> Int64 {
            switch self {
            case .income: totals.income
            case .expense: totals.expense
            case .balance: totals.balance
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("时间趋势").font(.headline)
            Picker("时间粒度", selection: $unit) {
                ForEach(TrendUnit.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Chart(points) { point in
                ForEach(Series.allCases) { series in
                    let day = point.day.date(in: .gmt)
                    let value = Double(series.amount(point.totals)) / 100
                    if points.count == 1 {
                        PointMark(x: .value("日期", day), y: .value("金额（元）", value))
                            .foregroundStyle(by: .value("收支", series.rawValue))
                    } else {
                        LineMark(x: .value("日期", day), y: .value("金额（元）", value), series: .value("收支", series.rawValue))
                            .foregroundStyle(by: .value("收支", series.rawValue))
                    }
                }
            }
            .chartForegroundStyleScale(["收入": Palette.accent, "支出": Palette.expense, "结余": Palette.balance])
            .chartYAxisLabel("元")
            .environment(\.timeZone, .gmt)
            .frame(height: 193)
            if points.count == 1, let point = points.first {
                ForEach(Series.allCases) { series in
                    LabeledContent(series.rawValue, value: Money.display(series.amount(point.totals))).font(.subheadline)
                }
            }
        }.card()
    }
}

private extension View {
    func card() -> some View { padding(13).background(Color.white, in: RoundedRectangle(cornerRadius: 14)) }
}
