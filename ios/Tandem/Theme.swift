import SwiftUI

/// The visual language, kept in one place so every screen agrees.
///
/// Paper-coloured ground rather than clinical white, a serif for anything a
/// clinician reads as a number, and a single warm red reserved *only* for
/// out-of-range values. Colour is never the sole carrier of meaning: every
/// status also has a word next to it.
enum Theme {
    static let ground    = Color(hex: 0xF4F1E8)   // paper
    static let card      = Color(hex: 0xFBF9F3)   // raised paper
    static let ink       = Color(hex: 0x1C1A15)   // text
    static let muted     = Color(hex: 0x6B6559)   // secondary text
    static let hairline  = Color(hex: 0xDDD7C8)   // rules and borders
    static let persimmon = Color(hex: 0xB5451F)   // OUT OF RANGE ONLY
    static let green     = Color(hex: 0x3D6B4A)   // in range / met
    static let slate     = Color(hex: 0x4A5568)   // unverifiable

    /// Serif, for display type and for every clinical number.
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    /// Sans, for labels and controls.
    static func label(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func tint(for status: String) -> Color {
        switch status {
        case "gap":          return persimmon
        case "met":          return green
        case "unverifiable": return slate
        default:             return muted
        }
    }

    /// The word that goes with the colour.
    static func word(for status: String) -> String {
        switch status {
        case "gap":          return "Open gap"
        case "met":          return "Met"
        case "unverifiable": return "Can't verify"
        case "excluded":     return "Excluded"
        default:             return "Not eligible"
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red:   Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8)  & 0xFF) / 255,
            blue:  Double( hex        & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// A hairline-bordered surface. Used everywhere instead of shadowed cards.
struct Panel<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// Small caps section heading.
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(Theme.label(11, .semibold))
            .tracking(0.8)
            .foregroundStyle(Theme.muted)
    }
}

/// A key/value row — the workhorse of both sides of the app.
struct DataRow: View {
    let key: String
    let value: String
    var valueColor: Color = Theme.ink
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key)
                .font(Theme.label(13, .regular))
                .foregroundStyle(Theme.muted)
            Spacer(minLength: 12)
            Text(value)
                .font(Theme.serif(14))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Primary action button: 52pt, 2pt outline, solid fill. Clearly tappable.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.label(16, .semibold))
            .foregroundStyle(Theme.card)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.ink.opacity(configuration.isPressed ? 0.78 : 1))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// Secondary action: same size and outline weight, unfilled.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.label(16, .semibold))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(configuration.isPressed ? Theme.hairline.opacity(0.6) : Color.clear)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
