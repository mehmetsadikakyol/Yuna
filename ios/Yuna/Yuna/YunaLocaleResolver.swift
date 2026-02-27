import Foundation

enum YunaLocaleResolver {

    static func resolveLocale(for language: YunaLanguage) -> Locale {
        Locale(identifier: canonicalIdentifier(for: language))
    }

    static func canonicalIdentifier(for language: YunaLanguage) -> String {
        switch language {
        case .en:   return "en-US"
        case .es:   return "es-ES"
        case .ptPT: return "pt-PT"
        case .de:   return "de-DE"
        case .fr:   return "fr-FR"
        case .it:   return "it-IT"
        case .ruRU: return "ru-RU"
        case .zhCN: return "zh-CN"
        case .jaJP: return "ja-JP"
        case .koKR: return "ko-KR"
        case .arSA: return "ar-SA"
        case .nlNL: return "nl-NL"
        }
    }

    /// İlk açılışta cihaz dilini desteklenen 12 dilden biriyle eşleştirir.
    /// Eşleşme bulunamazsa .en döner.
    static func detectDeviceLanguage() -> YunaLanguage {
        for prefId in Locale.preferredLanguages {
            guard let lc = Locale(identifier: prefId).languageCode else { continue }
            for lang in YunaLanguage.allCases {
                if Locale(identifier: canonicalIdentifier(for: lang)).languageCode == lc {
                    return lang
                }
            }
        }
        return .en
    }
}
