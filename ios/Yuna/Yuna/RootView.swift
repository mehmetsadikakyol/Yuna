import SwiftUI

struct RootView: View {

    @EnvironmentObject var appState: AppState

    var body: some View {
        switch appState.route {
        case .start:
            StartAnimationView()

        case .welcome:
            WelcomeView()

        case .paywall:
            SubscriptionView()

        case .main:
            MainView()
            
        case .unity:
            MainView()
        }
    }
}
