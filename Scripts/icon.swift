// Draws the app icon, the stack logo from site/public/favicon.svg, at every size
// macOS asks for. bundle.sh runs it and turns the folder into AppIcon.icns.
//
//   swift Scripts/icon.swift out.iconset
import AppKit
import SwiftUI

guard CommandLine.arguments.count == 2 else {
    print("usage: swift Scripts/icon.swift <out.iconset>")
    exit(64)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])

/// The logo's rectangles, in the favicon's 32-unit square, y down.
let bars: [(rect: CGRect, radius: CGFloat)] = [
    (CGRect(x: 10, y: 6, width: 12, height: 2), 1),
    (CGRect(x: 8, y: 10, width: 16, height: 2), 1),
    (CGRect(x: 6, y: 14, width: 20, height: 12), 3.6),
]

func png(pixels: Int) -> Data? {
    guard let context = CGContext(
        data: nil, width: pixels, height: pixels,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    // Drawn on Apple's 1024 grid: an 824 tile, with room around it for its shadow.
    let scale = CGFloat(pixels) / 1024
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: scale, y: -scale)

    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    context.saveGState()
    // Shadows ignore the transform, so this one is in pixels, y up.
    context.setShadow(
        offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale,
        color: CGColor(gray: 0, alpha: 0.3)
    )
    context.setFillColor(CGColor(srgbRed: 28 / 255, green: 28 / 255, blue: 30 / 255, alpha: 1))
    context.addPath(RoundedRectangle(cornerRadius: 185.4, style: .continuous).path(in: tile).cgPath)
    context.fillPath()
    context.restoreGState()

    context.translateBy(x: tile.minX, y: tile.minY)
    context.scaleBy(x: tile.width / 32, y: tile.height / 32)
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    for bar in bars {
        context.addPath(CGPath(
            roundedRect: bar.rect, cornerWidth: bar.radius, cornerHeight: bar.radius, transform: nil
        ))
    }
    context.fillPath()

    return context.makeImage().flatMap {
        NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
    }
}

try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        guard let data = png(pixels: points * scale) else {
            print("could not draw the icon at \(points * scale)px")
            exit(1)
        }
        let suffix = scale == 2 ? "@2x" : ""
        try data.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
    }
}
