import AppKit
import Darwin
import ObjectiveC.runtime

@MainActor
final class TouchBarPresenter: NSObject, NSTouchBarDelegate {
    private static let trayID = "com.johefernan.clawbar.tray"
    private static let logoID = NSTouchBarItem.Identifier("com.johefernan.clawbar.logo")
    private static let textID = NSTouchBarItem.Identifier("com.johefernan.clawbar.info")
    private static let previousID = NSTouchBarItem.Identifier("com.johefernan.clawbar.previous")
    private static let nextID = NSTouchBarItem.Identifier("com.johefernan.clawbar.next")
    private static let statusID = NSTouchBarItem.Identifier("com.johefernan.clawbar.status")
    private static let hostID = NSTouchBarItem.Identifier("com.johefernan.clawbar.host")
    private static let brightnessID = NSTouchBarItem.Identifier("com.johefernan.clawbar.brightness")
    private static let volumeID = NSTouchBarItem.Identifier("com.johefernan.clawbar.volume")
    private static let muteID = NSTouchBarItem.Identifier("com.johefernan.clawbar.mute")

    private var pages = ["ClawBar · starting"]
    private var pageIndex = 0
    private var bar: NSTouchBar?
    private var trayItem: NSCustomTouchBarItem?
    private weak var pageView: TouchBarPageView?
    private weak var previousButton: NSButton?
    private weak var nextButton: NSButton?
    private weak var brightnessSlider: NSSlider?
    private weak var volumeSlider: NSSlider?
    private weak var muteButton: NSButton?
    private var controlsTimer: Timer?
    private var meters: [GatewayMeter] = []
    private var showsBrightness = true
    private var showsVolume = true
    private var showsMute = true
    var onStatus: (() -> Void)?
    var onHost: (() -> Void)?

