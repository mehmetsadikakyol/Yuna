import SwiftUI
import StoreKit

struct WelcomeView: View {

    @EnvironmentObject var appState: AppState
    @State private var currentPage = 0

    private let pages: [OnboardingPage] = [
        OnboardingPage(
            title: NSLocalizedString("Smart AI Editing", comment: "") + ",\n" +
                   NSLocalizedString("Stunning Slideshow Videos", comment: ""),
            description: "",
            videoName: "onboarding_1",
            isFinal: false
        ),
        OnboardingPage(
            title: NSLocalizedString("Premium Assets & Music", comment: "") + "\n" +
                   NSLocalizedString("Perfect for Every Edit", comment: ""),
            description: "",
            videoName: "onboarding_2",
            isFinal: false
        ),
        OnboardingPage(
            title: NSLocalizedString("Help us improve", comment: ""),
            description:
                NSLocalizedString("Please support ClipIt by rating and recommending", comment: "") +
                "\n" +
                NSLocalizedString("to others on the App Store.", comment: ""),
            videoName: nil,
            isFinal: false
        ),
        OnboardingPage(
            title: NSLocalizedString("Create Like a Pro", comment: "") + "\n" +
                   NSLocalizedString("Unlock Your Potential", comment: ""),
            description: "",
            videoName: "onboarding_3",
            isFinal: true
        )
    ]

    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            TabView(selection: $currentPage) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                    OnboardingPageView(
                        page: page,
                        index: index,
                        totalCount: pages.count,
                        onContinue: {
                            handleContinue(for: index)
                        }
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // 🔴 SWIPE'I BURADA KAPATIYORUZ
            .gesture(
                DragGesture()
                    .onChanged { _ in }
            )
        }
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
