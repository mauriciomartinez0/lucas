import PulsoCore
import SwiftUI

/// Design tokens (docs/design/SPEC.md §2). Views never hardcode colors, fonts, radii or shadows.
enum Theme {
    // MARK: Colors

    /// Screen background.
    static let background = dynamic(0xFBFBFB, 0x0B0B0C)
    /// Floating buttons, pills and sheets that rest on `background`.
    static let surface = dynamic(0xFFFFFF, 0x1C1C1E)
    /// Chips, amount pills, neutral bars, selected segments.
    static let fill = dynamic(0xF0F0F0, 0x2A2A2D)
    /// Main text and icons.
    static let ink = dynamic(0x161618, 0xF5F5F7)
    /// Secondary text (4.9:1 or more on `background`).
    static let inkSecondary = dynamic(0x6B6B70, 0xA1A1A8, highContrast: (0x4A4A4F, 0xC9C9CF))
    /// Large placeholders, handles and dashed outlines: 3:1 or more on `background`, `surface` and `fill`.
    static let inkTertiary = dynamic(0x8A8A90, 0x7A7A80, highContrast: (0x5E5E63, 0xA8A8AE))
    /// Hairlines around outlined buttons.
    static let outline = dynamic(0xE4E4E6, 0x3A3A3D, highContrast: (0x8A8A90, 0x8A8A90))
    /// Text on category tints, which are light in both appearances.
    static let inkOnTint = Color(hex: 0x161618)
    static let inkSecondaryOnTint = Color(hex: 0x161618).opacity(0.68)
    /// Microphone button and "minus" badges. White glyphs only.
    static let coral = dynamic(0xF05B55, 0xF05B55)
    /// The button that finishes a dictation.
    static let voiceConfirm = Color(hex: 0xD0201A)
    /// Text that means "over budget" or "delete" (4.5:1 or more on `background`).
    static let negativeText = dynamic(0xD03B35, 0xFF7A73)
    /// "Plus" badges.
    static let green = dynamic(0x557F40, 0x6FA055)
    /// The confirm button of the entry screen; its glyph uses `background`.
    static let primaryButton = dynamic(0x333336, 0xF5F5F7)
    static let tagChip = dynamic(0xF3F0FB, 0x2B2640)
    static let tagIcon = dynamic(0x8064D3, 0xB7A3F2)

    /// A category tint from "#RRGGBB". Always the same in light and dark: pair it with `inkOnTint`.
    static func tint(_ hex: String) -> Color {
        var text = hex
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return Color(hex: 0xF0F0F0) }
        return Color(hex: value)
    }

    // MARK: Metrics

    /// Side margin of the header, pills and bottom buttons.
    static let margin: CGFloat = 16
    /// Side margin of bars and rows, which sit slightly inside the pills.
    static let contentMargin: CGFloat = 20
    /// Diameter of round buttons and height of the header pill; also the minimum touch target.
    static let control: CGFloat = 44
    static let rowIcon: CGFloat = 55

    /// As tall as `.large`, but iOS doesn't shrink the screen behind it into a card on black.
    static let fullSheet = PresentationDetent.fraction(0.999)

    // MARK: Fonts

    enum Weight: String {
        case light = "Light", regular = "Regular", semibold = "SemiBold", bold = "Bold", extraBold = "ExtraBold"
    }

    /// Nunito (OFL, Shared/Fonts), scaled with Dynamic Type relative to `style`.
    static func font(_ size: CGFloat, _ weight: Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        // Google's static files carry "NunitoExtraLight-<weight>" as PostScript name.
        .custom("NunitoExtraLight-" + weight.rawValue, size: size, relativeTo: style)
    }

    /// Sheet titles: "Tus listas".
    static let title = font(24, .extraBold, relativeTo: .title2)
    /// Row titles, amounts and buttons.
    static let bodyBold = font(16, .bold)
    static let body = font(16)
    /// Category name above a row title, date pills, tags.
    static let caption = font(12.5, relativeTo: .caption)
    static let captionBold = font(12.5, .bold, relativeTo: .caption)

    // MARK: Helpers

    /// `highContrast` replaces both values when the user turns on Increase Contrast.
    private static func dynamic(_ light: UInt32, _ dark: UInt32, highContrast: (UInt32, UInt32)? = nil) -> Color {
        Color(uiColor: UIColor { traits in
            let (light, dark) = traits.accessibilityContrast == .high ? highContrast ?? (light, dark) : (light, dark)
            return UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}

extension Color {
    init(hex value: UInt32) {
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// The app's name, set only in Config/Shared.xcconfig (`APP_NAME`). Texts never spell it out.
enum Brand {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
}

/// The white shape under floating controls. Its edge is only a soft shadow, so Increase Contrast adds a line.
struct FloatingSurface<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ shape: S) { self.shape = shape }

    var body: some View {
        shape
            .fill(Theme.surface)
            .overlay { if contrast == .increased { shape.strokeBorder(Theme.outline, lineWidth: 1.5) } }
            .shadow(color: .black.opacity(0.07), radius: 14, y: 6)
    }
}

/// An emoji on its category tint. Decorative: the parent supplies the label.
struct EmojiCircle: View {
    let emoji: String
    var tint: Color = Theme.fill
    var size: CGFloat = Theme.rowIcon

    var body: some View {
        Circle()
            .fill(tint)
            .frame(width: size, height: size)
            .overlay { Text(verbatim: emoji).font(.system(size: size * 0.42)) }
            .accessibilityHidden(true)
    }
}

extension EmojiCircle {
    init(_ category: SpendingCategory, size: CGFloat = Theme.rowIcon) {
        self.init(emoji: category.emoji, tint: Theme.tint(category.colorHex), size: size)
    }
}
