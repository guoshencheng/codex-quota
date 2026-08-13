import Foundation
import XCTest
@testable import CodexQuota

@MainActor
final class QuotaRefreshCoordinatorTests: XCTestCase {
    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_300)

    func testRefreshSavesSnapshotAndReloadsWidget() async {
        let snapshot = makeSnapshot()
        let cache = QuotaCacheSpy()
        let reloader = WidgetReloaderSpy()
        let coordinator = QuotaRefreshCoordinator(
            authStore: AuthStoreStub(result: .success(CodexCredentials(accessToken: "very-secret-token", accountID: "acct-test"))),
            apiClient: QuotaAPIClientStub(result: .success(snapshot)),
            snapshotStore: cache,
            widgetReloader: reloader,
            now: { self.fixedDate }
        )

        let status = await coordinator.refresh()

        XCTAssertEqual(cache.savedSnapshots, [snapshot])
        XCTAssertTrue(cache.recordedFailures.isEmpty)
        XCTAssertEqual(reloader.reloadCount, 1)
        XCTAssertEqual(
            status,
            .refreshed(CachedQuotaState(snapshot: snapshot, lastError: nil, lastAttemptAt: fixedDate))
        )
    }

    func testSuccessfulWeeklyRefreshAppendsOneHistoryPoint() async {
        let history = HistoryRepositorySpy()
        let snapshot = makeSnapshot(weekly: QuotaWindow(usedPercent: 38, resetAt: fixedDate))
        let coordinator = makeCoordinator(snapshot: snapshot, history: history)

        _ = await coordinator.refresh()

        XCTAssertEqual(history.samples.map(\.weeklyRemainingPercent), [62])
        XCTAssertEqual(history.appendCount, 1)
    }

    func testSuccessfulRefreshWithoutWeeklyWindowDoesNotAppend() async {
        let history = HistoryRepositorySpy()
        let snapshot = QuotaSnapshot(fiveHour: nil, weekly: nil, fetchedAt: fixedDate)
        let coordinator = makeCoordinator(snapshot: snapshot, history: history)

        _ = await coordinator.refresh()

        XCTAssertTrue(history.samples.isEmpty)
        XCTAssertEqual(history.appendCount, 0)
    }

    func testHistoryFailureDoesNotTurnQuotaRefreshIntoFailure() async {
        let history = HistoryRepositorySpy(shouldFail: true)
        let coordinator = makeCoordinator(snapshot: makeSnapshot(), history: history)

        let status = await coordinator.refresh()

        XCTAssertNotNil(status.cachedState?.snapshot)
        XCTAssertNil(status.failureReason)
        XCTAssertEqual(history.appendCount, 1)
    }

    func testUnauthorizedRefreshPreservesCachedSnapshotAndNeverExposesCredentials() async {
        let existingSnapshot = makeSnapshot()
        let existingState = CachedQuotaState(
            snapshot: existingSnapshot,
            lastError: nil,
            lastAttemptAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let cache = QuotaCacheSpy(initialState: existingState)
        let reloader = WidgetReloaderSpy()
        let coordinator = QuotaRefreshCoordinator(
            authStore: AuthStoreStub(result: .success(CodexCredentials(accessToken: "very-secret-token", accountID: "acct-test"))),
            apiClient: QuotaAPIClientStub(result: .failure(.unauthorized)),
            snapshotStore: cache,
            widgetReloader: reloader,
            now: { self.fixedDate }
        )

        let status = await coordinator.refresh()

        XCTAssertTrue(cache.savedSnapshots.isEmpty)
        XCTAssertEqual(cache.recordedFailures, [.unauthorized])
        XCTAssertEqual(cache.state?.snapshot, existingSnapshot)
        XCTAssertEqual(reloader.reloadCount, 1)
        XCTAssertEqual(status.failureReason, .accessDenied)
        XCTAssertFalse(String(describing: status).contains("very-secret-token"))
        XCTAssertFalse(status.bannerText.contains("very-secret-token"))
    }

    func testRefreshNowCoalescesOverlappingRequestsAndAllowsAnotherAfterCompletion() async {
        let snapshot = makeSnapshot()
        let apiClient = DelayedQuotaAPIClient()
        let coordinator = QuotaRefreshCoordinator(
            authStore: AuthStoreStub(result: .success(CodexCredentials(accessToken: "very-secret-token", accountID: "acct-test"))),
            apiClient: apiClient,
            snapshotStore: QuotaCacheSpy(),
            widgetReloader: WidgetReloaderSpy(),
            now: { self.fixedDate }
        )
        let viewModel = QuotaMenuViewModel(coordinator: coordinator)

        viewModel.refreshNow()
        viewModel.refreshNow()
        viewModel.refreshNow()
        await waitUntil { apiClient.fetchCount == 1 }

        apiClient.complete(with: snapshot)
        await waitUntil { viewModel.cachedState?.snapshot == snapshot }

        viewModel.refreshNow()
        await waitUntil { apiClient.fetchCount == 2 }
        apiClient.complete(with: snapshot)
    }

    private func makeSnapshot() -> QuotaSnapshot {
        makeSnapshot(weekly: QuotaWindow(usedPercent: 38, resetAt: fixedDate))
    }

    private func makeSnapshot(weekly: QuotaWindow?) -> QuotaSnapshot {
        QuotaSnapshot(
            fiveHour: QuotaWindow(usedPercent: 72, resetAt: fixedDate),
            weekly: weekly,
            fetchedAt: fixedDate
        )
    }

    private func makeCoordinator(
        snapshot: QuotaSnapshot,
        history: (any QuotaHistoryRepository)?
    ) -> QuotaRefreshCoordinator {
        QuotaRefreshCoordinator(
            authStore: AuthStoreStub(result: .success(CodexCredentials(accessToken: "very-secret-token", accountID: "acct-test"))),
            apiClient: QuotaAPIClientStub(result: .success(snapshot)),
            snapshotStore: QuotaCacheSpy(),
            widgetReloader: WidgetReloaderSpy(),
            historyRepository: history,
            now: { self.fixedDate }
        )
    }

    private func waitUntil(
        _ condition: @escaping @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0 ..< 100 {
            if condition() {
                return
            }
            await Task.yield()
        }
        XCTFail("Condition was not met", file: file, line: line)
    }
}

