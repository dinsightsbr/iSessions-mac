import Foundation

enum HistoryRange: String, CaseIterable, Identifiable {
    case day = "24h"
    case week = "7d"
    case month = "30d"

    var id: String { rawValue }

    var interval: TimeInterval {
        switch self {
        case .day: return 86_400
        case .week: return 7 * 86_400
        case .month: return 30 * 86_400
        }
    }

    /// Axis label in local time: "06:00", "seg", "14/10".
    func axisLabel(for date: Date) -> String {
        switch self {
        case .day: return LocalTime.time(date)
        case .week: return LocalTime.weekday(date)
        case .month: return LocalTime.dayMonth(date)
        }
    }

    /// Round instants in local time (every 6 h, every midnight, every 7 days) inside `domain`,
    /// leaving out the ones so close to an edge that their label would be cut. Each day is placed
    /// on its own, so a daylight saving change does not shift the ones after it.
    func ticks(in domain: ClosedRange<Date>) -> [Date] {
        let calendar = LocalTime.calendar
        let hours = self == .day ? [0, 6, 12, 18] : [0]
        let step = self == .month ? 7 : 1
        let margin = domain.upperBound.timeIntervalSince(domain.lowerBound) * 0.06
        var day = calendar.startOfDay(for: domain.lowerBound)
        var ticks: [Date] = []
        while day <= domain.upperBound {
            for hour in hours {
                let tick = hour == 0 ? day : calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
                if tick.timeIntervalSince(domain.lowerBound) > margin, domain.upperBound.timeIntervalSince(tick) > margin {
                    ticks.append(tick)
                }
            }
            guard let next = calendar.date(byAdding: .day, value: step, to: day) else { break }
            day = calendar.startOfDay(for: next)
        }
        return ticks
    }
}

/// What the all-accounts history compares.
enum HistoryMetric: String, CaseIterable, Identifiable {
    case session
    case weekly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .session: return "Sessão (5h)"
        case .weekly: return "Semanal"
        }
    }

    func value(in snapshot: UsageSnapshot) -> Double? {
        switch self {
        case .session: return snapshot.session?.utilization
        case .weekly: return snapshot.bindingWeekly?.utilization
        }
    }
}

struct HistoryPoint: Identifiable, Equatable {
    let date: Date
    let value: Double
    /// Consecutive points with the same segment are joined; a gap (Mac asleep, app closed) starts a new one.
    let segment: Int

    var id: TimeInterval { date.timeIntervalSince1970 }
}

/// One small chart: an account (all-accounts view) or a window of one account.
struct HistorySeries: Identifiable, Equatable {
    let id: String
    let title: String
    let caption: String?
    let points: [HistoryPoint]
    let peak: Double?
    let latest: Double?

    /// The value in effect at `date`: the last point at or before it. Nil before the first point
    /// and inside a gap (the app was not running, so nothing is known there).
    func value(at date: Date) -> Double? {
        guard let index = points.lastIndex(where: { $0.date <= date }) else { return nil }
        let point = points[index]
        if index + 1 < points.count, points[index + 1].segment != point.segment { return nil }
        return point.value
    }
}

enum HistoryBuilder {
    /// The app stores a point at least every 30 min while it runs, so a longer silence is a gap.
    static let gap: TimeInterval = 45 * 60
    /// Enough for a 380 pt wide chart; keeps hover and redraws cheap on 30-day ranges.
    static let maxPoints = 240

    /// One series per account for `metric`. `current` holds the latest snapshot of each account,
    /// which may be newer than the last stored point (the store skips unchanged values).
    static func accountSeries(
        accounts: [Account],
        history: [UsageSnapshot],
        current: [UUID: UsageSnapshot],
        metric: HistoryMetric,
        range: ClosedRange<Date>
    ) -> [HistorySeries] {
        accounts.map { account in
            var samples = history.filter { $0.accountId == account.id }
            if let latest = current[account.id], latest.fetchedAt > (samples.last?.fetchedAt ?? .distantPast) {
                samples.append(latest)
            }
            let values = samples.compactMap { snapshot in
                metric.value(in: snapshot).map { (snapshot.fetchedAt, $0) }
            }
            let caption: String? = metric == .weekly ? current[account.id]?.bindingWeekly?.shortLabel : nil
            return makeSeries(id: account.id.uuidString, title: account.name, caption: caption, samples: values, range: range)
        }
    }

    /// One series per window (5h, weekly, weekly per model) of a single account.
    static func windowSeries(
        history: [UsageSnapshot],
        current: UsageSnapshot?,
        range: ClosedRange<Date>
    ) -> [HistorySeries] {
        var samples = history
        if let current, current.fetchedAt > (samples.last?.fetchedAt ?? .distantPast) {
            samples.append(current)
        }
        var order: [String] = []
        var labels: [String: (label: String, sort: Int)] = [:]
        var values: [String: [(Date, Double)]] = [:]
        for snapshot in samples {
            for window in snapshot.primaryWindows {
                if labels[window.id] == nil {
                    order.append(window.id)
                }
                labels[window.id] = (window.label, window.sortOrder)
                values[window.id, default: []].append((snapshot.fetchedAt, window.utilization))
            }
        }
        return order
            .sorted { (labels[$0]?.sort ?? 9, $0) < (labels[$1]?.sort ?? 9, $1) }
            .map { id in
                makeSeries(id: id, title: labels[id]?.label ?? id, caption: nil, samples: values[id] ?? [], range: range)
            }
    }

    static func makeSeries(
        id: String,
        title: String,
        caption: String?,
        samples: [(Date, Double)],
        range: ClosedRange<Date>
    ) -> HistorySeries {
        let inRange = samples
            .filter { range.contains($0.0) }
            .sorted { $0.0 < $1.0 }
        let points = segmented(downsampled(inRange, range: range), range: range)
        return HistorySeries(
            id: id,
            title: title,
            caption: caption,
            points: points,
            peak: inRange.map(\.1).max(),
            latest: inRange.last?.1
        )
    }

    /// Keeps the highest sample of each time bucket, so peaks survive on long ranges.
    static func downsampled(_ samples: [(Date, Double)], range: ClosedRange<Date>) -> [(Date, Double)] {
        guard samples.count > maxPoints else { return samples }
        let width = range.upperBound.timeIntervalSince(range.lowerBound) / Double(maxPoints)
        var buckets: [Int: (Date, Double)] = [:]
        for sample in samples {
            let index = Int(sample.0.timeIntervalSince(range.lowerBound) / width)
            if let kept = buckets[index], kept.1 >= sample.1 { continue }
            buckets[index] = sample
        }
        return buckets.keys.sorted().compactMap { buckets[$0] }
    }

    /// Splits the line where consecutive points are further apart than a gap. After downsampling
    /// neighbours can be up to two buckets apart, so the threshold grows with the range.
    static func segmented(_ samples: [(Date, Double)], range: ClosedRange<Date>) -> [HistoryPoint] {
        let bucket = range.upperBound.timeIntervalSince(range.lowerBound) / Double(maxPoints)
        let threshold = max(gap, 2.5 * bucket)
        var segment = 0
        var previous: Date?
        return samples.map { sample in
            if let previous, sample.0.timeIntervalSince(previous) > threshold { segment += 1 }
            previous = sample.0
            return HistoryPoint(date: sample.0, value: min(sample.1, 100), segment: segment)
        }
    }
}
