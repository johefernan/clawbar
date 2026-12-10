import Foundation

@main
struct RegressionTests {
    @MainActor
    static func main() throws {
        var checks = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError(message) }
            checks += 1
        }
        func meters(_ row: [String: Any]) -> [GatewayMeter] {
            GatewayClient.statusMeters(systemInfo: nil, status: nil, sessionRows: [row])
        }
        func percent(_ title: String, _ row: [String: Any]) -> Double? {
            meters(row).first { $0.title == title }?.percent
        }
        expect(percent("Context", ["contextTokens": 1000, "totalTokens": 10, "percentUsed": 1]) == 1, "1% context must not become 100%")
        expect(percent("Context", ["contextTokens": 1000, "totalTokens": 5, "percentUsed": 0.5]) == 0.5, "fractional percent must remain a percent")
        expect(percent("Context", ["contextTokens": 1000, "totalTokens": 250]) == 25, "derive context percentage")
        expect(percent("Context", ["contextTokens": 100, "totalTokens": 200]) == 100, "clamp full context")
        expect(percent("Cache", ["usage": ["cacheRead": 100, "cacheHitPercent": 1]]) == 1, "1% cache must not become 100%")
        expect(percent("Cache", ["usage": ["cacheRead": 100, "cacheHitRate": 0.98]]) == 98, "cacheHitRate is a fraction")
        expect(percent("Cache", ["usage": ["cacheRead": 300, "inputTokens": 100]]) == 75, "derive cache hit percent")
        expect(percent("Cache", ["usage": ["cacheRead": 10]]) == nil, "unknown cache rate must not look like zero")
        expect(percent("Context", ["contextTokens": 100, "totalTokens": 10, "percentUsed": Double.nan]) == 10, "ignore nonfinite input")
        let capacity = GatewayClient.statusTouchBarPages(details: ["Context window: 272k", "Model: example"], meters: [])
        expect(capacity.contains("Context window: 272k"), "retain capacity when no usage meter exists")
        let bar = GatewayMeter(title: "Context", detail: "Context 44k/272k", percent: 16)
        let pages = GatewayClient.statusTouchBarPages(details: ["Context: 44k/272k", "Model: example"], meters: [bar])
        expect(pages == [bar.detail, "Model: example"], "meter/detail alignment and deduplication")
        for address in ["wss://gateway.example.com", "ws://localhost:18789", "ws://127.0.0.1:18789", "ws://[::1]:18789"] {
            try GatewayClient.validate(URL(string: address)!)
            checks += 1
        }
        for address in ["ws://remote.example.com", "https://gateway.example.com", "wss://user:password@gateway.example.com"] {
            var rejected = false
            do { try GatewayClient.validate(URL(string: address)!) } catch { rejected = true }
            expect(rejected, "reject unsafe endpoint")
        }
        print("Passed \(checks) regression checks (no network or Keychain access).")
    }
}
