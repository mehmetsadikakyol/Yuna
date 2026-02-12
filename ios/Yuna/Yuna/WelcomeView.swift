import SwiftUI
import StoreKit

struct WelcomeView: View {

    @EnvironmentObject var appState: AppState
    @State private var currentPage = 0

    private let pages: [OnboardingPage] = [
        OnboardingPage(
            title: NSLocalizedString("Your AI Companion", comment: "") + ",\n" +
                   NSLocalizedString("Anytime You Need", comment: ""),
            description: "",
            videoName: "onboarding_1",
            isFinal: false
        ),
        OnboardingPage(
            title: NSLocalizedString("Real Voice Conversations,", comment: "") + "\n" +
                   NSLocalizedString("That Feel Human", comment: ""),
            description: "",
            videoName: "onboarding_2",
            isFinal: false
        ),
        OnboardingPage(
            title: NSLocalizedString("Help us improve", comment: ""),
            description:
                NSLocalizedString("Please support Yuna by rating and recommending", comment: "") +
                "\n" +
                NSLocalizedString("to others on the App Store.", comment: ""),
            videoName: nil,
            isFinal: false
        ),
        OnboardingPage(
            title: NSLocalizedString("More Than Just Chat.", comment: "") + "\n" +
                   NSLocalizedString("Explore, Learn & Have Fun.", comment: ""),
            description: "",
            videoName: "onboarding_3",
            isFinal: true
        )
    ]

    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            LockedPageViewController(
                           pages: pages.enumerated().map { index, page in
                               OnboardingPageView(
                                   page: page,
                                   index: index,
                                   totalCount: pages.count,
                                   onContinue: {
                                       handleContinue(for: index)
                                   }
                               )
                           },
                           currentPage: $currentPage
                       )
           
        }.ignoresSafeArea(edges: .top)
        .statusBarHidden(true)
    }

    private func handleContinue(for index: Int) {
        if pages[index].isFinal {
            UserDefaults.standard.set(true, forKey: "Onboarding_Completed")
            appState.route = .paywall
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                currentPage += 1
            }
        }
    }
}
