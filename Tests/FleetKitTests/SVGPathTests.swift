import CoreGraphics
import Foundation
import Testing
@testable import FleetKit

private func expectClose(_ actual: CGFloat, _ expected: CGFloat,
                         tolerance: CGFloat = 0.75,
                         _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(abs(actual - expected) <= tolerance,
            "\(label): got \(actual), expected ~\(expected)",
            sourceLocation: sourceLocation)
}

@Suite("SVG path parsing")
struct SVGPathTests {

    @Test("Absolute and relative commands describe the same shape")
    func relativeMatchesAbsolute() {
        let absolute = SVGPath.cgPath(from: "M2 2 L12 2 L12 12 Z").boundingBoxOfPath
        let relative = SVGPath.cgPath(from: "m2 2 l10 0 l0 10 z").boundingBoxOfPath

        expectClose(relative.minX, absolute.minX, tolerance: 0.01, "minX")
        expectClose(relative.minY, absolute.minY, tolerance: 0.01, "minY")
        expectClose(relative.width, absolute.width, tolerance: 0.01, "width")
        expectClose(relative.height, absolute.height, tolerance: 0.01, "height")
    }

    /// SVG packs numbers with no separators — `-8-14` is two values, and arc
    /// flags run straight into the next coordinate. This is the parsing detail
    /// most likely to silently produce a mangled icon.
    @Test("Compact number packing parses correctly")
    func compactNumberPacking() {
        // Lucide's triangle-alert outline, which exercises both cases.
        let path = SVGPath.cgPath(
            from: "m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3")
        let box = path.boundingBoxOfPath

        #expect(!path.isEmpty)
        // The triangle spans very nearly the full 24-unit grid.
        expectClose(box.minX, 2, "minX")
        expectClose(box.maxX, 22, "maxX")
        expectClose(box.minY, 3, "minY")
        expectClose(box.maxY, 21, "maxY")
    }

    @Test("An arc sweeps around the centre it implies")
    func arcGeometry() {
        // Lucide's loader-circle: a 9-unit radius arc centred on (12,12).
        let box = SVGPath.cgPath(from: "M21 12a9 9 0 1 1-6.219-8.56").boundingBoxOfPath

        expectClose(box.midX, 12, "centre x")
        expectClose(box.midY, 12, "centre y")
        expectClose(box.width, 18, "width")
        expectClose(box.height, 18, "height")
    }

    @Test("A half arc covers half the circle, not the whole one")
    func arcSweepDirectionMatters() {
        // Same endpoints, opposite sweep: the two must bulge opposite ways.
        let up = SVGPath.cgPath(from: "M0 0 A5 5 0 0 1 10 0").boundingBoxOfPath
        let down = SVGPath.cgPath(from: "M0 0 A5 5 0 0 0 10 0").boundingBoxOfPath

        expectClose(up.height, 5, "sweep=1 height")
        expectClose(down.height, 5, "sweep=0 height")
        // One bulges to negative y, the other to positive.
        #expect(up.minY < -0.1 || down.minY < -0.1)
        #expect(up.maxY > 0.1 || down.maxY > 0.1)
        #expect(up.minY != down.minY, "sweep flag had no effect")
    }

    @Test("Horizontal and vertical shorthands work")
    func shorthandCommands() {
        let box = SVGPath.cgPath(from: "M2 2 H22 V22 H2 Z").boundingBoxOfPath
        expectClose(box.width, 20, tolerance: 0.01, "width")
        expectClose(box.height, 20, tolerance: 0.01, "height")
    }

    @Test("Malformed or empty data yields an empty path rather than crashing")
    func malformedInput() {
        #expect(SVGPath.cgPath(from: "").isEmpty)
        #expect(SVGPath.cgPath(from: "nonsense").isEmpty)
        // Truncated: the valid prefix survives, the rest is discarded.
        #expect(!SVGPath.cgPath(from: "M2 2 L12 12 L").isEmpty)
    }
}

@Suite("Lucide icons")
struct LucideIconTests {

    @Test("Every icon produces a non-empty path inside the 24-unit grid",
          arguments: LucideIcon.allCases)
    func allIconsRender(icon: LucideIcon) {
        let box = icon.cgPath().boundingBoxOfPath

        #expect(!icon.cgPath().isEmpty, "\(icon.rawValue) produced nothing")
        #expect(box.minX >= -0.5 && box.maxX <= 24.5, "\(icon.rawValue) overflows horizontally")
        #expect(box.minY >= -0.5 && box.maxY <= 24.5, "\(icon.rawValue) overflows vertically")
        // Every one of these icons is a roughly full-bleed circle or triangle.
        #expect(box.width > 15 && box.height > 15, "\(icon.rawValue) is suspiciously small")
    }

    @Test("Scaling preserves proportions")
    func scaling() {
        let box = LucideIcon.circle.cgPath(fittingSize: 48).boundingBoxOfPath
        // circle(12,12,r10) at 2x → spans 4…44.
        expectClose(box.minX, 4, "minX")
        expectClose(box.width, 40, "width")
    }

    @Test("Each activity maps to a visually distinct icon")
    func activityIconsAreDistinct() {
        let activities: [AgentSession.Activity] = [.waiting, .working, .idle, .unknown]
        let icons = activities.map(\.icon)
        #expect(Set(icons.map(\.rawValue)).count == 4, "two states share an icon")
    }
}
