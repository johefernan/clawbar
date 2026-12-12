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
    private static let controlsID = NSTouchBarItem.Identifier("com.johefernan.clawbar.controls")
    private static let brightnessID = NSTouchBarItem.Identifier("com.johefernan.clawbar.brightness")
    private static let volumeID = NSTouchBarItem.Identifier("com.johefernan.clawbar.volume")
    private static let muteID = NSTouchBarItem.Identifier("com.johefernan.clawbar.mute")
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
    private weak var brightnessValueLabel: NSTextField?
    private weak var volumeMinusButton: NSButton?
    private weak var volumePlusButton: NSButton?
    private weak var volumeValueLabel: NSTextField?
    private weak var muteButton: NSButton?
    private weak var controlsButton: NSButton?
    private var layoutRevision = 0
    private var controlsTimer: Timer?
    private var meters: [GatewayMeter] = []
    private var showsBrightness = true
    private var showsVolume = true
    private var showsMute = true
    private var controllersExpanded = false
    var onStatus: (() -> Void)?
    var onHost: (() -> Void)?
    var onControllersExpandedChange: ((Bool) -> Void)?

    func install() -> Bool {
        guard PrivateTouchBar.available else { return false }
        let item = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier(Self.trayID))
        item.view = NSButton(title: "ClawBar", target: self, action: #selector(showStatus))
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

    func configureControls(showBrightness: Bool, showVolume: Bool, showMute: Bool, controllersExpanded: Bool) {
        guard showsBrightness != showBrightness || showsVolume != showVolume || showsMute != showMute || self.controllersExpanded != controllersExpanded else { return }
        showsBrightness = showBrightness
        showsVolume = showVolume
        showsMute = showMute
        self.controllersExpanded = controllersExpanded
        updateControlsLayout(animated: false)
    }

    static func defaultItemIdentifiers(
        showBrightness: Bool,
        showVolume: Bool,
        showMute: Bool,
        controllersExpanded: Bool
    ) -> [NSTouchBarItem.Identifier] {
        var identifiers = [logoID, textID, previousID, nextID, hostID, statusID]
        if showBrightness || showVolume || showMute {
            identifiers.append(.flexibleSpace)
            identifiers.append(controlsID)
            if controllersExpanded {
                if showBrightness { identifiers.append(brightnessID) }
                if showVolume { identifiers.append(volumeID) }
                if showMute { identifiers.append(muteID) }
            }
        }
        return identifiers
    }

    @discardableResult
    func makeTouchBar() -> NSTouchBar {
        layoutRevision += 1
        let next = NSTouchBar()
        next.delegate = self
        next.defaultItemIdentifiers = Self.defaultItemIdentifiers(
            showBrightness: showsBrightness,
            showVolume: showsVolume,
            showMute: showsMute,
            controllersExpanded: controllersExpanded
        )
        bar = next
        pageView = nil
        previousButton = nil
        nextButton = nil
        brightnessMinusButton = nil
        brightnessPlusButton = nil
        brightnessValueLabel = nil
        volumeMinusButton = nil
        volumePlusButton = nil
        volumeValueLabel = nil
        muteButton = nil
        controlsButton = nil
        return next
    }

    // Updating the item list preserves the presented bar and status/page views.
    // Only the local controls fade; never dismiss the system-modal bar here.
    private func updateControlsLayout(animated: Bool) {
        guard let currentBar = bar else { return }
        layoutRevision += 1
        let revision = layoutRevision
        let identifiers = Self.defaultItemIdentifiers(
            showBrightness: showsBrightness, showVolume: showsVolume,
            showMute: showsMute, controllersExpanded: controllersExpanded
        )
        let label = controllersExpanded ? "Hide Touch Bar controls" : "Show Touch Bar controls"
        controlsButton?.toolTip = label
        controlsButton?.setAccessibilityLabel(label)
        let duration: TimeInterval = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.18 : 0
        let controlIDs = [Self.brightnessID, Self.volumeID, Self.muteID]
        let visibleViews = currentBar.defaultItemIdentifiers.compactMap { id -> NSView? in
            guard controlIDs.contains(id) else { return nil }
            return (currentBar.item(forIdentifier: id) as? NSCustomTouchBarItem)?.view
        }

        if !controllersExpanded && duration > 0 && !visibleViews.isEmpty {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = duration
                for view in visibleViews { view.animator().alphaValue = 0 }
            }, completionHandler: { [weak self, weak currentBar] in
                Task { @MainActor in
                    // Rapid toggles/settings edits must invalidate an older collapse.
                    guard let self, let currentBar,
                          self.bar === currentBar, self.layoutRevision == revision else { return }
                    currentBar.defaultItemIdentifiers = identifiers
                    for view in visibleViews { view.alphaValue = 1 }
                }
            })
        } else {
            currentBar.defaultItemIdentifiers = identifiers
            for id in controlIDs {
                guard identifiers.contains(id),
                      let view = (currentBar.item(forIdentifier: id) as? NSCustomTouchBarItem)?.view else { continue }
                view.alphaValue = duration > 0 ? 0 : 1
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = duration
                    view.animator().alphaValue = 1
                }
            }
        }
        refreshSystemControls()
    }

    func update(_ newPages: [String], meters newMeters: [GatewayMeter] = []) {
        pages = newPages.isEmpty ? ["Gateway status unavailable"] : newPages
        meters = newMeters
        pageIndex = min(pageIndex, pages.count - 1)
        renderCurrentPage()
    }

    func uninstall() {
        layoutRevision += 1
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
        brightnessValueLabel = nil
        volumeMinusButton = nil
        volumePlusButton = nil
        volumeValueLabel = nil
        muteButton = nil
        controlsButton = nil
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

    @objc private func toggleControllers() {
        setControllersExpanded(!controllersExpanded)
    }

    func setControllersExpanded(_ expanded: Bool, animated: Bool = true) {
        guard controllersExpanded != expanded else { return }
        controllersExpanded = expanded
        updateControlsLayout(animated: animated)
        onControllersExpandedChange?(controllersExpanded)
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
            brightnessValueLabel?.stringValue = Self.percentText(value)
            brightnessMinusButton?.isEnabled = value > 0
            brightnessPlusButton?.isEnabled = value < 1
        } else {
            brightnessValueLabel?.stringValue = "—"
            brightnessMinusButton?.isEnabled = false
            brightnessPlusButton?.isEnabled = false
        }
        if let value = SystemControls.outputVolume() {
            volumeValueLabel?.stringValue = Self.percentText(value)
            volumeMinusButton?.isEnabled = value > 0
            volumePlusButton?.isEnabled = value < 1
        } else {
            volumeValueLabel?.stringValue = "—"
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
        case Self.controlsID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let label = controllersExpanded ? "Hide Touch Bar controls" : "Show Touch Bar controls"
            let button = NSButton(
                image: symbolImage("gearshape.fill", description: label),
                target: self,
                action: #selector(toggleControllers)
            )
            button.isBordered = false
            button.contentTintColor = .systemGray
            button.imagePosition = .imageOnly
            button.toolTip = label
            button.setAccessibilityLabel(label)
            controlsButton = button
            item.view = button
            return item
        case Self.brightnessID:
            return stepperItem(
                identifier: identifier,
                title: "Brightness",
                symbol: "sun.max.fill",
                color: .systemYellow,
                value: SystemControls.displayBrightness(),
                decreaseAction: #selector(decreaseBrightness),
                increaseAction: #selector(increaseBrightness)
            )
        case Self.volumeID:
            return stepperItem(
                identifier: identifier,
                title: "Volume",
                symbol: "speaker.wave.2.fill",
                color: .systemBlue,
                value: SystemControls.outputVolume(),
                decreaseAction: #selector(decreaseVolume),
                increaseAction: #selector(increaseVolume)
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

    private func stepperItem(
        identifier: NSTouchBarItem.Identifier,
        title: String,
        symbol: String,
        color: NSColor,
        value: Float?,
        decreaseAction: Selector,
        increaseAction: Selector
    ) -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false

        let imageView = NSImageView(image: symbolImage(symbol, description: title))
        imageView.contentTintColor = color
        imageView.imageScaling = .scaleProportionallyDown
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 15),
            imageView.heightAnchor.constraint(equalToConstant: 15)
        ])

        let decrease = NSButton(title: "−", target: self, action: decreaseAction)
        let stepPercent = Int(Self.adjustmentStep * 100)
        let decreaseDescription = "Decrease " + title.lowercased() + " by " + String(stepPercent) + "%"
        decrease.isBordered = false
        decrease.contentTintColor = color
        decrease.toolTip = decreaseDescription
        decrease.setAccessibilityLabel(decreaseDescription)
        decrease.isEnabled = value.map { $0 > 0 } ?? false
        decrease.widthAnchor.constraint(equalToConstant: 22).isActive = true

        let valueLabel = NSTextField(labelWithString: value.map { Self.percentText($0) } ?? "—")
        valueLabel.alignment = .center
        valueLabel.font = .systemFont(ofSize: 10, weight: .medium)
        valueLabel.textColor = color
        valueLabel.widthAnchor.constraint(equalToConstant: 30).isActive = true

        let increase = NSButton(title: "+", target: self, action: increaseAction)
        let increaseDescription = "Increase " + title.lowercased() + " by " + String(stepPercent) + "%"
        increase.isBordered = false
        increase.contentTintColor = color
        increase.toolTip = increaseDescription
        increase.setAccessibilityLabel(increaseDescription)
        increase.isEnabled = value.map { $0 < 1 } ?? false
        increase.widthAnchor.constraint(equalToConstant: 22).isActive = true

        stack.addArrangedSubview(imageView)
        stack.addArrangedSubview(decrease)
        stack.addArrangedSubview(valueLabel)
        stack.addArrangedSubview(increase)
        stack.widthAnchor.constraint(equalToConstant: 104).isActive = true
        stack.heightAnchor.constraint(equalToConstant: 30).isActive = true
        item.view = stack
        if identifier == Self.brightnessID {
            brightnessMinusButton = decrease
            brightnessPlusButton = increase
            brightnessValueLabel = valueLabel
        } else if identifier == Self.volumeID {
            volumeMinusButton = decrease
            volumePlusButton = increase
            volumeValueLabel = valueLabel
        }
        return item
    }

    private static func percentText(_ value: Float) -> String {
        String(Int((value * 100).rounded())) + "%"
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
