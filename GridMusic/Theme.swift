import SwiftUI

struct AppTheme: Identifiable {
    var id: Int { index }
    var index: Int
    var name: String
    var color: Color
}

/// Twenty accent colours, all unlocked, kept muted and print-like.
/// Amber (index 0, the default) is the app's lamp-light accent; the
/// rest are quiet alternatives. Indices and names are stable because
/// the chosen index is persisted. Colour in the app otherwise comes
/// from album artwork, not from decoration.
enum ThemeCatalog {
    static let all: [AppTheme] = [
        AppTheme(index: 0, name: "Amber", color: Color(red: 0.85, green: 0.55, blue: 0.16)),
        AppTheme(index: 1, name: "Coral", color: Color(red: 0.78, green: 0.42, blue: 0.34)),
        AppTheme(index: 2, name: "Crimson", color: Color(red: 0.62, green: 0.20, blue: 0.24)),
        AppTheme(index: 3, name: "Rose", color: Color(red: 0.72, green: 0.42, blue: 0.48)),
        AppTheme(index: 4, name: "Magenta", color: Color(red: 0.55, green: 0.32, blue: 0.50)),
        AppTheme(index: 5, name: "Violet", color: Color(red: 0.45, green: 0.38, blue: 0.62)),
        AppTheme(index: 6, name: "Indigo", color: Color(red: 0.32, green: 0.38, blue: 0.60)),
        AppTheme(index: 7, name: "Navy", color: Color(red: 0.20, green: 0.30, blue: 0.48)),
        AppTheme(index: 8, name: "Sky", color: Color(red: 0.38, green: 0.55, blue: 0.68)),
        AppTheme(index: 9, name: "Cyan", color: Color(red: 0.30, green: 0.58, blue: 0.60)),
        AppTheme(index: 10, name: "Teal", color: Color(red: 0.22, green: 0.50, blue: 0.46)),
        AppTheme(index: 11, name: "Mint", color: Color(red: 0.45, green: 0.62, blue: 0.48)),
        AppTheme(index: 12, name: "Green", color: Color(red: 0.36, green: 0.54, blue: 0.32)),
        AppTheme(index: 13, name: "Lime", color: Color(red: 0.52, green: 0.60, blue: 0.28)),
        AppTheme(index: 14, name: "Gold", color: Color(red: 0.72, green: 0.56, blue: 0.22)),
        AppTheme(index: 15, name: "Orange", color: Color(red: 0.80, green: 0.46, blue: 0.24)),
        AppTheme(index: 16, name: "Copper", color: Color(red: 0.62, green: 0.40, blue: 0.28)),
        AppTheme(index: 17, name: "Burgundy", color: Color(red: 0.42, green: 0.20, blue: 0.26)),
        AppTheme(index: 18, name: "Slate", color: Color(red: 0.42, green: 0.48, blue: 0.54)),
        AppTheme(index: 19, name: "Graphite", color: Color(red: 0.32, green: 0.32, blue: 0.34))
    ]

    static func theme(at index: Int) -> AppTheme {
        if index >= 0 && index < all.count { return all[index] }
        return all[0]
    }
}

// MARK: - Design tokens

/// One identity: a nocturne is music for the night. Near-black warm
/// ink in dark mode, warm paper-white in light mode, one amber accent
/// (the default theme), and colour otherwise from album artwork.
/// Flat surfaces and hairline dividers; glass is kept for floating
/// chrome only (mini-player, player controls).
enum NocturneDesign {
    /// Corner-radius scale. Nothing outside these four values.
    static let radiusSmall: CGFloat = 6    // row artwork, small tiles
    static let radiusMedium: CGFloat = 10  // cards, chart artwork
    static let radiusLarge: CGFloat = 16   // player artwork, sheets
    static let radiusChrome: CGFloat = 24  // mini-player, retro body

    /// Near-black warm ink. Also the icon background.
    static let ink = Color(red: 0.05, green: 0.045, blue: 0.04)
    /// Warm paper-white.
    static let paper = Color(red: 0.98, green: 0.97, blue: 0.94)
    /// Lamp-light amber, matching the default theme colour.
    static let amber = Color(red: 0.85, green: 0.55, blue: 0.16)

