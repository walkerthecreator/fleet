import FleetKit
import SwiftUI

/// Renders a Lucide icon as a stroked shape, tinted by the ambient foreground
/// style like any SF Symbol would be.
struct LucideIconView: View {
    let icon: LucideIcon
    var size: CGFloat = 14
    /// In Lucide's 24-unit grid. Nudged up in the menu bar, where Lucide's
    /// default 2 reads lighter than the surrounding system glyphs.
    var strokeWidth: CGFloat = LucideIcon.nominalStrokeWidth

    var body: some View {
        LucideShape(icon: icon)
            .stroke(style: StrokeStyle(
                lineWidth: strokeWidth * size / LucideIcon.viewBox,
                lineCap: .round,
                lineJoin: .round
            ))
            .frame(width: size, height: size)
    }
}

private struct LucideShape: Shape {
    let icon: LucideIcon

    func path(in rect: CGRect) -> Path {
        Path(icon.cgPath(fittingSize: min(rect.width, rect.height)))
    }
}
