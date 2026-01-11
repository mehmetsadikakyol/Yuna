import Foundation

struct OnboardingPage: Identifiable {
    let id = UUID()
    let title: String
    let description: String
    let videoName: String?
    let isFinal: Bool

    var isRatingPage: Bool {
        videoName == nil
    }
}
