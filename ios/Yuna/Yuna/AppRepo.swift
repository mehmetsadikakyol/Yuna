//
//  AppRepo.swift
//  Yuna
//
//
//

import SwiftUI
import StoreKit
import SwiftyStoreKit

enum PremiumStatus {
    case initial
    case free
    case premium
}


enum PurchaseType {
    case weekly
    case yearly
    case weeklyDirect
    case yearlyDirect
}

class ReceiptRefreshDelegateWrapper: NSObject, SKRequestDelegate {
    let completion: () -> Void
    
    init(completion: @escaping () -> Void) {
        self.completion = completion
    }
    
    func requestDidFinish(_ request: SKRequest) {
        print("Receipt refresh done.")
        completion()
    }
    
    func request(_ request: SKRequest, didFailWithError error: Error) {
        print("Receipt refresh failed: \(error)")
        completion()
    }
}


class SubscriptionManager: NSObject {
    static let shared = SubscriptionManager()
    
    
    func refreshReceipt() async {
        await withCheckedContinuation { continuation in
            let request = SKReceiptRefreshRequest()
            let delegate = ReceiptRefreshDelegateWrapper {
                continuation.resume()
            }
            // request ile delegate’i retain et
            objc_setAssociatedObject(request, "delegate", delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

            request.delegate = delegate
            request.start()
        }
    }
    
}


class AppRepo {
    static var priceWeekly: String = ""
    static var priceYearly: String = ""
    
    static var priceWeeklyDirect: String = ""
    static var priceYearlyDirect: String = ""
    
    static var priceTrialWeekly: String = ""
    static var priceTrialYearly: String = ""

    
    static let appBundleId = "com.coreapps.yuna"
    
    static let purchaseWeekly = "weekly"
    static let purchaseYearly = "yearly"
    
    static let purchaseWeeklyDirect = "weeklydirect"
    static let purchaseYearlyDirect = "yearlydirect"
    

    public static var checkingProUser = false
    
    static var weeklyPurchasedBefore = false
    static var weeklyDirectPurchasedBefore = false
    static var yearlyPurchasedBefore = false
    static var yearlyDirectPurchasedBefore = false
    
    
    
    static var weeklyPremiumStatus:PremiumStatus = .initial
    static var weeklyDirectPremiumStatus:PremiumStatus = .initial
    static var yearlyPremiumStatus:PremiumStatus = .initial
    static var yearlyDirectPremiumStatus:PremiumStatus = .initial
    
    static var priceTrialWeeklyDecimal:NSDecimalNumber = NSDecimalNumber(value: 1)
    static var priceTrialYearlyDecimal:NSDecimalNumber = NSDecimalNumber(value: 1)
   
    static public var freeTrialAvailable: Bool = false
    
    @EnvironmentObject var appState: AppState
   
    
    public static func checkFixed() -> Bool
    {
           //Ref date
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "MM/dd/yyyy"
           
           
        //Get calendar
        let calendar = NSCalendar.current
           
        //Get just MM/dd/yyyy from current date
        let flags: Set<Calendar.Component> = [Calendar.Component.day, Calendar.Component.month, Calendar.Component.year]
        let components = calendar.dateComponents(flags, from: Date())
           
        // subat 9
        if let today = calendar.date(from: components), let someDate = dateFormatter.date(from: "02/09/2026"), someDate.timeIntervalSince(today).sign == .minus {
            return true
        } else {
            return false
        }
    }
    
    static public func checkProUser() async {
        // Aynı anda birden fazla doğrulama başlatmayı engelle
        guard checkingProUser == false else {
            return
        }
        
        checkingProUser = true
        defer { checkingProUser = false } // Her exit noktasında flag'i sıfırlar

        let status = await AppRepo.verifyPurchase()
        
        if (AppRepo.weeklyPurchasedBefore == false &&
            AppRepo.yearlyPurchasedBefore == false &&
            AppRepo.priceTrialYearlyDecimal.compare(NSDecimalNumber.zero) == .orderedSame &&
            AppRepo.priceTrialWeeklyDecimal.compare(NSDecimalNumber.zero) == .orderedSame
            )
        {
         
            AppRepo.freeTrialAvailable = true
        }
        
        // Eğer doğrulama başarısızsa
        if status == false {
            if AppRepo.weeklyPremiumStatus == .initial &&
                AppRepo.yearlyPremiumStatus == .initial &&
                AppRepo.yearlyDirectPremiumStatus == .initial &&
                AppRepo.weeklyDirectPremiumStatus == .initial {
                
                // 🔹 Burada Apple hatalarına karşı geçici premium davranışı düşünülüyor
                let previousPurchaseMaybeValid = checkPreviousPurchaseValidity()
                
                if previousPurchaseMaybeValid {
                    AppRepo.weeklyPremiumStatus = .premium
                }
            }
        }
    }
    
