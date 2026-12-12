import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let showBrightnessKey = "showTouchBarBrightnessControl"
    private static let showVolumeKey = "showTouchBarVolumeControl"
    private static let showMuteKey = "showTouchBarMuteControl"
    private static let controllersExpandedKey = "touchBarBrightnessVolumeExpanded"

    private var statusItem: NSStatusItem?
    private let touchBar = TouchBarPresenter()
    private let gateway = GatewayClient()
    private var settingsWindow: NSWindow?
    private var touchBarSettingsWindow: NSWindow?
    private var urlField: NSTextField?
    private var tokenField: NSSecureTextField?
    private var brightnessCheckbox: NSButton?
    private var volumeCheckbox: NSButton?
    private var muteCheckbox: NSButton?
    private var refreshing = false
    private var refreshRequested = false
    private var lastUpdated: Date?
    private var gatewayText = "Gateway not configured"
    private var cachedGatewayOrigin: String?
    private var cachedGatewayToken: String?
    private var cachedGatewayError: Error?
    private var remoteDetails: [String] = []
    private var hostOnlyPages: [String] = []
    private var hostMeters: [GatewayMeter] = []
    private var statusTouchBarPages: [String] = []
    private var statusMeters: [GatewayMeter] = []
    private var compactPages = ["Gateway not configured"]
    private var showingStatusDetails = false
    private var showingHostOnly = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            Self.showBrightnessKey: true,
            Self.showVolumeKey: true,
            Self.showMuteKey: true,
            Self.controllersExpandedKey: false
        ])
        setupMenu()
        touchBar.onStatus = { [weak self] in self?.showStatus() }
        touchBar.onHost = { [weak self] in self?.showHostOnly() }
        touchBar.onControllersExpandedChange = { expanded in
            UserDefaults.standard.set(expanded, forKey: Self.controllersExpandedKey)
        }
        touchBar.configureControls(
            showBrightness: UserDefaults.standard.bool(forKey: Self.showBrightnessKey),
            showVolume: UserDefaults.standard.bool(forKey: Self.showVolumeKey),
            showMute: UserDefaults.standard.bool(forKey: Self.showMuteKey),
            controllersExpanded: UserDefaults.standard.bool(forKey: Self.controllersExpandedKey)
        )
        _ = touchBar.install()
        render()
        refreshGateway()
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshGateway() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { touchBar.uninstall() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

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
        let detailsHeader = NSMenuItem(title: "OpenClaw Status", action: nil, keyEquivalent: "")
        detailsHeader.tag = 19
        detailsHeader.isEnabled = false
        menu.addItem(detailsHeader)
        menu.addItem(NSMenuItem(title: "Host Metrics", action: #selector(showHostOnlyMenu), keyEquivalent: "h"))
        menu.addItem(NSMenuItem(title: "Refresh Status", action: #selector(refreshMenu), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(showTouchBarSettings), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Configure Gateway…", action: #selector(showSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit ClawBar", action: #selector(quit), keyEquivalent: "q"))
        for entry in menu.items where entry.action != nil { entry.target = self }
        item.menu = menu
        statusItem = item
    }

    private func render() {
        if showingStatusDetails {
            let pages = statusTouchBarPages.isEmpty ? (remoteDetails.isEmpty ? [gatewayText] : remoteDetails) : statusTouchBarPages
            touchBar.update(pages, meters: statusMeters)
        } else if showingHostOnly {
            touchBar.update(hostOnlyPages.isEmpty ? [gatewayText] : hostOnlyPages, meters: hostMeters)
        } else {
            touchBar.update(compactPages.isEmpty ? [gatewayText] : compactPages)
        }
        if let status = statusItem?.menu?.item(withTag: 10) { status.title = gatewayText }
        if let lastUpdated {
            let time = lastUpdated.formatted(date: .omitted, time: .standard)
            statusItem?.button?.toolTip = "ClawBar · \(gatewayText) · last updated \(time)"
        } else {
            statusItem?.button?.toolTip = "ClawBar · \(gatewayText)"
        }
        if let header = statusItem?.menu?.item(withTag: 19) {
            header.title = showingStatusDetails ? "OpenClaw Status" : "CPU / RAM / Disk"
        }
        if let menu = statusItem?.menu {
            for item in menu.items where item.tag >= 20 { menu.removeItem(item) }
            let lines = showingStatusDetails ? remoteDetails : hostOnlyPages
            for (index, line) in (lines.isEmpty ? [gatewayText] : lines).enumerated() {
                let item = NSMenuItem(title: line, action: nil, keyEquivalent: "")
                item.tag = 20 + index
                item.isEnabled = false
                let meters = showingStatusDetails ? statusMeters : hostMeters
                let meter = meters.first(where: { line.hasPrefix($0.title + ":") || line.hasPrefix($0.title + " ") })
                let iconTitle = meter?.title ?? line
                let accent = MetricVisuals.accentColor(title: iconTitle, percent: meter?.percent)
                item.image = MetricVisuals.symbolImage(for: iconTitle, color: accent, pointSize: 14)

                let title = NSMutableAttributedString(string: line, attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .regular),
                    .foregroundColor: NSColor.labelColor
                ])
                let label = meter?.title ?? line.components(separatedBy: ":").first ?? line
                let labelLength = min(label.utf16.count, line.utf16.count)
                if labelLength > 0 {
                    title.addAttributes([
                        .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold),
                        .foregroundColor: accent
                    ], range: NSRange(location: 0, length: labelLength))
                }
                if let meter, meter.percent != nil, let percentEnd = line.firstIndex(of: "%") {
                    let percentStart = line[..<percentEnd].lastIndex(where: { !$0.isNumber && $0 != "." }).map { line.index(after: $0) } ?? line.startIndex
                    let percentAfter = line.index(after: percentEnd)
                    title.addAttribute(.foregroundColor, value: accent, range: NSRange(percentStart..<percentAfter, in: line))
                }
                if meter != nil, let start = line.firstIndex(where: { $0 == "▰" || $0 == "▱" }) {
                    let end = line[start...].firstIndex(where: { $0 != "▰" && $0 != "▱" }) ?? line.endIndex
                    title.addAttribute(.foregroundColor, value: accent, range: NSRange(start..<end, in: line))
                }
                item.attributedTitle = title
                menu.insertItem(item, at: 3 + index)
            }
        }
    }

    @objc private func refreshMenu() { showStatus() }

    @objc private func showHostOnlyMenu() { showHostOnly() }

    @objc private func showTouchBarSettings() {
        if let touchBarSettingsWindow {
            touchBarSettingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 190),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "Settings"

        let heading = NSTextField(labelWithString: "Touch Bar controls")
        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let brightness = NSButton(checkboxWithTitle: "Brightness", target: self, action: #selector(touchBarControlsChanged))
        let volume = NSButton(checkboxWithTitle: "Volume", target: self, action: #selector(touchBarControlsChanged))
        let mute = NSButton(checkboxWithTitle: "Mute", target: self, action: #selector(touchBarControlsChanged))
        brightness.state = UserDefaults.standard.bool(forKey: Self.showBrightnessKey) ? .on : .off
        volume.state = UserDefaults.standard.bool(forKey: Self.showVolumeKey) ? .on : .off
        mute.state = UserDefaults.standard.bool(forKey: Self.showMuteKey) ? .on : .off
        let note = NSTextField(wrappingLabelWithString: "Changes apply immediately. Brightness is available for supported built-in displays; volume and mute depend on the selected audio output.")
        note.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [heading, brightness, volume, mute, note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -16)
        ])
        window.contentView = content
        brightnessCheckbox = brightness
        volumeCheckbox = volume
        muteCheckbox = mute
        touchBarSettingsWindow = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func touchBarControlsChanged() {
        let showBrightness = brightnessCheckbox?.state == .on
        let showVolume = volumeCheckbox?.state == .on
        let showMute = muteCheckbox?.state == .on
        UserDefaults.standard.set(showBrightness, forKey: Self.showBrightnessKey)
        UserDefaults.standard.set(showVolume, forKey: Self.showVolumeKey)
        UserDefaults.standard.set(showMute, forKey: Self.showMuteKey)
        touchBar.configureControls(
            showBrightness: showBrightness,
            showVolume: showVolume,
            showMute: showMute,
            controllersExpanded: UserDefaults.standard.bool(forKey: Self.controllersExpandedKey)
        )
    }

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

    private func sharedToken(for url: URL) throws -> String? {
        let origin = Self.gatewayOrigin(url)
        // Cache a missing result too: do not re-prompt Keychain every timer tick.
        if cachedGatewayOrigin == origin {
            if let cachedGatewayError { throw cachedGatewayError }
            return cachedGatewayToken
        }
        cachedGatewayOrigin = origin
        cachedGatewayToken = nil
        cachedGatewayError = nil
        do {
            let token = try KeychainStore.loadToken(for: url)
            cachedGatewayToken = token
            return token
        } catch {
            cachedGatewayError = error
            throw error
        }
    }

    private func rememberSharedToken(_ token: String, for url: URL) {
        cachedGatewayOrigin = Self.gatewayOrigin(url)
        cachedGatewayToken = token
        cachedGatewayError = nil
    }

    private static func gatewayOrigin(_ url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        let host = url.host?.lowercased() ?? ""
        let port = url.port ?? (scheme == "wss" ? 443 : 80)
        return "\(scheme)://\(host):\(port)"
    }

    private func refreshGateway() {
        guard !refreshing else { refreshRequested = true; return }
        guard let rawURL = UserDefaults.standard.string(forKey: "gatewayURL"),
              let url = URL(string: rawURL) else {
            gatewayText = "Gateway not configured"
            remoteDetails = []
            hostOnlyPages = []
            hostMeters = []
            statusTouchBarPages = []
            statusMeters = []
            compactPages = [gatewayText]
            render()
            return
        }
        let token: String
        do {
            guard let stored = try sharedToken(for: url), !stored.isEmpty else {
                clearSnapshot()
                gatewayText = "Gateway token missing · open Settings"
                render()
                return
            }
            token = stored
        } catch {
            clearSnapshot()
            gatewayText = "\(error.localizedDescription) · open Settings to retry"
            render()
            return
        }
        refreshing = true
        gatewayText = "Gateway connecting…"
        compactPages = [gatewayText]
        remoteDetails = []
        render()
        Task {
            defer {
                refreshing = false
                if refreshRequested {
                    refreshRequested = false
                    refreshGateway()
                }
            }
            do {
                let snapshot = try await gateway.fetchSnapshot(url: url, token: token)
                // Settings may have changed while this request was suspended.
                guard !refreshRequested else { return }
                lastUpdated = snapshot.updatedAt
                gatewayText = snapshot.shortStatus
                remoteDetails = snapshot.detailLines
                hostOnlyPages = snapshot.hostOnlyPages
                hostMeters = snapshot.hostMeters
                statusTouchBarPages = snapshot.statusTouchBarPages
                statusMeters = snapshot.statusMeters
                compactPages = snapshot.touchBarPages
            } catch {
                guard !refreshRequested else { return }
                gatewayText = "Gateway offline · \(error.localizedDescription)"
                remoteDetails = []
                hostOnlyPages = []
                hostMeters = []
                statusTouchBarPages = []
                statusMeters = []
                compactPages = [gatewayText]
            }
            render()
        }
    }

    private func clearSnapshot() {
        remoteDetails = []
        hostOnlyPages = []
        hostMeters = []
        statusTouchBarPages = []
        statusMeters = []
        compactPages = []
    }

    @objc private func showSettings() {
        // An explicit settings visit allows retrying a denied/missing Keychain item.
        if cachedGatewayToken == nil || cachedGatewayError != nil {
            cachedGatewayOrigin = nil
            cachedGatewayError = nil
        }
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 205), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        // Swift owns this window. NSWindow must not self-release on the red close button.
        window.isReleasedWhenClosed = false
        window.title = "ClawBar Gateway"
        let url = NSTextField(string: UserDefaults.standard.string(forKey: "gatewayURL") ?? "wss://gateway.example.com")
        url.placeholderString = "wss://your-gateway.example.com"
        let token = NSSecureTextField()
        token.placeholderString = "Shared Gateway token (stored per Gateway in Keychain)"
        let hint = NSTextField(wrappingLabelWithString: "Use wss:// remotely; ws:// is allowed only on localhost. First connection may require approving this Mac with openclaw devices approve <requestId> on the Gateway machine. Credentials stay in macOS Keychain.")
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

    private static func makeMenuBarIcon() -> NSImage { ClawBarIcon.image() }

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
              scheme == "wss" || (scheme == "ws" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host?.lowercased() ?? "")),
              url.user == nil, url.password == nil else {
            gatewayText = "Invalid Gateway URL"
            render()
            return
        }
        if let token = tokenField?.stringValue, !token.isEmpty {
            do {
                try KeychainStore.saveToken(token, for: url)
                rememberSharedToken(token, for: url)
            } catch { gatewayText = "Could not save Gateway token to Keychain"; render(); return }
        }
        // Commit the endpoint only after any supplied credential was saved successfully.
        UserDefaults.standard.set(raw, forKey: "gatewayURL")
        tokenField?.stringValue = ""
        settingsWindow?.orderOut(nil)
        clearSnapshot()
        lastUpdated = nil
        refreshGateway()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    application.delegate = delegate
    // NSApplication.delegate is weak; retain our delegate for the entire event loop.
    withExtendedLifetime(delegate) { application.run() }
}