    func install() -> Bool {
        guard PrivateTouchBar.available else { return false }
        let item = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier(Self.trayID))
        item.view = NSButton(title: "ClawBar", target: self, action: #selector(showStatus))
        trayItem = item
        PrivateTouchBar.addTrayItem(item)
        buildBar()
        PrivateTouchBar.setControlStripPresence(Self.trayID, true)
        if let bar { PrivateTouchBar.present(bar, placement: 1, trayID: Self.trayID) }
        controlsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshSystemControls() }
        }
        refreshSystemControls()
        return true
    }

    func configureControls(showBrightness: Bool, showVolume: Bool, showMute: Bool) {
        guard showsBrightness != showBrightness || showsVolume != showVolume || showsMute != showMute else { return }
        showsBrightness = showBrightness
        showsVolume = showVolume
        showsMute = showMute
        guard bar != nil else { return }
        if let bar { PrivateTouchBar.dismiss(bar) }
        buildBar()
        if let bar { PrivateTouchBar.present(bar, placement: 1, trayID: Self.trayID) }
        refreshSystemControls()
    }

    static func defaultItemIdentifiers(showBrightness: Bool, showVolume: Bool, showMute: Bool) -> [NSTouchBarItem.Identifier] {
        var identifiers = [logoID, textID, previousID, nextID, hostID, statusID]
        if showBrightness { identifiers.append(brightnessID) }
        if showVolume { identifiers.append(volumeID) }
        if showMute { identifiers.append(muteID) }
        return identifiers
    }

    private func buildBar() {
        let next = NSTouchBar()
        next.delegate = self
        next.defaultItemIdentifiers = Self.defaultItemIdentifiers(
            showBrightness: showsBrightness,
            showVolume: showsVolume,
            showMute: showsMute
        )
        bar = next
        pageView = nil
        previousButton = nil
        nextButton = nil
        brightnessSlider = nil
        volumeSlider = nil
        muteButton = nil
    }

    func update(_ newPages: [String], meters newMeters: [GatewayMeter] = []) {
        pages = newPages.isEmpty ? ["Gateway status unavailable"] : newPages
        meters = newMeters
        pageIndex = min(pageIndex, pages.count - 1)
        renderCurrentPage()
    }

    func uninstall() {
        controlsTimer?.invalidate()
        controlsTimer = nil
        if let bar { PrivateTouchBar.dismiss(bar) }
        if let trayItem { PrivateTouchBar.removeTrayItem(trayItem) }
        PrivateTouchBar.setControlStripPresence(Self.trayID, false)
        bar = nil
        trayItem = nil
        pageView = nil
        previousButton = nil
        nextButton = nil
        brightnessSlider = nil
        volumeSlider = nil
        muteButton = nil
    }

    private func renderCurrentPage() {
        previousButton?.isEnabled = pageIndex > 0
        nextButton?.isEnabled = pageIndex + 1 < pages.count
        guard pages.indices.contains(pageIndex) else { return }
        let meter = meters.indices.contains(pageIndex) ? meters[pageIndex] : nil
        pageView?.update(text: pages[pageIndex], pageIndex: pageIndex, pageCount: pages.count, meter: meter)
    }

    static func meterColor(title: String, percent: Double) -> NSColor {
        TouchBarPageView.meterColor(title: title, percent: percent)
    }

    @objc private func previousPage() {
        guard pageIndex > 0 else { return }
        pageIndex -= 1
        renderCurrentPage()
    }

    @objc private func nextPage() {
        guard pageIndex + 1 < pages.count else { return }
        pageIndex += 1
        renderCurrentPage()
    }

    @objc private func showStatus() {
        pageIndex = 0
        renderCurrentPage()
        onStatus?()
    }

    @objc private func showHost() {
        pageIndex = 0
        renderCurrentPage()
        onHost?()
    }

    @objc private func brightnessChanged(_ sender: NSSlider) {
        _ = SystemControls.setDisplayBrightness(Float(sender.doubleValue / 100))
        refreshSystemControls()
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        _ = SystemControls.setOutputVolume(Float(sender.doubleValue / 100))
        refreshSystemControls()
    }

    @objc private func toggleMute() {
        guard let isMuted = SystemControls.outputMuted() else { return }
        _ = SystemControls.setOutputMuted(!isMuted)
        refreshSystemControls()
    }

    private func refreshSystemControls() {
        if let value = SystemControls.displayBrightness() {
            brightnessSlider?.doubleValue = Double(value * 100)
            brightnessSlider?.isEnabled = true
        } else {
            brightnessSlider?.isEnabled = false
        }
        if let value = SystemControls.outputVolume() {
            volumeSlider?.doubleValue = Double(value * 100)
            volumeSlider?.isEnabled = true
        } else {
            volumeSlider?.isEnabled = false
        }
        if let isMuted = SystemControls.outputMuted() {
            muteButton?.image = symbolImage(isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", description: isMuted ? "Unmute audio" : "Mute audio")
            muteButton?.toolTip = isMuted ? "Unmute audio" : "Mute audio"
            muteButton?.setAccessibilityLabel(isMuted ? "Unmute audio" : "Mute audio")
            muteButton?.isEnabled = true
        } else {
            muteButton?.image = symbolImage("speaker.slash.fill", description: "Mute unavailable")
            muteButton?.toolTip = "Mute is unavailable for the current output device"
            muteButton?.isEnabled = false
        }
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case Self.logoID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let button = NSButton(image: ClawBarIcon.image(), target: self, action: #selector(showStatus))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.toolTip = "ClawBar · OpenClaw Gateway"
            item.view = button
            return item
        case Self.textID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let view = TouchBarPageView(frame: NSRect(x: 0, y: 0, width: 330, height: 24))
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.widthAnchor.constraint(equalToConstant: 330),
                view.heightAnchor.constraint(equalToConstant: 24)
            ])
            pageView = view
            item.view = view
            renderCurrentPage()
            return item
        case Self.previousID:
            return button(identifier: identifier, title: "▲", action: #selector(previousPage))
        case Self.nextID:
            return button(identifier: identifier, title: "▼", action: #selector(nextPage))
        case Self.hostID:
            return button(identifier: identifier, title: "Host", action: #selector(showHost))
        case Self.statusID:
            return button(identifier: identifier, title: "Status", action: #selector(showStatus))
        case Self.brightnessID:
            return sliderItem(
                identifier: identifier,
                title: "Brightness",
                symbol: "sun.max.fill",
                value: SystemControls.displayBrightness(),
                action: #selector(brightnessChanged(_:))
            )
        case Self.volumeID:
            return sliderItem(
                identifier: identifier,
                title: "Volume",
                symbol: "speaker.wave.2.fill",
                value: SystemControls.outputVolume(),
                action: #selector(volumeChanged(_:))
            )
        case Self.muteID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let isMuted = SystemControls.outputMuted() ?? false
            let button = NSButton(
                image: symbolImage(isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", description: isMuted ? "Unmute audio" : "Mute audio"),
                target: self,
                action: #selector(toggleMute)
            )
            button.isBordered = false
            button.contentTintColor = NSColor(white: 0.92, alpha: 1)
            button.imagePosition = .imageOnly
            button.toolTip = isMuted ? "Unmute audio" : "Mute audio"
            button.setAccessibilityLabel(isMuted ? "Unmute audio" : "Mute audio")
            muteButton = button
            item.view = button
            refreshSystemControls()
            return item
        default:
            return nil
        }
    }

    private func sliderItem(identifier: NSTouchBarItem.Identifier, title: String, symbol: String, value: Float?, action: Selector) -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false

        let imageView = NSImageView(image: symbolImage(symbol, description: title))
        imageView.contentTintColor = NSColor(white: 0.92, alpha: 1)
        imageView.imageScaling = .scaleProportionallyDown
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 15),
            imageView.heightAnchor.constraint(equalToConstant: 15)
        ])

        let slider = NSSlider(value: Double((value ?? 0) * 100), minValue: 0, maxValue: 100, target: self, action: action)
        slider.isContinuous = true
        slider.isEnabled = value != nil
        slider.toolTip = title
        slider.setAccessibilityLabel(title)
        slider.widthAnchor.constraint(equalToConstant: 88).isActive = true
        stack.addArrangedSubview(imageView)
        stack.addArrangedSubview(slider)
        stack.widthAnchor.constraint(equalToConstant: 110).isActive = true
        stack.heightAnchor.constraint(equalToConstant: 30).isActive = true
        item.view = stack
        if identifier == Self.brightnessID { brightnessSlider = slider }
        if identifier == Self.volumeID { volumeSlider = slider }
        return item
    }

    private func symbolImage(_ name: String, description: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: description) ?? NSImage(size: NSSize(width: 16, height: 16))
    }

    private func button(identifier: NSTouchBarItem.Identifier, title: String, action: Selector) -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let button = NSButton(title: title, target: self, action: action)
        item.view = button
        if identifier == Self.previousID { previousButton = button }
        if identifier == Self.nextID { nextButton = button }
        renderCurrentPage()
        return item
    }
}

