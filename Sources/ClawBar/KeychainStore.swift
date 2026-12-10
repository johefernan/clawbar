import CryptoKit
import Foundation
import Security

enum KeychainStore {
    private static let service = "com.johefernan.clawbar"

    static func loadToken(for gateway: URL) throws -> String? {
        try loadString(account: gatewayAccount("shared-token", for: gateway))
    }

    static func saveToken(_ token: String, for gateway: URL) throws {
        try saveData(Data(token.utf8), account: gatewayAccount("shared-token", for: gateway))
    }

    static func loadDeviceToken(for deviceID: String, gateway: URL) throws -> String? {
        try loadString(account: gatewayAccount("device-token-\(deviceID)", for: gateway))
    }

    static func saveDeviceToken(_ token: String, for deviceID: String, gateway: URL) throws {
        try saveData(Data(token.utf8), account: gatewayAccount("device-token-\(deviceID)", for: gateway))
    }

    static func loadData(account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return result as? Data
    }

    static func saveData(_ data: Data, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    private static func loadString(account: String) throws -> String? {
        guard let data = try loadData(account: account) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func gatewayAccount(_ kind: String, for url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        let host = url.host?.lowercased() ?? ""
        let port = url.port ?? (scheme == "wss" ? 443 : 80)
        let origin = "\(scheme)://\(host):\(port)"
        let digest = SHA256.hash(data: Data(origin.utf8)).map { String(format: "%02x", $0) }.joined()
        return "\(kind)-\(digest)"
    }
}

struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { "Keychain operation failed (\(status))." }
}
