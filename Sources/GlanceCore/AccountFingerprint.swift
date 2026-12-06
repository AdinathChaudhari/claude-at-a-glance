import CryptoKit
import Foundation

/// A one-way fingerprint of the signed-in Claude account, read from Claude Code's ~/.claude.json
/// (`oauthAccount.accountUuid` + `organizationUuid`). Only the hash is kept, never the ids, so
/// saved credit figures can be matched to the account that produced them.
public enum AccountFingerprint {
    public static func current() -> String? {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return fingerprint(fromClaudeJSON: data)
    }

    /// Nil when the file has no account id.
    public static func fingerprint(fromClaudeJSON data: Data) -> String? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let account = root["oauthAccount"] as? [String: Any],
              let accountID = account["accountUuid"] as? String, !accountID.isEmpty else { return nil }
        let org = account["organizationUuid"] as? String ?? ""
        let digest = SHA256.hash(data: Data("\(accountID)|\(org)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
