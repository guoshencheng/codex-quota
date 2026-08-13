import Foundation
import XCTest
@testable import CodexQuota

@MainActor
final class QuotaMenuHistoryTests: XCTestCase {
    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_300)

    func testInitialRangeIs24HoursAndLoadsSamples() async {
        let samples = [
            sample(at: fixedDate.addingTimeInterval(-600), remaining: 72),
            sample(at: fixedDate, remaining: 65)
        ]
        let history = MenuHistoryRepositorySpy(samples: samples)
        let viewModel = makeViewModel(history: history)

        viewModel.start()
        await waitUntil { viewModel.historyPoints.count == samples.count }

        XCTAssertEqual(viewModel.historyRange, .last24Hours)
        XCTAssertEqual(viewModel.historyPoints, samples)
        XCTAssertFalse(viewModel.historyUnavailable)
        XCTAssertEqual(history.lastRange, .last24Hours)
    }

    func testChangingRangeReloadsLocalHistory() {
        let history = MenuHistoryRepositorySpy(samples: [])
        let viewModel = makeViewModel(history: history)

        viewModel.setHistoryRange(.last30Days)

        XCTAssertEqual(viewModel.historyRange, .last30Days)
        XCTAssertEqual(history.lastRange, .last30Days)
        XCTAssertEqual(history.fetchCount, 1)
    }

    func testHistoryReadFailureIsSafeAndDoesNotEraseCurrentQuota() {
        let snapshot = makeSnapshot()
        let history = MenuHistoryRepositorySpy(shouldFail: true)
        let viewModel = makeViewModel(history: history, snapshot: snapshot)

        viewModel.reloadHistory()

        XCTAssertTrue(viewModel.historyUnavailable)
        XCTAssertTrue(viewModel.historyPoints.isEmpty)
        XCTAssertEqual(viewModel.cachedState?.snapshot, snapshot)
    }

    func testGenerateDemoHistoryAddsCredentialFreePointsAndReloadsChartData() {
        let history = MenuHistoryRepositorySpy(samples: [])
        let viewModel = makeViewModel(history: history)

        viewModel.generateDemoHistory()

        XCTAssertEqual(history.appendedSamples.count, 57)
        XCTAssertEqual(viewModel.historyPoints.count, 57)
        XCTAssertEqual(viewModel.historyPoints.first?.weeklyRemainingPercent, 86)
        XCTAssertEqual(viewModel.historyPoints.last?.weeklyRemainingPercent, 60)
        XCTAssertFalse(viewModel.historyUnavailable)
        XCTAssertTrue(history.appendedSamples.allSatisfy { sample in
            sample.weeklyUsedPercent + sample.weeklyRemainingPercent == 100
        })
    }

    func testGenerateDemoHistoryKeepsExistingSamples() {
        let existing = sample(at: fixedDate, remaining: 91)
        let history = MenuHistoryRepositorySpy(samples: [existing])
        let viewModel = makeViewModel(history: history)

        viewModel.generateDemoHistory()

        XCTAssertEqual(viewModel.historyPoints.count, 58)
        XCTAssertEqual(viewModel.historyPoints.first, existing)
    }

    func testMenuCasesHideOneYearRangeWithoutRemovingStoreSupport() {
        XCTAssertEqual(QuotaHistoryRange.menuCases, [.last24Hours, .last7Days, .last30Days])
        XCTAssertTrue(QuotaHistoryRange.allCases.contains(.lastYear))
    }

    private func makeViewModel(
        history: (any QuotaHistoryRepository)?,
        snapshot: QuotaSnapshot? = nil
    ) -> QuotaMenuViewModel {
        let coordinator = QuotaRefreshCoordinator(
            authStore: MenuAuthStoreStub(),
            apiClient: MenuQuotaAPIClientStub(snapshot: snapshot ?? makeSnapshot()),
            snapshotStore: MenuQuotaCacheSpy(snapshot: snapshot),
            widgetReloader: MenuWidgetReloaderSpy(),
            historyRepository: history,
            now: { self.fixedDate }
        )
        return QuotaMenuViewModel(coordinator: coordinator, historyRepository: history)
    }

    private func makeSnapshot() -> QuotaSnapshot {
        QuotaSnapshot(
            fiveHour: nil,
            weekly: QuotaWindow(usedPercent: 38, resetAt: fixedDate),
            fetchedAt: fixedDate
        )
    }

    private func sample(at timestamp: Date, remaining: Int) -> QuotaHistorySample {
        QuotaHistorySample(
            timestamp: timestamp,
            weeklyRemainingPercent: remaining,
            weeklyUsedPercent: 100 - remaining,
            resetAt: fixedDate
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
private final class MenuHistoryRepositorySpy: QuotaHistoryRepository {
    private(set) var lastRange: QuotaHistoryRange?
    private(set) var fetchCount = 0
    private(set) var appendedSamples: [QuotaHistorySample] = []
    private let samples: [QuotaHistorySample]
    private let shouldFail: Bool

    init(samples: [QuotaHistorySample] = [], shouldFail: Bool = false) {
        self.samples = samples
        self.shouldFail = shouldFail
    }

    func fetch(range: QuotaHistoryRange, now: Date) throws -> [QuotaHistorySample] {
        fetchCount += 1
        lastRange = range
        if shouldFail {
            throw QuotaHistoryStoreError.unavailable
        }
        return samples + appendedSamples
    }

    func append(weeklyWindow: QuotaWindow, at timestamp: Date) throws {
        appendedSamples.append(
            QuotaHistorySample(
                timestamp: timestamp,
                weeklyRemainingPercent: weeklyWindow.remainingPercent,
                weeklyUsedPercent: weeklyWindow.usedPercent,
                resetAt: weeklyWindow.resetAt
            )
        )
    }
}

@MainActor
private struct MenuAuthStoreStub: CodexCredentialsLoading {
    func load() throws -> CodexCredentials {
        CodexCredentials(accessToken: "test-access-token", accountID: "acct-test")
    }
}

@MainActor
private struct MenuQuotaAPIClientStub: QuotaFetching {
    let snapshot: QuotaSnapshot

    func fetch(credentials: CodexCredentials) async throws -> QuotaSnapshot {
        snapshot
    }
}

@MainActor
private final class MenuQuotaCacheSpy: QuotaSnapshotCaching {
    private var state: CachedQuotaState?

    init(snapshot: QuotaSnapshot?) {
        if let snapshot {
            state = CachedQuotaState(snapshot: snapshot, lastError: nil, lastAttemptAt: snapshot.fetchedAt)
        }
    }

    func load() throws -> CachedQuotaState? {
        state
    }

    func save(snapshot: QuotaSnapshot, at attemptedAt: Date) throws {
        state = CachedQuotaState(snapshot: snapshot, lastError: nil, lastAttemptAt: attemptedAt)
    }

    func recordFailure(_ error: QuotaRefreshError, at attemptedAt: Date) throws {
        state = CachedQuotaState(snapshot: state?.snapshot, lastError: error, lastAttemptAt: attemptedAt)
    }
}

@MainActor
private final class MenuWidgetReloaderSpy: WidgetReloading {
    func reloadAllTimelines() {}
}
