import UIKit

enum WindowSize {

    static var size: CGSize {
        guard let windowScene = UIApplication.shared
            .connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let window = windowScene.windows.first(where: { $0.isKeyWindow }) else {
            return .zero
        }
        return window.bounds.size
    }

    static var width: CGFloat {
        size.width
    }

    static var height: CGFloat {
        size.height
    }

    static var safeInsets: UIEdgeInsets {
        guard let windowScene = UIApplication.shared
            .connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let window = windowScene.windows.first(where: { $0.isKeyWindow }) else {
            return .zero
        }
        return window.safeAreaInsets
    }

    static var safeHeight: CGFloat {
        height - safeInsets.top - safeInsets.bottom
    }

    static var safeWidth: CGFloat {
        width - safeInsets.left - safeInsets.right
    }
}
