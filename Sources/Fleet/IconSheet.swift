import AppKit
import CoreGraphics
import FleetKit
import Foundation

/// `fleet --icons out.png` renders every glyph to a contact sheet.
///
/// Vector path parsing is the kind of thing that compiles, runs, produces a
/// non-empty path, and still draws something subtly wrong — a mirrored arc, an
/// inverted sweep, a fill rule that swallows a subpath. Looking at the pixels is
/// the only real check.
enum IconSheet {
    static func render(to path: String) {
        let glyphs = Glyph.allCases
        // The sizes actually used, plus a large reference. Rendered at 2x, the
        // way a Retina display will draw them.
        let sizes: [CGFloat] = [11, 15, 24, 48]
        let scale: CGFloat = 2
        let cell: CGFloat = 80
        let width = Int(cell * CGFloat(glyphs.count) * scale)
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
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.setLineCap(.round)
        context.setLineJoin(.round)

        for (row, size) in sizes.enumerated() {
            for (column, glyph) in glyphs.enumerated() {
                context.saveGState()
                context.translateBy(
                    x: CGFloat(column) * cell + (cell - size) / 2,
                    y: CGFloat(row) * cell + (cell - size) / 2
                )
                context.addPath(glyph.cgPath(fittingSize: size))
                switch glyph.renderMode {
                case .stroke(let nominal):
                    // Mirror the menu bar's heavier weight at small sizes.
                    let weight = size <= 15 ? 2.25 : nominal
                    context.setLineWidth(weight * size / Glyph.viewBox)
                    context.strokePath()
                case .fill:
                    context.fillPath()
                }
                context.restoreGState()
            }
        }

        guard let image = context.makeImage() else { return }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
        print("rows: \(sizes.map { "\(Int($0))px" }.joined(separator: ", "))")
        print("columns: \(glyphs.map(\.rawValue).joined(separator: ", "))")
    }
}
