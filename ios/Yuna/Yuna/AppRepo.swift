//
//  AppRepo.swift
//  Yuna
//
//  Updated: Plus/Pro backend-managed subscriptions (Option A)
//  ✅ Client uses ONLY: POST /iap/claim
//  - Purchase/Restore -> claim -> cache plan
//  - App open / paywall open -> (optional) claim (if receipt exists) to refresh plan
//

import SwiftUI
import StoreKit
import SwiftyStoreKit

// MARK: - Receipt refresh (unchanged)
final class ReceiptRefreshDelegateWrapper: NSObject, SKRequestDelegate {
    let completion: () -> Void

    init(completion: @escaping () -> Void) {
        self.completion = completion
    }

    func requestDidFinish(_ request: SKRequest) {
        completion()
    }

    func request(_ request: SKRequest, didFailWithError error: Error) {
        completion()
    }
}

final class SubscriptionManager: NSObject {
    static let shared = SubscriptionManager()

    func refreshReceipt() async {
        await withCheckedContinuation { continuation in
            let request = SKReceiptRefreshRequest()
            let delegate = ReceiptRefreshDelegateWrapper {
                continuation.resume()
            }
            objc_setAssociatedObject(request, "delegate", delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            request.delegate = delegate
            request.start()
        }
    }
}

// MARK: - AppRepo
final class AppRepo {

    // MARK: - Plans
    enum Plan: String, Codable {
        case free
        case plus
        case pro

        var displayTitle: String {
            switch self {
            case .free: return "Free"
            case .plus: return "Plus"
            case .pro:  return "Pro"
            }
        }
    }

    // MARK: - Product IDs (StoreKit)
    static let productPlus = "com.coreapps.yuna.plus"
    static let productPro  = "com.coreapps.yuna.pro"

    // MARK: - Prices (shown in UI)
    static var pricePlus: String = ""
    static var pricePro: String = ""

    // MARK: - Manual Pro (keep)
    // UserDefaults key: manualProExpiryDate -> Date
    // if Date() < expiry => treat as PRO regardless of server
    static func isManualProActive() -> Bool {
        if let expiry = UserDefaults.standard.object(forKey: "manualProExpiryDate") as? Date {
            return Date() < expiry
        }
        return false
    }

    // MARK: - Cached plan (server)
    private static let udPlanKey = "yuna_plan_cached"

    static func cachedPlan() -> Plan {
        if isManualProActive() { return .pro }
        let raw = (UserDefaults.standard.string(forKey: udPlanKey) ?? "free").lowercased()
        return Plan(rawValue: raw) ?? .free
    }

    static func setCachedPlan(_ plan: Plan) {
        UserDefaults.standard.set(plan.rawValue, forKey: udPlanKey)
    }

    // MARK: - Backend endpoints (Option A)
    private static let baseURL = "https://yuna-api.coreapps.co"
    private static let pathClaim = "/iap/claim" // ✅ backend'deki gerçek endpoint

    // ✅ Client auth token (backend Bearer auth)
    static var appAuthToken: String {
        return "<APP_AUTH_TOKEN>"
    }

    // MARK: - Existing misc helper (unchanged)
    public static func checkFixed() -> Bool {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "MM/dd/yyyy"

        let calendar = Calendar.current
        let flags: Set<Calendar.Component> = [.day, .month, .year]
        let components = calendar.dateComponents(flags, from: Date())

        if let today = calendar.date(from: components),
           let someDate = dateFormatter.date(from: "02/09/2026"),
           someDate.timeIntervalSince(today).sign == .minus {
            return true
        } else {
            return false
        }
    }

    // MARK: - Public: gating
    static func isProUser(appState: AppState) async -> Bool {
        if isManualProActive() { return true }

        let p = cachedPlan()
        if p == .pro { return true }

        // Try claim once (receipt varsa planı günceller)
        await claimWithServer(appState: appState, allowReceiptRefresh: false)
        return cachedPlan() == .pro
    }

    static func isPlusOrPro(appState: AppState) async -> Bool {
        if isManualProActive() { return true }

        let p = cachedPlan()
        if p == .plus || p == .pro { return true }

        await claimWithServer(appState: appState, allowReceiptRefresh: false)
        let p2 = cachedPlan()
        return p2 == .plus || p2 == .pro
    }

    // MARK: - Prices
    static func checkPrices() async {
        await getInfo(productPlus)
        await getInfo(productPro)
    }

    private static func getInfo(_ productId: String) async {
        await withCheckedContinuation { continuation in
            SwiftyStoreKit.retrieveProductsInfo([productId]) { result in
                if let product = result.retrievedProducts.first {
                    let priceString = product.localizedPrice ?? ""
                    if productId == productPlus {
                        pricePlus = priceString
                    } else if productId == productPro {
                        pricePro = priceString
                    }
                }
                continuation.resume()
            }
        }
    }

    // MARK: - Purchase / Restore
    static func purchasePlus(appState: AppState) async {
        await purchase(productPlus, appState: appState)
    }

    static func purchasePro(appState: AppState) async {
        await purchase(productPro, appState: appState)
    }

