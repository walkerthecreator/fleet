import CoreGraphics
import Foundation

/// The vector icons this app draws.
///
/// Geometry is kept in the source set's own 24×24 viewBox; callers scale at draw
/// time. Adding an icon means pasting the elements out of its `.svg` — no font,
/// no asset catalog, no conversion step. Because `SVGPath` parses arbitrary path
/// data, icons from different sets mix freely: Lucide is stroke-based, Remix is
/// fill-based, and both render from the same pipeline.
public enum Glyph: String, CaseIterable, Sendable {
    case circleAlert
    case circleCheck
    case triangleAlert
    case circle
    case circleDashed
    case clock
    case chevronRight
    case square
    case squareCheck
    case settings
    case terminal
    /// Not from a set: a stack of cards, for "agents" in the menu bar.
    case stack
    /// Remix Icon's `loader-3` — two opposing crescents, filled.
    case loader3

    public static let viewBox: CGFloat = 24

    public enum Source: String, Sendable {
        case lucide
        case remix
    }

    public enum RenderMode: Sendable, Equatable {
        /// Stroke width in viewBox units. Lucide's nominal weight is 2.
        case stroke(width: CGFloat)
        case fill
    }

    public enum Element: Sendable {
        case path(String)
        case circle(x: CGFloat, y: CGFloat, r: CGFloat)
        case line(x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat)
        case roundedRect(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, r: CGFloat)
    }

    public var source: Source {
        switch self {
        case .loader3: .remix
        default: .lucide
        }
    }

    public var renderMode: RenderMode {
        switch self {
        // Remix draws solid shapes; stroking its outline would double the edges.
        case .loader3: .fill
        default: .stroke(width: 2)
        }
    }

    public var elements: [Element] {
        switch self {
        case .circleAlert:
            [
                .circle(x: 12, y: 12, r: 10),
                .line(x1: 12, y1: 8, x2: 12, y2: 12),
                // Zero-length segment: with a round cap this is the dot of the
                // exclamation mark. Lucide's own trick, kept.
                .line(x1: 12, y1: 16, x2: 12.01, y2: 16),
            ]
        case .circleCheck:
            [
                .circle(x: 12, y: 12, r: 10),
                .path("m16 9-5.5 5.5L8 12"),
            ]
        case .triangleAlert:
            [
                .path("m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3"),
                .path("M12 9v4"),
                .path("M12 17h.01"),
            ]
        case .circle:
            [.circle(x: 12, y: 12, r: 10)]
        case .circleDashed:
            [
                .path("M10.1 2.182a10 10 0 0 1 3.8 0"),
                .path("M13.9 21.818a10 10 0 0 1-3.8 0"),
                .path("M17.609 3.721a10 10 0 0 1 2.69 2.7"),
                .path("M2.182 13.9a10 10 0 0 1 0-3.8"),
                .path("M20.279 17.609a10 10 0 0 1-2.7 2.69"),
                .path("M21.818 10.1a10 10 0 0 1 0 3.8"),
                .path("M3.721 6.391a10 10 0 0 1 2.7-2.69"),
                .path("M6.391 20.279a10 10 0 0 1-2.69-2.7"),
            ]
        case .clock:
            [
                .circle(x: 12, y: 12, r: 10),
                .path("M12 6v6l4 2"),
            ]
        case .chevronRight:
            [.path("m9 18 6-6-6-6")]
        case .settings:
            [
                .path("M9.671 4.136a2.34 2.34 0 0 1 4.659 0 2.34 2.34 0 0 0 3.319 1.915 2.34 "
                      + "2.34 0 0 1 2.33 4.033 2.34 2.34 0 0 0 0 3.831 2.34 2.34 0 0 1-2.33 "
                      + "4.033 2.34 2.34 0 0 0-3.319 1.915 2.34 2.34 0 0 1-4.659 0 2.34 2.34 0 "
                      + "0 0-3.32-1.915 2.34 2.34 0 0 1-2.33-4.033 2.34 2.34 0 0 0 0-3.831A2.34 "
                      + "2.34 0 0 1 6.35 6.051a2.34 2.34 0 0 0 3.319-1.915"),
                .circle(x: 12, y: 12, r: 3),
            ]
        case .terminal:
            [
                .path("m4 17 6-6-6-6"),
                .line(x1: 12, y1: 19, x2: 20, y2: 19),
            ]
        case .stack:
            [
                .roundedRect(x: 3, y: 10, w: 18, h: 11.5, r: 3.5),
                .line(x1: 5.5, y1: 6.25, x2: 18.5, y2: 6.25),
                .line(x1: 8, y1: 2.5, x2: 16, y2: 2.5),
            ]
        case .square:
            [.roundedRect(x: 3, y: 3, w: 18, h: 18, r: 2)]
        case .squareCheck:
            [
                .roundedRect(x: 3, y: 3, w: 18, h: 18, r: 2),
                .path("m16 9-5.5 5.5L8 12"),
            ]
        case .loader3:
            [.path(
                "M3.05469 13H5.07065C5.55588 16.3923 8.47329 19 11.9998 19C15.5262 19 "
                + "18.4436 16.3923 18.9289 13H20.9448C20.4474 17.5 16.6323 21 11.9998 21C7.36721 "
                + "21 3.55213 17.5 3.05469 13ZM3.05469 11C3.55213 6.50005 7.36721 3 11.9998 3C16.6323 "
                + "3 20.4474 6.50005 20.9448 11H18.9289C18.4436 7.60771 15.5262 5 11.9998 5C8.47329 "
                + "5 5.55588 7.60771 5.07065 11H3.05469Z"
            )]
        }
    }

    /// The whole glyph as one path, in 24×24 viewBox space.
    public func cgPath() -> CGPath {
        let combined = CGMutablePath()
        for element in elements {
            switch element {
            case .path(let data):
                combined.addPath(SVGPath.cgPath(from: data))
            case .circle(let x, let y, let r):
                combined.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            case .line(let x1, let y1, let x2, let y2):
                combined.move(to: CGPoint(x: x1, y: y1))
                combined.addLine(to: CGPoint(x: x2, y: y2))
            case .roundedRect(let x, let y, let w, let h, let r):
                combined.addRoundedRect(
                    in: CGRect(x: x, y: y, width: w, height: h),
                    cornerWidth: r, cornerHeight: r
                )
            }
        }
        return combined
    }

    /// Scaled to fit `size`, ready to stroke or fill.
    public func cgPath(fittingSize size: CGFloat) -> CGPath {
        let scale = size / Self.viewBox
        var transform = CGAffineTransform(scaleX: scale, y: scale)
        return cgPath().copy(using: &transform) ?? cgPath()
    }
}
