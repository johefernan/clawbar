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

    // Shared by rendering and geometry regression checks. Regions never overlap.
    var layoutRegions: (counter: NSRect, title: NSRect, track: NSRect) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let counterWidth = max(34, (counterText as NSString).size(withAttributes: [.font: font]).width + 2)
        let counter = NSRect(x: bounds.minX, y: bounds.midY - 7, width: counterWidth, height: 14)
        let title = NSRect(x: counter.maxX + 8, y: counter.minY, width: 112, height: 14)
        let track = NSRect(x: title.maxX + 8, y: bounds.midY - 3, width: max(0, bounds.maxX - title.maxX - 8), height: 6)
        return (counter, title, track)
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
        // Clear the entire surface on each redraw, including when switching meter/text pages.
        NSColor.black.setFill()
        bounds.fill()
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: style
        ]
        let regions = layoutRegions
        (counterText as NSString).draw(in: regions.counter, withAttributes: attributes)
        guard let meter, let percent = displayPercent else {
            let rect = NSRect(x: regions.title.minX, y: regions.title.minY, width: max(0, bounds.maxX - regions.title.minX), height: 14)
            (text as NSString).draw(in: rect, withAttributes: attributes)
            return
        }
        let title = "\(meter.title) \(Int(percent.rounded()))%"
        (title as NSString).draw(in: regions.title, withAttributes: attributes)
        NSColor(white: 0.22, alpha: 1).setFill()
        NSBezierPath(roundedRect: regions.track, xRadius: 3, yRadius: 3).fill()
        let fillWidth = regions.track.width * CGFloat(percent) / 100
        guard fillWidth > 0 else { return }
        let fill = NSRect(x: regions.track.minX, y: regions.track.minY, width: fillWidth, height: regions.track.height)
        Self.meterColor(title: meter.title, percent: percent).setFill()
        NSBezierPath(roundedRect: fill, xRadius: min(3, fillWidth / 2), yRadius: 3).fill()
    }

    static func meterColor(title: String, percent: Double) -> NSColor {
        if title == "Cache" { return percent >= 80 ? .systemGreen : .systemOrange }
        if percent >= 85 { return .systemRed }
        if percent >= 70 { return .systemOrange }
        return title == "Context" ? .systemBlue : .systemGreen
    }
}
