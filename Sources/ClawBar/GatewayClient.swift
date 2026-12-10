import Foundation

struct GatewayMeter {
    let title: String
    let detail: String
    let percent: Double?
}

struct GatewaySnapshot {
    let sessionCount: Int?
    let model: String?
    let hostOnlyPages: [String]
    let hostMeters: [GatewayMeter]
    let detailLines: [String]
    let touchBarPages: [String]
    let statusTouchBarPages: [String]
    let statusMeters: [GatewayMeter]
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
        case .pairingRequired(let requestID): return "Device pairing required. On the Gateway machine, run openclaw devices list, then approve request \(requestID). Retry after approval."
        case .unexpectedScopes(let scopes): return "Gateway granted unexpected scopes: \(scopes.joined(separator: ", "))"
        case .rpcRejected(let message): return "Gateway request failed: \(message)"
        case .malformedResponse: return "Gateway returned an unreadable response."
        }
    }
}

@MainActor
final class GatewayClient {
    private var cachedIdentity: DeviceIdentity?
    private var cachedDeviceTokens: [String: String] = [:]
    private var loadedDeviceTokenKeys = Set<String>()

    func fetchSnapshot(url: URL, token: String) async throws -> GatewaySnapshot {
        let (session, socket, deadline) = try await connectedSocket(url: url, token: token)
        defer {
            deadline.cancel()
            socket.cancel(with: .goingAway, reason: nil)
            session.invalidateAndCancel()
        }

        _ = try await call("health", params: [:], over: socket)
        let status = try? await call("status", params: [:], over: socket)
        let systemInfo = try? await call("system.info", params: [:], over: socket)
        let sessions = try? await call("sessions.list", params: ["limit": 100], over: socket)
        guard socket.state == .running else { throw URLError(.timedOut) }
        let rows = Self.sessionRows(sessions)
        let summary = Self.statusObject(status)
        let count = Self.statusSessionCount(summary) ?? (sessions == nil ? nil : rows.count)
        let model = Self.modelName(summary, sessionRows: rows)
        let info = systemInfo as? [String: Any]
        let details = Self.detailLines(status: summary, systemInfo: info, sessionRows: rows)
        let hostPages = Self.hostOnlyPages(systemInfo: info)
        let hostMeters = Self.hostMeters(systemInfo: info)
        let pages = Self.compactPages(status: summary, systemInfo: info, sessionRows: rows)
        let statusMeters = Self.statusMeters(systemInfo: info, status: summary, sessionRows: rows)
        let statusPages = Self.statusTouchBarPages(details: details, meters: statusMeters)
        return GatewaySnapshot(sessionCount: count, model: model, hostOnlyPages: hostPages, hostMeters: hostMeters, detailLines: details, touchBarPages: pages, statusTouchBarPages: statusPages, statusMeters: statusMeters, updatedAt: Date())
    }

