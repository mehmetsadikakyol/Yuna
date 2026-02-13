import SwiftUI

struct StartAnimationView: View {

    @EnvironmentObject var appState: AppState

    @State private var showIcon = false
    @State private var slideProgress: CGFloat = 0
    @State private var visibleIndex = -1
    @State private var showFooter = false

 
    // ✅ CHANGE THESE to your new asset names
    private let outerImageName = "appIconOut"   // spinning ring / outer
    private let innerImageName = "appIconIn" // static inner

    private let letters = ["Y", "Yu", "Yun", "Yuna"]
    private let textWidth: CGFloat = 120

    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            VStack {
                Spacer()

                ZStack {
                    // 🔴 SLIDE CONTAINER
                    HStack(spacing: 10) {

                        ZStack {
                            // OUTER: entrance rotate + infinite rotate
                            Image(outerImageName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 76, height: 76)
                                .scaleEffect(showIcon ? 1 : 0.1)
                                .rotationEffect(showIcon ? .degrees(0) : .degrees(720))
                                .opacity(showIcon ? 1 : 0)
                                .animation(.easeInOut(duration: 2.0), value: showIcon)
                             
                            // INNER: same scale/opacity, NO rotation
                            Image(innerImageName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 76, height: 76)
                                .scaleEffect(showIcon ? 1 : 0.1)
                                .opacity(showIcon ? 1 : 0)
                                .animation(.easeInOut(duration: 2.0), value: showIcon)
                        }
                        .offset(x: 40)

                        Color.clear
                            .frame(width: textWidth, height: 60)
                    }
                    .offset(x: 6 - 40 * slideProgress)
                    .offset(y: 80)

                    // 🔵 TEXT OVERLAY
                    ZStack(alignment: .leading) {
                        ForEach(letters.indices, id: \.self) { i in
                            Text(letters[i])
                                .font(.system(size: 48, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: textWidth, alignment: .leading)
                                .opacity(visibleIndex >= i ? 1 : 0)
                                .animation(nil, value: visibleIndex)
                        }
                    }
                    .offset(x: 76 + 1 - 40 * slideProgress, y: 80)
                }

                Spacer()

                VStack(spacing: 30) {
                    Image("imagenLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)

                    Text("Crafted for You")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .offset(y: showFooter ? -15 : 0)
                }
                .opacity(showFooter ? 1 : 0)
                .animation(.easeInOut(duration: 0.8), value: showFooter)
                .padding(.bottom, 60)
            }
        }
        .onAppear { runAnimation() }
    }

    private func runAnimation() {
        showIcon = true

        // SLIDE
        withAnimation(.easeOut(duration: 1.5).delay(2.0)) {
            slideProgress = 1
        }

        // LETTERS
        for i in letters.indices {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0 + Double(i) * 0.2) {
                visibleIndex = i
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            showFooter = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.8) {
            animationFinished()
        }
    }

    public func presentePaywall() {
        appState.route = .paywall
    }
    
    private func animationFinished() {
        if (appState.onboardingCompleted) {
            let p = AppRepo.cachedPlan()
            if (p != .free) {
                appState.route = .main
                
                let settings = YunaIdentity.getSettings()
                let avatarIndex = YunaAvatar.allCases.firstIndex(of: settings.avatar) ?? 0
                
                UnityBridge.shared.setActiveAvatarId(avatarIndex)
                UnityBridge.shared.showUnity()
                
                UnityBridge.shared.onShowPaywall = {
                    presentePaywall()
                }
                
            } else {
                appState.route = .paywall
            }
        } else {
            appState.route = .welcome
        }
    }
}
