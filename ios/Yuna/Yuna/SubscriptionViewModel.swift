import SwiftUI
import Combine

@MainActor
final class SubscriptionViewModel: ObservableObject {

    static let shared = SubscriptionViewModel()
    @Published var selected: PurchaseType = .weeklyDirect
    
    enum PurchaseType {
        case weekly
        case weeklyDirect
        case yearly
        case yearlyDirect
    }

    // MARK: - UI State
    @Published var selectedPurchaseType: PurchaseType = .weekly
    @Published var freeTrialEnabled: Bool = true
    @Published var isLoading: Bool = false
    @Published var showAlert: Bool = false
    @Published var alertTitle: String = ""
    @Published var alertMessage: String = ""

    // MARK: - Prices (ProjectEditViewController mirror)
    @Published var priceWeekly: String = ""
    @Published var priceWeeklyDirect: String = ""
    @Published var priceYearly: String = ""
    @Published var priceYearlyDirect: String = ""
    @Published var priceTrialWeekly: String = ""
    @Published var priceTrialYearly: String = ""

    init() {
        Task {
            //await SubscriptionViewController.checkPrices()
            refreshFromGlobals()
        }
    }

    // UIKit’te refreshUI() ne yapıyorsa aynısı
    func refreshFromGlobals() {
        priceWeekly = AppRepo.priceWeekly
        priceYearly = AppRepo.priceYearly
   
        priceWeeklyDirect = AppRepo.priceWeeklyDirect
        priceYearlyDirect = AppRepo.priceYearlyDirect
        
        priceTrialWeekly = AppRepo.priceTrialWeekly
        priceTrialYearly = AppRepo.priceTrialYearly
    }

    // MARK: - Actions

    func purchaseSelected() {
        isLoading = true

        let purchaseId: String
        switch selectedPurchaseType {
        case .weekly:
            purchaseId = AppRepo.purchaseWeekly
        case .weeklyDirect:
            purchaseId = AppRepo.purchaseWeeklyDirect
        case .yearly:
            purchaseId = AppRepo.purchaseYearly
        case .yearlyDirect:
            purchaseId = AppRepo.purchaseYearlyDirect
        }

        //AppRepo.purchase(purchaseId)
    }

    func restore() {
        isLoading = true
        //SubscriptionViewController().restorePurchases()
    }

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
