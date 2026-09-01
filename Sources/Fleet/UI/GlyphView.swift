import FleetKit
import SwiftUI

/// Renders a `Glyph`, stroked or filled depending on which set it came from,
/// tinted by the ambient foreground style like any SF Symbol would be.
struct GlyphView: View {
    let glyph: Glyph
    var size: CGFloat = 14
    /// Override the source set's stroke weight, in 24-unit viewBox terms.
    var strokeWidth: CGFloat?
    /// Spin it. Only worth doing where the view is actually on screen.
    var animated = false

    @State private var spinning = false

    var body: some View {
        shape
            .frame(width: size, height: size)
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .animation(
                animated
                    ? .linear(duration: 1.1).repeatForever(autoreverses: false)
                    : nil,
                value: spinning
            )
            .onAppear { if animated { spinning = true } }
    }

    @ViewBuilder
    private var shape: some View {
        switch glyph.renderMode {
        case .stroke(let nominal):
            GlyphShape(glyph: glyph)
                .stroke(style: StrokeStyle(
                    lineWidth: (strokeWidth ?? nominal) * size / Glyph.viewBox,
                    lineCap: .round,
                    lineJoin: .round
                ))
        case .fill:
            GlyphShape(glyph: glyph).fill()
        }
    }
}

private struct GlyphShape: Shape {
    let glyph: Glyph

    func path(in rect: CGRect) -> Path {
        Path(glyph.cgPath(fittingSize: min(rect.width, rect.height)))
    }
}
