import SwiftUI
import UIKit

enum PatientTypography {
    enum Weight: String {
        case regular = "IBMPlexSans"
        case medium = "IBMPlexSans-Medm"
        case semibold = "IBMPlexSans-SmBld"
        case bold = "IBMPlexSans-Bold"
    }

    static let body = font(18)
    static let bodyMedium = font(18, .medium)
    static let bodyStrong = font(18, .semibold)
    static let label = font(15, relativeTo: .subheadline)
    static let labelStrong = font(15, .semibold, relativeTo: .subheadline)
    static let section = font(20, .semibold, relativeTo: .title2)
    static let page = font(30, .bold, relativeTo: .largeTitle)

    static func font(_ size: CGFloat, _ weight: Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    @MainActor
    static func styleNavigationChrome() {
        if let title = UIFont(name: Weight.semibold.rawValue, size: 17) {
            UINavigationBar.appearance().titleTextAttributes = [
                .font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: title)
            ]
        }
        if let tab = UIFont(name: Weight.medium.rawValue, size: 10) {
            let attributes = [NSAttributedString.Key.font: UIFontMetrics(forTextStyle: .caption2).scaledFont(for: tab)]
            UITabBarItem.appearance().setTitleTextAttributes(attributes, for: .normal)
            UITabBarItem.appearance().setTitleTextAttributes(attributes, for: .selected)
        }
    }
}
