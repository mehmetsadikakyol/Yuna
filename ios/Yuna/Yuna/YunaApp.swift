//
//  YunaApp.swift
//  Yuna
//
//
//

import SwiftUI

@main
struct YunaApp: App {

    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
        }
    }
}

