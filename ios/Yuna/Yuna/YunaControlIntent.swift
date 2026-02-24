//
//  YunaControlIntent.swift
//  Yuna + YunaControl (her iki target'a da ekle)
//
//  Bu intent ana uygulamada kayıtlı olmazsa Control Center'dan
//  uygulama açılamaz.
//

import AppIntents

struct YunaOpenIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Yuna"
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        return .result()
    }
}
