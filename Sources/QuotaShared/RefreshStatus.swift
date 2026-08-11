import Foundation

enum QuotaDisplayError: Equatable {
    case signInToCodex
    case accessDenied
    case requestTimedOut
    case quotaResponseChanged
    case unableToLoad

    var message: String {
        switch self {
        case .signInToCodex:
            "Sign in to Codex"
        case .accessDenied:
            "Access was denied"
        case .requestTimedOut:
            "Request timed out"
        case .quotaResponseChanged:
            "The quota response changed"
        case .unableToLoad:
            "Unable to load Codex quota"
        }
    }

    static func from(_ error: QuotaRefreshError?) -> QuotaDisplayError {
        switch error {
        case .notLoggedIn:
            .signInToCodex
        case .unauthorized:
            .accessDenied
        case .requestTimedOut:
            .requestTimedOut
        case .responseFormatChanged:
            .quotaResponseChanged
        case .transport, nil:
            .unableToLoad
        }
    }
}

/// A UI-facing result containing only normalized quota data and fixed, safe copy.
enum RefreshStatus: Equatable {
    case idle
    case refreshed(CachedQuotaState)
    case failed(QuotaDisplayError, CachedQuotaState?)

    var cachedState: CachedQuotaState? {
        switch self {
        case .idle:
            nil
        case let .refreshed(state):
            state
        case let .failed(_, state):
            state
        }
    }

    var failureReason: QuotaDisplayError? {
        guard case let .failed(reason, _) = self else {
            return nil
        }
        return reason
    }

    var bannerText: String {
        failureReason?.message ?? ""
    }
}
