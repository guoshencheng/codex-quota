import Combine
import Foundation

@MainActor
final class QuotaMenuViewModel: ObservableObject, QuotaRefreshStarting {
    @Published private(set) var cachedState: CachedQuotaState?
    @Published private(set) var refreshStatus: RefreshStatus = .idle

    private let coordinator: QuotaRefreshCoordinator
    private var refreshTimer: TimerSubscription?
    private var refreshTask: Task<Void, Never>?

    init(coordinator: QuotaRefreshCoordinator) {
        self.coordinator = coordinator
        cachedState = coordinator.cachedState()
    }

    convenience init() {
        self.init(coordinator: Self.liveCoordinator())
    }

    func start() {
        guard refreshTimer == nil else { return }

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
        }
    }

    private static func liveCoordinator() -> QuotaRefreshCoordinator {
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
            widgetReloader: WidgetTimelineReloader()
        )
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
