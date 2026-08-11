import Foundation
import WidgetKit
import XCTest
@testable import CodexQuota

@MainActor
final class QuotaWidgetTimelineProviderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let refreshDate = Date(timeIntervalSince1970: 1_700_000_300)

    func testReadyCacheProducesReadyEntryAndFiveMinuteRefresh() {
        let state = CachedQuotaState(
            snapshot: QuotaSnapshot(
                fiveHour: QuotaWindow(usedPercent: 70, resetAt: refreshDate),
                weekly: QuotaWindow(usedPercent: 30, resetAt: refreshDate),
                fetchedAt: now
            ),
            lastError: nil,
            lastAttemptAt: now
        )
        let provider = QuotaWidgetTimelineProvider(
            cache: StubQuotaSnapshotLoader(result: .success(state)),
            now: { self.now }
        )

        let timeline = provider.timeline()

        XCTAssertEqual(timeline.entries, [QuotaWidgetEntry(date: now, state: .ready(state))])
        XCTAssertEqual(timeline.policy, .after(now.addingTimeInterval(300)))
    }

    func testMissingCacheProducesUnavailableEntryAndFiveMinuteRefresh() {
        let provider = QuotaWidgetTimelineProvider(
            cache: StubQuotaSnapshotLoader(result: .success(nil)),
            now: { self.now }
        )

        let timeline = provider.timeline()

        XCTAssertEqual(
            timeline.entries,
            [QuotaWidgetEntry(date: now, state: .unavailable(.unableToLoad))]
        )
        XCTAssertEqual(timeline.policy, .after(now.addingTimeInterval(300)))
    }

    func testCacheReadErrorProducesUnavailableEntry() {
        let provider = QuotaWidgetTimelineProvider(
            cache: StubQuotaSnapshotLoader(result: .failure(CacheReadError.failed)),
            now: { self.now }
        )

        XCTAssertEqual(
            provider.timeline().entries,
            [QuotaWidgetEntry(date: now, state: .unavailable(.unableToLoad))]
        )
    }

    func testFailedRefreshWithCachedSnapshotProducesStaleEntry() {
        let snapshot = QuotaSnapshot(
            fiveHour: QuotaWindow(usedPercent: 70, resetAt: refreshDate),
            weekly: QuotaWindow(usedPercent: 30, resetAt: refreshDate),
            fetchedAt: now
        )
        let state = CachedQuotaState(
            snapshot: snapshot,
            lastError: .requestTimedOut,
            lastAttemptAt: refreshDate
        )
        let provider = QuotaWidgetTimelineProvider(
            cache: StubQuotaSnapshotLoader(result: .success(state)),
            now: { self.now }
        )

        XCTAssertEqual(
            provider.timeline().entries,
            [
                QuotaWidgetEntry(
                    date: now,
                    state: .stale(state, .requestTimedOut)
                ),
            ]
        )
    }
}

private struct StubQuotaSnapshotLoader: QuotaSnapshotLoading {
    let result: Result<CachedQuotaState?, Error>

    func load() throws -> CachedQuotaState? {
        try result.get()
    }
}

private enum CacheReadError: Error {
    case failed
}
