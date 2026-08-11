import SwiftUI

struct QuotaMenuView: View {
    @ObservedObject var viewModel: QuotaMenuViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Codex quota")
                .font(.headline)

            if let snapshot = viewModel.cachedState?.snapshot {
                quotaRow(title: "5 hours", window: snapshot.fiveHour)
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

            Divider()

            Button("Refresh now") {
                viewModel.refreshNow()
            }
        }
        .padding()
        .frame(width: 300)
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
