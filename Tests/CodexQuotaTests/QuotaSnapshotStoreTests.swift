import Foundation
import XCTest
@testable import CodexQuota

final class QuotaSnapshotStoreTests: XCTestCase {
    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
    private let laterDate = Date(timeIntervalSince1970: 1_700_000_300)
    private let suiteName = "CodexQuotaTests.\(UUID().uuidString)"

    func testSaveAndLoadRoundTripSnapshot() throws {
        let defaults = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = QuotaSnapshotStore(defaults: defaults)

        try store.save(snapshot: sampleSnapshot, at: fixedDate)

        XCTAssertEqual(
            try store.load(),
            CachedQuotaState(snapshot: sampleSnapshot, lastError: nil, lastAttemptAt: fixedDate)
        )
    }

    func testRecordFailureRetainsLastSuccessfulSnapshot() throws {
        let defaults = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = QuotaSnapshotStore(defaults: defaults)
        try store.save(snapshot: sampleSnapshot, at: fixedDate)

        try store.recordFailure(.requestTimedOut, at: laterDate)

        XCTAssertEqual(
            try store.load(),
            CachedQuotaState(
                snapshot: sampleSnapshot,
                lastError: .requestTimedOut,
                lastAttemptAt: laterDate
            )
        )
    }

    func testRecordFirstFailurePersistsErrorWithoutSnapshot() throws {
        let defaults = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = QuotaSnapshotStore(defaults: defaults)

        try store.recordFailure(.unauthorized, at: fixedDate)

        XCTAssertEqual(
            try store.load(),
            CachedQuotaState(snapshot: nil, lastError: .unauthorized, lastAttemptAt: fixedDate)
        )
    }

    func testSaveReplacesSnapshotAndClearsStaleError() throws {
        let defaults = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = QuotaSnapshotStore(defaults: defaults)
        try store.recordFailure(.transport, at: fixedDate)
        let replacement = QuotaSnapshot(
            fiveHour: QuotaWindow(usedPercent: 5, resetAt: laterDate),
            weekly: QuotaWindow(usedPercent: 8, resetAt: laterDate),
            fetchedAt: laterDate
        )

        try store.save(snapshot: replacement, at: laterDate)

        XCTAssertEqual(
            try store.load(),
            CachedQuotaState(snapshot: replacement, lastError: nil, lastAttemptAt: laterDate)
        )
    }

    func testSerializedCacheContainsNoCredentials() throws {
        let defaults = try isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = QuotaSnapshotStore(defaults: defaults)

        try store.save(snapshot: sampleSnapshot, at: fixedDate)

        let data = try XCTUnwrap(defaults.data(forKey: QuotaSnapshotStore.cacheKey))
        let serialized = try XCTUnwrap(String(data: data, encoding: .utf8))
        for forbiddenValue in ["access_token", "refresh_token", "id_token", "account_id", "test-access-token", "acct-test"] {
            XCTAssertFalse(serialized.contains(forbiddenValue), "Cache unexpectedly contains \(forbiddenValue)")
        }
    }

    private func isolatedDefaults() throws -> UserDefaults {
        let name = suiteName
        guard let defaults = UserDefaults(suiteName: name) else {
            throw XCTSkip("Unable to create isolated UserDefaults suite")
        }
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private var sampleSnapshot: QuotaSnapshot {
        QuotaSnapshot(
            fiveHour: QuotaWindow(usedPercent: 72, resetAt: fixedDate),
            weekly: QuotaWindow(usedPercent: 38, resetAt: laterDate),
            fetchedAt: fixedDate
        )
    }
}
