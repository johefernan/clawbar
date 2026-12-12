import AppKit

/// Shared native symbols and restrained accent colors for Status and Host metrics.
enum MetricVisuals {
    static func symbolName(for label: String) -> String {
        let value = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("ram") || value.contains("memory") { return "memorychip" }
        if value.contains("disk") || value.contains("drive") { return "internaldrive" }
        if value.hasPrefix("cpu") { return "cpu" }
        if value.contains("context") { return "text.alignleft" }
        if value.contains("cache") { return "arrow.clockwise.circle" }
        if value.contains("uptime") { return "clock" }
        if value.contains("cost") { return "dollarsign.circle" }
        if value.contains("token") { return "number" }
        if value.contains("heartbeat") { return "heart.fill" }
        if value.contains("compact") { return "arrow.triangle.2.circlepath" }
        if value.contains("model") || value.contains("config primary") { return "cpu" }
        if value.contains("openclaw") { return "bolt.horizontal.circle" }
        if value.contains("session") { return "bubble.left.and.bubble.right" }
        return "chart.bar.fill"
    }

    static func accentColor(title: String, percent: Double? = nil) -> NSColor {
        guard let percent, percent.isFinite else {
            switch title.lowercased() {
            case let value where value.contains("context"): return .systemBlue
            case let value where value.contains("cache"): return .systemGreen
            case let value where value.contains("uptime"): return .systemTeal
            case let value where value.contains("cost"): return .systemGreen
            default: return .systemBlue
            }
        }
        if title == "Cache" { return percent >= 80 ? .systemGreen : .systemOrange }
        if percent >= 85 { return .systemRed }
        if percent >= 70 { return .systemOrange }
        return title == "Context" ? .systemBlue : .systemGreen
    }

    /// Menu-only palette: dark ink in Aqua, bright accents in Dark Aqua.
    /// Touch Bar meters retain their original black-background palette.
    static func menuAccentColor(title: String, percent: Double? = nil) -> NSColor {
        let accent = accentColor(title: title, percent: percent)
        let light: NSColor
        if accent == .systemGreen { light = NSColor(srgbRed: 0.0, green: 0.38, blue: 0.12, alpha: 1) }
        else if accent == .systemOrange { light = NSColor(srgbRed: 0.55, green: 0.25, blue: 0.0, alpha: 1) }
        else if accent == .systemRed { light = NSColor(srgbRed: 0.70, green: 0.08, blue: 0.08, alpha: 1) }
        else { light = NSColor(srgbRed: 0.05, green: 0.30, blue: 0.60, alpha: 1) }
        return NSColor(name: nil, dynamicProvider: { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? accent : light
        })
    }

    static func symbolImage(for label: String, color: NSColor, pointSize: CGFloat = 13) -> NSImage? {
        guard let image = NSImage(systemSymbolName: symbolName(for: label), accessibilityDescription: label) else { return nil }
        let size = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        let palette = NSImage.SymbolConfiguration(paletteColors: [color])
        return image.withSymbolConfiguration(size.applying(palette))
    }
}
