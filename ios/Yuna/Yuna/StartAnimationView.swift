import SwiftUI

struct StartAnimationView: View {

    @EnvironmentObject var appState: AppState

    // MARK: - States
    @State private var showIcon = false
    @State private var shiftLeft = false
    @State private var showFooter = false
    @State private var visibleIndex = -1

    private let letters = ["Y", "Yu", "Yun", "Yuna"]

    // 🔴 SABİT TEXT WIDTH (en uzun kelime)
    private let textWidth: CGFloat = 120

    var body: some View {
        ZStack {
            Color.appBackgroundColor
                .ignoresSafeArea()

            VStack {
                Spacer()

                // MARK: - ICON + TEXT
                HStack(spacing: 80) {

                    Image("appIconColored")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 76, height: 76)
                        .opacity(showIcon ? 1 : 0)
                        .scaleEffect(showIcon ? 1 : 0.1)
                        .rotationEffect(showIcon ? .degrees(0) : .degrees(-180))
                        .animation(.easeInOut(duration: 1.2), value: showIcon)
                        .offset(x: 80)

                    // 🔵 TEXT CONTAINER
                    ZStack(alignment: .leading) {
                        ForEach(letters.indices, id: \.self) { index in
                            Text(letters[index])
                                .font(.system(size: 48, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: textWidth, alignment: .leading)
                                .opacity(visibleIndex >= index ? 1 : 0)
                                .animation(.easeInOut(duration: 0.2), value: visibleIndex)
                        }
                    }
                }
                // 🔴 TEK SLIDE – ASLA PARÇALANMAZ
                .offset(x: shiftLeft ? -40 : 0)
                .offset(y: 60)
                .animation(.easeOut(duration: 1.5), value: shiftLeft)

                Spacer()

                // MARK: - FOOTER
                VStack(spacing: 30) {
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
                .padding(.bottom, 60)
                .animation(.easeInOut(duration: 0.8), value: showFooter)
            }
        }
        .onAppear {
            runAnimation()
        }
    }

    // MARK: - FLOW
    private func runAnimation() {

        showIcon = true

        // SLIDE – 1 KEZ
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            shiftLeft = true
        }

        // ALPHA – İÇ İÇE
        for i in letters.indices {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.2) {
                visibleIndex = i
            }
        }

        // Footer
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            showFooter = true
        }

        // Finish
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            animationFinished()
        }
    }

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
