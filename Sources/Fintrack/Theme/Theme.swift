import SwiftUI
import AppKit

/// Fintrack design tokens.
///
/// Layering follows Apple's Liquid Glass HIG: real `glassEffect` is reserved for
/// the floating control layer (toolbars, buttons, the converter cluster); content
/// cards sit on standard materials over an ambient mesh-gradient window background.
enum FT {

    /// The single interactive accent, adaptive: the brand green on the light
    /// theme (soft mint paper), the brand mint on the dark glass theme.
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            // Dark: the brand mint (oklch 0.82 0.16 165) — a different green from
            // income, so "interactive" and "money in" never share a colour.
            // Light: the same hue deepened until it holds contrast on white
            // (oklch 0.5 0.104 165, #047554): 5.7:1 with white text, 5.2:1 as
            // text on the window background.
            ? NSColor(srgbRed: 0.214, green: 0.894, blue: 0.667, alpha: 1)
            : NSColor(srgbRed: 0.016, green: 0.460, blue: 0.330, alpha: 1)
    })

    /// Companion tone for gradients (app mark): a deeper brand green in light
    /// (oklch 0.42 0.088 165, #015C41), teal in dark.
    static let accentDeep = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.0, green: 0.516, blue: 0.474, alpha: 1)
            : NSColor(srgbRed: 0.003, green: 0.360, blue: 0.254, alpha: 1)
    })

    /// Income and expense are appearance-aware and measured: ≥ 4.5:1 on the
    /// card surface in both themes (light oklch 0.5/145 and 0.55/25; dark
    /// 0.87/145 and 0.84/30). Light income sits 20° from the light accent, as
    /// in dark. Never used for interaction — that is `accent`.
    /// Text on an accent-filled control: near-black on the dark mint, white on
    /// the light green — at least 5.7:1 both ways.
    static let accentForeground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.05, green: 0.12, blue: 0.09, alpha: 1)
            : NSColor.white
    })

    static let income = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.525, green: 0.946, blue: 0.547, alpha: 1)
            : NSColor(srgbRed: 0.136, green: 0.464, blue: 0.174, alpha: 1)
    })
    static let expense = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1.0, green: 0.542, blue: 0.511, alpha: 1)
            : NSColor(srgbRed: 0.817, green: 0.108, blue: 0.162, alpha: 1)
    })

    // MARK: Type scale (SF Pro via system font)

    /// 34pt / semibold, tight tracking — screen titles.
    static let displayFont = Font.system(size: 34, weight: .semibold)
    /// 44pt / semibold — the hero balance number.
    static let heroNumberFont = Font.system(size: 44, weight: .semibold)
    /// 21pt / semibold — section headers.
    static let taglineFont = Font.system(size: 21, weight: .semibold)
    /// 17pt / regular — body.
    static let bodyFont = Font.system(size: 17)
    /// 14pt — captions.
    static let captionFont = Font.system(size: 14)

    // MARK: Metrics

    static let cardRadius: CGFloat = 24
    static let smallRadius: CGFloat = 14
    static let cardPadding: CGFloat = 20
    static let gridSpacing: CGFloat = 16
    static let pagePadding: CGFloat = 28
}

// MARK: - Ambient background

