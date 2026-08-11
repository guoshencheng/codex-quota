import Foundation

struct CodexCredentials: Equatable {
    let accessToken: String
    let accountID: String
}

enum CodexAuthError: Error, Equatable {
    case missingCredentials
    case unreadableFile
    case invalidFormat
}

struct CodexAuthStore {
    let fileURL: URL

    init(fileURL: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/auth.json")) {
        self.fileURL = fileURL
    }

    func load() throws -> CodexCredentials {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw CodexAuthError.unreadableFile
        }

        let document: AuthDocument
        do {
            document = try JSONDecoder().decode(AuthDocument.self, from: data)
        } catch {
            throw CodexAuthError.invalidFormat
        }

        guard
            let accessToken = document.tokens?.accessToken,
            !accessToken.isEmpty,
            let accountID = document.tokens?.accountID,
            !accountID.isEmpty
        else {
            throw CodexAuthError.missingCredentials
        }

        return CodexCredentials(accessToken: accessToken, accountID: accountID)
    }
}

private struct AuthDocument: Decodable {
    let tokens: Tokens?

    struct Tokens: Decodable {
        let accessToken: String?
        let accountID: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case accountID = "account_id"
        }
    }
}
