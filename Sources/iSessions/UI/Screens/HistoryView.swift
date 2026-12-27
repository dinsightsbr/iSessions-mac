import SwiftUI
import Charts

/// "Histórico": one small chart per account (or per limit of one account), all on the same
/// 0–100 % scale and the same time axis so they compare by eye. Hovering any chart reads all
/// of them at the same instant.
@MainActor
struct HistoryView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var hover = HistoryHover()

    private var range: HistoryRange { store.historyRange }
    private var metric: HistoryMetric { store.historyMetric }

    var body: some View {
        let end = store.historyEnd
        let domain = end.addingTimeInterval(-range.interval)...end
        let filtered = filteredAccount
        let series = makeSeries(account: filtered, domain: domain)

        VStack(alignment: .leading, spacing: 10) {
            controls(filtered: filtered)

            if store.accounts.isEmpty {
                EmptyState(
                    icon: "chart.xyaxis.line",
                    title: "Nenhuma conta",
                    message: "Adicione uma conta para começar a guardar o histórico."
                )
            } else if series.allSatisfy({ $0.points.isEmpty }) {
                EmptyState(
                    icon: "chart.xyaxis.line",
                    title: "Ainda sem histórico",
                    message: "O app guarda um ponto a cada atualização enquanto está aberto. Volte em alguns minutos."
                )
            } else {
                HoverCaption(hover: hover, fallback: caption(for: filtered), now: store.now)
                VStack(spacing: 12) {
                    ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                        SeriesRow(
                            series: item,
                            domain: domain,
                            range: range,
                            showAxis: index == series.count - 1,
                            hover: hover
                        )
                    }
                }
            }
        }
        .padding(.horizontal, Theme.contentInset - Theme.rowOutset)
        .padding(.top, 2)
        .environment(\.timeZone, LocalTime.timeZone)
        .environment(\.calendar, LocalTime.calendar)
    }

    private var filteredAccount: Account? {
        guard let id = store.historyAccountId else { return nil }
        return store.accounts.first { $0.id == id }
    }

    private func makeSeries(account: Account?, domain: ClosedRange<Date>) -> [HistorySeries] {
        let since = domain.lowerBound
        if let account {
            return HistoryBuilder.windowSeries(
                history: store.history.snapshots(for: account.id, since: since),
                current: store.snapshot(for: account),
                range: domain
            )
        }
        return HistoryBuilder.accountSeries(
            accounts: store.accounts,
            history: store.history.snapshots.filter { $0.fetchedAt >= since },
            current: store.snapshots,
            metric: metric,
            range: domain
        )
    }

    private func caption(for account: Account?) -> String {
        if let account {
            return "Cada limite de \(account.name)"
        }
        return "\(metric.title) de cada conta"
    }

    @ViewBuilder
    private func controls(filtered: Account?) -> some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Conta", selection: $store.historyAccountId) {
                    Text("Todas as contas").tag(UUID?.none)
                    Divider()
                    ForEach(store.accounts) { account in
                        Text(account.name).tag(Optional(account.id))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 5) {
                    Text(filtered?.name ?? "Todas as contas")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Ver todas as contas ou só uma")

            Spacer(minLength: 8)

            Picker("Período", selection: $store.historyRange) {
                ForEach(HistoryRange.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 140)
        }

        if filtered == nil {
            Picker("Medida", selection: $store.historyMetric) {
                ForEach(HistoryMetric.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

/// Shared hover position; only the views that draw it observe it, so the charts themselves do
/// not redraw on every mouse move.
@MainActor
final class HistoryHover: ObservableObject {
    @Published var date: Date?
}

private struct HoverCaption: View {
    @ObservedObject var hover: HistoryHover
    let fallback: String
    let now: Date

    var body: some View {
        Text(hover.date.map { LocalTime.dayTime($0, now: now) } ?? fallback)
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

private struct SeriesRow: View {
    let series: HistorySeries
    let domain: ClosedRange<Date>
    let range: HistoryRange
    let showAxis: Bool
    let hover: HistoryHover

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(series.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                if let caption = series.caption {
                    Text(caption)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                SeriesValue(series: series, hover: hover)
            }
            SeriesChart(series: series, domain: domain, range: range, showAxis: showAxis, hover: hover)
        }
    }
}

/// Value at the hovered instant (or the latest), plus the peak of the period.
private struct SeriesValue: View {
    let series: HistorySeries
    @ObservedObject var hover: HistoryHover

    var body: some View {
        let value = hover.date == nil ? series.latest : hover.date.flatMap { series.value(at: $0) }
        HStack(spacing: 6) {
            Text(value?.percentText ?? "—")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
            if let peak = series.peak {
                Text("pico \(peak.percentText)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SeriesChart: View {
    let series: HistorySeries
    let domain: ClosedRange<Date>
    let range: HistoryRange
    let showAxis: Bool
    let hover: HistoryHover

    var body: some View {
        Chart {
            ForEach(series.points) { point in
                AreaMark(
                    x: .value("Hora", point.date),
                    yStart: .value("Base", 0.0),
                    yEnd: .value("Uso", point.value),
                    series: .value("Trecho", point.segment)
                )
                .interpolationMethod(.stepEnd)
                .foregroundStyle(Theme.accent.opacity(0.12))

                LineMark(
                    x: .value("Hora", point.date),
                    y: .value("Uso", point.value),
                    series: .value("Trecho", point.segment)
                )
                .interpolationMethod(.stepEnd)
                .foregroundStyle(Theme.accent)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            RuleMark(y: .value("Limite", 100.0))
                .foregroundStyle(Color.primary.opacity(0.10))
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...100)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: range.ticks(in: domain)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.primary.opacity(0.10))
                if showAxis {
                    AxisValueLabel(anchor: .top) {
                        if let date = value.as(Date.self) {
                            Text(range.axisLabel(for: date))
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            HoverLayer(proxy: proxy, hover: hover, domain: domain)
        }
        .frame(height: showAxis ? 52 : 34)
        .accessibilityLabel("\(series.title): pico \(series.peak?.percentText ?? "—"), agora \(series.latest?.percentText ?? "—")")
    }
}

/// Tracks the pointer over a chart and draws the shared crosshair.
private struct HoverLayer: View {
    let proxy: ChartProxy
    @ObservedObject var hover: HistoryHover
    let domain: ClosedRange<Date>

    var body: some View {
        GeometryReader { geometry in
            let plot = proxy.plotFrame.map { geometry[$0] } ?? CGRect(origin: .zero, size: geometry.size)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            if let date: Date = proxy.value(atX: location.x - plot.minX) {
                                hover.date = min(max(date, domain.lowerBound), domain.upperBound)
                            }
                        case .ended:
                            hover.date = nil
                        }
                    }
                if let date = hover.date, let x = proxy.position(forX: date) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.35))
                        .frame(width: 1, height: plot.height)
                        .offset(x: plot.minX + x - 0.5, y: plot.minY)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}
