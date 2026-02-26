import Foundation

enum YunaLocaleResolver {

    // languageCode → canonical identifier (12 desteklenen dil)
    private static let canonicalByLangCode: [String: String] = {
        var map: [String: String] = [:]
        for lang in YunaLanguage.allCases where lang != .auto {
            let id = canonicalIdentifier(for: lang)
            if let lc = Locale(identifier: id).languageCode {
                map[lc] = id
            }
        }
        return map
    }()

    static func resolveLocale(for language: YunaLanguage) -> Locale {
        if language == .auto {
            for prefId in Locale.preferredLanguages {
                if let lc = Locale(identifier: prefId).languageCode,
                   let canonicalId = canonicalByLangCode[lc] {
                    return Locale(identifier: canonicalId)
                }
            }
            return Locale(identifier: "en-US")
        }

        return Locale(identifier: canonicalIdentifier(for: language))
    }

    static func canonicalIdentifier(for language: YunaLanguage) -> String {
        switch language {
        case .auto: return "en-US"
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
}
