import AppKit
import FleetKit
import SwiftUI

/// The panel's colours: Apple's grouped-list palette, with text shades dark
/// enough (or light enough) to read at 12 points.
struct Palette {
    let isDark: Bool

    init(_ scheme: ColorScheme) { isDark = scheme == .dark }

    /// Behind the cards.
    var background: Color { isDark ? Self.rgb(0x1C1C1E) : Self.rgb(0xF2F2F7) }
    var card: Color { isDark ? Self.rgb(0x2C2C2E) : .white }
    var label: Color { isDark ? .white : Self.rgb(0x1C1C1E) }
    var secondary: Color { isDark ? Self.rgb(0xB4B4BA) : Self.rgb(0x5C5C61) }
    var separator: Color { Self.rgb(0x787880).opacity(isDark ? 0.36 : 0.24) }
    var hover: Color { label.opacity(isDark ? 0.07 : 0.05) }
    /// Orange as text. The system one is too pale to read on white.
    var attention: Color { isDark ? Self.rgb(0xFFB340) : Self.rgb(0xA84800) }
    var success: Color { isDark ? Self.rgb(0x4CD96F) : Self.rgb(0x1B7430) }
    /// A filled button under white text.
    var action: Color { Self.rgb(0x0068D9) }

    private static func rgb(_ hex: Int) -> Color {
        Color(
            red: Double(hex >> 16 & 0xFF) / 255,
            green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension Text {
    /// Error messages mark command names with backticks. Render those as code
    /// rather than as literal punctuation.
    init(inlineMarkdown string: String) {
        let parsed = try? AttributedString(
            markdown: string,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )
        self.init(parsed ?? AttributedString(string))
    }
}

enum Metrics {
    static let panelWidth: CGFloat = 380
    /// Rows beyond this height scroll. Clamped to the screen, less room for the
    /// menu bar and the panel's own header.
    @MainActor static var maxListHeight: CGFloat {
        min(690, (NSScreen.main?.visibleFrame.height ?? 800) - 130)
    }
    static let cardRadius: CGFloat = 14
    static let rowHeight: CGFloat = 54
    /// Space either side of a card.
    static let inset: CGFloat = 14
}

/// Rows on a rounded card, the building block of the whole panel.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Palette(scheme).card)
            .clipShape(.rect(cornerRadius: Metrics.cardRadius, style: .continuous))
    }
}

/// The system's own spinner, drawn by hand: the real one is an AppKit control,
/// which `ImageRenderer` cannot draw.
struct Spinner: View {
    var size: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let spokes = 8

    var body: some View {
        // Only ticks while the menu is on screen.
        TimelineView(.periodic(from: .distantPast, by: reduceMotion ? 3_600 : 0.125)) { timeline in
            let ticks = timeline.date.timeIntervalSinceReferenceDate / 0.125
            let step = reduceMotion ? 0 : Int(ticks.rounded(.down)) % spokes
            Canvas { context, canvas in
                let radius = canvas.width / 2
                for spoke in 0..<spokes {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: -radius * 0.42))
                    path.addLine(to: CGPoint(x: 0, y: -radius * 0.86))
                    let turn = CGAffineTransform(translationX: radius, y: radius)
                        .rotated(by: 2 * .pi * Double(spoke) / Double(spokes))
                    // The brightest spoke leads, with a tail fading behind it.
                    let age = Double((step - spoke + spokes) % spokes) / Double(spokes)
                    context.opacity = 1 - age * 0.85
                    context.stroke(
                        path.applying(turn),
                        with: .foreground,
                        style: StrokeStyle(lineWidth: radius * 0.22, lineCap: .round)
                    )
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// `ImageRenderer` cannot draw a `ScrollView`, so `fleet --preview` asks for
    /// the list laid out in full.
    @Entry var laysOutInFull = false
}

/// Grows with its content up to `maxHeight`, then scrolls. An edge with more
/// beyond it fades out, so a cut-off list never passes for a complete one.
struct FadingScrollView<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.laysOutInFull) private var laysOutInFull
    /// The content's position within the visible area.
    @State private var frame: CGRect = .zero

    private let fade: CGFloat = 36

    var body: some View {
        let space = "FadingScrollView"
        if laysOutInFull {
            content
        } else {
            ScrollView {
                content.onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named(space))
                } action: { frame = $0 }
            }
            .coordinateSpace(.named(space))
            // Set outright: left to itself inside a menu bar window, a scroll
            // view settles on far less height than its content needs.
            .frame(height: frame.height > 0 ? min(frame.height, maxHeight) : maxHeight)
            .scrollBounceBehavior(.basedOnSize)
            // The fade already says there is more, without costing a gutter for
            // people whose scroll bars are always on.
            .scrollIndicators(.never)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: min(fade, hiddenAbove))
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: min(fade, hiddenBelow))
                }
            }
        }
    }

    // Growing the fade with the distance left makes it melt away at the ends
    // rather than blink off.
    private var hiddenAbove: CGFloat { max(0, -frame.minY) }
    private var hiddenBelow: CGFloat { max(0, frame.maxY - maxHeight) }
}
