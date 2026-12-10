import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let touchBar = TouchBarPresenter()
    private let gateway = GatewayClient()
    private var settingsWindow: NSWindow?
    private var urlField: NSTextField?
    private var tokenField: NSSecureTextField?
    private var refreshing = false
    private var gatewayText = "Gateway not configured"
    private var cachedGatewayOrigin: String?
    private var cachedGatewayToken: String?
    private var remoteDetails: [String] = []
    private var hostOnlyPages: [String] = []
    private var hostMeters: [GatewayMeter] = []
    private var compactPages = ["Gateway not configured"]
    private var showingStatusDetails = false
    private var showingHostOnly = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        touchBar.onStatus = { [weak self] in self?.showStatus() }
        touchBar.onHost = { [weak self] in self?.showHostOnly() }
        _ = touchBar.install()
        render()
        refreshGateway()
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshGateway() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { touchBar.uninstall() }

    private func setupMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = Self.makeMenuBarIcon()
            button.imagePosition = .imageOnly
            button.toolTip = "ClawBar · OpenClaw Gateway"
        }
        let menu = NSMenu()
        let status = NSMenuItem(title: gatewayText, action: nil, keyEquivalent: "")
        status.tag = 10
        menu.addItem(status)
        menu.addItem(.separator())
        let detailsHeader = NSMenuItem(title: "Gateway host and OpenClaw status", action: nil, keyEquivalent: "")
        detailsHeader.tag = 19
        detailsHeader.isEnabled = false
        menu.addItem(detailsHeader)
        menu.addItem(NSMenuItem(title: "Host CPU / RAM / Disk", action: #selector(showHostOnlyMenu), keyEquivalent: "h"))
        menu.addItem(NSMenuItem(title: "Refresh Status", action: #selector(refreshMenu), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: "Configure Gateway…", action: #selector(showSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit ClawBar", action: #selector(quit), keyEquivalent: "q"))
        for entry in menu.items where entry.action != nil { entry.target = self }
        item.menu = menu
        statusItem = item
    }

    private func render() {
        if showingStatusDetails {
            touchBar.update(remoteDetails.isEmpty ? [gatewayText] : remoteDetails)
        } else if showingHostOnly {
            touchBar.update(hostOnlyPages.isEmpty ? ["Host metrics unavailable"] : hostOnlyPages, meters: hostMeters)
        } else {
            touchBar.update(compactPages)
        }
        if let status = statusItem?.menu?.item(withTag: 10) { status.title = gatewayText }
        if let header = statusItem?.menu?.item(withTag: 19) {
            header.title = showingStatusDetails ? "OpenClaw Status" : "Gateway host · CPU / RAM / Disk"
        }
        if let menu = statusItem?.menu {
            for item in menu.items where item.tag >= 20 { menu.removeItem(item) }
            let lines = showingStatusDetails ? remoteDetails : hostOnlyPages
            for (index, line) in (lines.isEmpty ? ["Host metrics or status unavailable"] : lines).enumerated() {
                let item = NSMenuItem(title: line, action: nil, keyEquivalent: "")
                item.tag = 20 + index
                item.isEnabled = false
                menu.insertItem(item, at: 3 + index)
            }
        }
    }

    @objc private func refreshMenu() { showStatus() }

    @objc private func showHostOnlyMenu() { showHostOnly() }

    private func showStatus() {
        showingStatusDetails = true
        showingHostOnly = false
        render()
        refreshGateway()
    }

    private func showHostOnly() {
        showingStatusDetails = false
        showingHostOnly = true
        render()
        refreshGateway()
    }

    private func sharedToken(for url: URL) -> String? {
        let origin = Self.gatewayOrigin(url)
        if cachedGatewayOrigin == origin, let cachedGatewayToken { return cachedGatewayToken }
        let token = KeychainStore.loadToken(for: url)
        cachedGatewayOrigin = origin
        cachedGatewayToken = token
        return token
    }

    private func rememberSharedToken(_ token: String, for url: URL) {
        cachedGatewayOrigin = Self.gatewayOrigin(url)
        cachedGatewayToken = token
    }

    private static func gatewayOrigin(_ url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        let host = url.host?.lowercased() ?? ""
        let port = url.port ?? (scheme == "wss" ? 443 : 80)
        return "\(scheme)://\(host):\(port)"
    }

    private func refreshGateway() {
        guard !refreshing else { return }
        guard let rawURL = UserDefaults.standard.string(forKey: "gatewayURL"),
              let url = URL(string: rawURL),
              let token = sharedToken(for: url), !token.isEmpty else {
            gatewayText = "Gateway not configured"
            remoteDetails = []
            hostOnlyPages = []
            hostMeters = []
            compactPages = [gatewayText]
            render()
            return
        }
        refreshing = true
        gatewayText = "Gateway connecting…"
        compactPages = [gatewayText]
        remoteDetails = []
        render()
        Task {
            defer { refreshing = false }
            do {
                let snapshot = try await gateway.fetchSnapshot(url: url, token: token)
                gatewayText = snapshot.shortStatus
                remoteDetails = snapshot.detailLines
                hostOnlyPages = snapshot.hostOnlyPages
                hostMeters = snapshot.hostMeters
                compactPages = snapshot.touchBarPages
            } catch {
                gatewayText = "Gateway offline · \(error.localizedDescription)"
                remoteDetails = []
                hostOnlyPages = []
                hostMeters = []
                compactPages = [gatewayText]
            }
            render()
        }
    }

    @objc private func showSettings() {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 205), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "ClawBar Gateway"
        let url = NSTextField(string: UserDefaults.standard.string(forKey: "gatewayURL") ?? "wss://gateway.example.com")
        url.placeholderString = "wss://your-gateway.example.com"
        let token = NSSecureTextField()
        token.placeholderString = "Shared Gateway token (stored per Gateway in Keychain)"
        let hint = NSTextField(wrappingLabelWithString: "Use wss:// remotely; ws:// is allowed only on localhost. First connection may require approving this Mac with openclaw devices approve <requestId> on the Gateway host. Credentials stay in macOS Keychain.")
        hint.textColor = .secondaryLabelColor
        let save = NSButton(title: "Save and connect", target: self, action: #selector(saveSettings))

        let stack = NSStackView(views: [Self.row("Gateway URL", url), Self.row("Token", token), hint, save])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 18)
        ])
        window.contentView = content
        urlField = url
        tokenField = token
        settingsWindow = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func makeMenuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.lockFocus()
        NSColor.black.setStroke()
        let left = NSBezierPath()
        left.lineWidth = 1.9
        left.lineCapStyle = .round
        left.lineJoinStyle = .round
        left.move(to: NSPoint(x: 8.0, y: 9.2))
        left.curve(to: NSPoint(x: 3.1, y: 13.2), controlPoint1: NSPoint(x: 5.5, y: 8.8), controlPoint2: NSPoint(x: 4.0, y: 10.2))
        left.curve(to: NSPoint(x: 4.1, y: 16.0), controlPoint1: NSPoint(x: 1.8, y: 14.7), controlPoint2: NSPoint(x: 2.8, y: 16.9))
        left.curve(to: NSPoint(x: 7.5, y: 13.1), controlPoint1: NSPoint(x: 5.4, y: 15.5), controlPoint2: NSPoint(x: 6.4, y: 14.2))
        left.stroke()
        let right = NSBezierPath()
        right.lineWidth = 1.9
        right.lineCapStyle = .round
        right.lineJoinStyle = .round
        right.move(to: NSPoint(x: 10.0, y: 9.2))
        right.curve(to: NSPoint(x: 14.9, y: 13.2), controlPoint1: NSPoint(x: 12.5, y: 8.8), controlPoint2: NSPoint(x: 14.0, y: 10.2))
        right.curve(to: NSPoint(x: 13.9, y: 16.0), controlPoint1: NSPoint(x: 16.2, y: 14.7), controlPoint2: NSPoint(x: 15.2, y: 16.9))
        right.curve(to: NSPoint(x: 10.5, y: 13.1), controlPoint1: NSPoint(x: 12.6, y: 15.5), controlPoint2: NSPoint(x: 11.6, y: 14.2))
        right.stroke()
        let stem = NSBezierPath()
        stem.lineWidth = 1.9
        stem.lineCapStyle = .round
        stem.move(to: NSPoint(x: 9.0, y: 9.6))
        stem.curve(to: NSPoint(x: 9.0, y: 2.7), controlPoint1: NSPoint(x: 7.7, y: 6.8), controlPoint2: NSPoint(x: 7.8, y: 4.1))
        stem.curve(to: NSPoint(x: 11.0, y: 2.0), controlPoint1: NSPoint(x: 9.7, y: 1.1), controlPoint2: NSPoint(x: 10.7, y: 1.2))
        stem.stroke()
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: 7.0, y: 7.2, width: 4.0, height: 4.0)).fill()
        image.unlockFocus()
        image.isTemplate = true
        return image
    }

    private static func row(_ label: String, _ field: NSView) -> NSStackView {
        let title = NSTextField(labelWithString: label)
        title.widthAnchor.constraint(equalToConstant: 90).isActive = true
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 370).isActive = true
        let row = NSStackView(views: [title, field])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    @objc private func saveSettings() {
        guard let raw = urlField?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              url.host != nil,
              scheme == "wss" || (scheme == "ws" && ["localhost", "127.0.0.1", "::1"].contains(url.host?.lowercased() ?? "")),
              url.user == nil, url.password == nil else {
            gatewayText = "Invalid Gateway URL"
            render()
            return
        }
        UserDefaults.standard.set(raw, forKey: "gatewayURL")
        if let token = tokenField?.stringValue, !token.isEmpty {
            do {
                try KeychainStore.saveToken(token, for: url)
                rememberSharedToken(token, for: url)
            } catch { gatewayText = "Could not save Gateway token to Keychain"; render(); return }
        }
        settingsWindow?.close()
        settingsWindow = nil
        urlField = nil
        tokenField = nil
        refreshGateway()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
