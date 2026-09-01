import CoreGraphics
import Foundation

/// Minimal SVG path-data parser — enough for Lucide's generated icons.
///
/// Supports `M L H V C S Q T A Z` in both absolute and relative forms, implicit
/// command repetition, and the compact number packing SVG allows
/// (`m21.73 18-8-14a2 2 0 0 0-3.48 0`). Arcs use the endpoint→centre
/// parameterisation from the SVG spec, drawn via a transformed unit circle so
/// elliptical and rotated arcs work as well as Lucide's circular ones.
///
/// Paths are built in the icon's own 24×24 viewBox space; scaling to the render
/// size happens at draw time.
public enum SVGPath {

    public static func cgPath(from data: String) -> CGPath {
        let path = CGMutablePath()
        var scanner = Scanner(data)

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        // Reflection point for smooth curves (S/T).
        var lastCubicControl: CGPoint?
        var lastQuadControl: CGPoint?
        var command: Character?

        while true {
            if let letter = scanner.nextCommandLetter() {
                command = letter
            } else if scanner.hasMoreNumbers {
                // Implicit repetition: a second coordinate pair after M means L.
                switch command {
                case "M": command = "L"
                case "m": command = "l"
                default: break
                }
            } else {
                break
            }
            guard let command else { break }

            let relative = command.isLowercase
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
            }

            switch Character(command.uppercased()) {
            case "M":
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                current = point(x, y)
                subpathStart = current
                path.move(to: current)
                lastCubicControl = nil; lastQuadControl = nil

            case "L":
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                current = point(x, y)
                path.addLine(to: current)
                lastCubicControl = nil; lastQuadControl = nil

            case "H":
                guard let x = scanner.number() else { return path }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
                lastCubicControl = nil; lastQuadControl = nil

            case "V":
                guard let y = scanner.number() else { return path }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
                lastCubicControl = nil; lastQuadControl = nil

            case "C":
                guard let x1 = scanner.number(), let y1 = scanner.number(),
                      let x2 = scanner.number(), let y2 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                let c1 = point(x1, y1), c2 = point(x2, y2)
                current = point(x, y)
                path.addCurve(to: current, control1: c1, control2: c2)
                lastCubicControl = c2; lastQuadControl = nil

            case "S":
                guard let x2 = scanner.number(), let y2 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                let c1 = reflect(lastCubicControl, about: current)
                let c2 = point(x2, y2)
                current = point(x, y)
                path.addCurve(to: current, control1: c1, control2: c2)
                lastCubicControl = c2; lastQuadControl = nil

            case "Q":
                guard let x1 = scanner.number(), let y1 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                let c = point(x1, y1)
                current = point(x, y)
                path.addQuadCurve(to: current, control: c)
                lastQuadControl = c; lastCubicControl = nil

            case "T":
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                let c = reflect(lastQuadControl, about: current)
                current = point(x, y)
                path.addQuadCurve(to: current, control: c)
                lastQuadControl = c; lastCubicControl = nil

            case "A":
                guard let rx = scanner.number(), let ry = scanner.number(),
                      let rotation = scanner.number(),
                      let largeArc = scanner.flag(), let sweep = scanner.flag(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                let end = point(x, y)
                addArc(to: path, from: current, to: end, rx: rx, ry: ry,
                       rotationDegrees: rotation, largeArc: largeArc, sweep: sweep)
                current = end
                lastCubicControl = nil; lastQuadControl = nil

            case "Z":
                path.closeSubpath()
                current = subpathStart
                lastCubicControl = nil; lastQuadControl = nil

            default:
                return path
            }
        }
        return path
    }

    private static func reflect(_ control: CGPoint?, about point: CGPoint) -> CGPoint {
        guard let control else { return point }
        return CGPoint(x: 2 * point.x - control.x, y: 2 * point.y - control.y)
    }

    /// SVG endpoint arc → centre parameterisation (spec appendix F.6.5), then
    /// drawn as a unit circle under a transform that applies the radii and
    /// rotation. Lets one code path cover circular, elliptical and rotated arcs.
    private static func addArc(
        to path: CGMutablePath,
        from start: CGPoint, to end: CGPoint,
        rx: CGFloat, ry: CGFloat,
        rotationDegrees: CGFloat, largeArc: Bool, sweep: Bool
    ) {
        guard start != end else { return }
        var rx = abs(rx), ry = abs(ry)
        guard rx > 0, ry > 0 else {
            path.addLine(to: end)
            return
        }

        let phi = rotationDegrees * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)

