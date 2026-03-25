//
//  AppRepo.swift
//  Yuna
//
//  ✅ StoreKit 2 + Backend-managed subscriptions
//  ✅ Client uses ONLY: POST /iap/claim
//
//  Purchase: Product.purchase() -> VerificationResult.jwsRepresentation -> /iap/claim -> cache plan
//  Restore:  AppStore.sync() + Transaction.currentEntitlements -> result.jwsRepresentation -> /iap/claim
//  App open/paywall: Transaction.currentEntitlements -> claim -> cache plan
//

import Foundation
import StoreKit
import SwiftUI

final class AppRepo {

    // MARK: - Plans
    enum Plan: String, Codable, Hashable {
        case free, plus, pro, ultra

        var displayTitle: String {
            switch self {
            case .free: return "Free"
            case .plus: return "Plus Weekly"
            case .pro:  return "Pro Weekly"
            case .ultra:  return "Ultra Weekly"
            }
        }

        /// Plan hiyerarşisi
        var level: Int {
            switch self {
            case .free:  return 0
            case .plus:  return 1
            case .pro:   return 2
            case .ultra: return 3
            }
        }
        
        var productId: String {
            switch self {
            case .free:  return "com.coreapps.yuna.free"
            case .plus:  return "com.coreapps.yuna.plus"
            case .pro:   return "com.coreapps.yuna.pro"
            case .ultra: return "com.coreapps.yuna.ultra"
            }
        }
        
        
    }

    // MARK: - Product IDs
    static let productPlus = "com.coreapps.yuna.plus"
    static let productPro  = "com.coreapps.yuna.pro"
    static let productUltra  = "com.coreapps.yuna.ultra"
    
    

    // MARK: - Prices (UI)
    static var pricePlus: String = ""
    static var pricePro: String = ""
    static var priceUltra: String = ""
    
    static var activePlan: Plan = .free

    // MARK: - Plan limits (fetched from /credits)
    static var planVoiceLimits: [String: Int] = [:]
    static var planTextLimits: [String: Int] = [:]

    static func voiceLimit(for plan: Plan) -> Int {
        return planVoiceLimits[plan.rawValue] ?? defaultVoiceLimit(for: plan)
    }

    static func textLimit(for plan: Plan) -> Int {
        return planTextLimits[plan.rawValue] ?? defaultTextLimit(for: plan)
    }

    private static func defaultVoiceLimit(for plan: Plan) -> Int {
        switch plan {
        case .ultra: return 30000
        case .pro:   return 11000
        case .plus:  return 5000
        case .free:  return 500
        }
    }

    private static func defaultTextLimit(for plan: Plan) -> Int {
        switch plan {
        case .ultra: return 1000
        case .pro:   return 250
        case .plus:  return 100
        case .free:  return 25
        }
    }

    // MARK: - Manual Pro (keep)
    static func isManualProActive() -> Bool {
        if let expiry = UserDefaults.standard.object(forKey: "manualProExpiryDate") as? Date {
            return Date() < expiry
        }
        return false
    }

    // MARK: - Cached plan
    private static let udPlanKey = "yuna_plan_cached"

    static func cachedPlan() -> Plan {
        return activePlan
    }

    static func setCachedPlan(_ plan: Plan) {
        activePlan = plan
    }

    // MARK: - Backend
    private static let baseURL = "https://yuna-api.coreapps.co"
    private static let pathClaim = "/iap/claim"

    static var appAuthToken: String {
        // sende sabit token var
        return "<APP_AUTH_TOKEN>"
    }

  
    // MARK: - Prices
    static func checkPrices() async {
        do {
            let products = try await Product.products(for: [productPlus, productPro, productUltra])
            for p in products {
                if p.id == productPlus { pricePlus = p.displayPrice }
                if p.id == productPro  { pricePro  = p.displayPrice }
                if p.id == productUltra  { priceUltra  = p.displayPrice }
            }
        } catch {
            // silent
        }
    }

    // MARK: - Purchase
    static func purchasePlus(appState: AppState) async {
        await purchase(productId: productPlus, appState: appState)
    }

    static func purchasePro(appState: AppState) async {
        await purchase(productId: productPro, appState: appState)
    }
    
    static func purchaseUltra(appState: AppState) async {
        await purchase(productId: productUltra, appState: appState)
    }

