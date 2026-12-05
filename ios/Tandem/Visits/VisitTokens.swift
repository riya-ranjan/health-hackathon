import SwiftUI

enum VisitTokens {
    static let canvas = Color(hex: 0xF7F9F8)
    static let surface = Color(hex: 0xFFFFFF)
    static let mutedSurface = Color(hex: 0xEAF3F0)
    static let primary = Color(hex: 0x176B60)
    static let pressed = Color(hex: 0x12564D)
    static let text = Color(hex: 0x172B2B)
    static let muted = Color(hex: 0x526563)
    static let border = Color(hex: 0xD8E2DF)
    static let controlBorder = Color(hex: 0x758983)
    static let success = Color(hex: 0x176B48)
    static let successBackground = Color(hex: 0xE5F4EA)
    static let warning = Color(hex: 0x805000)
    static let warningBackground = Color(hex: 0xFFF3D6)
    static let danger = Color(hex: 0xA12632)
    static let dangerBackground = Color(hex: 0xFCE9EA)
    static let controlRadius: CGFloat = 10
    static let cardRadius: CGFloat = 16
    static let touchTarget: CGFloat = 48
    static let contentWidth: CGFloat = 760
}

struct VisitCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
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
    @ScaledMetric(relativeTo: .title2) private var size = 22.0

    var body: some View {
        Text(title).font(.system(size: size, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}
