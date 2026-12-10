import AppKit
import Darwin
import ObjectiveC.runtime

@MainActor
final class TouchBarPresenter: NSObject, NSTouchBarDelegate {
    private static let trayID = "com.johefernan.clawbar.tray"
    private static let textID = NSTouchBarItem.Identifier("com.johefernan.clawbar.info")
    private static let previousID = NSTouchBarItem.Identifier("com.johefernan.clawbar.previous")
    private static let nextID = NSTouchBarItem.Identifier("com.johefernan.clawbar.next")
    private static let statusID = NSTouchBarItem.Identifier("com.johefernan.clawbar.status")

    private var pages = ["ClawBar · starting"]
    private var pageIndex = 0
    private var bar: NSTouchBar?
    private var trayItem: NSCustomTouchBarItem?
    private weak var pageLabel: NSTextField?
    var onStatus: (() -> Void)?

    func install() -> Bool {
        guard PrivateTouchBar.available else { return false }
        let item = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier(Self.trayID))
        item.view = NSButton(title: "ClawBar", target: self, action: #selector(showStatus))
        trayItem = item
        PrivateTouchBar.addTrayItem(item)
        let next = NSTouchBar()
        next.delegate = self
        next.defaultItemIdentifiers = [Self.textID, Self.previousID, Self.nextID, Self.statusID]
        bar = next
        PrivateTouchBar.setControlStripPresence(Self.trayID, true)
        PrivateTouchBar.present(next, placement: 1, trayID: Self.trayID)
        return true
    }

    func update(_ newPages: [String]) {
        pages = newPages.isEmpty ? ["Gateway status unavailable"] : newPages
        pageIndex = min(pageIndex, pages.count - 1)
        pageLabel?.stringValue = currentPage
    }

    func uninstall() {
        if let bar { PrivateTouchBar.dismiss(bar) }
        if let trayItem { PrivateTouchBar.removeTrayItem(trayItem) }
        PrivateTouchBar.setControlStripPresence(Self.trayID, false)
        bar = nil
        trayItem = nil
        pageLabel = nil
    }

    private var currentPage: String {
        guard pages.indices.contains(pageIndex) else { return "ClawBar" }
        return "\(pageIndex + 1)/\(pages.count)  \(pages[pageIndex])"
    }

    @objc private func previousPage() {
        guard pageIndex > 0 else { return }
        pageIndex -= 1
        pageLabel?.stringValue = currentPage
    }

    @objc private func nextPage() {
        guard pageIndex + 1 < pages.count else { return }
        pageIndex += 1
        pageLabel?.stringValue = currentPage
    }

    @objc private func showStatus() {
        pageIndex = 0
        pageLabel?.stringValue = currentPage
        onStatus?()
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case Self.textID:
            let item = NSCustomTouchBarItem(identifier: identifier)
            let label = NSTextField(labelWithString: currentPage)
            label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            label.textColor = .labelColor
            label.lineBreakMode = .byTruncatingTail
            label.cell?.usesSingleLineMode = true
            label.widthAnchor.constraint(equalToConstant: 330).isActive = true
            pageLabel = label
            item.view = label
            return item
        case Self.previousID:
            return button(identifier: identifier, title: "▲", action: #selector(previousPage))
        case Self.nextID:
            return button(identifier: identifier, title: "▼", action: #selector(nextPage))
        case Self.statusID:
            return button(identifier: identifier, title: "Status", action: #selector(showStatus))
        default:
            return nil
        }
    }

    private func button(identifier: NSTouchBarItem.Identifier, title: String, action: Selector) -> NSTouchBarItem {
        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = NSButton(title: title, target: self, action: action)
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
