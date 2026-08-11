import SwiftUI
import WidgetKit

struct QuotaWidgetView: View {
    let entry: QuotaWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch entry.state {
            case let .ready(state):
                quotaContent(state)
            case let .stale(state, reason):
                quotaContent(state)
                staleFooter(snapshot: state.snapshot, reason: reason)
            case let .unavailable(reason):
                unavailableContent(reason)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func quotaContent(_ state: CachedQuotaState) -> some View {
        if let snapshot = state.snapshot {
            Text("Codex quota")
                .font(.headline)
            quotaRow(title: "5 hours", window: snapshot.fiveHour)
            quotaRow(title: "Week", window: snapshot.weekly)
        } else {
            unavailableContent(.from(state.lastError))
        }
    }

    private func quotaRow(title: String, window: QuotaWindow?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 4)
                Text(window.map { "\($0.remainingPercent)% left" } ?? "Unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if let window {
                ProgressView(value: Double(window.usedPercent), total: 100)
                    .progressViewStyle(.linear)
                Text("Resets \(window.resetAt, style: .relative)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func staleFooter(snapshot: QuotaSnapshot?, reason: QuotaDisplayError) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let snapshot {
                Text("Updated \(snapshot.fetchedAt, style: .relative)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("Update failed — \(reason.message)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func unavailableContent(_ reason: QuotaDisplayError) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Unable to load Codex quota")
                .font(.headline)
            Text(reason.message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
