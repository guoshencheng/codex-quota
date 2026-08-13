import Combine
import Foundation

@MainActor
final class QuotaMenuViewModel: ObservableObject, QuotaRefreshStarting {
    @Published private(set) var cachedState: CachedQuotaState?
    @Published private(set) var refreshStatus: RefreshStatus = .idle
    @Published private(set) var historyRange = QuotaHistoryRange.last24Hours
    @Published private(set) var historyPoints: [QuotaHistorySample] = []
    @Published private(set) var historyUnavailable = false

    private let coordinator: QuotaRefreshCoordinator
    private let historyRepository: (any QuotaHistoryRepository)?
    private var refreshTimer: TimerSubscription?
    private var refreshTask: Task<Void, Never>?

    init(
        coordinator: QuotaRefreshCoordinator,
        historyRepository: (any QuotaHistoryRepository)? = nil
    ) {
        self.coordinator = coordinator
        self.historyRepository = historyRepository
        cachedState = coordinator.cachedState()
    }

    convenience init() {
        // The unit-test host launches the full menu-bar App target. It must not
        // touch the user's App Group filesystem while XCTest is establishing its
        // connection; all history behavior is covered with injected repositories.
        let history: (any QuotaHistoryRepository)? = Self.isRunningUnderXCTest
            ? nil
            : LazyQuotaHistoryRepository()

        self.init(
            coordinator: Self.liveCoordinator(historyRepository: history),
            historyRepository: history
        )
    }

    func start() {
        guard refreshTimer == nil else { return }

        if historyRepository is LazyQuotaHistoryRepository {
            // Defer the first production SQLite read until the app has returned
            // to its run loop. Opening an App Group store must never block
            // menu-bar/test-host startup.
            DispatchQueue.main.async { [weak self] in
                self?.reloadHistory()
            }
        } else {
            // Injected/in-memory repositories are already non-blocking and must
            // be visible immediately to previews and deterministic tests.
            reloadHistory()
        }
        refreshNow()
        refreshTimer = TimerSubscription(
            Timer
                .publish(every: 300, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] _ in
                    self?.refreshNow()
                }
        )
    }

    func refreshNow() {
        guard refreshTask == nil else { return }

        let coordinator = coordinator
        refreshTask = Task { [weak self, coordinator] in
            let status = await coordinator.refresh()
            guard let self else { return }
            refreshStatus = status
            cachedState = status.cachedState ?? coordinator.cachedState()
            refreshTask = nil
            reloadHistory()
        }
    }

    func setHistoryRange(_ range: QuotaHistoryRange) {
        historyRange = range
        reloadHistory()
    }

    func reloadHistory() {
        guard let historyRepository else {
            historyPoints = []
            historyUnavailable = true
            return
        }

        do {
            historyPoints = try historyRepository.fetch(range: historyRange, now: Date())
            historyUnavailable = false
        } catch {
            historyPoints = []
            historyUnavailable = true
        }
    }

    /// Adds a small, credential-free data set so the chart can be checked before
    /// the first real five-minute refresh has produced enough observations.
    /// This is explicit user action rather than automatic fake data generation.
    func generateDemoHistory(at now: Date = .now) {
        guard let historyRepository else {
            historyPoints = []
            historyUnavailable = true
            return
        }

        let remainingValues = [
            84, 81, 86, 78, 75, 77, 71, 73,
            67, 64, 69, 61, 65, 58, 62, 55,
            59, 52, 56, 49, 53, 47, 50, 45
        ]
        let resetAt = now.addingTimeInterval(5 * 24 * 60 * 60)
        let start = now.addingTimeInterval(-Double(remainingValues.count - 1) * 60 * 60)

        do {
            for (index, remaining) in remainingValues.enumerated() {
                try historyRepository.append(
                    weeklyWindow: QuotaWindow(
                        usedPercent: 100 - remaining,
                        resetAt: resetAt
                    ),
                    at: start.addingTimeInterval(Double(index) * 60 * 60)
                )
            }
            reloadHistory()
        } catch {
            historyPoints = []
            historyUnavailable = true
        }
    }

    private static func liveCoordinator(
        historyRepository: (any QuotaHistoryRepository)?
    ) -> QuotaRefreshCoordinator {
        let cache: any QuotaSnapshotCaching
        do {
            cache = try QuotaSnapshotStore()
        } catch {
            cache = UnavailableQuotaSnapshotStore()
        }

        return QuotaRefreshCoordinator(
            authStore: CodexAuthStore(),
            apiClient: QuotaAPIClient(),
            snapshotStore: cache,
            widgetReloader: WidgetTimelineReloader(),
            historyRepository: historyRepository
        )
    }

    private static var isRunningUnderXCTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}

/// Defers opening the production SQLite store until the first history operation.
/// App construction stays cheap even when the App Group is unavailable or busy.
@MainActor
private final class LazyQuotaHistoryRepository: QuotaHistoryRepository {
    private var store: QuotaHistoryStore?
    private var didResolve = false

    private func resolvedStore() throws -> QuotaHistoryStore {
        if let store {
            return store
        }
        guard !didResolve else {
            throw QuotaHistoryStoreError.unavailable
        }
        didResolve = true
        do {
            let store = try QuotaHistoryStore()
            self.store = store
            return store
        } catch {
            throw QuotaHistoryStoreError.unavailable
        }
    }

    func append(weeklyWindow: QuotaWindow, at timestamp: Date) throws {
        try resolvedStore().append(weeklyWindow: weeklyWindow, at: timestamp)
    }

    func fetch(range: QuotaHistoryRange, now: Date) throws -> [QuotaHistorySample] {
        try resolvedStore().fetch(range: range, now: now)
    }
}

/// Releasing the view model releases this holder and deterministically cancels its
/// repeating publisher. The unchecked annotation is confined to Combine's
/// non-Sendable cancellation token, which is only created and used on the main actor.
private final class TimerSubscription: @unchecked Sendable {
    private let cancellable: AnyCancellable

    init(_ cancellable: AnyCancellable) {
        self.cancellable = cancellable
    }

    deinit {
        cancellable.cancel()
    }
}

private struct UnavailableQuotaSnapshotStore: QuotaSnapshotCaching {
    func load() throws -> CachedQuotaState? {
        nil
    }

    func save(snapshot: QuotaSnapshot, at attemptedAt: Date) throws {
        throw QuotaSnapshotStoreError.appGroupUnavailable
    }

    func recordFailure(_ error: QuotaRefreshError, at attemptedAt: Date) throws {
        throw QuotaSnapshotStoreError.appGroupUnavailable
    }
}
