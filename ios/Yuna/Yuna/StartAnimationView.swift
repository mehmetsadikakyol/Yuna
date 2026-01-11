import SwiftUI

struct StartAnimationView: View {

    @EnvironmentObject var appState: AppState

    // MARK: - Animation States
    @State private var showIcon = false
    @State private var revealIndex = 0
    @State private var shiftLeft = false
    @State private var showFooter = false

    private let appNameLetters = ["C", "Cl", "Cli", "Clip", "ClipI", "ClipIt"]

    var body: some View {
        ZStack {
            Color.appBackgroundColor
                .ignoresSafeArea()

            VStack {
                Spacer()

                HStack(spacing: -2) {

                    // App Icon
                    Image("appIconColored")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 76, height: 76)
                        .opacity(showIcon ? 1 : 0)
                        .scaleEffect(showIcon ? 1 : 0.1)
                        .rotationEffect(showIcon ? .degrees(0) : .degrees(-180))
                        .offset(x: shiftLeft ? -40 : 0)
                        .animation(.easeInOut(duration: 1.2), value: showIcon)
                        .animation(.easeOut(duration: 1.4), value: shiftLeft)

                    // Animated Text
                    ZStack {
                        ForEach(appNameLetters.indices, id: \.self) { index in
                            Text(appNameLetters[index])
                                .font(.system(size: 48, weight: .bold))
                                .foregroundColor(.white)
                                .opacity(revealIndex >= index ? 1 : 0)
                                .offset(x: shiftLeft ? -40 : 0)
                                .animation(.easeInOut(duration: 0.2), value: revealIndex)
                                .animation(.easeOut(duration: 1.4), value: shiftLeft)
                        }
                    }
                }

                Spacer()

                VStack(spacing: 12) {
                    Image("imagenLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)
                        .opacity(showFooter ? 1 : 0)

                    Text("Crafted for You")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .opacity(showFooter ? 1 : 0)
                        .offset(y: showFooter ? -15 : 0)
                }
                .padding(.bottom, 90)
                .animation(.easeInOut(duration: 0.8), value: showFooter)
            }
        }
        .onAppear {
            runAnimation()
        }
    }

    // MARK: - Animation Flow

    private func runAnimation() {

        // Icon
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            showIcon = true
        }

        // Letters reveal
        for i in 0..<appNameLetters.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + Double(i) * 0.2) {
                revealIndex = i
            }
        }

        // Slide left
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            shiftLeft = true
        }

        // Footer
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            showFooter = true
        }

        // Finish
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            animationFinished()
        }
    }

    // MARK: - Routing

    private func animationFinished() {

        if !appState.onboardingCompleted {
            appState.route = .welcome
        } else if appState.shouldShowPaywall {
            appState.route = .paywall
        } else {
            appState.route = .unity
        }
    }
}