    /// Page background: ink at night, paper by day.
    static let background = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.05, green: 0.045, blue: 0.04, alpha: 1)
            : UIColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1)
    })

    /// Flat raised surface (tiles, preview cards, placeholders).
    static let surface = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.10, green: 0.09, blue: 0.085, alpha: 1)
            : UIColor(red: 0.94, green: 0.92, blue: 0.88, alpha: 1)
    })

    /// Hairline divider / border.
    static let hairline = Color.primary.opacity(0.10)

    /// Serif display face for large titles and the player track
    /// title only — the printed-programme half of the identity.
    /// Everything else stays SF.
    static func displayFont(_ style: Font.TextStyle) -> Font {
        .system(style, design: .serif).weight(.semibold)
    }
}

extension View {
    /// Flat surface with a hairline edge. The default container;
    /// glass is reserved for floating chrome.
    func flatSurface(cornerRadius: CGFloat = NocturneDesign.radiusMedium)
        -> some View {
        background(NocturneDesign.surface,
                   in: RoundedRectangle(cornerRadius: cornerRadius,
                                        style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius,
                                      style: .continuous)
                .stroke(NocturneDesign.hairline, lineWidth: 1))
    }
}

// MARK: - Liquid Glass

/// Liquid Glass, kept for floating chrome only: the mini-player and
/// the player controls. Everything else uses flat surfaces.
/// - iOS 26+: native SwiftUI `glassEffect` (needs Xcode 26 SDK to build).
/// - iOS 17-25: quiet fallback — ultraThinMaterial, a hairline edge,
///   a light shadow. No specular sweep, no gradient border.
/// - Toggle off (Settings > Appearance > Liquid Glass): solid surfaces.
/// Respects Reduce Transparency (more opaque) in the fallback.
struct LiquidGlass<S: Shape>: ViewModifier {
    var shape: S
    var interactive: Bool = false
    var tint: Color? = nil

    @AppStorage("liquidGlassEnabled") private var enabled: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if !enabled {
            content
                .background(NocturneDesign.surface, in: shape)
                .overlay(shape.stroke(NocturneDesign.hairline, lineWidth: 1))
        } else if #available(iOS 26.0, *) {
            nativeGlass(content)
        } else {
            fallbackGlass(content)
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private func nativeGlass(_ content: Content) -> some View {
        if interactive {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.glassEffect(.regular, in: shape)
        }
    }

    private func fallbackGlass(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(reduceTransparency
                               ? AnyShapeStyle(NocturneDesign.surface)
                               : AnyShapeStyle(.ultraThinMaterial))
                    if let tint = tint {
                        shape.fill(tint.opacity(colorScheme == .dark ? 0.10 : 0.07))
                    }
                }
            }
            .overlay(shape.stroke(NocturneDesign.hairline, lineWidth: 1))
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.08),
                    radius: 8, x: 0, y: 2)
    }
}

/// Groups nearby glass elements so they blend/morph together on iOS 26
/// (GlassEffectContainer); a plain container on older systems.
struct LiquidGlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

extension View {
    func liquidGlass<S: Shape>(in shape: S,
                               interactive: Bool = false,
                               tint: Color? = nil) -> some View {
        modifier(LiquidGlass(shape: shape, interactive: interactive, tint: tint))
    }

    func liquidGlass(cornerRadius: CGFloat,
                     interactive: Bool = false,
                     tint: Color? = nil) -> some View {
        liquidGlass(in: RoundedRectangle(cornerRadius: cornerRadius,
                                         style: .continuous),
                    interactive: interactive, tint: tint)
    }

    func liquidGlassCapsule(interactive: Bool = false,
                            tint: Color? = nil) -> some View {
        liquidGlass(in: Capsule(), interactive: interactive, tint: tint)
    }

    func liquidGlassCircle(interactive: Bool = false,
                           tint: Color? = nil) -> some View {
        liquidGlass(in: Circle(), interactive: interactive, tint: tint)
    }
}
