import SwiftUI

struct SubscriptionView: View {

    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack {
            Spacer()

            Text("Go Premium")
                .font(.largeTitle)

            Spacer()

            Button("Subscribe") {
                appState.route = .main
            }
            .padding()
        }
    }
}
