import AppKit
import FleetKit
import SwiftUI

/// The menu bar item itself: how many agents are running, with an orange dot
/// when one of them needs you.
///
/// Drawn as a single image because it has to be: a `MenuBarExtra` label keeps
/// only plain text and images, and silently drops any shape. Nothing animates
/// up here either. A menu bar item that redraws forever is a battery cost with
/// no reader.
struct MenuBarLabel: View {
    let summary: FleetSummary

    var body: some View {
        Image(nsImage: Self.image(for: summary))
            .accessibilityLabel(summary.accessibilityLabel)
    }

    static func image(for summary: FleetSummary) -> NSImage {
        let number = summary.badgeCount.map { "\($0)" as NSString }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let numberSize = number?.size(withAttributes: [.font: font]) ?? .zero
        let icon: CGFloat = 16
        let gap: CGFloat = number == nil ? 0 : 4
        let size = NSSize(width: icon + gap + ceil(numberSize.width), height: 18)
        let status = summary.status

        // Drawn on demand rather than once, so `labelColor` follows the menu
        // bar as it turns light or dark with the wallpaper.
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let ink: NSColor = switch status {
            case .unavailable: .systemRed
            case .loading, .empty: .secondaryLabelColor
            case .needsYou, .working, .settled: .labelColor
            }
            context.saveGState()
            context.translateBy(x: 0, y: (size.height - icon) / 2)
            context.addPath(status.glyph.cgPath(fittingSize: icon))
            context.setStrokeColor(ink.cgColor)
            context.setLineWidth(2.2 * icon / Glyph.viewBox)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
            context.restoreGState()

            if status == .needsYou {
                let dot = CGRect(x: icon - 6, y: 0.5, width: 7, height: 7)
                // A clear ring keeps the dot apart from the icon behind it.
                context.setBlendMode(.clear)
                context.fillEllipse(in: dot.insetBy(dx: -1.5, dy: -1.5))
                context.setBlendMode(.normal)
                context.setFillColor(NSColor.systemOrange.cgColor)
                context.fillEllipse(in: dot)
            }
            number?.draw(
                at: NSPoint(x: icon + gap, y: (size.height - numberSize.height) / 2),
                withAttributes: [.font: font, .foregroundColor: ink]
            )
            return true
        }
        image.isTemplate = false
        return image
    }
}