    static func verifyPurchase() async -> Bool {
        // 1️⃣ Receipt URL kontrolü
        var receiptURL = Bundle.main.appStoreReceiptURL
        var fileExists = false
        
        if let url = receiptURL {
            fileExists = FileManager.default.fileExists(atPath: url.path)
        }
        
        // 2️⃣ Receipt yok veya dosya eksikse refresh yap
        if !fileExists {
            print("Receipt not found or file missing. Attempting to refresh...")
            await SubscriptionManager.shared.refreshReceipt()
            
            // Refresh sonrası tekrar kontrol
            receiptURL = Bundle.main.appStoreReceiptURL
            if let url = receiptURL {
                fileExists = FileManager.default.fileExists(atPath: url.path)
            }
            
            // Hala yoksa false dön
            if !fileExists {
                print("Receipt still not available after refresh.")
                return false
            }
        }
        
        // 3️⃣ Receipt var, doğrulamayı yap
        let success = await verifyReceiptAndSubs()
       
        
        return success
    }

    static func checkPreviousPurchaseValidity() -> Bool {
        if let expiryYearly = UserDefaults.standard.object(forKey: "lastYearlyProExpiryDate") as? Date {
            if expiryYearly > Date() {
                print("✅ Offline check: previous purchase still valid until \(expiryYearly)")
                return true
            }
        }
        if let expiryYearlyDirect = UserDefaults.standard.object(forKey: "lastYearlyDirectProExpiryDate") as? Date {
            if expiryYearlyDirect > Date() {
                print("✅ Offline check: previous purchase still valid until \(expiryYearlyDirect)")
                return true
            }
        }
       
        if let expiryWeekly = UserDefaults.standard.object(forKey: "lastWeeklyProExpiryDate") as? Date {
            if expiryWeekly > Date() {
                print("✅ Offline check: previous purchase still valid until \(expiryWeekly)")
                return true
            }
        }
        if let expiryWeeklyDirect = UserDefaults.standard.object(forKey: "lastWeeklyDirectProExpiryDate") as? Date {
            if expiryWeeklyDirect > Date() {
                print("✅ Offline check: previous purchase still valid until \(expiryWeeklyDirect)")
                return true
            }
        }
        print("❌ Offline check: no valid previous purchase found")
        return false
    }

    
    static func verifyReceipt(completion: @escaping (VerifyReceiptResult) -> Void) {
        
        let appleValidator = AppleReceiptValidator(service: .production, sharedSecret: "<APP_STORE_SHARED_SECRET>")
        SwiftyStoreKit.verifyReceipt(using: appleValidator, completion: completion)
    }
    
    static func verifySubs(_ receipt:ReceiptInfo, _ productId:String, _ expireSaveKey:String) -> VerifySubscriptionResult
    {
        let purchaseResult = SwiftyStoreKit.verifySubscription(
            ofType: .autoRenewable,
            productId: productId,
            inReceipt: receipt)
        
        
        switch purchaseResult {
        case .purchased(let expiryDate, let items):
            print("product is valid until \(expiryDate)\n\(items)\n")
            
                let savedExpiry = UserDefaults.standard.object(forKey: expireSaveKey) as? Date

                // Eğer mevcut kayıt yoksa veya yeni tarih daha ileri ise güncelle
                if savedExpiry == nil {
                    UserDefaults.standard.set(expiryDate, forKey: expireSaveKey)
                } else if expiryDate > savedExpiry! {
                    UserDefaults.standard.set(expiryDate, forKey: expireSaveKey)
                }
            
            
        case .expired(let expiryDate, let items):
            print("product is expired since \(expiryDate)\n\(items)\n")
            
            if UserDefaults.standard.object(forKey: expireSaveKey) != nil {
                UserDefaults.standard.removeObject(forKey: expireSaveKey)
            }
            
            
            
        case .notPurchased:
            print("This product has never been purchased")
            
            
            
        }
        
        return purchaseResult
        
    }
    
