import SwiftUI

struct QuotaMenuView: View {
    @ObservedObject var viewModel: QuotaMenuViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Codex quota")
                .font(.headline)

            if let snapshot = viewModel.cachedState?.snapshot {
                quotaRow(title: "Week", window: snapshot.weekly)

                Text("Last updated \(snapshot.fetchedAt, style: .relative)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let reason = viewModel.refreshStatus.failureReason {
                    failureBanner("Update failed — \(reason.message)")
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Unable to load Codex quota")
                        .font(.headline)
                    if let reason = viewModel.refreshStatus.failureReason {
                        Text(reason.message)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            historyCard

            Divider()

            Button("Refresh now") {
                viewModel.refreshNow()
            }
        }
        .padding()
        .frame(width: 300)
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("History")
                    .font(.headline)
                Spacer()
                Text("Weekly remaining")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Picker("History range", selection: Binding(
                get: { viewModel.historyRange },
                set: { viewModel.setHistoryRange($0) }
            )) {
                ForEach(QuotaHistoryRange.allCases) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            QuotaHistoryChartView(
                points: viewModel.historyPoints,
                range: viewModel.historyRange,
                unavailable: viewModel.historyUnavailable
            )

            if !viewModel.historyUnavailable && viewModel.historyPoints.isEmpty {
                Button("Generate sample data") {
                    viewModel.generateDemoHistory()
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
                Text("Adds local preview points so the chart can be checked before the first real refresh.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    private func quotaRow(title: String, window: QuotaWindow?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .fontWeight(.medium)
                Spacer()
                Text(window.map { "\($0.remainingPercent)% left" } ?? "Unavailable")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if let window {
                ProgressView(value: Double(window.usedPercent), total: 100)
                Text("Resets \(window.resetAt, style: .relative)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func failureBanner(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }
}
