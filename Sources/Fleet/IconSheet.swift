import AppKit
import CoreGraphics
import FleetKit
import Foundation

/// `fleet --icons out.png` renders every icon to a contact sheet.
///
/// Vector path parsing is the kind of thing that compiles, runs, produces a
/// non-empty path, and still draws something subtly wrong — a mirrored arc, an
/// inverted sweep. Looking at the pixels is the only real check.
enum IconSheet {
    static func render(to path: String) {
        let icons = LucideIcon.allCases
        // The sizes actually used, plus a large reference. Rendered at 2x, the
        // way a Retina display will draw them.
        let sizes: [CGFloat] = [13, 15, 24, 48]
        let scale: CGFloat = 2
        let cell: CGFloat = 88
        let width = Int(cell * CGFloat(icons.count) * scale)
        let height = Int(cell * CGFloat(sizes.count) * scale)

        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // Bitmap contexts are y-up; SVG and SwiftUI are y-down. Flip once so
        // what this sheet shows is what the app will draw.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.scaleBy(x: scale, y: scale)

        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setLineCap(.round)
        context.setLineJoin(.round)

        for (row, icon) in sizes.enumerated() {
            // The menu bar uses a slightly heavier stroke; mirror that here.
            let strokeWidth = icon <= 15 ? 2.25 : LucideIcon.nominalStrokeWidth
            context.setLineWidth(strokeWidth * icon / LucideIcon.viewBox)
            for (column, lucide) in icons.enumerated() {
                context.saveGState()
                context.translateBy(
                    x: CGFloat(column) * cell + (cell - icon) / 2,
                    y: CGFloat(row) * cell + (cell - icon) / 2
                )
                context.addPath(lucide.cgPath(fittingSize: icon))
                context.strokePath()
                context.restoreGState()
            }
        }

        guard let image = context.makeImage() else { return }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        print("wrote \(path) — rows: \(sizes.map { "\(Int($0))px" }.joined(separator: ", "))")
        print("columns: \(icons.map(\.rawValue).joined(separator: ", "))")
    }
}
