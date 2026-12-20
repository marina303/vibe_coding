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
            VStack(alignment: .leading, spacing: Palette.sectionSpacing) {
                controls
                statistics
            }
            .padding(.horizontal, Palette.pageInset)
            .padding(.vertical, Palette.controlSpacing)
        }
        .background(Palette.surface.ignoresSafeArea())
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
    }

    @ViewBuilder private var statistics: some View {
        if range == nil {
            Label("结束日期不能早于开始日期", systemImage: "calendar.badge.exclamationmark")
                .foregroundStyle(Palette.error)
        } else if resultKey == key, let result {
            switch result {
            case .success(let stats):
                if stats.hasEntries {
                    sectionDivider
                    StatsSummaryView(totals: stats.totals)
                    sectionDivider
                    CategoryChart(groups: stats.categories.filter { $0.category.kind == kind }, kind: $kind)
                    sectionDivider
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

    private var sectionDivider: some View { Divider().overlay(Palette.separator) }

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
        VStack(alignment: .leading, spacing: Palette.controlSpacing) {
            summaryRow("总收入", totals.income, color: Palette.income)
            summaryRow("总支出", totals.expense, color: Palette.expense)
            summaryRow("结余", totals.balance, color: Palette.ink, emphasized: true)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("stats.totals")
    }

    private func summaryRow(_ label: String, _ amount: Int64, color: Color, emphasized: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Palette.controlSpacing) {
            Text(label).foregroundStyle(emphasized ? Palette.ink : Palette.secondary)
            Spacer(minLength: 4)
            Text(Money.display(amount))
                .foregroundStyle(color)
                .fontWeight(.semibold)
                .multilineTextAlignment(.trailing)
        }
        .font(emphasized ? .title3.weight(.semibold) : .body)
    }
}

private struct CategoryChart: View {
    let groups: [CategoryTotal]
    @Binding var kind: EntryKind
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分类占比").font(.headline).foregroundStyle(Palette.ink)
            Picker("收支分类", selection: $kind) {
                ForEach(EntryKind.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            if groups.isEmpty {
                Text("这个范围内暂无\(kind.title)记录").foregroundStyle(Palette.secondary)
            } else {
                Chart(Array(groups.enumerated()), id: \.element.id) { index, group in
                    SectorMark(angle: .value("金额", Double(group.amount)), innerRadius: .ratio(0.61), angularInset: 1)
                        .foregroundStyle(color(index))
                        .accessibilityLabel(group.category.filterTitle)
                        .accessibilityValue(Money.display(group.amount))
                }
                .frame(height: 165)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                        GridRow(alignment: .firstTextBaseline) {
                            HStack(spacing: 7) {
                                Circle().fill(color(index)).frame(width: 9, height: 9).accessibilityHidden(true)
                                Text(group.category.filterTitle).foregroundStyle(Palette.ink)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(Money.display(group.amount))
                                .monospacedDigit().foregroundStyle(Palette.amount(group.category.kind))
                                .multilineTextAlignment(.trailing).gridColumnAlignment(.trailing)
                            Text(group.share, format: .percent.precision(.fractionLength(0...1)))
                                .monospacedDigit().foregroundStyle(Palette.secondary)
                                .gridColumnAlignment(.trailing)
                        }
                    }
                }
                .font(.subheadline)
            }
        }
    }

    private func color(_ index: Int) -> Color {
        Palette.categoryColors[index % Palette.categoryColors.count]
    }
}

private struct TrendChart: View {
    let points: [TrendPoint]
    @Binding var unit: TrendUnit

    private enum Series: String, CaseIterable, Identifiable {
        case income = "收入", expense = "支出", balance = "结余"
        var id: Self { self }
        var color: Color {
            switch self {
            case .income: Palette.income
            case .expense: Palette.expense
            case .balance: Palette.trendBalance
            }
        }
        var stroke: StrokeStyle {
            switch self {
            case .income: StrokeStyle(lineWidth: 2)
            case .expense: StrokeStyle(lineWidth: 2, dash: [6, 4])
            case .balance: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 4])
            }
        }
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
            Text("时间趋势").font(.headline).foregroundStyle(Palette.ink)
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
                            .lineStyle(series.stroke)
                    }
                }
            }
            .chartForegroundStyleScale(["收入": Palette.income, "支出": Palette.expense, "结余": Palette.trendBalance])
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisTick()
                    if let date = value.as(Date.self) {
                        AxisValueLabel {
                            Text(axisLabel(date)).font(.caption2.monospacedDigit())
                        }
                    }
                }
            }
            .chartYAxisLabel("元")
            .environment(\.timeZone, .gmt)
            .frame(height: 193)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { legend }
                VStack(alignment: .leading, spacing: 8) { legend }
            }
            if points.count == 1, let point = points.first {
                ForEach(Series.allCases) { series in
                    LabeledContent(series.rawValue) {
                        Text(Money.display(series.amount(point.totals)))
                            .monospacedDigit()
                            .foregroundStyle(series == .balance ? Palette.ink : series.color)
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private func axisLabel(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 1
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        let spansYears = points.first?.day.rawValue.prefix(4) != points.last?.day.rawValue.prefix(4)
        switch unit {
        case .day: return spansYears ? "\(year)/\(month)/\(day)" : "\(month)/\(day)"
        case .month: return spansYears ? "\(year)/\(month)" : "\(month)月"
        case .year: return "\(year)"
        }
    }

    private var legend: some View {
        ForEach(Series.allCases) { series in
            HStack(spacing: 6) {
                if points.count == 1 {
                    Circle().fill(series.color).frame(width: 8, height: 8)
                } else {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 4))
                        path.addLine(to: CGPoint(x: 22, y: 4))
                    }
                    .stroke(series.color, style: series.stroke)
                    .frame(width: 22, height: 8)
                }
                Text(series.rawValue).font(.caption).foregroundStyle(Palette.secondary)
            }
        }
    }
}