/// Slowly drifting mesh gradient — the content-layer backdrop the glass controls
/// float above. Rich enough for glass to refract, calm enough to read over.
struct FTBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if scheme == .dark {
                TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    MeshGradient(
                        width: 3,
                        height: 3,
                        points: Self.points(at: t),
                        colors: Self.darkColors
                    )
                }
            } else {
                // Light mode is soft mint paper: a still canvas with two faint
                // green washes, white hairline cards on top. No drift here,
                // matching the web app's light theme.
                Self.lightWash
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// 3×3 mesh; edge points pinned, interior points drift on slow sine paths.
    private static func points(at t: TimeInterval) -> [SIMD2<Float>] {
        let s = t / 14.0
        func drift(_ x: Double, _ y: Double, _ ax: Double, _ ay: Double, _ phase: Double) -> SIMD2<Float> {
            SIMD2<Float>(
                Float(x + ax * sin(s + phase)),
                Float(y + ay * cos(s * 0.8 + phase))
            )
        }
        return [
            .init(0, 0), .init(0.5, 0), .init(1, 0),
            drift(0, 0.55, 0, 0.08, 1.3),
            drift(0.55, 0.5, 0.16, 0.14, 0),
            drift(1, 0.45, 0, 0.09, 2.1),
            .init(0, 1), .init(0.5, 1), .init(1, 1),
        ]
    }

    // Light canvas, converted from the web tokens (oklch → sRGB):
    // background oklch(0.97 0.006 170) #F1F6F4, wash A oklch(0.95 0.035 160)
    // #DBF6E7, wash B oklch(0.958 0.022 200) #E1F6F7.
    private static let lightCanvas = Color(red: 0.947, green: 0.966, blue: 0.958)
    private static let lightWashA = Color(red: 0.860, green: 0.966, blue: 0.904)
    private static let lightWashB = Color(red: 0.883, green: 0.965, blue: 0.968)

    /// The web's light backdrop: `radial-gradient(60% 55% at 30% 60%, A,
    /// transparent 70%)` and `radial-gradient(55% 50% at 75% 50%, B,
    /// transparent 70%)` over the canvas.
    private static var lightWash: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                lightCanvas
                blob(lightWashA, radii: CGSize(width: 0.60 * w, height: 0.55 * h), center: CGPoint(x: 0.30 * w, y: 0.60 * h))
                blob(lightWashB, radii: CGSize(width: 0.55 * w, height: 0.50 * h), center: CGPoint(x: 0.75 * w, y: 0.50 * h))
            }
        }
    }

    /// One elliptical wash: full colour at the centre, clear at 70% of its radii.
    private static func blob(_ color: Color, radii: CGSize, center: CGPoint) -> some View {
        EllipticalGradient(
            stops: [.init(color: color, location: 0), .init(color: color.opacity(0), location: 0.7)],
            center: .center,
            startRadiusFraction: 0,
            endRadiusFraction: 0.5
        )
        .frame(width: radii.width * 2, height: radii.height * 2)
        .position(center)
    }

    private static let darkColors: [Color] = [
        // Top row near-black so it blends with the macOS-reserved menu-bar
        // strip in full screen (which the app can't fill).
        Color(red: 0.02, green: 0.03, blue: 0.04), Color(red: 0.02, green: 0.04, blue: 0.05), Color(red: 0.02, green: 0.03, blue: 0.05),
        Color(red: 0.05, green: 0.20, blue: 0.14), Color(red: 0.08, green: 0.18, blue: 0.19), Color(red: 0.04, green: 0.16, blue: 0.21),
        Color(red: 0.06, green: 0.10, blue: 0.09), Color(red: 0.05, green: 0.14, blue: 0.15), Color(red: 0.04, green: 0.13, blue: 0.15),
    ]
}

// MARK: - Modifiers

/// Content-layer card surface: standard material with a scheme-adaptive rim.
/// Per the Liquid Glass HIG, content cards use materials — real `glassEffect`
/// is reserved for the floating control layer.
///
/// Dark mode: translucent thin material + white rim glow over the mesh.
/// Light mode: opaque white card + teal-leaning hairline + the web's soft
/// two-layer shadow, so cards stay visible against the pale mint backdrop.
private struct GlassCardSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat
    var tint: Color?

    /// Light hairline: oklch(0.3 0.03 180) (#1C332E), a near-black that leans
    /// teal like the rest of the light neutrals.
    private static let lightHairline = Color(red: 0.111, green: 0.199, blue: 0.182).opacity(0.12)
    /// oklch(0.3 0.04 180) at 5% (#14342F).
    private static let lightShadow = Color(red: 0.077, green: 0.205, blue: 0.182).opacity(0.05)

    func body(content: Content) -> some View {
        let isDark = scheme == .dark
        content
            .background {
                ZStack {
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint.opacity(isDark ? 0.12 : 0.08))
                    }
                }
                .background(
                    // Dark: translucent material glowing over the mesh.
                    // Light: opaque white card on mint paper.
                    isDark ? AnyShapeStyle(.thinMaterial) : AnyShapeStyle(Color.white),
                    in: .rect(cornerRadius: cornerRadius, style: .continuous)
                )
                .background {
                    // Light only: the web's card shadow, tinted the same teal
                    // as the hairline (oklch 0.3 0.04 180 at 5%, two layers).
                    if !isDark {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color.white)
                            .shadow(color: Self.lightShadow, radius: 1, y: 1)
                            .shadow(color: Self.lightShadow, radius: 8, y: 4)
                    }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isDark
                            ? AnyShapeStyle(LinearGradient(
                                colors: [.white.opacity(0.22), .white.opacity(0.04)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ))
                            : AnyShapeStyle(Self.lightHairline),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = FT.cardRadius, tint: Color? = nil) -> some View {
        modifier(GlassCardSurface(cornerRadius: cornerRadius, tint: tint))
    }

    /// Page chrome shared by every screen: padding + max content width.
    func pageContent() -> some View {
        padding(FT.pagePadding)
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity)
    }
}
