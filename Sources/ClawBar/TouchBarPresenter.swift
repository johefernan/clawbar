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
    private static let brightnessLevelsID = NSTouchBarItem.Identifier("com.johefernan.clawbar.brightness.levels")
    private static let audioLevelsID = NSTouchBarItem.Identifier("com.johefernan.clawbar.audio.levels")
    private static let adjustmentStep: Float = 0.05

    private var pages = ["ClawBar · starting"]
    private var pageIndex = 0
    private var bar: NSTouchBar?
    private var trayItem: NSCustomTouchBarItem?
    private weak var pageView: TouchBarPageView?
    private weak var previousButton: NSButton?
    private weak var nextButton: NSButton?
    private weak var brightnessMinusButton: NSButton?
    private weak var brightnessPlusButton: NSButton?
    private weak var volumeMinusButton: NSButton?
    private weak var volumePlusButton: NSButton?
    private weak var muteButton: NSButton?
    private weak var brightnessSlider: NSSlider?
    private weak var volumeSlider: NSSlider?
    private var controlsTimer: Timer?
    private var meters: [GatewayMeter] = []
    private var showsBrightness = true
    private var showsVolume = true
    private enum ExpandedControl { case brightness, audio }
    private var expandedControl: ExpandedControl?
    private weak var brightnessLauncher: NSButton?
    private weak var audioLauncher: NSButton?
    var onOverview: (() -> Void)?
    var onStatus: (() -> Void)?
    var onHost: (() -> Void)?

    func install() -> Bool {
        guard PrivateTouchBar.available else { return false }
        let item = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier(Self.trayID))
        item.view = NSButton(title: "ClawBar", target: self, action: #selector(showOverview))
        trayItem = item
        PrivateTouchBar.addTrayItem(item)
        makeTouchBar()
        PrivateTouchBar.setControlStripPresence(Self.trayID, true)
        if let bar { PrivateTouchBar.present(bar, placement: 1, trayID: Self.trayID) }
        controlsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshSystemControls() }
        }
        refreshSystemControls()
        return true
    }

    func configureControls(showBrightness: Bool, showVolume: Bool) {
        guard showsBrightness != showBrightness || showsVolume != showVolume else { return }
        if (!showBrightness && expandedControl == .brightness) || (!showVolume && expandedControl == .audio) {
            expandedControl = nil
        }
        showsBrightness = showBrightness
        showsVolume = showVolume
        updateControlsLayout()
    }

    static func defaultItemIdentifiers(showBrightness: Bool, showVolume: Bool) -> [NSTouchBarItem.Identifier] {
        var identifiers = [logoID, textID, previousID, nextID, hostID, statusID]
        if showBrightness || showVolume {
            identifiers.append(.flexibleSpace)
            if showBrightness { identifiers.append(brightnessID) }
            if showVolume { identifiers.append(volumeID) }
        }
        return identifiers
    }

    // Native popovers do not reliably open from the private system-modal bar.
    // Keep that bar installed and insert/remove only the selected controller.
    private func updateControlsLayout() {
        var ids = Self.defaultItemIdentifiers(showBrightness: showsBrightness, showVolume: showsVolume)
        if let expandedControl {
            // Preserve the OpenClaw panel and its item identities. Only replace
            // the two launcher buttons with the selected right-aligned menu.
            ids.removeAll { $0 == Self.brightnessID || $0 == Self.volumeID }
            ids.append(expandedControl == .brightness ? Self.brightnessLevelsID : Self.audioLevelsID)
        }
        bar?.defaultItemIdentifiers = ids
        for (button, title, expanded) in [(brightnessLauncher, "brightness", expandedControl == .brightness),
                                           (audioLauncher, "audio", expandedControl == .audio)] {
            let label = (expanded ? "Hide " : "Show ") + title + " controls"
            button?.toolTip = label
            button?.setAccessibilityLabel(label)
        }
        refreshSystemControls()
    }

    @objc private func toggleBrightnessControls() {
        guard showsBrightness else { return }
        expandedControl = expandedControl == .brightness ? nil : .brightness
        updateControlsLayout()
    }

    @objc private func toggleAudioControls() {
        guard showsVolume else { return }
        expandedControl = expandedControl == .audio ? nil : .audio
        updateControlsLayout()
    }

    @objc private func collapseControls() {
        expandedControl = nil
        updateControlsLayout()
    }

    @discardableResult
    func makeTouchBar() -> NSTouchBar {
        let next = NSTouchBar()
        next.delegate = self
        next.defaultItemIdentifiers = Self.defaultItemIdentifiers(
            showBrightness: showsBrightness,
            showVolume: showsVolume
        )
        bar = next
        expandedControl = nil
        pageView = nil
        previousButton = nil
        nextButton = nil
        brightnessMinusButton = nil
        brightnessPlusButton = nil
        volumeMinusButton = nil
        volumePlusButton = nil
        muteButton = nil
        brightnessSlider = nil
        volumeSlider = nil
        brightnessLauncher = nil
        audioLauncher = nil
        return next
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
        brightnessMinusButton = nil
        brightnessPlusButton = nil
        volumeMinusButton = nil
        volumePlusButton = nil
        muteButton = nil
        brightnessSlider = nil
        volumeSlider = nil
        brightnessLauncher = nil
        audioLauncher = nil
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

    @objc private func showOverview() {
        pageIndex = 0
        renderCurrentPage()
        onOverview?()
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
        _ = SystemControls.setDisplayBrightness(sender.floatValue)
        refreshSystemControls()
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        _ = SystemControls.setOutputVolume(sender.floatValue)
        refreshSystemControls()
    }

    @objc private func decreaseBrightness() {
        adjustBrightness(by: -Self.adjustmentStep)
    }

    @objc private func increaseBrightness() {
        adjustBrightness(by: Self.adjustmentStep)
    }

    private func adjustBrightness(by delta: Float) {
        guard let value = SystemControls.displayBrightness() else { return }
        _ = SystemControls.setDisplayBrightness(value + delta)
        refreshSystemControls()
    }

    @objc private func decreaseVolume() {
        adjustVolume(by: -Self.adjustmentStep)
    }

    @objc private func increaseVolume() {
        adjustVolume(by: Self.adjustmentStep)
    }

    private func adjustVolume(by delta: Float) {
        guard let value = SystemControls.outputVolume() else { return }
        _ = SystemControls.setOutputVolume(value + delta)
        refreshSystemControls()
    }

    @objc private func toggleMute() {
        guard let isMuted = SystemControls.outputMuted() else { return }
        _ = SystemControls.setOutputMuted(!isMuted)
        refreshSystemControls()
    }

    private func refreshSystemControls() {
        if let value = SystemControls.displayBrightness() {
            brightnessSlider?.floatValue = value
            brightnessSlider?.isEnabled = true
            brightnessMinusButton?.isEnabled = value > 0
            brightnessPlusButton?.isEnabled = value < 1
        } else {
            brightnessSlider?.isEnabled = false
            brightnessMinusButton?.isEnabled = false
            brightnessPlusButton?.isEnabled = false
        }
        if let value = SystemControls.outputVolume() {
            volumeSlider?.floatValue = value
            volumeSlider?.isEnabled = true
            volumeMinusButton?.isEnabled = value > 0
            volumePlusButton?.isEnabled = value < 1
        } else {
            volumeSlider?.isEnabled = false
            volumeMinusButton?.isEnabled = false
            volumePlusButton?.isEnabled = false
        }
        if let isMuted = SystemControls.outputMuted() {
            muteButton?.image = symbolImage(isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", description: isMuted ? "Unmute audio" : "Mute audio")
            muteButton?.contentTintColor = isMuted ? .systemRed : .systemBlue
            muteButton?.toolTip = isMuted ? "Unmute audio" : "Mute audio"
            muteButton?.setAccessibilityLabel(isMuted ? "Unmute audio" : "Mute audio")
            muteButton?.isEnabled = true
        } else {
            muteButton?.image = symbolImage("speaker.slash.fill", description: "Mute unavailable")
            muteButton?.contentTintColor = .systemGray
            muteButton?.toolTip = "Mute is unavailable for the current output device"
            muteButton?.isEnabled = false
        }
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case Self.logoID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let button = NSButton(image: ClawBarIcon.image(), target: self, action: #selector(showOverview))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.toolTip = "ClawBar · Overview"
            button.setAccessibilityLabel("Show ClawBar overview")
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
            return launcherItem(identifier: identifier, title: "Brightness", symbol: "sun.max.fill", color: .systemYellow, action: #selector(toggleBrightnessControls))
        case Self.volumeID:
            return launcherItem(identifier: identifier, title: "Audio", symbol: "speaker.wave.2.fill", color: .systemBlue, action: #selector(toggleAudioControls))
        case Self.brightnessLevelsID:
            return levelControlItem(
                identifier: identifier,
                title: "Brightness",
                lowerSymbol: "sun.min.fill",
                upperSymbol: "sun.max.fill",
                color: .systemYellow,
                value: SystemControls.displayBrightness(),
                decreaseAction: #selector(decreaseBrightness),
                increaseAction: #selector(increaseBrightness),
                sliderAction: #selector(brightnessChanged(_:))
            )
        case Self.audioLevelsID:
            return levelControlItem(
                identifier: identifier,
                title: "Volume",
                lowerSymbol: "speaker.wave.1.fill",
                upperSymbol: "speaker.wave.3.fill",
                color: .systemBlue,
                value: SystemControls.outputVolume(),
                decreaseAction: #selector(decreaseVolume),
                increaseAction: #selector(increaseVolume),
                sliderAction: #selector(volumeChanged(_:))
            )
        default:
            return nil
        }
    }

    private func launcherItem(identifier: NSTouchBarItem.Identifier, title: String, symbol: String, color: NSColor, action: Selector) -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let launcher = levelButton(symbol: symbol, description: "Show " + title.lowercased() + " controls", color: color,
                                   action: action, enabled: true)
        if identifier == Self.brightnessID { brightnessLauncher = launcher } else { audioLauncher = launcher }
        item.view = launcher
        return item
    }

    private func levelControlItem(
        identifier: NSTouchBarItem.Identifier,
        title: String,
        lowerSymbol: String,
        upperSymbol: String,
        color: NSColor,
        value: Float?,
        decreaseAction: Selector,
        increaseAction: Selector,
        sliderAction: Selector
    ) -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false

        let stepPercent = Int((Self.adjustmentStep * 100).rounded())
        let decreaseDescription = "Decrease " + title.lowercased() + " by " + String(stepPercent) + "%"
        let increaseDescription = "Increase " + title.lowercased() + " by " + String(stepPercent) + "%"

        let decrease = levelButton(
            symbol: lowerSymbol, description: decreaseDescription, color: color,
            action: decreaseAction, enabled: value.map { $0 > 0 } ?? false
        )
        let increase = levelButton(
            symbol: upperSymbol, description: increaseDescription, color: color,
            action: increaseAction, enabled: value.map { $0 < 1 } ?? false
        )
        let slider = NSSlider(value: Double(value ?? 0), minValue: 0, maxValue: 1, target: self, action: sliderAction)
        slider.isContinuous = true
        slider.isEnabled = value != nil
        slider.trackFillColor = color
        slider.setAccessibilityLabel(title)
        slider.widthAnchor.constraint(equalToConstant: 100).isActive = true
        stack.addArrangedSubview(decrease)
        stack.addArrangedSubview(slider)
        stack.addArrangedSubview(increase)
        if identifier == Self.audioLevelsID {
            let mute = levelButton(symbol: "speaker.slash.fill", description: "Mute audio", color: .systemBlue,
                                   action: #selector(toggleMute), enabled: SystemControls.outputMuted() != nil)
            stack.addArrangedSubview(mute)
            muteButton = mute
        }
        let close = levelButton(symbol: "xmark", description: "Hide " + title.lowercased() + " controls", color: color,
                                action: #selector(collapseControls), enabled: true)
        stack.addArrangedSubview(close)
        // Explicit size prevents AppKit from dropping a custom item whose fitting width is ambiguous.
        let buttonCount: CGFloat = identifier == Self.audioLevelsID ? 4 : 3
        stack.widthAnchor.constraint(equalToConstant: 100 + buttonCount * 34 + buttonCount * 3).isActive = true
        stack.heightAnchor.constraint(equalToConstant: 30).isActive = true
        item.view = stack
        if identifier == Self.brightnessLevelsID {
            brightnessSlider = slider
            brightnessMinusButton = decrease
            brightnessPlusButton = increase
        } else if identifier == Self.audioLevelsID {
            volumeSlider = slider
            volumeMinusButton = decrease
            volumePlusButton = increase
        }
        refreshSystemControls()
        return item
    }

    private func levelButton(symbol: String, description: String, color: NSColor, action: Selector, enabled: Bool) -> NSButton {
        let button = NSButton(image: symbolImage(symbol, description: description), target: self, action: action)
        button.title = ""
        button.isBordered = false
        button.contentTintColor = color
        button.imagePosition = .imageOnly
        button.toolTip = description
        button.setAccessibilityLabel(description)
        button.isEnabled = enabled
        button.widthAnchor.constraint(equalToConstant: 34).isActive = true
        button.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return button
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
