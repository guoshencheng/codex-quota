import Foundation

@MainActor
protocol QuotaRefreshStarting {
    func start()
}

/// Starts refresh work when the menu-bar application launches, rather than when its
/// transient popover is first opened.
@MainActor
final class QuotaAppLifecycle {
    private let refresher: any QuotaRefreshStarting

    init(refresher: any QuotaRefreshStarting) {
        self.refresher = refresher
    }

    func start() {
        refresher.start()
    }
}
