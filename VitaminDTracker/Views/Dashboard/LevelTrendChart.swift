import Charts
import SwiftUI
import VitaminDTrackerCore

/// Which way the level is heading, and a line with one point per day.
/// Touch and hold the chart to read any day.
struct LevelTrendChart: View {
    let trend: LevelTrend
    /// True when the first point is a blood test instead of a starting estimate.
    let startsAtBloodTest: Bool

    @State private var touchedDate: Date?

    /// Where the dashboard starts calling a level "Sufficient".
    private static let sufficient = 30.0
    /// Shows at least this much range, so a day's small wobble doesn't look like a cliff.
    private static let smallestRange = 8.0

    var body: some View {
        if let first = trend.points.first, let last = trend.points.last, trend.points.count > 1 {
            VStack(alignment: .leading, spacing: 10) {
                heading
                chart(from: first, to: last)
                    .frame(height: 150)
                HStack {
                    Text(startLabel(first))
                    Spacer()
                    Text("Today")
                }
                .padding(.trailing, 22) // Clear of the scale, so "Today" sits under its point.
                .font(.system(size: 12, design: .rounded))
                .foregroundColor(.textSecondary)
                .accessibilityHidden(true)
            }
        } else {
            Label("Your trend starts tomorrow, with a new point each day.", systemImage: "chart.line.uptrend.xyaxis")
                .bodyText()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var touched: LevelTrend.Point? { touchedDate.flatMap(trend.point(nearest:)) }

    /// The trend, or the touched day while a finger is on the chart.
    private var heading: some View {
        HStack(spacing: 8) {
            if let touched {
                Text(touched.date, format: .dateTime.weekday(.wide).month().day())
                    .foregroundColor(.textSecondary)
                Spacer()
                Text("\(touched.level, format: .number.precision(.fractionLength(1))) ng/mL")
                    .fontWeight(.semibold)
                    .foregroundColor(.textPrimary)
            } else if let direction = trend.direction, let change = trend.recentChange {
                Image(systemName: direction.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.trendLine)
                    .frame(width: 26, height: 26)
                    .background(Color.sunYellowLight.opacity(0.6), in: Circle())
                Text(direction.title)
                    .fontWeight(.semibold)
                    .foregroundColor(.textPrimary)
                Spacer()
                Text("\(change.amount, format: .number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))) in \(change.days) \(change.days == 1 ? "day" : "days")")
                    .foregroundColor(.textSecondary)
            }
        }
        .font(.system(size: 15, design: .rounded))
        .frame(height: 26)
        .accessibilityElement(children: .combine)
    }

    private func startLabel(_ first: LevelTrend.Point) -> String {
        let day = first.date.formatted(.dateTime.month().day())
        guard trend.startsAtAnchor else { return day }
        return startsAtBloodTest ? "Blood test, \(day)" : "Started \(day)"
    }

    private var range: ClosedRange<Double> {
        let levels = trend.points.map(\.level)
        guard let low = levels.min(), let high = levels.max() else { return 0...Self.smallestRange }
        let half = max(Self.smallestRange, (high - low) * 1.4) / 2
        let bottom = max(0, (low + high) / 2 - half)
        return bottom...(bottom + half * 2)
    }

    /// Keeps the label off the line, which passes nearby at the start of the chart.
    private var sufficientLabelSide: AnnotationPosition {
        let start = trend.points.prefix(max(1, trend.points.count / 3))
        return start.map(\.level).reduce(0, +) / Double(start.count) < Self.sufficient ? .top : .bottom
    }

    private func chart(from first: LevelTrend.Point, to last: LevelTrend.Point) -> some View {
        Chart {
            if range.contains(Self.sufficient) {
                RuleMark(y: .value("Sufficient", Self.sufficient))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.textSecondary.opacity(0.45))
                    .annotation(position: sufficientLabelSide, alignment: .leading, spacing: 3) {
                        Text("Sufficient from 30")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundColor(.textSecondary)
                    }
            }

            ForEach(trend.points) { point in
                AreaMark(x: .value("Day", point.date),
                         yStart: .value("Bottom", range.lowerBound),
                         yEnd: .value("Level", point.level))
                    .foregroundStyle(LinearGradient(
                        colors: [Color.sunYellow.opacity(0.45), Color.sunYellow.opacity(0)],
                        startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                    .accessibilityHidden(true)
                LineMark(x: .value("Day", point.date), y: .value("Level", point.level))
                    .foregroundStyle(Color.trendLine)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                    .accessibilityLabel(point.date.formatted(.dateTime.month(.wide).day()))
                    .accessibilityValue("\(point.level.formatted(.number.precision(.fractionLength(1)))) nanograms per milliliter")
            }

            if let touched {
                RuleMark(x: .value("Day", touched.date))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Color.textSecondary.opacity(0.4))
            }
            dot(at: touched ?? last)
        }
        .chartYScale(domain: range)
        .chartXScale(domain: first.date...last.date, range: .plotDimension(startPadding: 2, endPadding: 8))
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel()
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .chartXSelection(value: $touchedDate)
        .sensoryFeedback(.selection, trigger: touched?.date)
    }

    @ChartContentBuilder
    private func dot(at point: LevelTrend.Point) -> some ChartContent {
        PointMark(x: .value("Day", point.date), y: .value("Level", point.level))
            .symbolSize(170)
            .foregroundStyle(Color.cardBackground)
            .accessibilityHidden(true)
        PointMark(x: .value("Day", point.date), y: .value("Level", point.level))
            .symbolSize(80)
            .foregroundStyle(Color.trendLine)
            .accessibilityHidden(true)
    }
}

private extension LevelTrend.Direction {
    var title: String {
        switch self {
        case .up: return "Trending up"
        case .down: return "Trending down"
        case .steady: return "Holding steady"
        }
    }

    var symbol: String {
        switch self {
        case .up: return "arrow.up.right"
        case .down: return "arrow.down.right"
        case .steady: return "arrow.right"
        }
    }
}