    @MainActor
    private static func purchase(productId: String, appState: AppState) async {
        print("IAP: purchase() start productId=\(productId)")

        if isManualProActive() {
            print("IAP: manual pro active -> return")
            setCachedPlan(.pro)
            return
        }

        let userId = YunaIdentity.getOrCreateUserId()
        guard !userId.isEmpty else {
            print("IAP: userId empty -> return")
            return
        }
        print("IAP: userId=\(userId)")

        
        let token = UUID(uuidString: userId)
        print("IAP: token parsed? \(token != nil)")

        await drainUnfinishedTransactions()
        
        do {
            print("IAP: fetching products...")
            let products = try await Product.products(for: [productId])
            print("IAP: products.count=\(products.count) ids=\(products.map{$0.id})")

            guard let product = products.first else {
                print("IAP: product not found -> return")
                return
            }

            // ✅ 1) Purchase (sen tokensiz bırakmak istiyorsun -> öyle kalsın)
            print("IAP: calling product.purchase() ...")
            let result = try await product.purchase()
            print("IAP: purchase() returned: \(result)")

            switch result {
            case .success(let verificationResult):
                print("IAP: success -> verificationResult received")
                switch verificationResult {
                case .verified(let transaction):
                    print("IAP: verified transaction productId=\(transaction.productID)")

                    // ✅ Claim (server)
                    let jws = verificationResult.jwsRepresentation
                    print("IAP signedTransactionInfo=\(jws)")
                    if let _ = await claimSignedTransactionInfo(
                        userId: userId,
                        signedTransactionInfo: jws
                    ) {
                        await transaction.finish()
                    } else {
                        print("IAP claim failed — will retry via entitlement listener")
                        return
                    }

                    // ✅ converge
                    _ = await claimCurrentEntitlements()
                  
                case .unverified(_, let err):
                    print("IAP: unverified err=\(err)")
                }

            case .pending:
                print("IAP: pending")
            case .userCancelled:
                print("IAP: userCancelled")
            @unknown default:
               ProgressHUD.dismiss()
                AppRepo.showMessage(question: NSLocalizedString("Failed", comment: ""), text: NSLocalizedString("Unknown error. Please contact support.", comment: ""), showCancel: false, completion:  { (result) in })
                print("IAP: unknown result")
                
            }

        } catch {
           
            print("IAP: purchase error:", error)
            
            ProgressHUD.dismiss()
            AppRepo.showMessage(question: NSLocalizedString("Failed", comment: ""), text: NSLocalizedString("Unknown error. Please contact support.", comment: ""), showCancel: false, completion:  { (result) in })
                
        }
    }
    
    // MARK: - Restore
    static func restorePurchases(appState: AppState) async {
        if isManualProActive() {
            setCachedPlan(.pro)
            return
        }

        do { try await AppStore.sync() } catch { /* ignore */ }

        _ = await claimCurrentEntitlements()
    }

    static func drainUnfinishedTransactions() async {
           let userId = YunaIdentity.getOrCreateUserId()
           guard !userId.isEmpty else { return }

           // Store ile senkronize et (özellikle sandbox'ta işe yarıyor)
           //try? await AppStore.sync()

           for await result in Transaction.unfinished {
               guard case .verified(let transaction) = result else { continue }

               // Sadece bizim ürünler
               if transaction.productID != productPlus && transaction.productID != productPro && transaction.productID != productUltra {
                   await transaction.finish()
                   continue
               }

               // ✅ JWS: VerificationResult'tan alınır
               let jws = result.jwsRepresentation
               if let _ = await claimSignedTransactionInfo(userId: userId, signedTransactionInfo: jws)
               {
                   // ✅ backlog'u temizleyen kritik nokta
                   await transaction.finish()
               }
           }

           // İstersen en sonda entitlement snapshot al
           _ = await claimCurrentEntitlements()
    }
   
    
    // MARK: - Claim current entitlements
    @discardableResult
    static func claimCurrentEntitlements() async -> Plan? {
        if isManualProActive() {
            setCachedPlan(.pro)
            return .pro
        }

        let userId = YunaIdentity.getOrCreateUserId()
            guard !userId.isEmpty else { return nil }

        var best: Plan? = nil

        for await result in Transaction.currentEntitlements {
            // result = VerificationResult<Transaction>
            guard case .verified(let t) = result else { continue }

            // sadece bizim productlar
            if t.productID != productPlus && t.productID != productPro && t.productID != productUltra { continue }
            if t.revocationDate != nil { continue }

            // ✅ JWS string burada da result'tan alınır (Transaction'dan DEĞİL)
            let jws = result.jwsRepresentation

            if let p = await claimSignedTransactionInfo(userId: userId, signedTransactionInfo: jws) {
                best = maxPlan(best, p)
            }
    
        }

        return best
    }
    
    // MARK: - StoreKit2 transaction listener (MUST)
    private static var updatesTask: Task<Void, Never>?

