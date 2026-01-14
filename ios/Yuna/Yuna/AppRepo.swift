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
    
    static var priceWeeklyDirect: String = "9.99"
    static var priceYearlyDirect: String = "79.99"
    
    static var priceTrialWeekly: String = "0"
    static var priceTrialYearly: String = "0"
    
    static var purchaseWeekly: String = ""
    static var purchaseWeeklyDirect: String = ""
    
    static var purchaseYearly: String = ""
    static var purchaseYearlyDirect: String = ""
    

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
    
    
    static func verifyReceiptAndSubs() async -> Bool {
        await withCheckedContinuation { continuation in
            verifyReceipt { result in
                
                switch result {
                case .success(let receipt):
                    
                    // weekly
                    let productIdWeekly = ProjectEditViewController.appBundleId + "." + ProjectEditViewController.purchaseWeekly
                    let purchaseResultWeekly = SubscriptionViewController.verifySubs(receipt, productIdWeekly, "lastWeeklyProExpiryDate")
                    
                    switch purchaseResultWeekly {
                    case .purchased(let expiryDate, let items):
                        ProjectEditViewController.weeklyPremiumStatus = .premium
                        ProjectEditViewController.weeklyPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (ProjectEditViewController.weeklyPremiumStatus == .initial) {
                            ProjectEditViewController.weeklyPremiumStatus = .free
                            ProjectEditViewController.weeklyPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (ProjectEditViewController.weeklyPremiumStatus == .initial){
                            ProjectEditViewController.weeklyPremiumStatus = .free
                        }
                    }
                    
                    // weekly direct
                    let productIdWeeklyDirect = ProjectEditViewController.appBundleId + "." + ProjectEditViewController.purchaseWeeklyDirect
                    let purchaseResultWeeklyDirect = SubscriptionViewController.verifySubs(receipt, productIdWeeklyDirect, "lastWeeklyDirectProExpiryDate")
                    
                    switch purchaseResultWeeklyDirect {
                    case .purchased(let expiryDate, let items):
                        ProjectEditViewController.weeklyDirectPremiumStatus = .premium
                        ProjectEditViewController.weeklyDirectPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (ProjectEditViewController.weeklyDirectPremiumStatus == .initial) {
                            ProjectEditViewController.weeklyDirectPremiumStatus = .free
                            ProjectEditViewController.weeklyDirectPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (ProjectEditViewController.weeklyDirectPremiumStatus == .initial){
                            ProjectEditViewController.weeklyDirectPremiumStatus = .free
                        }
                    }
                    
                    // yearly
                    let productIdYearly = ProjectEditViewController.appBundleId + "." + ProjectEditViewController.purchaseYearly
                    let purchaseResultYearly = SubscriptionViewController.verifySubs(receipt, productIdYearly, "lastYearlyProExpiryDate")
                    
                    switch purchaseResultYearly {
                    case .purchased(let expiryDate, let items):
                        ProjectEditViewController.yearlyPremiumStatus = .premium
                        ProjectEditViewController.yearlyPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (ProjectEditViewController.yearlyPremiumStatus == .initial) {
                            ProjectEditViewController.yearlyPremiumStatus = .free
                            ProjectEditViewController.yearlyPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (ProjectEditViewController.yearlyPremiumStatus == .initial){
                            ProjectEditViewController.yearlyPremiumStatus = .free
                        }
                    }
                    
                    // yearly direct
                    let productIdYearlyDirect = ProjectEditViewController.appBundleId + "." + ProjectEditViewController.purchaseYearlyDirect
                    let purchaseResultYearlyDirect = SubscriptionViewController.verifySubs(receipt, productIdYearlyDirect, "lastYearlyDirectProExpiryDate")
                    
                    switch purchaseResultYearlyDirect {
                    case .purchased(let expiryDate, let items):
                        ProjectEditViewController.yearlyDirectPremiumStatus = .premium
                        ProjectEditViewController.yearlyDirectPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (ProjectEditViewController.yearlyDirectPremiumStatus == .initial) {
                            ProjectEditViewController.yearlyDirectPremiumStatus = .free
                            ProjectEditViewController.yearlyDirectPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (ProjectEditViewController.yearlyDirectPremiumStatus == .initial){
                            ProjectEditViewController.yearlyDirectPremiumStatus = .free
                        }
                    }
                    
                    // monthly
                    let productIdMonthly = ProjectEditViewController.appBundleId + "." + ProjectEditViewController.purchaseMonthly
                    let purchaseResultMonthly = SubscriptionViewController.verifySubs(receipt, productIdMonthly, "lastMonthlyProExpiryDate")
                    
                    switch purchaseResultMonthly {
                    case .purchased(let expiryDate, let items):
                        ProjectEditViewController.monthlyPremiumStatus = .premium
                        ProjectEditViewController.monthlyPurchasedBefore = true
                    case .expired(let expiryDate, let items):
                        if (ProjectEditViewController.monthlyPremiumStatus == .initial) {
                            ProjectEditViewController.monthlyPremiumStatus = .free
                            ProjectEditViewController.monthlyPurchasedBefore = true
                        }
                    case .notPurchased:
                        if (ProjectEditViewController.monthlyPremiumStatus == .initial){
                            ProjectEditViewController.monthlyPremiumStatus = .free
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
    

}

