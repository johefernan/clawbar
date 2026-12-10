import AppKit

/// A single drawing surface: no stacked/hidden text views competing for 24pt of height.
@MainActor
final class TouchBarPageView: NSView {
    private var text = "ClawBar · starting"
    private var meter: GatewayMeter?
    private(set) var counterText = "1/1"

    override var isOpaque: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 330, height: 24) }

    var displayPercent: Double? {
        guard let percent = meter?.percent, percent.isFinite else { return nil }
        return min(100, max(0, percent))
    }

    // Keep the counter, symbol, label, and progress track in distinct hit-free regions.
    var layoutRegions: (counter: NSRect, symbol: NSRect, title: NSRect, track: NSRect) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        let counterWidth = max(34, (counterText as NSString).size(withAttributes: [.font: font]).width + 2)
        let counter = NSRect(x: bounds.minX, y: bounds.midY - 7, width: counterWidth, height: 14)
        let symbol = NSRect(x: counter.maxX + 7, y: bounds.midY - 6, width: 12, height: 12)
        let title = NSRect(x: symbol.maxX + 6, y: counter.minY, width: 104, height: 14)
        let track = NSRect(x: title.maxX + 7, y: bounds.midY - 3, width: max(0, bounds.maxX - title.maxX - 7), height: 6)
        return (counter, symbol, title, track)
    }

    func update(text: String, pageIndex: Int, pageCount: Int, meter: GatewayMeter?) {
        self.text = text
        self.meter = meter
        counterText = "\(pageIndex + 1)/\(max(1, pageCount))"
        toolTip = meter?.detail ?? text
        setAccessibilityElement(true)
        setAccessibilityLabel("\(counterText) \(meter?.detail ?? text)")
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Clear the entire surface on each redraw, including when switching metric/text pages.
        NSColor.black.setFill()
        bounds.fill()
        let regions = layoutRegions
        let counterAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor(white: 0.72, alpha: 1)
        ]
        (counterText as NSString).draw(in: regions.counter, withAttributes: counterAttributes)

        let titleText = meter?.title ?? text
        let accent = MetricVisuals.accentColor(title: titleText, percent: displayPercent)
        if let icon = MetricVisuals.symbolImage(for: titleText, color: accent, pointSize: 12) {
            icon.draw(in: regions.symbol)
        }

        guard let meter, let percent = displayPercent else {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor(white: 0.9, alpha: 1),
                .paragraphStyle: style
            ]
            let textRect = NSRect(x: regions.title.minX, y: regions.title.minY, width: max(0, bounds.maxX - regions.title.minX), height: regions.title.height)
            (text as NSString).draw(in: textRect, withAttributes: attributes)
            return
        }

        let title = NSMutableAttributedString(string: "\(meter.title) ", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(white: 0.88, alpha: 1)
        ])
        title.append(NSAttributedString(string: "\(Int(percent.rounded()))%", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: accent
        ]))
        title.draw(in: regions.title)

        NSColor(white: 0.22, alpha: 1).setFill()
        NSBezierPath(roundedRect: regions.track, xRadius: 3, yRadius: 3).fill()
        let fillWidth = regions.track.width * CGFloat(percent) / 100
        guard fillWidth > 0 else { return }
        let fill = NSRect(x: regions.track.minX, y: regions.track.minY, width: fillWidth, height: regions.track.height)
        accent.setFill()
        NSBezierPath(roundedRect: fill, xRadius: min(3, fillWidth / 2), yRadius: 3).fill()
    }

    static func meterColor(title: String, percent: Double) -> NSColor {
        MetricVisuals.accentColor(title: title, percent: percent)
    }
}
