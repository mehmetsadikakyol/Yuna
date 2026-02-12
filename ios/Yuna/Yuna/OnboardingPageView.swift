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
            .lineSpacing(9) // 👈 6–12 arası ideal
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
                .opacity(enableContinue ? 1.0 : 0.5)
                .animation(.easeInOut(duration: 0.25), value: enableContinue)
        }
        .disabled(!enableContinue)
        .padding(.horizontal, 40)
    }


    
    private var ratingView: some View {
        Image("ratingImage")
            .resizable()
            .scaledToFit()
            .frame(
                maxWidth: WindowSize.width
            )
            .ignoresSafeArea(edges: .top)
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
            AppStore.requestReview(in: scene)
        }
    }

    private var videoSize: (width: CGFloat, height: CGFloat) {

        var h = (WindowSize.width * 6) / 4
        h = min(h, WindowSize.height - 200)

        let w = (h / 6) * 4

        return (w, h)
    }
    
    private var videoSection: some View {
        ZStack(alignment: .bottom) {

            
            LoopingVideoView(videoName: page.videoName!).ignoresSafeArea(edges: .top)
                       .frame(width: videoSize.width, height: videoSize.height)
                      
            // Gradient (last %20)
            LinearGradient(
                colors: [
                    Color.clear,
                    Color.appBackgroundColor
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: videoSize.height * 0.25)
        }
        .frame(width: videoSize.width, height: videoSize.height)// ✅ container da kesin
    }

    

    var body: some View {
            VStack(spacing: 0) {

                if page.isRatingPage {
                    ratingView
                } else {
                    videoSection
                }

                Spacer()

                titleView.padding(.top, -40)

                if !page.description.isEmpty {
                    descriptionView
                        .padding(.top, 12)
                }

                Spacer()

                continueButton
                    .padding(.bottom, 40)
            }
            .background(Color.appBackgroundColor)
            .onAppear {
                handleOnAppear()
            }
        }
    }
