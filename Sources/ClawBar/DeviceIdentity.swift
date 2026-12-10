import CryptoKit
import Foundation

struct DeviceIdentity {
    let deviceID: String
    let publicKey: Curve25519.Signing.PublicKey
    private let privateKey: Curve25519.Signing.PrivateKey

    static func loadOrCreate() throws -> DeviceIdentity {
        let raw: Data
        if let stored = try KeychainStore.loadData(account: "device-identity-ed25519-private") {
            raw = stored
        } else {
            let generated = Curve25519.Signing.PrivateKey()
            raw = generated.rawRepresentation
            try KeychainStore.saveData(raw, account: "device-identity-ed25519-private")
        }
        let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
        let publicKey = privateKey.publicKey
        let digest = SHA256.hash(data: publicKey.rawRepresentation)
        let deviceID = digest.map { String(format: "%02x", $0) }.joined()
        return DeviceIdentity(deviceID: deviceID, publicKey: publicKey, privateKey: privateKey)
    }

    func sign(_ payload: String) throws -> String {
        let signature = try privateKey.signature(for: Data(payload.utf8))
        return Self.base64URL(signature)
    }

    var publicKeyBase64URL: String { Self.base64URL(publicKey.rawRepresentation) }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