private enum PrivateTouchBar {
    private static let framework = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)

    static var available: Bool {
        method(NSTouchBar.self, "presentSystemModalTouchBar:placement:systemTrayItemIdentifier:") != nil
    }

    static func present(_ bar: NSTouchBar, placement: Int, trayID: String) {
        let name = "presentSystemModalTouchBar:placement:systemTrayItemIdentifier:"
        guard let implementation = method(NSTouchBar.self, name) else { return }
        typealias Function = @convention(c) (AnyClass, Selector, NSTouchBar, Int, NSString) -> Void
        unsafeBitCast(implementation, to: Function.self)(NSTouchBar.self, NSSelectorFromString(name), bar, placement, trayID as NSString)
    }

    static func dismiss(_ bar: NSTouchBar) { callOne(NSTouchBar.self, "dismissSystemModalTouchBar:", bar) }
    static func addTrayItem(_ item: NSTouchBarItem) { callOne(NSTouchBarItem.self, "addSystemTrayItem:", item) }
    static func removeTrayItem(_ item: NSTouchBarItem) { callOne(NSTouchBarItem.self, "removeSystemTrayItem:", item) }

    static func setControlStripPresence(_ identifier: String, _ present: Bool) {
        guard let framework, let symbol = dlsym(framework, "DFRElementSetControlStripPresenceForIdentifier") else { return }
        typealias Function = @convention(c) (CFString, Bool) -> Void
        unsafeBitCast(symbol, to: Function.self)(identifier as CFString, present)
    }

    private static func method(_ type: AnyClass, _ name: String) -> IMP? {
        guard let metaclass = object_getClass(type),
              let method = class_getInstanceMethod(metaclass, NSSelectorFromString(name)) else { return nil }
        return method_getImplementation(method)
    }

    private static func callOne(_ type: AnyClass, _ name: String, _ argument: AnyObject) {
        guard let implementation = method(type, name) else { return }
        typealias Function = @convention(c) (AnyClass, Selector, AnyObject) -> Void
        unsafeBitCast(implementation, to: Function.self)(type, NSSelectorFromString(name), argument)
    }
}
