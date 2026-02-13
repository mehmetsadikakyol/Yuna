import Foundation
import Speech

enum YunaLocaleResolver {

    static func resolveLocale(for language: YunaLanguage) -> Locale {
        let supported = SFSpeechRecognizer.supportedLocales()

        func supportedExact(_ identifier: String) -> Locale? {
            supported.first { $0.identifier == identifier }
        }

        func supportedByLanguageCodeFirst(_ languageCode: String) -> Locale? {
            // NOTE: Set olduğu için "ilk" nondeterministic olabilir (sen bunu OK dedin).
            supported.first { $0.languageCode == languageCode }
        }

        func fallbackEnUS() -> Locale {
            supportedExact("en-US") ?? Locale(identifier: "en-US")
        }

        // languageCode ("en") -> canonical identifier ("en-US") map (senin YunaLanguage canonical listenden)
        let canonicalByLangCode: [String: String] = {
            var map: [String: String] = [:]
            for l in YunaLanguage.allCases where l != .auto {
                let id = canonicalIdentifier(for: l)
                let loc = Locale(identifier: id)
                if let lc = loc.languageCode, map[lc] == nil {
                    map[lc] = id
                }
            }
            return map
        }()

        // ✅ AUTO
        if language == .auto {
            for prefId in Locale.preferredLanguages {
                // 1) exact identifier match
                if let exact = supportedExact(prefId) {
                    return exact
                }

                // 2) canonical identifier match by languageCode (en-TR -> en -> en-US)
                let prefLoc = Locale(identifier: prefId)
                guard let lc = prefLoc.languageCode else { continue }

                if let canonicalId = canonicalByLangCode[lc],
                   let canonicalHit = supportedExact(canonicalId) {
                    return canonicalHit
                }

                // 3) first supported locale that matches languageCode (en-ID OK)
                if let any = supportedByLanguageCodeFirst(lc) {
                    return any
                }
            }

            // 4) final fallback
            return fallbackEnUS()
        }

        // ✅ NON-AUTO
        let canonicalId = canonicalIdentifier(for: language)

        // 1) exact canonical match
        if let exact = supportedExact(canonicalId) {
            return exact
        }

        // 2) languageCode first match (fallback within same language)
        let canonicalLoc = Locale(identifier: canonicalId)
        if let lc = canonicalLoc.languageCode,
           let any = supportedByLanguageCodeFirst(lc) {
            return any
        }

        // 3) final fallback
        return fallbackEnUS()
    }

    private static func canonicalIdentifier(for language: YunaLanguage) -> String {
        switch language {
        case .auto: return "en-US"
        case .en:   return "en-US"
        case .es:   return "es-ES"
        case .ptBR: return "pt-BR"
        case .de:   return "de-DE"
        case .fr:   return "fr-FR"
        case .it:   return "it-IT"
        case .tr:   return "tr-TR"
        case .ruRU: return "ru-RU"
        case .zhCN: return "zh-CN"
        case .jaJP: return "ja-JP"
        case .koKR: return "ko-KR"
        case .arSA: return "ar-SA"
            
            // ⭐ NEW
            case .nlNL: return "nl-NL"
            case .svSE: return "sv-SE"
            case .nbNO: return "nb-NO"
            case .fiFI: return "fi-FI"
        }
    }
}
