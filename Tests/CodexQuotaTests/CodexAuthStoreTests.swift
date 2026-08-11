import XCTest
@testable import CodexQuota

final class CodexAuthStoreTests: XCTestCase {
    func testLoadReadsAccessTokenAndAccountID() throws {
        let store = CodexAuthStore(fileURL: fixtureURL(named: "auth-valid"))

        XCTAssertEqual(
            try store.load(),
            CodexCredentials(accessToken: "test-access-token", accountID: "acct-test")
        )
    }

    func testLoadRejectsMissingAccountID() {
        assertLoadError(named: "auth-missing-account", equals: .missingCredentials)
    }

    func testLoadRejectsEmptyAccountID() {
        assertLoadError(named: "auth-empty-account", equals: .missingCredentials)
    }

    func testLoadRejectsMissingAccessToken() {
        assertLoadError(named: "auth-missing-access-token", equals: .missingCredentials)
    }

    func testLoadRejectsEmptyAccessToken() {
        assertLoadError(named: "auth-empty-access-token", equals: .missingCredentials)
    }

    func testLoadRejectsUnreadableFile() {
        let fileURL = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString)
            .appendingPathExtension("json")

        XCTAssertThrowsError(try CodexAuthStore(fileURL: fileURL).load()) { error in
            XCTAssertEqual(error as? CodexAuthError, .unreadableFile)
        }
    }

    func testLoadRejectsInvalidJSON() {
        assertLoadError(named: "auth-invalid", equals: .invalidFormat)
    }

    private func assertLoadError(named fixtureName: String, equals expectedError: CodexAuthError) {
        let store = CodexAuthStore(fileURL: fixtureURL(named: fixtureName))

        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? CodexAuthError, expectedError)
        }
    }

    private func fixtureURL(named name: String) -> URL {
        guard let url = Bundle(for: Self.self).url(forResource: name, withExtension: "json") else {
            XCTFail("Missing test fixture: \(name).json")
            fatalError("Missing test fixture")
        }
        return url
    }
}
