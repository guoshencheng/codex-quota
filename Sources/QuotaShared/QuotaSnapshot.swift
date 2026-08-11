import Foundation

struct QuotaWindow: Codable, Equatable {
    let usedPercent: Int
    let resetAt: Date

    var remainingPercent: Int {
        100 - usedPercent
    }
}

struct QuotaSnapshot: Codable, Equatable {
    let fiveHour: QuotaWindow?
    let weekly: QuotaWindow?
    let fetchedAt: Date
}

enum QuotaRefreshError: Error, Codable, Equatable {
    case notLoggedIn
    case unauthorized
    case requestTimedOut
    case transport
    case responseFormatChanged
}
