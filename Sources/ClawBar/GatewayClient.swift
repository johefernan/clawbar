import Foundation

struct GatewaySnapshot {
    let sessionCount: Int?
    let model: String?
    let updatedAt: Date

    var shortStatus: String {
        var parts = ["Gateway online"]
        if let sessionCount { parts.append("\(sessionCount) sessions") }
        if let model, !model.isEmpty { parts.append(model) }
        return parts.joined(separator: " · ")
    }
}

enum GatewayClientError: LocalizedError {
    case invalidURL
    case insecureRemoteWebSocket
    case missingChallenge
    case handshakeRejected(String)
    case pairingRequired(String)
    case unexpectedScopes([String])
    case rpcRejected(String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Enter a valid Gateway WebSocket URL."
        case .insecureRemoteWebSocket: return "Remote Gateways require wss://; ws:// is allowed only on localhost."
        case .missingChallenge: return "Gateway did not send a connect challenge."
        case .handshakeRejected(let message): return "Gateway authentication failed: \(message)"
        case .pairingRequired(let requestID): return "Device pairing required. On the Gateway host, run openclaw devices list, then approve request \(requestID). Retry after approval."
        case .unexpectedScopes(let scopes): return "Gateway granted unexpected scopes: \(scopes.joined(separator: ", "))"
        case .rpcRejected(let message): return "Gateway request failed: \(message)"
        case .malformedResponse: return "Gateway returned an unreadable response."
        }
    }
}

final class GatewayClient {
    func fetchSnapshot(url: URL, token: String) async throws -> GatewaySnapshot {
        try Self.validate(url)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        let socket = session.webSocketTask(with: url)
        socket.resume()
        defer {
            socket.cancel(with: .goingAway, reason: nil)
            session.invalidateAndCancel()
        }

        let challenge = try await receiveObject(from: socket)
        guard challenge["type"] as? String == "event",
              challenge["event"] as? String == "connect.challenge",
              let challengePayload = challenge["payload"] as? [String: Any],
              let nonce = challengePayload["nonce"] as? String,
              let signedAt = (challengePayload["ts"] as? NSNumber)?.int64Value, signedAt >= 0 else {
            throw GatewayClientError.missingChallenge
        }

        let identity = try DeviceIdentity.loadOrCreate()
        let authToken = KeychainStore.loadDeviceToken(for: identity.deviceID, gateway: url) ?? token
        let scopes = ["operator.read"]
        let payload = [
            "v3", identity.deviceID, "cli", "operator", "operator", scopes.joined(separator: ","),
            String(signedAt), authToken, nonce, "macos", "mac"
        ].joined(separator: "|")
        let device: [String: Any] = [
            "id": identity.deviceID, "publicKey": identity.publicKeyBase64URL,
            "signature": try identity.sign(payload), "signedAt": signedAt, "nonce": nonce
        ]

        let connectID = UUID().uuidString
        let connect: [String: Any] = [
            "type": "req", "id": connectID, "method": "connect",
            "params": [
                "minProtocol": 4, "maxProtocol": 4,
                "client": ["id": "cli", "version": "0.1.0", "platform": "macos", "deviceFamily": "mac", "mode": "operator"],
                "role": "operator", "scopes": scopes,
                "caps": [], "commands": [], "permissions": [String: Bool](),
                "auth": ["token": authToken], "device": device,
                "locale": Locale.current.identifier, "userAgent": "ClawBar/0.1.0"
            ]
        ]
        try await send(connect, over: socket)
        let hello = try await response(for: connectID, from: socket)
        guard hello["ok"] as? Bool == true else {
            let message = Self.errorMessage(hello)
            let details = (hello["error"] as? [String: Any])?["details"] as? [String: Any]
            if details?["code"] as? String == "PAIRING_REQUIRED",
               let requestID = details?["requestId"] as? String {
                throw GatewayClientError.pairingRequired(requestID)
            }
            throw GatewayClientError.handshakeRejected(message)
        }
        let helloPayload = hello["payload"] as? [String: Any]
        let auth = helloPayload?["auth"] as? [String: Any]
        let grantedScopes = Set(auth?["scopes"] as? [String] ?? [])
        guard grantedScopes == Set(["operator.read"]) else {
            throw GatewayClientError.unexpectedScopes(Array(grantedScopes).sorted())
        }
        if let deviceToken = auth?["deviceToken"] as? String, !deviceToken.isEmpty {
            try KeychainStore.saveDeviceToken(deviceToken, for: identity.deviceID, gateway: url)
        }

        _ = try await call("health", params: [:], over: socket)
        let status = try? await call("status", params: [:], over: socket)
        let sessions = try? await call("sessions.list", params: ["limit": 100], over: socket)
        let rows = Self.sessionRows(sessions)
        return GatewaySnapshot(sessionCount: sessions == nil ? nil : rows.count, model: Self.modelName(status), updatedAt: Date())
    }

    private func call(_ method: String, params: [String: Any], over socket: URLSessionWebSocketTask) async throws -> Any {
        let id = UUID().uuidString
        try await send(["type": "req", "id": id, "method": method, "params": params], over: socket)
        let frame = try await response(for: id, from: socket)
        guard frame["ok"] as? Bool == true else { throw GatewayClientError.rpcRejected(Self.errorMessage(frame)) }
        return frame["payload"] ?? [:]
    }

    private func response(for id: String, from socket: URLSessionWebSocketTask) async throws -> [String: Any] {
        while true {
            let frame = try await receiveObject(from: socket)
            if frame["type"] as? String == "res", frame["id"] as? String == id { return frame }
        }
    }

    private func receiveObject(from socket: URLSessionWebSocketTask) async throws -> [String: Any] {
        let message = try await socket.receive()
        let data: Data
        switch message {
        case .string(let text): data = Data(text.utf8)
        case .data(let bytes): data = bytes
        @unknown default: throw GatewayClientError.malformedResponse
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GatewayClientError.malformedResponse
        }
        return object
    }

    private func send(_ object: [String: Any], over socket: URLSessionWebSocketTask) async throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        guard let text = String(data: data, encoding: .utf8) else { throw GatewayClientError.malformedResponse }
        try await socket.send(.string(text))
    }

    private static func validate(_ url: URL) throws {
        guard let scheme = url.scheme?.lowercased(), let host = url.host else { throw GatewayClientError.invalidURL }
        let localHosts: Set<String> = ["localhost", "127.0.0.1", "::1"]
        if scheme == "wss" { return }
        if scheme == "ws", localHosts.contains(host.lowercased()) { return }
        throw GatewayClientError.insecureRemoteWebSocket
    }

    private static func errorMessage(_ frame: [String: Any]) -> String {
        let error = frame["error"] as? [String: Any]
        return (error?["message"] as? String) ?? (error?["code"] as? String) ?? "request rejected"
    }

    private static func sessionRows(_ payload: Any?) -> [[String: Any]] {
        if let rows = payload as? [[String: Any]] { return rows }
        if let object = payload as? [String: Any], let rows = object["sessions"] as? [[String: Any]] { return rows }
        return []
    }

    private static func modelName(_ payload: Any?) -> String? {
        guard let object = payload as? [String: Any] else { return nil }
        for key in ["model", "defaultModel", "primaryModel"] {
            if let value = object[key] as? String { return value }
        }
        if let agent = object["agent"] as? [String: Any], let value = agent["model"] as? String { return value }
        return nil
    }
}
