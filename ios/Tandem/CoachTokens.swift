import SwiftUI

enum CoachTokens {
    static let canvas = Color(hex: 0xF7F9F8)
    static let surface = Color(hex: 0xFFFFFF)
    static let surfaceMuted = Color(hex: 0xEAF3F0)
    static let primary = Color(hex: 0x176B60)
    static let primaryPressed = Color(hex: 0x12564D)
    static let text = Color(hex: 0x172B2B)
    static let muted = Color(hex: 0x526563)
    static let border = Color(hex: 0xD8E2DF)
    static let controlBorder = Color(hex: 0x758983)
    static let warning = Color(hex: 0x805000)
    static let warningBackground = Color(hex: 0xFFF3D6)
    static let danger = Color(hex: 0xA12632)
    static let dangerBackground = Color(hex: 0xFCE9EA)

    static let space1: CGFloat = 4
    static let space2: CGFloat = 8
    static let space3: CGFloat = 12
    static let space4: CGFloat = 16
    static let space6: CGFloat = 24
    static let space8: CGFloat = 32
    static let controlRadius: CGFloat = 10
    static let cardRadius: CGFloat = 16
    static let patientTarget: CGFloat = 48
    static let clinicianTarget: CGFloat = 44
    static let patientWidth: CGFloat = 760

    static let label = Font.subheadline
    static let clinicianBody = Font.callout
    static let patientBody = Font.body
    static let section = Font.title2.weight(.semibold)
    static let page = Font.largeTitle.weight(.semibold)
}

struct CoachCard<Content: View>: View {
    var tint = CoachTokens.surface
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(CoachTokens.space4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint, in: RoundedRectangle(cornerRadius: CoachTokens.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: CoachTokens.cardRadius)
                    .strokeBorder(CoachTokens.border)
                    .allowsHitTesting(false)
            }
    }
}

struct CoachButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var primary = true
    var clinician = false

    func makeBody(configuration: Configuration) -> some View {
        let fill = primary
            ? (configuration.isPressed ? CoachTokens.primaryPressed : CoachTokens.primary)
            : (configuration.isPressed ? CoachTokens.surfaceMuted : CoachTokens.surface)
        configuration.label
            .font((clinician ? CoachTokens.clinicianBody : CoachTokens.patientBody).weight(.semibold))
            .padding(.horizontal, CoachTokens.space3)
            .padding(.vertical, CoachTokens.space2)
            .frame(maxWidth: .infinity, minHeight: clinician ? CoachTokens.clinicianTarget : CoachTokens.patientTarget)
            .background(fill, in: RoundedRectangle(cornerRadius: CoachTokens.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: CoachTokens.controlRadius)
                    .strokeBorder(primary ? Color.clear : CoachTokens.primary)
            }
            .foregroundStyle(primary ? CoachTokens.surface : CoachTokens.primary)
            .opacity(isEnabled ? 1 : 0.55)
    }
}
