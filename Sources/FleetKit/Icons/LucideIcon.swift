import CoreGraphics
import Foundation

/// The Lucide icons this app uses, transcribed verbatim from lucide-static
/// v1.39.0 (ISC licensed — see docs/THIRD-PARTY.md).
///
/// Geometry is kept in Lucide's own 24×24 viewBox with a nominal 2-unit stroke;
/// callers scale both at draw time. Adding an icon means pasting the elements
/// from its `.svg` — no conversion step, no asset catalog.
public enum LucideIcon: String, CaseIterable, Sendable {
    case circleAlert
    case triangleAlert
    case loaderCircle
    case circle
    case circleDashed
    case circleDot

    /// Lucide's design grid. Everything is expressed in these units.
    public static let viewBox: CGFloat = 24
    /// Lucide's nominal stroke width, in viewBox units.
    public static let nominalStrokeWidth: CGFloat = 2

    public enum Element: Sendable {
        case path(String)
        case circle(x: CGFloat, y: CGFloat, r: CGFloat)
        case line(x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat)
    }

    public var elements: [Element] {
        switch self {
        case .circleAlert:
            [
                .circle(x: 12, y: 12, r: 10),
                .line(x1: 12, y1: 8, x2: 12, y2: 12),
                // Zero-length segment: with a round cap this renders as the dot
                // of the exclamation mark. That is Lucide's own trick, kept.
                .line(x1: 12, y1: 16, x2: 12.01, y2: 16),
            ]
        case .triangleAlert:
            [
                .path("m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3"),
                .path("M12 9v4"),
                .path("M12 17h.01"),
            ]
        case .loaderCircle:
            [.path("M21 12a9 9 0 1 1-6.219-8.56")]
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
        case .circleDot:
            [
                .circle(x: 12, y: 12, r: 1),
                .circle(x: 12, y: 12, r: 10),
            ]
        }
    }

    /// The whole icon as one path, in 24×24 viewBox space.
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
            }
        }
        return combined
    }

    /// Scaled to fit `size`, ready to stroke.
    public func cgPath(fittingSize size: CGFloat) -> CGPath {
        let scale = size / Self.viewBox
        var transform = CGAffineTransform(scaleX: scale, y: scale)
        return cgPath().copy(using: &transform) ?? cgPath()
    }
}
