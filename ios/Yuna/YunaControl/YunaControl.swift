//
//  YunaControl.swift
//  YunaControl (sadece bu target'a ekle)
//
//  YunaOpenIntent, YunaControlIntent.swift'te tanımlı —
//  o dosya her iki target'a da eklenmiş olmalı.
//

import WidgetKit
import AppIntents
import SwiftUI

@available(iOS 18.0, *)
struct YunaOpenControl: ControlWidget {
    static let kind = "com.coreapps.yuna.control.open"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: YunaOpenIntent()) {
                Label("Yuna", systemImage: "sparkles")
            }
        }
        .displayName("Yuna")
        .description("Open Yuna")
    }
}
