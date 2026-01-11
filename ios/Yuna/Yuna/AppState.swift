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

    @Published var route: Route = .start
    
    @Published var shouldShowPaywall: Bool = true
    
    
    @Published var onboardingCompleted: Bool {
        didSet {
            UserDefaults.standard.set(onboardingCompleted, forKey: "Onboarding_Completed")
        }
    }

    @Published var hasSubscription: Bool = false

    init() {
        self.onboardingCompleted = UserDefaults.standard.bool(forKey: "Onboarding_Completed")
    }
}


