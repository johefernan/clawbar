import AppKit

@MainActor
enum ClawBarIcon {
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.lockFocus()
        NSColor.labelColor.setStroke()
        NSColor.labelColor.setFill()

        // Claw silhouette paired with three ascending status bars: the ClawBar mark.
        let claws = NSBezierPath()
        claws.lineWidth = 1.8
        claws.lineCapStyle = .round
        claws.lineJoinStyle = .round
        claws.move(to: NSPoint(x: 7.7, y: 10.3))
        claws.curve(to: NSPoint(x: 3.0, y: 13.7), controlPoint1: NSPoint(x: 5.4, y: 10.2), controlPoint2: NSPoint(x: 4.0, y: 11.2))
        claws.curve(to: NSPoint(x: 4.2, y: 16.0), controlPoint1: NSPoint(x: 2.0, y: 15.3), controlPoint2: NSPoint(x: 3.2, y: 16.6))
        claws.curve(to: NSPoint(x: 7.3, y: 13.4), controlPoint1: NSPoint(x: 5.4, y: 15.6), controlPoint2: NSPoint(x: 6.2, y: 14.2))
        claws.move(to: NSPoint(x: 10.3, y: 10.3))
        claws.curve(to: NSPoint(x: 15.0, y: 13.7), controlPoint1: NSPoint(x: 12.6, y: 10.2), controlPoint2: NSPoint(x: 14.0, y: 11.2))
        claws.curve(to: NSPoint(x: 13.8, y: 16.0), controlPoint1: NSPoint(x: 16.0, y: 15.3), controlPoint2: NSPoint(x: 14.8, y: 16.6))
        claws.curve(to: NSPoint(x: 10.7, y: 13.4), controlPoint1: NSPoint(x: 12.6, y: 15.6), controlPoint2: NSPoint(x: 11.8, y: 14.2))
        claws.stroke()

        NSBezierPath(ovalIn: NSRect(x: 7.0, y: 8.0, width: 4.0, height: 4.0)).fill()
        let bars: [(CGFloat, CGFloat)] = [(5.3, 2.4), (8.0, 3.6), (10.7, 4.8)]
        for (x, height) in bars {
            let bar = NSRect(x: x, y: 2.0, width: 2.0, height: height)
            NSBezierPath(roundedRect: bar, xRadius: 1.0, yRadius: 1.0).fill()
        }

        image.unlockFocus()
        image.isTemplate = true
        return image
    }
}
