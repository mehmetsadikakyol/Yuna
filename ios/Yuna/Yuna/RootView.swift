import SwiftUI

struct RootView: View {

    @EnvironmentObject var appState: AppState

    var body: some View {
        ZStack {
            switch appState.route {
            case .start:
                StartAnimationView()
                
            case .welcome:
                WelcomeView()
                
            case .paywall:
                SubscriptionPaywallView()
                
            case .main:
                MainView()
                
            case .unity:
                MainView()
            }
        }.statusBarHidden(true)
    }
        
    
}
