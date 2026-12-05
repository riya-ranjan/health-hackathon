import SwiftUI

/// The clinician panel's EHR palette and dimensions, adapted for patient touch targets.
enum Theme {
    static let ground = Color(hex: 0xF3F5F9)
    static let card = Color(hex: 0xFFFFFF)
    static let mutedSurface = Color(hex: 0xEDF3FB)
    static let ink = Color(hex: 0x192538)
    static let muted = Color(hex: 0x516078)
    static let hairline = Color(hex: 0xDCE4EF)
    static let controlBorder = Color(hex: 0x8493A8)
    static let primary = Color(hex: 0x185ABA)
    static let primaryPressed = Color(hex: 0x10488F)
    static let focus = Color(hex: 0x528BE2)
    static let green = Color(hex: 0x14664F)
    static let successBackground = Color(hex: 0xE7F7F1)
    static let danger = Color(hex: 0x9C2946)
    static let dangerBackground = Color(hex: 0xFCEAF0)
    static let warning = Color(hex: 0x825310)
    static let warningBackground = Color(hex: 0xFDF1D9)

    static let space1: CGFloat = 4
    static let space2: CGFloat = 8
    static let space3: CGFloat = 12
    static let space4: CGFloat = 16
    static let space6: CGFloat = 24
    static let space8: CGFloat = 32
    static let cardRadius: CGFloat = 8
    static let controlRadius: CGFloat = 5
    static let patientTarget: CGFloat = 48
    static let patientWidth: CGFloat = 760

    static func text(_ size: CGFloat, _ weight: PatientTypography.Weight = .regular,
                     relativeTo style: Font.TextStyle = .body) -> Font {
        PatientTypography.font(size, weight, relativeTo: style)
    }

    static func label(_ size: CGFloat, _ weight: PatientTypography.Weight = .medium) -> Font {
        PatientTypography.font(size, weight, relativeTo: .subheadline)
    }

    static func tint(for status: String) -> Color {
        switch status {
        case "gap":          return danger
        case "met":          return green
        case "unverifiable": return warning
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

/// A hairline-bordered surface.
struct Panel<Content: View>: View {
    var padding = Theme.space4
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(Theme.hairline)
                    .allowsHitTesting(false)
            }
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(PatientTypography.section)
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A key/value row.
struct DataRow: View {
    let key: String
    let value: String
    var valueColor: Color = Theme.ink
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key)
                .font(PatientTypography.label)
                .foregroundStyle(Theme.muted)
            Spacer(minLength: Theme.space3)
            Text(value)
                .font(PatientTypography.body)
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct PatientStatusChip: View {
    let text: String
    let foreground: Color
    let background: Color

    var body: some View {
        Text(text)
            .font(PatientTypography.labelStrong)
            .padding(.vertical, Theme.space1)
            .padding(.horizontal, Theme.space3)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
    }
}

struct PatientNoticeSurface: ViewModifier {
    let accent: Color
    let fill: Color

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .fill(fill)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(accent).frame(width: 3)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            }
    }
}
