import Foundation

protocol HTTPSession: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: HTTPSession {}

struct QuotaAPIClient {
    private let session: any HTTPSession
    private let now: @Sendable () -> Date

    init(
        session: any HTTPSession = URLSession.shared,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.session = session
        self.now = now
    }

    func fetch(credentials: CodexCredentials) async throws -> QuotaSnapshot {
        let request = try usageRequest(credentials: credentials)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw QuotaRefreshError.requestTimedOut
        } catch {
            throw QuotaRefreshError.transport
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw QuotaRefreshError.transport
        }

        switch httpResponse.statusCode {
        case 200 ..< 300:
            return try QuotaPayloadDecoder().decode(data: data, fetchedAt: now())
        case 401, 403:
            throw QuotaRefreshError.unauthorized
        default:
            throw QuotaRefreshError.transport
        }
    }

    private func usageRequest(credentials: CodexCredentials) throws -> URLRequest {
        guard let url = URL(string: "https://chatgpt.com/backend-api/wham/usage") else {
            throw QuotaRefreshError.transport
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(credentials.accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
}

struct QuotaPayloadDecoder {
    func decode(data: Data, fetchedAt: Date) throws -> QuotaSnapshot {
        let payload: UsagePayload
        do {
            payload = try JSONDecoder().decode(UsagePayload.self, from: data)
        } catch {
            throw QuotaRefreshError.responseFormatChanged
        }

        return QuotaSnapshot(
            fiveHour: QuotaWindow(
                usedPercent: payload.rateLimit.primaryWindow.usedPercent.value,
                resetAt: payload.rateLimit.primaryWindow.resetAt.value
            ),
            weekly: QuotaWindow(
                usedPercent: payload.rateLimit.secondaryWindow.usedPercent.value,
                resetAt: payload.rateLimit.secondaryWindow.resetAt.value
            ),
            fetchedAt: fetchedAt
        )
    }
}

private struct UsagePayload: Decodable {
    let rateLimit: RateLimit

    enum CodingKeys: String, CodingKey {
        case rateLimit = "rate_limit"
    }

    struct RateLimit: Decodable {
        let primaryWindow: Window
        let secondaryWindow: Window

        enum CodingKeys: String, CodingKey {
            case primaryWindow = "primary_window"
            case secondaryWindow = "secondary_window"
        }
    }

    struct Window: Decodable {
        let usedPercent: Percentage
        let resetAt: ResetTimestamp

        enum CodingKeys: String, CodingKey {
            case usedPercent = "used_percent"
            case resetAt = "reset_at"
        }
    }
}

private struct Percentage: Decodable {
    let value: Int

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let integer = try? container.decode(Int.self) {
            try Self.validate(integer, decoder: decoder)
            value = integer
            return
        }

        if let decimal = try? container.decode(Double.self),
           decimal.isFinite,
           decimal == decimal.rounded(.towardZero),
           decimal >= 0,
           decimal <= 100 {
            value = Int(decimal)
            return
        }

        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "used_percent must be a whole number between 0 and 100."
        )
    }

    private static func validate(_ value: Int, decoder: any Decoder) throws {
        guard (0 ... 100).contains(value) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "used_percent must be between 0 and 100."
                )
            )
        }
    }
}

private struct ResetTimestamp: Decodable {
    let value: Date

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let seconds = try? container.decode(Double.self), seconds.isFinite {
            value = Date(timeIntervalSince1970: seconds)
            return
        }

        if let timestamp = try? container.decode(String.self),
           let date = ISO8601DateFormatter().date(from: timestamp) {
            value = date
            return
        }

        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "reset_at must be a Unix seconds number or ISO-8601 timestamp."
        )
    }
}