    private func connectedSocket(url: URL, token: String) async throws -> (URLSession, URLSessionWebSocketTask, Task<Void, Never>) {
        try Self.validate(url)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        let socket = session.webSocketTask(with: url)
        socket.maximumMessageSize = 2 * 1024 * 1024
        socket.resume()
        // URLSession request timeouts do not reliably bound an established WebSocket receive.
        let deadline = Task {
            do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { return }
            socket.cancel(with: .goingAway, reason: nil)
        }
        do {
            let challenge = try await receiveObject(from: socket)
            guard challenge["type"] as? String == "event",
                  challenge["event"] as? String == "connect.challenge",
                  let challengePayload = challenge["payload"] as? [String: Any],
                  let nonce = challengePayload["nonce"] as? String,
                  let signedAt = (challengePayload["ts"] as? NSNumber)?.int64Value, signedAt >= 0 else {
                throw GatewayClientError.missingChallenge
            }

            let identity: DeviceIdentity
            if let cachedIdentity { identity = cachedIdentity }
            else {
                identity = try DeviceIdentity.loadOrCreate()
                cachedIdentity = identity
            }
            let tokenKey = Self.deviceTokenKey(deviceID: identity.deviceID, gateway: url)
            let deviceToken = try cachedDeviceToken(for: identity.deviceID, gateway: url, cacheKey: tokenKey)
            let authToken = deviceToken ?? token
            let scopes = ["operator.read"]
            let payload = [
                "v3", identity.deviceID, "cli", "cli", "operator", scopes.joined(separator: ","),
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
                    "client": ["id": "cli", "version": "0.1.0", "platform": "macos", "deviceFamily": "mac", "mode": "cli"],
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
            if let issuedToken = auth?["deviceToken"] as? String, !issuedToken.isEmpty, issuedToken != deviceToken {
                try KeychainStore.saveDeviceToken(issuedToken, for: identity.deviceID, gateway: url)
                cachedDeviceTokens[tokenKey] = issuedToken
                loadedDeviceTokenKeys.insert(tokenKey)
            }
            return (session, socket, deadline)
        } catch {
            deadline.cancel()
            socket.cancel(with: .goingAway, reason: nil)
            session.invalidateAndCancel()
            throw error
        }
    }

    private func cachedDeviceToken(for deviceID: String, gateway: URL, cacheKey: String) throws -> String? {
        if let token = cachedDeviceTokens[cacheKey] { return token }
        guard !loadedDeviceTokenKeys.contains(cacheKey) else { return nil }
        let storedToken = try KeychainStore.loadDeviceToken(for: deviceID, gateway: gateway)
        loadedDeviceTokenKeys.insert(cacheKey)
        if let token = storedToken {
            cachedDeviceTokens[cacheKey] = token
            return token
        }
        return nil
    }

    private static func deviceTokenKey(deviceID: String, gateway: URL) -> String {
        let scheme = gateway.scheme?.lowercased() ?? ""
        let host = gateway.host?.lowercased() ?? ""
        let port = gateway.port ?? (scheme == "wss" ? 443 : 80)
        return "\(scheme)://\(host):\(port)|\(deviceID)"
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

    static func validate(_ url: URL) throws {
        guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { throw GatewayClientError.invalidURL }
        let localHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]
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

    private static func statusObject(_ payload: Any?) -> [String: Any]? {
        guard let object = payload as? [String: Any] else { return nil }
        guard let summary = object["summary"] as? [String: Any] else { return object }
        var merged = object
        for (key, value) in summary { merged[key] = value }
        return merged
    }

    private static func statusSessionCount(_ status: [String: Any]?) -> Int? {
        guard let sessions = status?["sessions"] as? [String: Any] else { return nil }
        return (sessions["count"] as? NSNumber)?.intValue
    }

    private static func currentSessionRow(_ status: [String: Any]?, sessionRows: [[String: Any]]) -> [String: Any]? {
        if let recent = (status?["sessions"] as? [String: Any])?["recent"] as? [[String: Any]],
           let current = recent.first { return current }
        return sessionRows.first
    }

    private static func modelName(_ status: [String: Any]?, sessionRows: [[String: Any]]) -> String? {
        let current = currentSessionRow(status, sessionRows: sessionRows)
        let provider = (current?["provider"] as? String) ?? (current?["modelProvider"] as? String) ?? (current?["providerOverride"] as? String)
        for key in ["selectedModel", "modelOverride", "model", "modelId", "configuredModel"] {
            if let value = current?[key] as? String, !value.isEmpty {
                if value.contains("/") { return value }
                if let provider { return "\(provider)/\(value)" }
                return value
            }
        }
        if let value = current?["modelDisplayName"] as? String, !value.isEmpty { return value }
        let sessions = status?["sessions"] as? [String: Any]
        if let model = (sessions?["defaults"] as? [String: Any])?["model"] as? String { return model }
        for key in ["model", "defaultModel", "primaryModel"] {
            if let value = status?[key] as? String { return value }
        }
        return nil
    }

    private static func openClawVersion(_ status: [String: Any]?) -> String? {
        for key in ["runtimeVersion", "openclawVersion", "version", "gatewayVersion"] {
            if let value = status?[key] as? String, !value.isEmpty { return value }
        }
        if let gateway = status?["gateway"] as? [String: Any], let value = gateway["version"] as? String { return value }
        return nil
    }

    private static func detailLines(status: [String: Any]?, systemInfo: [String: Any]?, sessionRows: [[String: Any]]) -> [String] {
        var lines: [String] = []
        if let total = integer(systemInfo?["memoryTotalBytes"]), let free = integer(systemInfo?["memoryFreeBytes"]), total > 0 {
            let used = total - min(total, free)
            let percent = Double(used) * 100 / Double(total)
            lines.append(String(format: "RAM %.0f%% %@ · %@ / %@", percent, visualBar(percent), bytes(used, style: .memory), bytes(total, style: .memory)))
        }
        if let total = integer(systemInfo?["diskTotalBytes"]), let free = integer(systemInfo?["diskAvailableBytes"]), total > 0 {
            let used = total - min(total, free)
            let percent = Double(used) * 100 / Double(total)
            lines.append("Host Disk \(bytes(free, style: .file)) free · \(visualBar(percent))")
        }
        if let uptime = integer(systemInfo?["uptimeMs"]) { lines.append("Uptime: \(duration(uptime))") }
        if let version = openClawVersion(status) { lines.append("OpenClaw: \(version)") }
        appendSessionDetails(status: status, sessionRows: sessionRows, to: &lines)
        if let heartbeat = status?["heartbeat"] as? [String: Any],
           let agents = heartbeat["agents"] as? [[String: Any]] {
            let enabled = agents.filter { $0["enabled"] as? Bool == true }.count
            lines.append("Heartbeat: \(enabled) enabled agent\(enabled == 1 ? "" : "s")")
        }
        return lines
    }

    private static func compactPages(status: [String: Any]?, systemInfo: [String: Any]?, sessionRows: [[String: Any]]) -> [String] {
        var pages: [String] = []
        if let version = openClawVersion(status) { pages.append("OpenClaw \(version)") }
        if let model = modelName(status, sessionRows: sessionRows) { pages.append("Model \(model)") } else { pages.append("Model unavailable") }
        if let host = systemInfo?["machineName"] as? String, let os = systemInfo?["osLabel"] as? String { pages.append("Host \(host) · \(os)") }
        if let cores = integer(systemInfo?["cpuCount"]) {
            let cpu = systemInfo?["cpuModel"] as? String
            pages.append("CPU \(cores) cores\(cpu.map { " · " + $0 } ?? "")")
        }
        if let total = integer(systemInfo?["memoryTotalBytes"]), let free = integer(systemInfo?["memoryFreeBytes"]) {
            pages.append("RAM \(bytes(total - min(total, free), style: .memory)) used / \(bytes(total, style: .memory))")
        }
        if let total = integer(systemInfo?["diskTotalBytes"]), let free = integer(systemInfo?["diskAvailableBytes"]) {
            pages.append("Host Disk \(bytes(free, style: .file)) free / \(bytes(total, style: .file))")
        }
        return pages.isEmpty ? ["Gateway status unavailable"] : pages
    }

    private static func hostMeters(systemInfo: [String: Any]?) -> [GatewayMeter] {
        let eventLoop = systemInfo?["eventLoop"] as? [String: Any]
        let cpuBreakdown = eventLoop?["cpuBreakdown"] as? [String: Any]
        let cpuValue = firstMetric(["hostCPUPercent", "cpuUsagePercent"], in: [cpuBreakdown, eventLoop, systemInfo])
            ?? firstMetric(["hostUtilization", "cpuUsage"], in: [cpuBreakdown, eventLoop, systemInfo]).map { $0 * 100 }
        let cpuPercent = cpuValue.map { min(100, max(0, $0)) }
        let cpuCount = integer(systemInfo?["cpuCount"])
        var cpuDetail = cpuPercent.map { String(format: "CPU: %.0f%% used", $0) } ?? "CPU: usage unavailable"
        if let cpuCount { cpuDetail += " · \(cpuCount) cores" }
        let ram = hostUsage(total: integer(systemInfo?["memoryTotalBytes"]), free: integer(systemInfo?["memoryFreeBytes"]), style: .memory, label: "RAM")
        let disk = hostUsage(total: integer(systemInfo?["diskTotalBytes"]), free: integer(systemInfo?["diskAvailableBytes"]), style: .file, label: "Host Disk")
        return [
            GatewayMeter(title: "CPU", detail: cpuDetail, percent: cpuPercent),
            GatewayMeter(title: "RAM", detail: ram.detail, percent: ram.percent),
            GatewayMeter(title: "Host Disk", detail: disk.detail, percent: disk.percent)
        ]
    }

    private static func hostOnlyPages(systemInfo: [String: Any]?) -> [String] {
        hostMeters(systemInfo: systemInfo).map(\.detail)
    }

    static func statusMeters(systemInfo: [String: Any]?, status: [String: Any]?, sessionRows: [[String: Any]]) -> [GatewayMeter] {
        var meters = hostMeters(systemInfo: systemInfo).filter { $0.title == "RAM" || $0.title == "Host Disk" }
        let recent = (status?["sessions"] as? [String: Any]).flatMap { ($0["recent"] as? [[String: Any]])?.first }
        let row = recent ?? sessionRows.first
        let usage = row?["usage"] as? [String: Any]
        let nestedUsage = recent?["usage"] as? [String: Any]
        let lastUsage = (row?["lastUsage"] as? [String: Any]) ?? (recent?["lastUsage"] as? [String: Any])
        let responseUsage = (row?["lastResponseUsage"] as? [String: Any]) ?? (recent?["lastResponseUsage"] as? [String: Any])
        let candidates = [responseUsage, lastUsage, nestedUsage, usage, recent, row, status]
        let input = firstMetric(["inputTokens", "lastInputTokens", "promptTokens", "input", "tokensIn"], in: candidates)
        let cacheRead = firstMetric(["cacheRead", "cacheReadTokens", "cacheReadInputTokens", "cachedTokens"], in: candidates)
        let cacheWrite = firstMetric(["cacheWrite", "cacheWriteTokens", "cacheCreationInputTokens"], in: candidates)
        let used = firstMetric(["totalTokens", "contextUsedTokens"], in: [recent, row, status])
        let context = firstMetric(["contextTokens", "contextWindow", "contextCapacityTokens"], in: [recent, row, (status?["sessions"] as? [String: Any])?["defaults"] as? [String: Any], status])
        let contextPercent = firstMetric(["percentUsed", "contextPercent", "contextUsagePercent"], in: [recent, row, status])
        if let context, let used {
            let rawPercent = contextPercent ?? (context > 0 ? used / context * 100 : 0)
            let percent = min(100, max(0, rawPercent))
            meters.append(GatewayMeter(title: "Context", detail: "Context \(compactCount(used))/\(compactCount(context)) · \(Int(percent))%", percent: percent))
        }
        if let cacheRead {
            let rate = firstMetric(["cacheHitPercent"], in: candidates)
                ?? firstMetric(["cacheHitRate"], in: candidates).map { $0 * 100 }
                ?? input.map { cacheRead / max(cacheRead + $0, 1) * 100 }
            let percent = rate.map { min(100, max(0, $0)) }
            let writes = cacheWrite.flatMap { $0 > 0 ? $0 : nil } ?? input ?? cacheWrite
            let suffix = writes.map { ", \(compactCount($0)) new" } ?? ""
            let rateText = rate.map { String(format: "%.0f%% hit", $0) } ?? "hit rate unavailable"
            meters.append(GatewayMeter(title: "Cache", detail: "Cache \(rateText) · \(compactCount(cacheRead)) cached\(suffix)", percent: percent))
        }
        return meters
    }

    static func statusTouchBarPages(details: [String], meters: [GatewayMeter]) -> [String] {
        let meterPages = meters.map(\.detail)
        let otherDetails = details.filter { line in
            !meters.contains { line.hasPrefix($0.title + ":") || line.hasPrefix($0.title + " ") }
        }
        let pages = meterPages + otherDetails
        return pages.isEmpty ? ["Status unavailable"] : pages
    }
    private static func visualBar(_ percent: Double, width: Int = 8) -> String {
        let normalized = min(100, max(0, percent))
        let filled = Int((normalized / 100 * Double(width)).rounded())
        return String(repeating: "▰", count: filled) + String(repeating: "▱", count: width - filled)
    }

    private static func hostUsage(total: UInt64?, free: UInt64?, style: ByteCountFormatter.CountStyle, label: String) -> (detail: String, percent: Double?) {
        guard let total, total > 0, let free else { return ("\(label): usage unavailable", nil) }
        let used = total - min(total, free)
        let percent = Double(used) * 100 / Double(total)
        return ("\(label): \(bytes(used, style: style)) / \(bytes(total, style: style)) (\(Int(percent))%)", percent)
    }

    private static func appendSessionDetails(status: [String: Any]?, sessionRows: [[String: Any]], to lines: inout [String]) {
        let recent = (status?["sessions"] as? [String: Any]).flatMap { ($0["recent"] as? [[String: Any]])?.first }
        let row = recent ?? sessionRows.first
        if let model = modelName(status, sessionRows: sessionRows), !model.isEmpty {
            let isPinned = (row?["pinned"] as? Bool == true) || row?["pinnedAt"] != nil
            let sessionLabel = (row?["displayName"] as? String) ?? (row?["label"] as? String)
            let suffix = isPinned ? " · pinned session" : (sessionLabel.map { " · \($0)" } ?? "")
            lines.append("Model: \(model)\(suffix)")
        }

        let defaults = (status?["sessions"] as? [String: Any])?["defaults"] as? [String: Any]
        let config = status?["config"] as? [String: Any]
        let models = status?["models"] as? [String: Any]
        let agents = status?["agents"] as? [String: Any]
        let agentDefaults = agents?["defaults"] as? [String: Any]
        let configuredModel = [
            config?["primaryModel"] as? String,
            (config?["model"] as? [String: Any])?["primary"] as? String,
            models?["primary"] as? String,
            (agentDefaults?["model"] as? [String: Any])?["primary"] as? String,
            agentDefaults?["model"] as? String,
            status?["primaryModel"] as? String,
            status?["defaultModel"] as? String,
            defaults?["model"] as? String
        ].compactMap { $0 }.first
        if let configuredModel { lines.append("Config primary: \(configuredModel)") }

        let usage = row?["usage"] as? [String: Any]
        let nestedUsage = recent?["usage"] as? [String: Any]
        let lastUsage = (row?["lastUsage"] as? [String: Any]) ?? (recent?["lastUsage"] as? [String: Any])
        let responseUsage = (row?["lastResponseUsage"] as? [String: Any]) ?? (recent?["lastResponseUsage"] as? [String: Any])
        let usageCandidates = [responseUsage, lastUsage, nestedUsage, usage, recent, row, status]
        if let input = firstMetric(["inputTokens", "lastInputTokens", "promptTokens", "input", "tokensIn"], in: usageCandidates),
           let output = firstMetric(["outputTokens", "lastOutputTokens", "completionTokens", "output", "tokensOut"], in: usageCandidates) {
            lines.append("Tokens: \(compactCount(input)) in · \(compactCount(output)) out")
        }
        let cacheRead = firstMetric(["cacheRead", "cacheReadTokens", "cacheReadInputTokens", "cachedTokens"], in: usageCandidates)
        let cacheWrite = firstMetric(["cacheWrite", "cacheWriteTokens", "cacheCreationInputTokens"], in: usageCandidates)
        let input = firstMetric(["inputTokens", "lastInputTokens", "promptTokens", "input", "tokensIn"], in: usageCandidates)
        let output = firstMetric(["outputTokens", "lastOutputTokens", "completionTokens", "output", "tokensOut"], in: usageCandidates)
        let totalTokens = firstMetric(["totalTokens", "contextUsedTokens"], in: [recent, row, status])
        let context = firstMetric(["contextTokens", "contextWindow", "contextCapacityTokens"], in: [recent, row, defaults, status])
        let percent = firstMetric(["percentUsed", "contextPercent", "contextUsagePercent"], in: [recent, row, status])
        let costObject = usageCandidates.compactMap { $0?["cost"] as? [String: Any] }.first
        let cost = firstMetric(["estimatedCost", "estimatedCostUsd", "lastCost", "lastReplyCost", "costUsd", "totalCost", "cost"], in: usageCandidates)
            ?? firstMetric(["total", "totalCost", "estimated", "usd"], in: [costObject])
        if let cost { lines.append(String(format: "Cost: $%.4f estimated", cost)) }
        if let cacheRead {
            let hitRate = firstMetric(["cacheHitPercent"], in: usageCandidates)
                ?? firstMetric(["cacheHitRate"], in: usageCandidates).map { $0 * 100 }
                ?? input.map { cacheRead / max(cacheRead + $0, 1) * 100 }
            let newTokens = cacheWrite.flatMap { $0 > 0 ? $0 : nil } ?? input ?? cacheWrite ?? output
            let hitText = hitRate.map { String(format: "%.0f%% hit", $0) } ?? "hit rate unavailable"
            let newText = newTokens.map { ", \(compactCount($0)) new" } ?? ""
            let bar = hitRate.map { " " + visualBar($0) } ?? ""
            lines.append("Cache: \(hitText)\(bar) · \(compactCount(cacheRead)) cached\(newText)")
        }
        if let context {
            let used = totalTokens
            if let used {
                let rawPercentUsed = percent ?? (context > 0 ? used / context * 100 : 0)
                let percentUsed = min(100, max(0, rawPercentUsed))
                lines.append("Context: \(compactCount(used))/\(compactCount(context)) · \(Int(percentUsed))% \(visualBar(percentUsed))")
            } else {
                lines.append("Context window: \(compactCount(context))")
            }
        }
        if let compactions = firstMetric(["compactionCount", "compactions"], in: [recent, row, status]) {
            lines.append("Compactions: \(plainCount(compactions))")
        }
    }

    private static func firstMetric(_ keys: [String], in objects: [[String: Any]?]) -> Double? {
        for object in objects.compactMap({ $0 }) {
            for key in keys {
                if let number = object[key] as? NSNumber, number.doubleValue.isFinite, number.doubleValue >= 0 { return number.doubleValue }
                if let text = object[key] as? String, let value = Double(text), value.isFinite, value >= 0 { return value }
            }
        }
        return nil
    }

    private static func plainCount(_ value: Double) -> String {
        guard value.isFinite, value >= 0 else { return "?" }
        return value.formatted(.number.precision(.fractionLength(0)))
    }

    private static func compactCount(_ value: Double) -> String {
        if value >= 1_000_000 { return String(format: "%.0fm", value / 1_000_000) }
        if value >= 1_000 { return String(format: "%.0fk", value / 1_000) }
        return plainCount(value)
    }

    private static func integer(_ value: Any?) -> UInt64? {
        guard let number = value as? NSNumber, number.doubleValue.isFinite, number.doubleValue >= 0 else { return nil }
        guard number.doubleValue < Double(UInt64.max) else { return nil }
        return number.uint64Value
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    private static func bytes(_ value: UInt64, style: ByteCountFormatter.CountStyle) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(value, UInt64(Int64.max))), countStyle: style)
    }

    private static func duration(_ milliseconds: UInt64) -> String {
        let seconds = milliseconds / 1000
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        return days > 0 ? "\(days)d \(hours)h" : "\(hours)h \(minutes)m"
    }
}
