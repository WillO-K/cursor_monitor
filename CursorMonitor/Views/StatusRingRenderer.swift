import AppKit
import SwiftUI

enum StatusRingRenderer {
    private static let canvasSize: CGFloat = 22
    private static let ringDiameter: CGFloat = 18
    private static let lineWidth: CGFloat = 3.5
    private static let centerFont = NSFont.systemFont(ofSize: 9, weight: .medium)

    private static let turquoise = NSColor(red: 0.49, green: 0.90, blue: 0.82, alpha: 1)
    private static let amber = NSColor(red: 1.0, green: 0.78, blue: 0.2, alpha: 1)

    static func image(for meter: UsageMeter, isLoading: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: canvasSize, height: canvasSize), flipped: false) { _ in
            drawRing(for: meter, isLoading: isLoading)
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func drawRing(for meter: UsageMeter, isLoading: Bool) {
        let padding = (canvasSize - ringDiameter) / 2
        let ringRect = NSRect(x: padding, y: padding, width: ringDiameter, height: ringDiameter)
        let center = NSPoint(x: ringRect.midX, y: ringRect.midY)
        let radius = (ringDiameter - lineWidth) / 2

        let trackPath = NSBezierPath(ovalIn: ringRect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2))
        trackPath.lineWidth = lineWidth
        NSColor.labelColor.withAlphaComponent(0.18).setStroke()
        trackPath.stroke()

        let progress = ringProgress(for: meter)
        if progress > 0 {
            let startAngle: CGFloat = 90
            let endAngle = startAngle - (360 * progress)
            let progressPath = NSBezierPath()
            progressPath.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: startAngle,
                endAngle: endAngle,
                clockwise: true
            )
            progressPath.lineWidth = lineWidth
            progressPath.lineCapStyle = .round
            ringColor(for: meter).withAlphaComponent(isLoading ? 0.75 : 1).setStroke()
            progressPath.stroke()
        }

        let label = meter.pool.ringCenterLabel as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: centerFont,
            .foregroundColor: NSColor.labelColor
        ]
        let labelSize = label.size(withAttributes: attributes)
        let labelRect = NSRect(
            x: center.x - labelSize.width / 2,
            y: center.y - labelSize.height / 2,
            width: labelSize.width,
            height: labelSize.height
        )
        label.draw(in: labelRect, withAttributes: attributes)
    }

    private static func ringProgress(for meter: UsageMeter) -> CGFloat {
        switch meter.displayMode {
        case .percent:
            return CGFloat(min(max(meter.progress, 0), 1))
        case .currency:
            if let limitCents = meter.limitCents, limitCents > 0 {
                return CGFloat(min(max(meter.progress, 0), 1))
            }
            return meter.usedCents > 0 ? 1 : 0
        case .unavailable:
            return 0
        }
    }

    private static func ringColor(for meter: UsageMeter) -> NSColor {
        switch meter.displayMode {
        case .percent:
            let percent = meter.progress * 100
            if percent >= 95 { return .systemRed }
            if percent >= 80 { return amber }
            return turquoise
        case .currency, .unavailable:
            return turquoise
        }
    }
}

struct StatusRingLabel: View {
    let meter: UsageMeter
    let isLoading: Bool

    var body: some View {
        Image(nsImage: StatusRingRenderer.image(for: meter, isLoading: isLoading))
            .renderingMode(.original)
            .help(meter.menuBarTooltip)
    }
}