@MainActor
private struct AuthStoreStub: CodexCredentialsLoading {
    let result: Result<CodexCredentials, CodexAuthError>

    func load() throws -> CodexCredentials {
        try result.get()
    }
}

@MainActor
private struct QuotaAPIClientStub: QuotaFetching {
    let result: Result<QuotaSnapshot, QuotaRefreshError>

    func fetch(credentials: CodexCredentials) async throws -> QuotaSnapshot {
        try result.get()
    }
}

@MainActor
private final class QuotaCacheSpy: QuotaSnapshotCaching {
    private(set) var state: CachedQuotaState?
    private(set) var savedSnapshots: [QuotaSnapshot] = []
    private(set) var recordedFailures: [QuotaRefreshError] = []

    init(initialState: CachedQuotaState? = nil) {
        state = initialState
    }

    func load() throws -> CachedQuotaState? {
        state
    }

    func save(snapshot: QuotaSnapshot, at attemptedAt: Date) throws {
        savedSnapshots.append(snapshot)
        state = CachedQuotaState(snapshot: snapshot, lastError: nil, lastAttemptAt: attemptedAt)
    }

    func recordFailure(_ error: QuotaRefreshError, at attemptedAt: Date) throws {
        recordedFailures.append(error)
        state = CachedQuotaState(snapshot: state?.snapshot, lastError: error, lastAttemptAt: attemptedAt)
    }
}

@MainActor
private final class WidgetReloaderSpy: WidgetReloading {
    private(set) var reloadCount = 0

    func reloadAllTimelines() {
        reloadCount += 1
    }
}

@MainActor
private final class HistoryRepositorySpy: QuotaHistoryRepository {
    private(set) var samples: [QuotaHistorySample] = []
    private(set) var appendCount = 0
    private let shouldFail: Bool

    init(shouldFail: Bool = false) {
        self.shouldFail = shouldFail
    }

    func append(weeklyWindow: QuotaWindow, at timestamp: Date) throws {
        appendCount += 1
        if shouldFail {
            throw QuotaHistoryStoreError.unavailable
        }
        samples.append(
            QuotaHistorySample(
                timestamp: timestamp,
                weeklyRemainingPercent: weeklyWindow.remainingPercent,
                weeklyUsedPercent: weeklyWindow.usedPercent,
                resetAt: weeklyWindow.resetAt
            )
        )
    }

    func fetch(range: QuotaHistoryRange, now: Date) throws -> [QuotaHistorySample] {
        samples
    }
}

@MainActor
private final class DelayedQuotaAPIClient: QuotaFetching {
    private var continuation: CheckedContinuation<QuotaSnapshot, Never>?
    private(set) var fetchCount = 0

    func fetch(credentials: CodexCredentials) async throws -> QuotaSnapshot {
        fetchCount += 1
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
    }

    func complete(with snapshot: QuotaSnapshot) {
        let continuation = continuation
        self.continuation = nil
        continuation?.resume(returning: snapshot)
    }
}