        let dx = (start.x - end.x) / 2, dy = (start.y - end.y) / 2
        let x1p =  cosPhi * dx + sinPhi * dy
        let y1p = -sinPhi * dx + cosPhi * dy

        // Scale up radii that are too small to span the endpoints.
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 {
            let scale = sqrt(lambda)
            rx *= scale; ry *= scale
        }

        let numerator = max(0, rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p)
        let denominator = rx * rx * y1p * y1p + ry * ry * x1p * x1p
        var coefficient = denominator == 0 ? 0 : sqrt(numerator / denominator)
        if largeArc == sweep { coefficient = -coefficient }

        let cxp =  coefficient * rx * y1p / ry
        let cyp = -coefficient * ry * x1p / rx
        let center = CGPoint(
            x: cosPhi * cxp - sinPhi * cyp + (start.x + end.x) / 2,
            y: sinPhi * cxp + cosPhi * cyp + (start.y + end.y) / 2
        )

        let startVector = CGPoint(x: (x1p - cxp) / rx, y: (y1p - cyp) / ry)
        let endVector = CGPoint(x: (-x1p - cxp) / rx, y: (-y1p - cyp) / ry)
        let theta = atan2(startVector.y, startVector.x)
        var delta = atan2(endVector.y, endVector.x) - theta
        if !sweep, delta > 0 { delta -= 2 * .pi }
        if sweep, delta < 0 { delta += 2 * .pi }

        let transform = CGAffineTransform(translationX: center.x, y: center.y)
            .rotated(by: phi)
            .scaledBy(x: rx, y: ry)
        path.addArc(
            center: .zero, radius: 1,
            startAngle: theta, endAngle: theta + delta,
            clockwise: delta < 0,
            transform: transform
        )
    }
}

/// Tolerant number/command tokeniser for SVG path data.
private struct Scanner {
    private let characters: [Character]
    private var index = 0

    init(_ string: String) { characters = Array(string) }

    private mutating func skipSeparators() {
        while index < characters.count,
              characters[index] == " " || characters[index] == ","
                || characters[index].isNewline || characters[index] == "\t" {
            index += 1
        }
    }

    mutating func nextCommandLetter() -> Character? {
        skipSeparators()
        guard index < characters.count, characters[index].isLetter else { return nil }
        defer { index += 1 }
        return characters[index]
    }

    var hasMoreNumbers: Bool {
        var scan = index
        while scan < characters.count,
              characters[scan] == " " || characters[scan] == ","
                || characters[scan].isNewline || characters[scan] == "\t" {
            scan += 1
        }
        guard scan < characters.count else { return false }
        let character = characters[scan]
        return character.isNumber || character == "-" || character == "+" || character == "."
    }

    mutating func number() -> CGFloat? {
        skipSeparators()
        guard index < characters.count else { return nil }
        var text = ""

        if characters[index] == "-" || characters[index] == "+" {
            text.append(characters[index]); index += 1
        }
        var seenDot = false
        while index < characters.count {
            let character = characters[index]
            if character.isNumber {
                text.append(character); index += 1
            } else if character == ".", !seenDot {
                seenDot = true; text.append(character); index += 1
            } else if character == "e" || character == "E" {
                // Exponent, optionally signed. Only consume if it really is one.
                var lookahead = index + 1
                if lookahead < characters.count,
                   characters[lookahead] == "-" || characters[lookahead] == "+" {
                    lookahead += 1
                }
                guard lookahead < characters.count, characters[lookahead].isNumber else { break }
                text.append(contentsOf: characters[index..<lookahead])
                index = lookahead
                while index < characters.count, characters[index].isNumber {
                    text.append(characters[index]); index += 1
                }
            } else {
                break
            }
        }
        return Double(text).map { CGFloat($0) }
    }

    /// Arc flags are single digits and may be written with no separator at all
    /// (`0 0 0-3.48`), so they cannot be read with the generic number scanner.
    mutating func flag() -> Bool? {
        skipSeparators()
        guard index < characters.count,
              characters[index] == "0" || characters[index] == "1" else { return nil }
        defer { index += 1 }
        return characters[index] == "1"
    }
}
