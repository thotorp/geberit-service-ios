import SwiftUI
import UIKit

/// Light, dark, or as the phone. Kept on the phone.
enum Look: String, CaseIterable {
    case phone, light, dark

    static let key = "look"

    var title: String {
        switch self {
        case .phone: return tr("look.phone")
        case .light: return tr("look.light")
        case .dark: return tr("look.dark")
        }
    }

    /// On the window itself, so that messages and shared pages follow too.
    @MainActor
    func apply() {
        let style: UIUserInterfaceStyle = self == .phone ? .unspecified : self == .light ? .light : .dark
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}
