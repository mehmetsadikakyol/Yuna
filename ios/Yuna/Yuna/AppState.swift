import Foundation
import Combine

enum AppFlow {
    case startAnimation
    case onboarding
    case paywall
    case main
}

final class AppState: ObservableObject {
    @Published var flow: AppFlow = .startAnimation
}
