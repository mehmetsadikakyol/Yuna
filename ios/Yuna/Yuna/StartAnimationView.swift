import SwiftUI

struct StartAnimationView: View {

    @EnvironmentObject var appState: AppState

    @State private var showIcon = false
    @State private var slideProgress: CGFloat = 0
    @State private var visibleIndex = -1
    @State private var showFooter = false

    private let letters = ["Y", "Yu", "Yun", "Yuna"]
    private let textWidth: CGFloat = 120

    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            VStack {
                Spacer()

                ZStack {
                    // 🔴 SLIDE CONTAINER (TEK VE TEMİZ)
                    HStack(spacing: 10) {

                        Image("appIconColored")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 76, height: 76)
                            .scaleEffect(showIcon ? 1 : 0.1)
                            .rotationEffect(showIcon ? .degrees(0) : .degrees(-180))
                            .opacity(showIcon ? 1 : 0)
                            .animation(.easeInOut(duration: 1.2), value: showIcon)
                            .offset(x: 40)

                        Color.clear
                            .frame(width: textWidth, height: 60)
                    }
                    .offset(x: 6 - 40 * slideProgress)
                    .offset(y: 80)

                    // 🔵 TEXT OVERLAY (SLIDE’A BAĞLI DEĞİL)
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

        // SLIDE (TEK ANİMASYON)
        withAnimation(.easeOut(duration: 1.5).delay(1.2)) {
            slideProgress = 1
        }

        // HARFLER
        for i in letters.indices {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2 + Double(i) * 0.2) {
                visibleIndex = i
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            showFooter = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            animationFinished()
        }
    }

    private func animationFinished() {
        
        if (appState.onboardingCompleted)
        {
            ProgressHUD.colorBackground = UIColor.init(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.3)
            ProgressHUD.colorHUD = UIColor.init(red: 26.0/255.0, green: 28.0/255.0, blue: 36.0/255.0, alpha: 1.0)
            ProgressHUD.colorProgress = .gray
            ProgressHUD.colorAnimation = .gray
            ProgressHUD.colorStatus = .white
            ProgressHUD.animate(NSLocalizedString("Loading profile", comment: "") + "...", interaction: false)
            
            Task {
                let proUser = await AppRepo.isProUser()
                DispatchQueue.main.async {
                    ProgressHUD.dismiss()
                    
                    if (proUser)
                    {
                        appState.route = .main
                    }
                    else
                    {
                        appState.route = .paywall
                    }
                }
            }
        }
        else {
            appState.route = .welcome
            
          
            
            
        }
        
    }
}
