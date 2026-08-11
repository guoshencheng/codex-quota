import Foundation
import WidgetKit

enum QuotaWidgetState: Equatable {
    case ready(CachedQuotaState)
    case stale(CachedQuotaState, QuotaDisplayError)
    case unavailable(QuotaDisplayError)
}

struct QuotaWidgetEntry: TimelineEntry, Equatable {
    let date: Date
    let state: QuotaWidgetState
}

/// A cache-only WidgetKit provider. It deliberately has no auth, API, or networking dependency.
struct QuotaWidgetTimelineProvider: TimelineProvider {
    private let cache: any QuotaSnapshotLoading
    private let now: () -> Date

    init(cache: any QuotaSnapshotLoading, now: @escaping () -> Date = Date.init) {
        self.cache = cache
        self.now = now
    }

    init() {
        cache = (try? QuotaSnapshotStore()) ?? EmptyQuotaSnapshotLoader()
        now = Date.init
    }

    func placeholder(in context: Context) -> QuotaWidgetEntry {
        QuotaWidgetEntry(date: now(), state: .unavailable(.unableToLoad))
    }

    func getSnapshot(in context: Context, completion: @escaping (QuotaWidgetEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaWidgetEntry>) -> Void) {
        completion(timeline())
    }

    func timeline() -> Timeline<QuotaWidgetEntry> {
        let currentDate = now()
        return Timeline(
            entries: [QuotaWidgetEntry(date: currentDate, state: cachedState())],
            policy: .after(currentDate.addingTimeInterval(300))
        )
    }

    private func entry() -> QuotaWidgetEntry {
        QuotaWidgetEntry(date: now(), state: cachedState())
    }

    private func cachedState() -> QuotaWidgetState {
        do {
            guard let state = try cache.load() else {
                return .unavailable(.unableToLoad)
            }
            guard state.snapshot != nil else {
                return .unavailable(.from(state.lastError))
            }
            guard state.lastError == nil else {
                return .stale(state, .from(state.lastError))
            }
            return .ready(state)
        } catch {
            return .unavailable(.unableToLoad)
        }
    }
}

private struct EmptyQuotaSnapshotLoader: QuotaSnapshotLoading {
    func load() throws -> CachedQuotaState? {
        nil
    }
}