    static func verifyReceiptAndSubs() async -> Bool {
        await withCheckedContinuation { continuation in
            verifyReceipt { result in
                
                switch result {
                case .success(let receipt):
                    
                    // weekly
                    let productIdWeekly = AppRepo.appBundleId + "." + AppRepo.purchaseWeekly
                    let purchaseResultWeekly = AppRepo.verifySubs(receipt, productIdWeekly, "lastWeeklyProExpiryDate")
                    
                    switch purchaseResultWeekly {
                    case .purchased(let expiryDate, let items):
                        AppRepo.weeklyPremiumStatus = .premium
                        AppRepo.weeklyPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (AppRepo.weeklyPremiumStatus == .initial) {
                            AppRepo.weeklyPremiumStatus = .free
                            AppRepo.weeklyPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (AppRepo.weeklyPremiumStatus == .initial){
                            AppRepo.weeklyPremiumStatus = .free
                        }
                    }
                    
                    // weekly direct
                    let productIdWeeklyDirect = AppRepo.appBundleId + "." + AppRepo.purchaseWeeklyDirect
                    let purchaseResultWeeklyDirect = AppRepo.verifySubs(receipt, productIdWeeklyDirect, "lastWeeklyDirectProExpiryDate")
                    
                    switch purchaseResultWeeklyDirect {
                    case .purchased(let expiryDate, let items):
                        AppRepo.weeklyDirectPremiumStatus = .premium
                        AppRepo.weeklyDirectPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (AppRepo.weeklyDirectPremiumStatus == .initial) {
                            AppRepo.weeklyDirectPremiumStatus = .free
                            AppRepo.weeklyDirectPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (AppRepo.weeklyDirectPremiumStatus == .initial){
                            AppRepo.weeklyDirectPremiumStatus = .free
                        }
                    }
                    
                    // yearly
                    let productIdYearly = AppRepo.appBundleId + "." + AppRepo.purchaseYearly
                    let purchaseResultYearly = AppRepo.verifySubs(receipt, productIdYearly, "lastYearlyProExpiryDate")
                    
                    switch purchaseResultYearly {
                    case .purchased(let expiryDate, let items):
                        AppRepo.yearlyPremiumStatus = .premium
                        AppRepo.yearlyPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (AppRepo.yearlyPremiumStatus == .initial) {
                            AppRepo.yearlyPremiumStatus = .free
                            AppRepo.yearlyPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (AppRepo.yearlyPremiumStatus == .initial){
                            AppRepo.yearlyPremiumStatus = .free
                        }
                    }
                    
                    // yearly direct
                    let productIdYearlyDirect = AppRepo.appBundleId + "." + AppRepo.purchaseYearlyDirect
                    let purchaseResultYearlyDirect = AppRepo.verifySubs(receipt, productIdYearlyDirect, "lastYearlyDirectProExpiryDate")
                    
                    switch purchaseResultYearlyDirect {
                    case .purchased(let expiryDate, let items):
                        AppRepo.yearlyDirectPremiumStatus = .premium
                        AppRepo.yearlyDirectPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (AppRepo.yearlyDirectPremiumStatus == .initial) {
                            AppRepo.yearlyDirectPremiumStatus = .free
                            AppRepo.yearlyDirectPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (AppRepo.yearlyDirectPremiumStatus == .initial){
                            AppRepo.yearlyDirectPremiumStatus = .free
                        }
                    }
                 
                    continuation.resume(returning: true) // ✅ Başarılı
                    
                    
                case .error(let error):
                    print(error)
                    continuation.resume(returning: false) // basarisiz
                }
                
            }
        }
    }
    
    static public func isProUserFastQueryWithoutCheck() -> Bool
    {
        
        if let expiry = UserDefaults.standard.object(forKey: "manualProExpiryDate") as? Date {
            if Date() < expiry {
                return true
            }
        }
            
            
        if (AppRepo.weeklyPremiumStatus == .premium ||
            AppRepo.yearlyPremiumStatus == .premium ||
            AppRepo.yearlyDirectPremiumStatus == .premium ||
            AppRepo.weeklyDirectPremiumStatus == .premium)
        {
            return true
        }
        
        return false
    }
        
        
    static public func isProUser() async -> Bool
    {
        // test_premium
        //AppRepo.weeklyPremiumStatus = .premium
        
        if let expiry = UserDefaults.standard.object(forKey: "manualProExpiryDate") as? Date {
            if Date() < expiry {
                return true
            }
        }
            
        if (AppRepo.weeklyPremiumStatus == .premium ||
            AppRepo.yearlyPremiumStatus == .premium ||
            AppRepo.yearlyDirectPremiumStatus == .premium ||
            AppRepo.weeklyDirectPremiumStatus == .premium)
        {
            return true
        }
        
        if (AppRepo.weeklyPremiumStatus == .free &&
            AppRepo.yearlyPremiumStatus == .free &&
            AppRepo.yearlyDirectPremiumStatus == .free &&
            AppRepo.weeklyDirectPremiumStatus == .free)
        {
            return false
        }
        
        if (AppRepo.priceWeekly == "" &&
            AppRepo.priceYearly == "")
        {
            await AppRepo.checkPrices()
        }
        
        // .error || .initial
        if (AppRepo.weeklyPremiumStatus == .initial &&
            AppRepo.yearlyPremiumStatus == .initial &&
            AppRepo.yearlyDirectPremiumStatus == .initial &&
            AppRepo.weeklyDirectPremiumStatus == .initial)
        {
            await AppRepo.checkProUser()
        }
        
        if (AppRepo.weeklyPremiumStatus == .premium ||
            AppRepo.yearlyPremiumStatus == .premium ||
            AppRepo.yearlyDirectPremiumStatus == .premium ||
            AppRepo.weeklyDirectPremiumStatus == .premium)
        {
            return true
        }
        
        return false
        
    }
    
    static public func checkPrices() async {

        await getInfo(AppRepo.purchaseWeekly)
        
        await getInfo(AppRepo.purchaseWeeklyDirect)
        
        await getInfo(AppRepo.purchaseYearly)
        
        await getInfo(AppRepo.purchaseYearlyDirect)
        
    }
    
    static func getInfo(_ purchase: String) async {
        await withCheckedContinuation { continuation in
            
            SwiftyStoreKit.retrieveProductsInfo([AppRepo.appBundleId + "." + purchase]) { result in
                
                if let product = result.retrievedProducts.first {
                    
                    let price = product.price as NSDecimalNumber  // Ürünün fiyatını al
                    
                    // Para birimi formatlayıcı
                    let formatter = NumberFormatter()
                    formatter.numberStyle = .currency
                    formatter.locale = product.priceLocale  // Kullanıcının bölgesine uygun format
                    
                    
                    let priceString = product.localizedPrice!
                    
                    
                    if (purchase == AppRepo.purchaseWeekly)
                    {
                        AppRepo.priceWeekly = priceString
                        
                        if let introPrice = product.introductoryPrice {
                            if let trialPrice = introPrice.localizedPrice
                            {
                                AppRepo.priceTrialWeekly = trialPrice
                                AppRepo.priceTrialWeeklyDecimal = introPrice.price as NSDecimalNumber
                            }
                        }
                        
                        
                        /*if (SubscriptionViewController.latestSubscriptionViewController != nil)
                        {
                            SubscriptionViewController.latestSubscriptionViewController?.refreshUI()
                        }*/
                        
                    }
                    else if (purchase == AppRepo.purchaseWeeklyDirect)
                    {
                        AppRepo.priceWeeklyDirect = priceString
                        
                        /*if (SubscriptionViewController.latestSubscriptionViewController != nil)
                        {
                            SubscriptionViewController.latestSubscriptionViewController?.refreshUI()
                        }*/
                        
                    }
                    else if (purchase == AppRepo.purchaseYearly)
                    {
                        AppRepo.priceYearly = priceString
                        
                        if let introPrice = product.introductoryPrice {
                            if let trialPrice = introPrice.localizedPrice
                            {
                                AppRepo.priceTrialYearly = trialPrice
                                AppRepo.priceTrialYearlyDecimal = introPrice.price as NSDecimalNumber
                            }
                        }
                        
                        /*if (SubscriptionViewController.latestSubscriptionViewController != nil)
                        {
                            SubscriptionViewController.latestSubscriptionViewController?.refreshUI()
                        }*/
                        
                    }
                    else if (purchase == AppRepo.purchaseYearlyDirect)
                    {
                        AppRepo.priceYearlyDirect = priceString
                        
                        /*if (SubscriptionViewController.latestSubscriptionViewController != nil)
                        {
                            SubscriptionViewController.latestSubscriptionViewController?.refreshUI()
                        }*/
                        
                    }
                    
                    
                } else if let invalidProductId = result.invalidProductIDs.first {
                    
                    print(invalidProductId)
                    // invalidProductId
                } else {
                    let errorString = result.error?.localizedDescription ?? "Unknown error. Please contact support"
                    print(errorString)
                }
                
                continuation.resume()
            }
        }
    }
    
    static func showMessage(question: String, text: String, showCancel: Bool, completion:@escaping (_ result: Bool)->Void)
    {
        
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
    
    static func restorePurchases(appState: AppState) {
        
        SwiftyStoreKit.restorePurchases(atomically: true) { results in
            
            for purchase in results.restoredPurchases where purchase.needsFinishTransaction {
                // Deliver content from server, then:
                SwiftyStoreKit.finishTransaction(purchase.transaction)
            }
            
            if results.restoreFailedPurchases.count > 0 {
                print("Restore Failed: \(results.restoreFailedPurchases)")
                
                DispatchQueue.main.async {
                    
                    
                    
                    self.showMessage(question: NSLocalizedString("Restore failed", comment: ""), text: NSLocalizedString("Unknown error. Please contact support.", comment: ""), showCancel: false, completion:  { (result) in
                        
                       
                        ProgressHUD.dismiss()
                    })
                    
                    
                }
                
            } else if results.restoredPurchases.count > 0 {
                print("Restore Success: \(results.restoredPurchases)")
                
                DispatchQueue.main.async {
                    
                     
                    self.showMessage(question: NSLocalizedString("Purchases Restored", comment: ""), text: NSLocalizedString("All purchases have been restored.", comment: ""), showCancel: false, completion:  { (result) in
                        
                        appState.route = .main
                        
                        ProgressHUD.dismiss()
                    })
                    
                    Task {
                        await AppRepo.checkProUser()
                       }
                    
                    
                    
                }
                
            } else {
                print("Nothing to Restore")
                
                DispatchQueue.main.async {
                    
                    
                    self.showMessage(question: NSLocalizedString("Nothing to restore", comment: ""), text: NSLocalizedString("No previous purchases were found.", comment: ""), showCancel: false, completion:  { (result) in
                        
                        
                        ProgressHUD.dismiss()
                    })
                    
                    
                }
                
                
            }
        }
    }
    
    
    static func purchase(_ purchase: String, appState: AppState) {
        
        SwiftyStoreKit.purchaseProduct(AppRepo.appBundleId + "." + purchase, atomically: true) { result in
            
            if case .success(let purchase) = result {
                // Deliver content from server, then:
                if purchase.needsFinishTransaction {
                    SwiftyStoreKit.finishTransaction(purchase.transaction)
                }
                
                Task {
                    await AppRepo.checkProUser()
                   }
            }
            
            switch result {
            case .success(let purchase):
                
                print("Purchase Success: \(purchase.productId)")
                 
                
                if (purchase.productId == AppRepo.appBundleId + "." + AppRepo.purchaseWeekly)
                {
                    AppRepo.weeklyPremiumStatus = .premium
                }
                else if (purchase.productId == AppRepo.appBundleId + "." + AppRepo.purchaseWeeklyDirect)
                {
                    AppRepo.weeklyDirectPremiumStatus = .premium
                }
                else if (purchase.productId == AppRepo.appBundleId + "." + AppRepo.purchaseYearly)
                {
                    AppRepo.yearlyPremiumStatus = .premium
                }
                else if (purchase.productId == AppRepo.appBundleId + "." + AppRepo.purchaseYearlyDirect)
                {
                    AppRepo.yearlyDirectPremiumStatus = .premium
                }
                
                DispatchQueue.main.async {
                    AppRepo.showMessage(question: NSLocalizedString("Thank you", comment: ""), text: NSLocalizedString("Your purchase was successful. Enjoy pro features.", comment: ""), showCancel: false, completion:  { (result) in
                        
                        
                        appState.route = .main
                        
                        ProgressHUD.dismiss()
                        
                        
                        
                    })
                }
                
                
                
                
            case .error(let error):
                print("Purchase Failed: \(error)")
                DispatchQueue.main.async {
                    
                    
                    
                    self.showMessage(question: NSLocalizedString("Purchase failed", comment: ""), text: NSLocalizedString("Unknown error. Please contact support.", comment: ""), showCancel: false, completion:  { (result) in
                        
                       
                        ProgressHUD.dismiss()
                    })
                    
                    
                }
                
            case .deferred(purchase: let purchase):
                print("TODO : deferred")
                DispatchQueue.main.async {
                    
                    appState.route = .main
                    
                    ProgressHUD.dismiss()
                    
                }
                
                
            }
            
            
            
            
        }
    }
    

}