    static func restorePurchases(appState: AppState) async {
        await withCheckedContinuation { continuation in
            SwiftyStoreKit.restorePurchases(atomically: true) { results in

                for purchase in results.restoredPurchases where purchase.needsFinishTransaction {
                    SwiftyStoreKit.finishTransaction(purchase.transaction)
                }

                if results.restoreFailedPurchases.count > 0 {
                    DispatchQueue.main.async {
                        showMessage(
                            question: NSLocalizedString("Restore failed", comment: ""),
                            text: NSLocalizedString("Unknown error. Please contact support.", comment: ""),
                            showCancel: false
                        ) { _ in
                            ProgressHUD.dismiss()
                        }
                    }
                    continuation.resume()
                    return
                }

                Task {
                    // ✅ Restore sonrası: receipt refresh + claim
                    await claimWithServer(appState: appState, allowReceiptRefresh: true)

                    DispatchQueue.main.async {
                        showMessage(
                            question: NSLocalizedString("Purchases Restored", comment: ""),
                            text: NSLocalizedString("Your subscription status has been refreshed.", comment: ""),
                            showCancel: false
                        ) { _ in
                            appState.route = .main
                            ProgressHUD.dismiss()
                        }
                    }
                    continuation.resume()
                }
            }
        }
    }

    private static func purchase(_ productId: String, appState: AppState) async {
        await withCheckedContinuation { continuation in
            SwiftyStoreKit.purchaseProduct(productId, atomically: true) { result in

                if case .success(let purchase) = result {
                    if purchase.needsFinishTransaction {
                        SwiftyStoreKit.finishTransaction(purchase.transaction)
                    }

                    Task {
                        // ✅ Purchase sonrası: receipt refresh + claim
                        await claimWithServer(appState: appState, allowReceiptRefresh: true)

                        DispatchQueue.main.async {
                            showMessage(
                                question: NSLocalizedString("Thank you", comment: ""),
                                text: NSLocalizedString("Your purchase was successful.", comment: ""),
                                showCancel: false
                            ) { _ in
                                appState.route = .main
                                ProgressHUD.dismiss()
                            }
                        }

                        continuation.resume()
                    }
                    return
                }

                switch result {
                case .error(let error):
                    print("Purchase Failed:", error)
                    DispatchQueue.main.async {
                        showMessage(
                            question: NSLocalizedString("Purchase failed", comment: ""),
                            text: NSLocalizedString("Unknown error. Please contact support.", comment: ""),
                            showCancel: false
                        ) { _ in
                            ProgressHUD.dismiss()
                        }
                    }
                    continuation.resume()

                case .deferred:
                    DispatchQueue.main.async {
                        appState.route = .main
                        ProgressHUD.dismiss()
                    }
                    continuation.resume()

                default:
                    continuation.resume()
                }
            }
        }
    }

    // MARK: - Server: claim (the only call)
    /// - allowReceiptRefresh: purchase/restore sonrası true; app açılışında false (hızlı)
    @discardableResult
    static func claimWithServer(appState: AppState, allowReceiptRefresh: Bool) async -> Plan? {
        if isManualProActive() {
            setCachedPlan(.pro)
            return .pro
        }

        let userId = (appState.userId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if userId.isEmpty { return nil }

        // receipt base64
        var receiptB64 = readReceiptBase64()
        if (receiptB64 == nil || receiptB64!.isEmpty), allowReceiptRefresh {
            await SubscriptionManager.shared.refreshReceipt()
            receiptB64 = readReceiptBase64()
        }

        // Receipt yoksa claim anlamsız -> silent return
        guard let receipt = receiptB64, !receipt.isEmpty else { return nil }
        guard let url = URL(string: baseURL + pathClaim) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let token = appAuthToken
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "userId": userId,
            "receipt": receipt
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code < 200 || code >= 300 { return nil }

            // Expected minimal: { "plan": "free"|"plus"|"pro" }
            // (Backend ekstra alan dönse bile burada umursamıyoruz)
            if let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let p = String(obj["plan"] as? String ?? "free").lowercased()
                if let plan = Plan(rawValue: p) {
                    setCachedPlan(plan)
                    return plan
                }
            }
            return nil
        } catch {
            return nil
        }
    }

    private static func readReceiptBase64() -> String? {
        guard let url = Bundle.main.appStoreReceiptURL,
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return data.base64EncodedString()
    }

    // MARK: - UI helpers (unchanged)
    static func showMessage(question: String, text: String, showCancel: Bool, completion: @escaping (_ result: Bool) -> Void) {
        let alert = AVmixAlertViewController(
            title: question,
            message: text,
            showCancel: showCancel,
            okColor: UIColor(red: 0.0/255.0, green: 202.0/255.0, blue: 255.0/255.0, alpha: 1.0),
            cancelColor: UIColor(red: 210.0/255.0, green: 210.0/255.0, blue: 210.0/255.0, alpha: 1.0)
        ) { result in
            completion(result)
        }

        if let topVC = UIApplication.shared.topMostViewController() {
            topVC.present(alert, animated: true)
        }
    }
}
