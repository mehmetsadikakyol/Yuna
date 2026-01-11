import SwiftUI

struct RootView: View {

    @EnvironmentObject var appState: AppState

    var body: some View {
        switch appState.flow {
        case .startAnimation:
            StartAnimationView()

        case .onboarding:
            WelcomeView()

        case .paywall:
            SubscriptionView()

        case .main:
            MainView()
        }
    }
}
