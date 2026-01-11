import SwiftUI

struct StartAnimationView: View {

    @EnvironmentObject var appState: AppState

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 16) {
                Text("YUNA")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundColor(.white)

                Text("by CoreApps")
                    .font(.system(size: 14))
                    .foregroundColor(.gray)
            }
        }
        .onAppear {
            startAnimationFlow()
        }
    }

    private func startAnimationFlow() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            // ŞİMDİLİK onboarding'e geçelim
            appState.flow = .onboarding
        }
    }
}
