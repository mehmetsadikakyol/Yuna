import SwiftUI
import Combine

@MainActor
final class SubscriptionViewModel: ObservableObject {

    static let shared = SubscriptionViewModel()
  
    // MARK: - UI State
    @Published var selectedPurchaseType: PurchaseType = .weeklyDirect
    @Published var freeTrialEnabled: Bool = false
  
  // MARK: - Actions

    func selectWeekly() {
        selectedPurchaseType = freeTrialEnabled ? .weekly : .weeklyDirect
    }

    func selectYearly() {
        selectedPurchaseType = freeTrialEnabled ? .yearly : .yearlyDirect
    }

    func toggleFreeTrial() {
        freeTrialEnabled.toggle()
        selectedPurchaseType = freeTrialEnabled ? .weekly : .weeklyDirect
    }
}
