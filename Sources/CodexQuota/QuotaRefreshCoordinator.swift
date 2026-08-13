import Foundation

/// Narrow dependencies make the refresh pipeline deterministic and prevent credentials
/// from crossing into the cache or UI layers.
@MainActor
protocol CodexCredentialsLoading {
    func load() throws -> CodexCredentials
}

@MainActor
protocol QuotaFetching {
    func fetch(credentials: CodexCredentials) async throws -> QuotaSnapshot
}

@MainActor
protocol QuotaSnapshotCaching {
    func load() throws -> CachedQuotaState?
    func save(snapshot: QuotaSnapshot, at attemptedAt: Date) throws
    func recordFailure(_ error: QuotaRefreshError, at attemptedAt: Date) throws
}

/// Keeps WidgetKit out of the testable refresh pipeline.
@MainActor
protocol WidgetReloading {
    func reloadAllTimelines()
}

@MainActor
final class QuotaRefreshCoordinator {
    private let authStore: any CodexCredentialsLoading
    private let apiClient: any QuotaFetching
    private let snapshotStore: any QuotaSnapshotCaching
    private let historyRepository: (any QuotaHistoryRepository)?
    private let widgetReloader: any WidgetReloading
    private let now: () -> Date

    init(
        authStore: any CodexCredentialsLoading,
        apiClient: any QuotaFetching,
        snapshotStore: any QuotaSnapshotCaching,
        widgetReloader: any WidgetReloading,
        historyRepository: (any QuotaHistoryRepository)? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.authStore = authStore
        self.apiClient = apiClient
        self.snapshotStore = snapshotStore
        self.historyRepository = historyRepository
        self.widgetReloader = widgetReloader
        self.now = now
    }

    func cachedState() -> CachedQuotaState? {
        try? snapshotStore.load()
    }

    /// Performs the only credential-bearing pipeline. Its returned value never includes
    /// a credential or an underlying error description suitable only for diagnostics.
    func refresh() async -> RefreshStatus {
        defer { widgetReloader.reloadAllTimelines() }

        let credentials: CodexCredentials
        do {
            credentials = try authStore.load()
        } catch {
            return recordFailure(.notLoggedIn, displayError: .signInToCodex)
        }

        do {
            let snapshot = try await apiClient.fetch(credentials: credentials)
            let attemptedAt = now()
            do {
                try snapshotStore.save(snapshot: snapshot, at: attemptedAt)

                // History is an auxiliary best-effort record. A persistence failure
                // must not turn an otherwise successful quota refresh into an error,
                // and no point is recorded for snapshots without a weekly window.
                if let weeklyWindow = snapshot.weekly {
                    do {
                        try historyRepository?.append(weeklyWindow: weeklyWindow, at: attemptedAt)
                    } catch {
                        // Keep the successful quota result and its safe status. The
                        // history repository intentionally hides raw persistence errors.
                    }
                }

                return .refreshed(
                    CachedQuotaState(snapshot: snapshot, lastError: nil, lastAttemptAt: attemptedAt)
                )
            } catch {
                return .failed(.unableToLoad, cachedState())
            }
        } catch let error as QuotaRefreshError {
            return recordFailure(error, displayError: Self.displayError(for: error))
        } catch {
            return recordFailure(.transport, displayError: .unableToLoad)
        }
    }

    private func recordFailure(
        _ error: QuotaRefreshError,
        displayError: QuotaDisplayError
    ) -> RefreshStatus {
        do {
            try snapshotStore.recordFailure(error, at: now())
        } catch {
            return .failed(.unableToLoad, cachedState())
        }
        return .failed(displayError, cachedState())
    }

    private static func displayError(for error: QuotaRefreshError) -> QuotaDisplayError {
        switch error {
        case .notLoggedIn:
            .signInToCodex
        case .unauthorized:
            .accessDenied
        case .requestTimedOut:
            .requestTimedOut
        case .responseFormatChanged:
            .quotaResponseChanged
        case .transport:
            .unableToLoad
        }
    }
}

extension CodexAuthStore: CodexCredentialsLoading {}
extension QuotaAPIClient: QuotaFetching {}
extension QuotaSnapshotStore: QuotaSnapshotCaching {}
