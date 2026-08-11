import Foundation

/// The complete credential-free state shared by the host application and widget extension.
struct CachedQuotaState: Codable, Equatable {
    /// This is absent until the first successful usage request completes.
    let snapshot: QuotaSnapshot?
    let lastError: QuotaRefreshError?
    let lastAttemptAt: Date
}

enum QuotaSnapshotStoreError: Error, Equatable {
    case appGroupUnavailable
}

/// Reads the cache required for quota display without exposing any write or network APIs.
protocol QuotaSnapshotLoading {
    func load() throws -> CachedQuotaState?
}

/// Persists quota display data in the shared App Group. Credentials never enter this type.
struct QuotaSnapshotStore: QuotaSnapshotLoading {
    static let appGroupIdentifier = "group.com.guoshencheng.codexquota"
    static let cacheKey = "cachedQuotaState"

    private let defaults: UserDefaults

    /// Creates the production store backed by the host application and widget App Group.
    init() throws {
        guard let defaults = UserDefaults(suiteName: Self.appGroupIdentifier) else {
            throw QuotaSnapshotStoreError.appGroupUnavailable
        }
        self.defaults = defaults
    }

    /// Allows tests and previews to provide an isolated store without touching the App Group.
    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func load() throws -> CachedQuotaState? {
        guard let data = defaults.data(forKey: Self.cacheKey) else {
            return nil
        }
        return try JSONDecoder().decode(CachedQuotaState.self, from: data)
    }

    /// Records a successful request, replacing old quota values and clearing stale errors.
    func save(snapshot: QuotaSnapshot, at attemptedAt: Date = .now) throws {
        try persist(
            CachedQuotaState(snapshot: snapshot, lastError: nil, lastAttemptAt: attemptedAt)
        )
    }

    /// Records a safe refresh failure without discarding the last successfully fetched quota.
    func recordFailure(_ error: QuotaRefreshError, at attemptedAt: Date) throws {
        let previousSnapshot = try load()?.snapshot
        try persist(
            CachedQuotaState(
                snapshot: previousSnapshot,
                lastError: error,
                lastAttemptAt: attemptedAt
            )
        )
    }

    private func persist(_ state: CachedQuotaState) throws {
        let data = try JSONEncoder().encode(state)
        defaults.set(data, forKey: Self.cacheKey)
    }
}
