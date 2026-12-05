import SwiftUI

enum CoachTokens {
    static let canvas = Theme.ground
    static let surface = Theme.card
    static let surfaceMuted = Theme.mutedSurface
    static let primary = Theme.primary
    static let primaryPressed = Theme.primaryPressed
    static let text = Theme.ink
    static let muted = Theme.muted
    static let border = Theme.hairline
    static let controlBorder = Theme.controlBorder
    static let warning = Theme.warning
    static let warningBackground = Theme.warningBackground
    static let danger = Theme.danger
    static let dangerBackground = Theme.dangerBackground

    static let space1 = Theme.space1
    static let space2 = Theme.space2
    static let space3 = Theme.space3
    static let space4 = Theme.space4
    static let space6 = Theme.space6
    static let space8 = Theme.space8
    static let controlRadius = Theme.controlRadius
    static let cardRadius = Theme.cardRadius
    static let patientTarget = Theme.patientTarget
    static let clinicianTarget: CGFloat = 44
    static let patientWidth = Theme.patientWidth

    static let label = PatientTypography.label
    static let labelStrong = PatientTypography.labelStrong
    static let patientBody = PatientTypography.body
    static let patientBodyMedium = PatientTypography.bodyMedium
    static let patientBodyStrong = PatientTypography.bodyStrong
    static let section = PatientTypography.section
    static let page = PatientTypography.page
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
            .font(clinician ? PatientTypography.font(16, .semibold, relativeTo: .callout) : CoachTokens.patientBodyStrong)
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
