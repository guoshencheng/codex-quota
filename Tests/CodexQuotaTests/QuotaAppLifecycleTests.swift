import XCTest
@testable import CodexQuota

@MainActor
final class QuotaAppLifecycleTests: XCTestCase {
    func testStartBeginsRefreshIndependentlyOfMenuPopoverAppearance() {
        let refresher = RefreshStarterSpy()
        let lifecycle = QuotaAppLifecycle(refresher: refresher)

        lifecycle.start()

        XCTAssertEqual(refresher.startCount, 1)
    }
}

@MainActor
private final class RefreshStarterSpy: QuotaRefreshStarting {
    private(set) var startCount = 0

    func start() {
        startCount += 1
    }
}
