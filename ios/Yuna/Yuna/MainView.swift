import SwiftUI

struct MainView: View {

    @EnvironmentObject var appState: AppState
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Color.appBackgroundColor
                .ignoresSafeArea()

            VStack {
                // Top bar
                HStack {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(12)
                            .contentShape(Rectangle())
                    }

                    Spacer()
                }
                .padding(.top, 8)
                .padding(.horizontal, 8)

                Spacer()

                // Start Button (center)
                Button {
                    //appState.route = .unity
                    if let topVC = UIApplication.shared.topMostViewController() {
                           UnityBridge.shared.presentUnity(from: topVC)
                       }
                    
                } label: {
                    Text("Start")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.black)
                        .frame(width: 220, height: 56)
                        .background(
                            LinearGradient(
                                colors: [.yellow, .orange, .pink],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .cornerRadius(16)
                }

                Spacer()
            }
        }
        .statusBarHidden(true)
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(appState)
        }
    }
}