    /// Call ONCE at app launch (e.g. App init / AppState init)
    static func startTransactionListener(appState: AppState) {
        guard updatesTask == nil else { return }

        updatesTask = Task(priority: .background) {
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }

                // Only our products
                if transaction.productID != productPlus && transaction.productID != productPro && transaction.productID != productUltra {
                    await transaction.finish()
                    continue
                }

                // Claim (requires userId)
                let userId = appState.userId
                if !userId.isEmpty {
                    // We cannot use Transaction.jwsRepresentation (doesn't exist).
                    // Updates stream gives VerificationResult<Transaction> => update.jwsRepresentation exists.
                    let jws = update.jwsRepresentation
                    if let _ = await claimSignedTransactionInfo(userId: userId, signedTransactionInfo: jws){
                        await transaction.finish()
                    }
                }

                // Optional: refresh entitlements to converge
                _ = await claimCurrentEntitlements()
            }
        }
    }

    static func showMessage(question: String, text: String, showCancel: Bool, completion: @escaping (_ result: Bool) -> Void) {
        
        let alert = AVmixAlertViewController(
                  title: question,
                  message: text,
                  showCancel: showCancel,
                  okColor: UIColor.init(red: 0.0 / 255.0, green: 202.0 / 255.0, blue: 255.0 / 255.0, alpha: 1.0),
                  cancelColor: UIColor.init(red: 210.0/255.0, green: 210.0/255.0, blue: 210.0/255.0, alpha: 1.0)
              ) { result in
                  if result {
                      completion(true)
                  } else {
                      completion(false)
                  }
              }
              if let topVC = UIApplication.shared.topMostViewController() {
                  topVC.present(alert, animated: true)
              }
    }
    // MARK: - Backend call: /iap/claim
    @discardableResult
    private static func claimSignedTransactionInfo(userId: String, signedTransactionInfo: String) async -> Plan? {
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
            "signedTransactionInfo": signedTransactionInfo
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code < 200 || code >= 300 {
                // debug etmek istersen:
                print("claim failed", code, String(data: data, encoding: .utf8) ?? "")
                return nil
            }

            if let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let raw = String(obj["plan"] as? String ?? "free").lowercased()
                if let plan = Plan(rawValue: raw) {
                    setCachedPlan(plan)
                    return plan
                }
            }
            return nil
        } catch {
            return nil
        }
    }

    // MARK: - Helpers
    
    private static func maxPlan(_ a: Plan?, _ b: Plan) -> Plan {
        guard let a else { return b }
        if a == .ultra || b == .ultra { return .ultra }
        if a == .pro || b == .pro { return .pro }
        if a == .plus || b == .plus { return .plus }
        
        return .free
    }

    // MARK: - UI helper (senin eski helperın)
    public static func checkFixed() -> Bool {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "MM/dd/yyyy"

        let calendar = Calendar.current
        let flags: Set<Calendar.Component> = [.day, .month, .year]
        let components = calendar.dateComponents(flags, from: Date())

        if let today = calendar.date(from: components),
           // 1 nisan
           let someDate = dateFormatter.date(from: "04/01/2026"),
           someDate.timeIntervalSince(today).sign == .minus {
            return true
        } else {
            return false
        }
    }
    
    
    public static func getCredits() async {
        let userId = YunaIdentity.getOrCreateUserId()
        
        let base = "https://yuna-api.coreapps.co"
        guard var comps = URLComponents(string: base + "/credits") else { return }
        comps.queryItems = [URLQueryItem(name: "userId", value: userId)]
        guard let url = comps.url else { return }

        let token = "<APP_AUTH_TOKEN>"

      
        do {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !token.isEmpty {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }

            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return }


            let decoded = try JSONDecoder().decode(MainView.CreditsResponse.self, from: data)

            let plan = (decoded.plan ?? "").uppercased()
            let tRem = decoded.textRemaining ?? max(0, (decoded.textLimit ?? 0) - (decoded.textUsed ?? 0))
            let vRem = decoded.voiceRemaining ?? max(0, (decoded.voiceLimit ?? 0) - (decoded.voiceUsed ?? 0))

           
            //creditsTextRemaining = tRem
            //creditsVoiceRemaining = vRem
            
            
            let raw = String(decoded.plan ?? "free").lowercased()
            if let plan = AppRepo.Plan(rawValue: raw) {
                AppRepo.setCachedPlan(plan)
            }

            if let limits = decoded.planLimits {
                let entries: [(String, MainView.PlanLimitEntry?)] = [
                    ("free", limits.free),
                    ("plus", limits.plus),
                    ("pro", limits.pro),
                    ("ultra", limits.ultra),
                ]
                for (key, entry) in entries {
                    if let v = entry?.voiceLimit { AppRepo.planVoiceLimits[key] = v }
                    if let t = entry?.textLimit  { AppRepo.planTextLimits[key] = t }
                }
            }

        } catch {
        }
    }
    
}
