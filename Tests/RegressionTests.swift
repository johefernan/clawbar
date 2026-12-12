import Foundation
import AppKit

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
        let allControls = TouchBarPresenter.defaultItemIdentifiers(
            showBrightness: true, showVolume: true, showMute: true, controllersExpanded: true
        ).map { $0.rawValue }
        expect(Array(allControls.suffix(5)) == [
            NSTouchBarItem.Identifier.flexibleSpace.rawValue,
            "com.johefernan.clawbar.controls",
            "com.johefernan.clawbar.brightness",
            "com.johefernan.clawbar.volume",
            "com.johefernan.clawbar.mute"
        ], "colored controllers are right-aligned with mute at the far right")
        let collapsedControls = TouchBarPresenter.defaultItemIdentifiers(
            showBrightness: true, showVolume: true, showMute: true, controllersExpanded: false
        ).map { $0.rawValue }
        expect(Array(collapsedControls.suffix(2)) == [
                   NSTouchBarItem.Identifier.flexibleSpace.rawValue,
                   "com.johefernan.clawbar.controls"
               ] &&
               !collapsedControls.contains("com.johefernan.clawbar.brightness") &&
               !collapsedControls.contains("com.johefernan.clawbar.volume") &&
               !collapsedControls.contains("com.johefernan.clawbar.mute"),
               "gear collapses brightness, volume, and mute at the right margin")
        let muteOnly = TouchBarPresenter.defaultItemIdentifiers(
            showBrightness: false, showVolume: false, showMute: true, controllersExpanded: true
        ).map { $0.rawValue }
        expect(Array(muteOnly.suffix(2)) == [
            "com.johefernan.clawbar.controls",
            "com.johefernan.clawbar.mute"
        ], "mute remains the rightmost item when shown alone")
        let noOptionalControls = TouchBarPresenter.defaultItemIdentifiers(
            showBrightness: false, showVolume: false, showMute: false, controllersExpanded: false
        ).map { $0.rawValue }
        expect(!noOptionalControls.contains("com.johefernan.clawbar.brightness") && !noOptionalControls.contains("com.johefernan.clawbar.volume") && !noOptionalControls.contains("com.johefernan.clawbar.mute"), "settings can hide every optional controller")
        for address in ["wss://gateway.example.com", "ws://localhost:18789", "ws://127.0.0.1:18789", "ws://[::1]:18789"] {
            try GatewayClient.validate(URL(string: address)!)
            checks += 1
        }
        for address in ["ws://remote.example.com", "https://gateway.example.com", "wss://user:password@gateway.example.com"] {
            var rejected = false
            do { try GatewayClient.validate(URL(string: address)!) } catch { rejected = true }
            expect(rejected, "reject unsafe endpoint")
        }
        for label in ["CPU", "RAM", "Host Disk", "Context", "Cache", "Uptime", "Cost", "Tokens", "Heartbeat", "Compactions"] {
            let image = MetricVisuals.symbolImage(for: label, color: .systemBlue)
            expect(image != nil, "\(label) must map to an available SF Symbol")
        }
        _ = NSApplication.shared
        let presenter = TouchBarPresenter()
        let liveBar = presenter.makeTouchBar()
        let statusID = NSTouchBarItem.Identifier("com.johefernan.clawbar.status")
        let infoID = NSTouchBarItem.Identifier("com.johefernan.clawbar.info")
        let gearID = NSTouchBarItem.Identifier("com.johefernan.clawbar.controls")
        let volumeID = NSTouchBarItem.Identifier("com.johefernan.clawbar.volume")
        let statusItem = liveBar.item(forIdentifier: statusID)
        let infoItem = liveBar.item(forIdentifier: infoID)
        let gearItem = liveBar.item(forIdentifier: gearID) as? NSCustomTouchBarItem
        expect(statusItem != nil && infoItem != nil && gearItem != nil, "create stable Touch Bar items")
        for _ in 0..<10 {
            presenter.setControllersExpanded(true, animated: false)
            expect(liveBar.defaultItemIdentifiers.contains(volumeID), "expand updates the existing bar")
            expect((gearItem?.view as? NSButton)?.toolTip == "Hide Touch Bar controls", "gear label tracks expansion")
            presenter.setControllersExpanded(false, animated: false)
            expect(!liveBar.defaultItemIdentifiers.contains(volumeID), "collapse updates the existing bar")
            expect(liveBar.item(forIdentifier: statusID) === statusItem &&
                   liveBar.item(forIdentifier: infoID) === infoItem &&
                   liveBar.item(forIdentifier: gearID) === gearItem,
                   "repeated toggles preserve status, page, and gear item identity")
        }
        presenter.configureControls(showBrightness: false, showVolume: true, showMute: false, controllersExpanded: true)
        expect(liveBar.defaultItemIdentifiers.contains(volumeID) && liveBar.item(forIdentifier: infoID) === infoItem,
               "Settings changes also preserve the presented bar and page")
        let view = TouchBarPageView(frame: NSRect(x: 0, y: 0, width: 330, height: 24))
        for (index, title) in ["RAM", "Host Disk", "Context"].enumerated() {
            view.update(text: title, pageIndex: index, pageCount: 9, meter: GatewayMeter(title: title, detail: "numeric detail", percent: 50))
            expect(view.counterText == "\(index + 1)/9", "metric page counter must remain visible")
            let regions = view.layoutRegions
            expect(!regions.counter.intersects(regions.symbol), "counter and symbol cannot overlap")
            expect(!regions.symbol.intersects(regions.title), "symbol and label cannot overlap")
            expect(!regions.title.intersects(regions.track), "title and bar cannot overlap")
            expect(NSImage(systemSymbolName: MetricVisuals.symbolName(for: title), accessibilityDescription: title) != nil, "metric must have an available SF Symbol")
            expect(regions.track.width > 100 && regions.track.height == 6 && view.bounds.contains(regions.track), "bar must retain a visible frame")
        }
        func render(_ existing: NSBitmapImageRep? = nil) -> NSBitmapImageRep {
            let bitmap = existing ?? NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 330, pixelsHigh: 24, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
            view.draw(view.bounds)
            NSGraphicsContext.restoreGraphicsState()
            return bitmap
        }
        view.update(text: "RAM detail", pageIndex: 0, pageCount: 9, meter: GatewayMeter(title: "RAM", detail: "RAM detail", percent: 50))
        let x = Int(view.layoutRegions.track.minX + 10)
        let image = render()
        let barPixel = image.colorAt(x: x, y: 12)!.usingColorSpace(.deviceRGB)!
        let symbolRegion = view.layoutRegions.symbol
        let hasColoredSymbolPixels = (Int(symbolRegion.minX)..<Int(symbolRegion.maxX)).contains { column in
            (Int(symbolRegion.minY)..<Int(symbolRegion.maxY)).contains { row in
                let color = image.colorAt(x: column, y: row)!.usingColorSpace(.deviceRGB)!
                return color.redComponent > 0.1 || color.greenComponent > 0.1 || color.blueComponent > 0.1
            }
        }
        expect(hasColoredSymbolPixels, "metric SF Symbol must render visibly")
        let hasCounterPixels = (0..<34).contains { column in
            (0..<24).contains { row in
                let color = image.colorAt(x: column, y: row)!.usingColorSpace(.deviceRGB)!
                return color.redComponent > 0.5 && color.greenComponent > 0.5 && color.blueComponent > 0.5
            }
        }
        expect(hasCounterPixels, "counter must actually draw visible pixels")
        expect(barPixel.greenComponent > barPixel.redComponent && barPixel.greenComponent > barPixel.blueComponent, "RAM fill must render green, not grey")
        view.update(text: "", pageIndex: 3, pageCount: 9, meter: nil)
        let clearedPixel = render(image).colorAt(x: x, y: 12)!.usingColorSpace(.deviceRGB)!
        expect(clearedPixel.redComponent < 0.01 && clearedPixel.greenComponent < 0.01 && clearedPixel.blueComponent < 0.01, "text-page redraw must clear the previous meter")
        expect(view.counterText == "4/9" && view.displayPercent == nil, "plain pages retain counters without a meter")
        print("Passed \(checks) regression checks (no network or Keychain access).")
    }
}
