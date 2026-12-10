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

    private var pages = ["ClawBar · starting"]
    private var pageIndex = 0
    private var bar: NSTouchBar?
    private var trayItem: NSCustomTouchBarItem?
    private weak var pageLabel: NSTextField?
    private weak var meterRow: NSStackView?
    private weak var meterTitle: NSTextField?
    private weak var meterProgress: MeterBarView?
    private weak var meterDetail: NSTextField?
    private weak var previousButton: NSButton?
    private weak var nextButton: NSButton?
    private var meters: [GatewayMeter] = []
    var onStatus: (() -> Void)?
    var onHost: (() -> Void)?

    func install() -> Bool {
        guard PrivateTouchBar.available else { return false }
        let item = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier(Self.trayID))
        item.view = NSButton(title: "ClawBar", target: self, action: #selector(showStatus))
        trayItem = item
        PrivateTouchBar.addTrayItem(item)
        let next = NSTouchBar()
        next.delegate = self
        next.defaultItemIdentifiers = [Self.logoID, Self.textID, Self.previousID, Self.nextID, Self.hostID, Self.statusID]
        bar = next
        PrivateTouchBar.setControlStripPresence(Self.trayID, true)
        PrivateTouchBar.present(next, placement: 1, trayID: Self.trayID)
        return true
    }

    func update(_ newPages: [String], meters newMeters: [GatewayMeter] = []) {
        pages = newPages.isEmpty ? ["Gateway status unavailable"] : newPages
        meters = newMeters
        pageIndex = min(pageIndex, pages.count - 1)
        renderCurrentPage()
    }

    func uninstall() {
        if let bar { PrivateTouchBar.dismiss(bar) }
        if let trayItem { PrivateTouchBar.removeTrayItem(trayItem) }
        PrivateTouchBar.setControlStripPresence(Self.trayID, false)
        bar = nil
        trayItem = nil
        pageLabel = nil
        meterRow = nil
        meterTitle = nil
        meterProgress = nil
        meterDetail = nil
        previousButton = nil
        nextButton = nil
    }

    private var currentPage: String {
        guard pages.indices.contains(pageIndex) else { return "ClawBar" }
        return "\(pageIndex + 1)/\(pages.count)  \(pages[pageIndex])"
    }

    private func renderCurrentPage() {
        pageLabel?.stringValue = currentPage
        previousButton?.isEnabled = pageIndex > 0
        nextButton?.isEnabled = pageIndex + 1 < pages.count
        guard meters.indices.contains(pageIndex), let percent = meters[pageIndex].percent, percent.isFinite else {
            pageLabel?.isHidden = false
            meterRow?.isHidden = true
            return
        }
        let meter = meters[pageIndex]
        let value = min(100, max(0, percent))
        meterTitle?.stringValue = "\(meter.title) \(Int(value.rounded()))%"
        meterDetail?.stringValue = "\(pageIndex + 1)/\(pages.count)  \(meter.detail)"
        meterProgress?.isHidden = false
        meterProgress?.percent = value
        meterProgress?.tint = Self.meterColor(title: meter.title, percent: value)
        pageLabel?.isHidden = true
        meterRow?.isHidden = false
    }

    static func meterColor(title: String, percent: Double) -> NSColor {
        if title == "Cache" { return percent >= 80 ? .systemGreen : .systemOrange }
        if percent >= 85 { return .systemRed }
        if percent >= 70 { return .systemOrange }
        return title == "Context" ? .systemBlue : .systemGreen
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

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case Self.logoID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let button = NSButton(title: "ClawBar", image: ClawBarIcon.image(), target: self, action: #selector(showStatus))
            button.isBordered = false
            button.imagePosition = .imageLeading
            button.font = .systemFont(ofSize: 10, weight: .semibold)
            button.toolTip = "ClawBar · OpenClaw Gateway"
            item.view = button
            return item
        case Self.textID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let container = NSView()
            let label = NSTextField(labelWithString: currentPage)
            label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            label.textColor = .labelColor
            label.lineBreakMode = .byTruncatingTail
            label.cell?.usesSingleLineMode = true
            let title = NSTextField(labelWithString: "")
            title.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            title.textColor = .labelColor
            title.lineBreakMode = .byTruncatingTail
            title.cell?.usesSingleLineMode = true
            let progress = MeterBarView()
            let metric = NSStackView(views: [title, progress])
            metric.orientation = .horizontal
            metric.alignment = .centerY
            metric.spacing = 8
            let detail = NSTextField(labelWithString: "")
            detail.font = .monospacedDigitSystemFont(ofSize: 9, weight: .regular)
            detail.textColor = .secondaryLabelColor
            detail.lineBreakMode = .byTruncatingTail
            detail.cell?.usesSingleLineMode = true
            let row = NSStackView(views: [metric, detail])
            row.orientation = .vertical
            row.alignment = .centerY
            row.spacing = 1
            row.isHidden = true
            container.addSubview(label)
            container.addSubview(row)
            label.translatesAutoresizingMaskIntoConstraints = false
            row.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                container.widthAnchor.constraint(equalToConstant: 330),
                container.heightAnchor.constraint(equalToConstant: 24),
                label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                row.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                row.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                row.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                title.widthAnchor.constraint(equalToConstant: 112),
                progress.widthAnchor.constraint(equalToConstant: 198),
                progress.heightAnchor.constraint(equalToConstant: 6),
                detail.widthAnchor.constraint(equalTo: container.widthAnchor)
            ])
            pageLabel = label
            meterRow = row
            meterTitle = title
            meterProgress = progress
            meterDetail = detail
            item.view = container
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
        default:
            return nil
        }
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

@MainActor
private final class MeterBarView: NSView {
    var percent: Double = 0 { didSet { needsDisplay = true } }
    var tint: NSColor = .systemGreen { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 0.5, dy: 1)
        NSColor.tertiaryLabelColor.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2).fill()
        let fillWidth = track.width * CGFloat(min(100, max(0, percent))) / 100
        guard fillWidth > 0 else { return }
        let fill = NSRect(x: track.minX, y: track.minY, width: fillWidth, height: track.height)
        tint.setFill()
        NSBezierPath(roundedRect: fill, xRadius: fill.height / 2, yRadius: fill.height / 2).fill()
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
