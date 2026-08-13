import Foundation
import XCTest
@testable import CodexQuota

@MainActor
final class QuotaHistoryStoreTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testAppendAndFetchReturnsAscendingWeeklySamples() throws {
        let store = try QuotaHistoryStore.inMemory()
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 28, resetAt: now), at: now)
        try store.append(
            weeklyWindow: QuotaWindow(usedPercent: 35, resetAt: now),
            at: now.addingTimeInterval(300)
        )

        let points = try store.fetch(range: .last24Hours, now: now.addingTimeInterval(300))

        XCTAssertEqual(points.map(\.weeklyRemainingPercent), [72, 65])
        XCTAssertEqual(points.map(\.timestamp), [now, now.addingTimeInterval(300)])
        XCTAssertEqual(points.map(\.weeklyUsedPercent), [28, 35])
    }

    func testFetchPrunesPointsOlderThanOneYear() throws {
        let store = try QuotaHistoryStore.inMemory()
        let old = now.addingTimeInterval(-365 * 24 * 60 * 60 - 1)
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 90, resetAt: now), at: old)
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 20, resetAt: now), at: now)

        let points = try store.fetch(range: .lastYear, now: now)

        XCTAssertEqual(points.map(\.weeklyRemainingPercent), [80])
    }

    func testRangesUseTheirOwnCutoff() throws {
        let store = try QuotaHistoryStore.inMemory()
        try store.append(
            weeklyWindow: QuotaWindow(usedPercent: 10, resetAt: now),
            at: now.addingTimeInterval(-2 * 24 * 60 * 60)
        )
        try store.append(
            weeklyWindow: QuotaWindow(usedPercent: 20, resetAt: now),
            at: now.addingTimeInterval(-12 * 60 * 60)
        )

        XCTAssertEqual(try store.fetch(range: .last24Hours, now: now).count, 1)
        XCTAssertEqual(try store.fetch(range: .last7Days, now: now).count, 2)
    }

    func testEmptyStoreReturnsEmptyArray() throws {
        let store = try QuotaHistoryStore.inMemory()
        XCTAssertTrue(try store.fetch(range: .last24Hours, now: now).isEmpty)
    }

    func testDuplicateTimestampsRemainSeparateObservations() throws {
        let store = try QuotaHistoryStore.inMemory()
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 10, resetAt: now), at: now)
        try store.append(weeklyWindow: QuotaWindow(usedPercent: 20, resetAt: now), at: now)

        let points = try store.fetch(range: .last24Hours, now: now)

        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(Set(points.map(\.weeklyRemainingPercent)), Set([90, 80]))
    }
}
