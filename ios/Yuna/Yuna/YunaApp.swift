//
//  YunaApp.swift
//  Yuna
//
//
//

import SwiftUI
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
                        // 1) fiyatları çek
                        await AppRepo.checkPrices()
                        
                        await AppRepo.getCredits()

                        await AppRepo.drainUnfinishedTransactions()
                    }
                    
              
                    
                    AppRepo.startTransactionListener(appState: appState)
                }
        }
    }
}
