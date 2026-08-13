import Charts
import SwiftUI

/// The menu-bar history visualization. It intentionally receives only the
/// credential-free samples returned by the local history repository.
struct QuotaHistoryChartView: View {
    let points: [QuotaHistorySample]
    let range: QuotaHistoryRange
    let unavailable: Bool

    var body: some View {
        Group {
            if unavailable {
                unavailableView
            } else if points.isEmpty {
                emptyView
            } else {
                chart
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var chart: some View {
        Chart {
            // Use the array offset as the ForEach identity. The persistence
            // layer deliberately retains duplicate timestamps, so timestamp
            // alone is not a safe SwiftUI identity for chart marks.
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                AreaMark(
                    x: .value("Time", point.timestamp),
                    y: .value("Remaining", point.weeklyRemainingPercent)
                )
                .foregroundStyle(.blue.opacity(0.16))

                LineMark(
                    x: .value("Time", point.timestamp),
                    y: .value("Remaining", point.weeklyRemainingPercent)
                )
                .foregroundStyle(.blue)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .chartYScale(domain: 0 ... 100)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let percent = value.as(Int.self) {
                        Text("\(percent)%")
                            .font(.caption2)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(format: xAxisFormat)
            }
        }
        .frame(height: 148)
        .accessibilityLabel("Weekly remaining quota history for \(range.rawValue)")
    }

    private var xAxisFormat: Date.FormatStyle {
        switch range {
        case .last24Hours:
            .dateTime.hour().minute()
        case .last7Days, .last30Days:
            .dateTime.month(.abbreviated).day()
        case .lastYear:
            .dateTime.month(.abbreviated)
        }
    }

    private var emptyView: some View {
        Text("No history for this range")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(height: 148)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("No quota history for the selected range")
    }

    private var unavailableView: some View {
        VStack(spacing: 6) {
            Image(systemName: "externaldrive.badge.xmark")
                .foregroundStyle(.secondary)
            Text("History unavailable")
                .font(.caption)
            Text("The local history database could not be opened.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(height: 148)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
