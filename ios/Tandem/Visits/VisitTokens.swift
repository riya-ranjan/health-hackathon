import SwiftUI

enum VisitTokens {
    static let canvas = Theme.ground
    static let surface = Theme.card
    static let mutedSurface = Theme.mutedSurface
    static let primary = Theme.primary
    static let pressed = Theme.primaryPressed
    static let text = Theme.ink
    static let muted = Theme.muted
    static let border = Theme.hairline
    static let controlBorder = Theme.controlBorder
    static let success = Theme.green
    static let successBackground = Theme.successBackground
    static let warning = Theme.warning
    static let warningBackground = Theme.warningBackground
    static let danger = Theme.danger
    static let dangerBackground = Theme.dangerBackground
    static let controlRadius = Theme.controlRadius
    static let cardRadius = Theme.cardRadius
    static let touchTarget = Theme.patientTarget
    static let contentWidth = Theme.patientWidth
    static let body = PatientTypography.body
    static let bodyStrong = PatientTypography.bodyStrong
    static let label = PatientTypography.label
    static let labelStrong = PatientTypography.labelStrong
    static let section = PatientTypography.section
    static let page = PatientTypography.page
    static let appointmentTitle = PatientTypography.font(20, .semibold, relativeTo: .title3)
}

struct VisitCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(Theme.space4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(VisitTokens.surface, in: RoundedRectangle(cornerRadius: VisitTokens.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: VisitTokens.cardRadius)
                    .strokeBorder(VisitTokens.border)
                    .allowsHitTesting(false)
            }
    }
}

struct VisitSectionTitle: View {
    let title: String
    var body: some View {
        Text(title).font(VisitTokens.section)
            .accessibilityAddTraits(.isHeader)
    }
}
