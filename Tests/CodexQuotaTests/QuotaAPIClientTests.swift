import Foundation
import XCTest
@testable import CodexQuota

final class QuotaAPIClientTests: XCTestCase {
    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_123)

    func testDecodeMapsPrimaryAndSecondaryWindows() throws {
        let snapshot = try QuotaPayloadDecoder().decode(
            data: fixtureData(named: "usage-valid"),
            fetchedAt: fixedDate
        )

        XCTAssertEqual(snapshot.fiveHour?.usedPercent, 72)
        XCTAssertEqual(snapshot.fiveHour?.remainingPercent, 28)
        XCTAssertEqual(snapshot.fiveHour?.resetAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(snapshot.weekly?.usedPercent, 38)
        XCTAssertEqual(snapshot.weekly?.remainingPercent, 62)
        XCTAssertEqual(snapshot.weekly?.resetAt, ISO8601DateFormatter().date(from: "2026-08-18T00:00:00Z"))
        XCTAssertEqual(snapshot.fetchedAt, fixedDate)
    }

    func testDecodeAcceptsWeeklyOnlyWindow() throws {
        let snapshot = try QuotaPayloadDecoder().decode(
            data: fixtureData(named: "usage-weekly-only"),
            fetchedAt: fixedDate
        )

        XCTAssertNil(snapshot.fiveHour)
        XCTAssertEqual(snapshot.weekly?.usedPercent, 28)
        XCTAssertEqual(snapshot.weekly?.remainingPercent, 72)
    }

    func testDecodeRejectsNonWholePercentage() {
        assertResponseFormatChanged(fixture: "usage-invalid-values")
    }

    func testDecodeRejectsPercentageOutsideAllowedRange() {
        assertResponseFormatChanged(fixture: "usage-out-of-range")
    }

    func testDecodeRejectsInvalidResetTimestamp() {
        assertResponseFormatChanged(fixture: "usage-invalid-timestamp")
    }

    func testFetchBuildsExpectedUsageRequest() async throws {
        let session = HTTPSessionStub(mode: .response(status: 200, data: fixtureData(named: "usage-valid")))
        let now = fixedDate
        let client = QuotaAPIClient(session: session, now: { now })

        _ = try await client.fetch(credentials: CodexCredentials(accessToken: "test-access", accountID: "acct-test"))

        let request = await session.capturedRequest()
        XCTAssertEqual(request?.httpMethod, "GET")
        XCTAssertEqual(request?.url, URL(string: "https://chatgpt.com/backend-api/wham/usage"))
        XCTAssertEqual(request?.value(forHTTPHeaderField: "Authorization"), "Bearer test-access")
        XCTAssertEqual(request?.value(forHTTPHeaderField: "ChatGPT-Account-Id"), "acct-test")
        XCTAssertEqual(request?.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertNil(request?.httpBody)
    }

    func testFetchMapsUnauthorizedStatusCodes() async {
        for status in [401, 403] {
            let session = HTTPSessionStub(mode: .response(status: status, data: Data()))
            let now = fixedDate
            let client = QuotaAPIClient(session: session, now: { now })

            await assertFetchError(client, equals: .unauthorized)
        }
    }

    func testFetchMapsTimeout() async {
        let session = HTTPSessionStub(mode: .timedOut)
        let now = fixedDate
        let client = QuotaAPIClient(session: session, now: { now })

        await assertFetchError(client, equals: .requestTimedOut)
    }

    func testFetchMapsOtherTransportErrors() async {
        let session = HTTPSessionStub(mode: .transportFailure)
        let now = fixedDate
        let client = QuotaAPIClient(session: session, now: { now })

        await assertFetchError(client, equals: .transport)
    }

    private func assertResponseFormatChanged(fixture name: String) {
        XCTAssertThrowsError(
            try QuotaPayloadDecoder().decode(data: fixtureData(named: name), fetchedAt: fixedDate)
        ) { error in
            XCTAssertEqual(error as? QuotaRefreshError, .responseFormatChanged)
        }
    }

    private func assertFetchError(_ client: QuotaAPIClient, equals expectedError: QuotaRefreshError) async {
        do {
            _ = try await client.fetch(credentials: CodexCredentials(accessToken: "test-access", accountID: "acct-test"))
            XCTFail("Expected fetch to throw \(expectedError)")
        } catch {
            XCTAssertEqual(error as? QuotaRefreshError, expectedError)
        }
    }

    private func fixtureData(named name: String) -> Data {
        guard let url = Bundle(for: Self.self).url(forResource: name, withExtension: "json") else {
            XCTFail("Missing test fixture: \(name).json")
            fatalError("Missing test fixture")
        }

        do {
            return try Data(contentsOf: url)
        } catch {
            XCTFail("Unable to read fixture: \(name).json")
            fatalError("Unable to read fixture")
        }
    }
}

private actor HTTPSessionStub: HTTPSession {
    enum Mode {
        case response(status: Int, data: Data)
        case timedOut
        case transportFailure
    }

    private let mode: Mode
    private var request: URLRequest?

    init(mode: Mode) {
        self.mode = mode
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        self.request = request

        switch mode {
        case let .response(status, data):
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: status,
                httpVersion: nil,
                headerFields: nil
            )!
            return (data, response)
        case .timedOut:
            throw URLError(.timedOut)
        case .transportFailure:
            throw URLError(.notConnectedToInternet)
        }
    }

    func capturedRequest() -> URLRequest? {
        request
    }
}
