import Foundation
import AppKit

@main
struct RegressionTests {
    @MainActor
    static func main() throws {
        var checks = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError("REGRESSION FAILURE #\(checks + 1): " + message) }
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
        let brightnessID = NSTouchBarItem.Identifier("com.johefernan.clawbar.brightness")
        let volumeID = NSTouchBarItem.Identifier("com.johefernan.clawbar.volume")
        let baseItems = TouchBarPresenter.defaultItemIdentifiers(showBrightness: false, showVolume: false)
        for showBrightness in [false, true] {
            for showVolume in [false, true] {
                let ids = TouchBarPresenter.defaultItemIdentifiers(showBrightness: showBrightness, showVolume: showVolume)
                expect(ids.contains(brightnessID) == showBrightness, "Settings controls brightness launcher")
                expect(ids.contains(volumeID) == showVolume, "Settings controls audio launcher including mute")
                expect(ids.contains(.flexibleSpace) == (showBrightness || showVolume), "launchers stay right-aligned")
                expect(ids.count == baseItems.count + (showBrightness || showVolume ? 1 : 0) + (showBrightness ? 1 : 0) + (showVolume ? 1 : 0), "no separate gear or mute item")
            }
        }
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
        let statusItem = liveBar.item(forIdentifier: statusID)
        let infoItem = liveBar.item(forIdentifier: infoID)
        let brightnessItem = liveBar.item(forIdentifier: brightnessID) as? NSCustomTouchBarItem
        let audioItem = liveBar.item(forIdentifier: volumeID) as? NSCustomTouchBarItem
        guard let brightnessButton = brightnessItem?.view as? NSButton,
              let audioButton = audioItem?.view as? NSButton else { fatalError("missing launcher buttons") }
        expect(brightnessButton.target === presenter && audioButton.target === presenter, "launchers target the retained presenter")
        let brightnessLevelsID = NSTouchBarItem.Identifier("com.johefernan.clawbar.brightness.levels")
        let audioLevelsID = NSTouchBarItem.Identifier("com.johefernan.clawbar.audio.levels")
        func tap(_ button: NSButton) {
            expect(button.sendAction(button.action, to: button.target), "launcher action is delivered")
        }
        for _ in 0..<10 {
            tap(brightnessButton)
            expect(liveBar.defaultItemIdentifiers.contains(brightnessLevelsID) && !liveBar.defaultItemIdentifiers.contains(audioLevelsID), "sun tap expands brightness in the existing bar")
            expect(brightnessButton.toolTip == "Hide brightness controls", "brightness label tracks expansion")
            tap(brightnessButton)
            expect(!liveBar.defaultItemIdentifiers.contains(brightnessLevelsID), "second sun tap collapses brightness")
            tap(audioButton)
            expect(liveBar.defaultItemIdentifiers.contains(audioLevelsID), "speaker tap expands audio")
            tap(brightnessButton)
            expect(liveBar.defaultItemIdentifiers.contains(brightnessLevelsID) && !liveBar.defaultItemIdentifiers.contains(audioLevelsID), "switching controllers closes the previous menu to preserve space")
            tap(brightnessButton)
            tap(audioButton)
            tap(audioButton)
            expect(!liveBar.defaultItemIdentifiers.contains(audioLevelsID), "second speaker tap collapses audio")
            expect(liveBar.item(forIdentifier: statusID) === statusItem && liveBar.item(forIdentifier: infoID) === infoItem, "taps preserve status/page item identity")
        }
        for (contentID, expectedButtons, sliderAction) in [
            (brightnessLevelsID, 3, "brightnessChanged:"), (audioLevelsID, 4, "volumeChanged:")
        ] {
            tap(contentID == brightnessLevelsID ? brightnessButton : audioButton)
            let content = liveBar.item(forIdentifier: contentID) as? NSCustomTouchBarItem
            guard let stack = content?.view as? NSStackView else { fatalError("missing control stack") }
            let sliders = stack.arrangedSubviews.compactMap { $0 as? NSSlider }
            let buttons = stack.arrangedSubviews.compactMap { $0 as? NSButton }
            expect(sliders.count == 1 && buttons.count == expectedButtons, "slider plus level buttons, with mute only in audio and x to collapse")
            expect(sliders.first?.minValue == 0 && sliders.first?.maxValue == 1 && sliders.first?.isContinuous == true, "continuous full-range slider")
            expect(sliders.first?.action == NSSelectorFromString(sliderAction) && sliders.first?.target === presenter, "slider targets its matching system control")
            expect(buttons.prefix(2).allSatisfy { $0.title.isEmpty && $0.image != nil && ($0.toolTip?.contains("5%") ?? false) }, "icon-only level buttons retain 5% steps")
            if expectedButtons == 3 {
                expect(buttons.last?.action == NSSelectorFromString("collapseControls") && buttons.last?.toolTip == "Hide brightness controls" && buttons.last?.image != nil, "brightness menu has an x collapse button")
            }
            if expectedButtons == 4 {
                expect(buttons.last?.action == NSSelectorFromString("collapseControls") && buttons.last?.toolTip == "Hide volume controls" && buttons.last?.image != nil, "audio menu has an x collapse button")
                expect(buttons[buttons.count - 2].action == NSSelectorFromString("toggleMute"), "audio menu always contains mute")
                expect(buttons.last?.sendAction(buttons.last?.action, to: buttons.last?.target) == true, "x action is delivered")
                expect(!liveBar.defaultItemIdentifiers.contains(audioLevelsID), "audio x collapses the expanded menu")
            }
        }
        presenter.configureControls(showBrightness: true, showVolume: false)
        expect(!liveBar.defaultItemIdentifiers.contains(audioLevelsID), "hiding audio also collapses its active controls")
        for _ in 0..<10 {
            presenter.configureControls(showBrightness: false, showVolume: true)
            expect(!liveBar.defaultItemIdentifiers.contains(brightnessID) && liveBar.defaultItemIdentifiers.contains(volumeID), "hide brightness without hiding audio")
            presenter.configureControls(showBrightness: true, showVolume: false)
            expect(liveBar.defaultItemIdentifiers.contains(brightnessID) && !liveBar.defaultItemIdentifiers.contains(volumeID), "hide audio and its mute together")
            presenter.configureControls(showBrightness: true, showVolume: true)
            expect(liveBar.item(forIdentifier: statusID) === statusItem && liveBar.item(forIdentifier: infoID) === infoItem, "Settings updates preserve status/page item identity")
        }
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
