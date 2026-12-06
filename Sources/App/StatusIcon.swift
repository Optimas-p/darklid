import AppKit

/// Menu bar glyph "Second screen": an external monitor with a closed laptop in front of it.
/// Drawn in code on an 18 x 18 pt canvas (top-left origin), so it stays sharp at every scale.
/// - Off: empty monitor frame, template image (macOS tints it for light and dark menu bars).
/// - On: the monitor screen is filled red.
/// - Unknown: three yellow dots on the screen.
/// On and Unknown are not templates (they carry colour); their outline uses `labelColor`,
/// which the drawing handler resolves for the menu bar's current appearance.
enum StatusIcon {
    static let size = NSSize(width: 18, height: 18)

    static func image(for state: SleepState, accessibilityDescription: String) -> NSImage {
        let image = NSImage(size: size, flipped: true) { _ in
            let outline: NSColor = (state == .off) ? .black : .labelColor
            drawBase(outline)
            switch state {
            case .off:
                break
            case .on:
                NSColor.systemRed.setFill()
                NSBezierPath(roundedRect: NSRect(x: 4, y: 4, width: 10, height: 5.5), xRadius: 0.75, yRadius: 0.75).fill()
            case .unknown:
                NSColor.systemYellow.setFill()
                for x in [5.75, 9.0, 12.25] {
                    NSBezierPath(ovalIn: NSRect(x: x - 1.3, y: 6.75 - 1.3, width: 2.6, height: 2.6)).fill()
                }
            }
            return true
        }
        image.isTemplate = (state == .off)
        image.accessibilityDescription = accessibilityDescription
        return image
    }

    /// Monitor frame (1.5 pt stroke) and the closed laptop slab below it.
    private static func drawBase(_ color: NSColor) {
        color.setStroke()
        color.setFill()
        let frame = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 1.75, width: 14.5, height: 10), xRadius: 2, yRadius: 2)
        frame.lineWidth = 1.5
        frame.stroke()
        NSBezierPath(roundedRect: NSRect(x: 4, y: 14.25, width: 10, height: 2.25), xRadius: 1.125, yRadius: 1.125).fill()
    }
}
