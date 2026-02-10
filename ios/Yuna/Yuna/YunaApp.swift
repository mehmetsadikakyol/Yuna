//
//  YunaApp.swift
//  Yuna
//
//
//

import SwiftUI
import SwiftyStoreKit
import StoreKit

@main
struct YunaApp: App {

    @StateObject private var appState = AppState()

    init() {
          
       }
    
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .onAppear {
                    Task
                    {
                        await AppRepo.checkPrices()
                    }
                    
                    SwiftyStoreKit.shouldAddStorePaymentHandler = { payment, product in
                        return true
                    }
                    
                    AppRepo.startTransactionListener(appState: appState)
                }
        }
    }
}
