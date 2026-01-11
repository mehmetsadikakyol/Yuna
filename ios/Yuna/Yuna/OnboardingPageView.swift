import SwiftUI
import StoreKit

struct OnboardingPageView: View {

    let page: OnboardingPage
    let index: Int
    let totalCount: Int
    let onContinue: () -> Void

    @State private var enableContinue = true
    
    private var titleView: some View {
        Text(page.title)
            .font(.system(size: 26, weight: .bold))
            .foregroundColor(.DefaultFontColor)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
    }

    
    private var descriptionView: some View {
        Text(page.description)
            .font(.system(size: 14))
            .foregroundColor(.DefaultFontColor)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
    }

    
    private var continueButton: some View {
        Button(action: onContinue) {
            Text(page.isFinal ? "Start Now" : "Continue")
                .font(.system(size: 18, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .foregroundColor(.SecondaryFontColor)
                .background(
                    LinearGradient(
                        colors: [.SellColor1, .SellColor2, .SellColor3],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .cornerRadius(16)
                .padding(.horizontal, 40)
        }
        .disabled(!enableContinue)
    }

    
    private var ratingView: some View {
        VStack {
            Image("ratingImage")
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 300)
        }
    }

    private func handleOnAppear() {
        if page.isRatingPage {
            requestRating()
            enableContinue = false

            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                enableContinue = true
            }
        }
    }

    private func requestRating() {
        if let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
            SKStoreReviewController.requestReview(in: scene)
        }
    }


    var body: some View {
        GeometryReader { geo in
            VStack {

                if page.isRatingPage {
                    ratingView
                } else {
                    LoopingVideoView(videoName: page.videoName!)
                        .frame(height: geo.size.height * 0.55)
                        .clipped()
                }

                Spacer()

                titleView

                if !page.description.isEmpty {
                    descriptionView
                }

                Spacer()

                continueButton
            }
            .padding(.bottom, 40)
            .onAppear {
                handleOnAppear()
            }
        }
    }
}
