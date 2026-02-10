import Foundation
import Combine

final class AppState: ObservableObject {

    enum Route {
        case start
        case welcome
        case paywall
        case main
        case unity
    }

    // MARK: - Routing
    @Published var route: Route = .start
    @Published var shouldShowPaywall: Bool = true

    // MARK: - Onboarding
    @Published var onboardingCompleted: Bool {
        didSet {
            UserDefaults.standard.set(onboardingCompleted, forKey: "Onboarding_Completed")
        }
    }

    // MARK: - Subscription (server truth)
    @Published var hasSubscription: Bool = false

    // MARK: - User Identity (🔥 SINGLE SOURCE OF TRUTH)
    let userId: String

    init() {
        self.onboardingCompleted = UserDefaults.standard.bool(
            forKey: "Onboarding_Completed"
        )

        // ✅ KEYCHAIN-BASED USER ID
        self.userId = YunaIdentity.getOrCreateUserId()
    }
}
