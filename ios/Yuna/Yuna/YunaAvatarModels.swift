import Foundation

enum YunaAvatar: String, CaseIterable, Codable, Identifiable {
    case yuna
    case kevin

    var id: String { rawValue }


    /// Buraya asset isimlerini bağlayacaksın (Image("..."))
    /// Şimdilik placeholder kullanacağız.
    var imageAssetName: String {
        switch self {
        case .yuna: return "avatar_yuna"
        case .kevin: return "avatar_kevin"
        }
    }
}



/// Cevap dili (UI dilinden ayrı)
enum YunaLanguage: String, CaseIterable, Codable, Identifiable {
    case auto

    case en
    case es
    case ptBR
    case de
    case fr
    case it
    case tr
    case ruRU
    case zhCN
    case jaJP
    case koKR
    case arSA
    
    // ⭐ NEW MARKETS (importance order)
        case nlNL     // Dutch
        case svSE     // Swedish
        case nbNO     // Norwegian Bokmål
        case fiFI     // Finnish

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .en: return "English"
        case .es: return "Español"
        case .ptBR: return "Português (Brasil)"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .it: return "Italiano"
        case .tr: return "Türkçe"
        case .ruRU: return "Русский"
        case .zhCN: return "中文 (简体)"
        case .jaJP: return "日本語"
        case .koKR: return "한국어"
        case .arSA: return "العربية"
            // ⭐ NEW
            case .nlNL: return "Nederlands"
            case .svSE: return "Svenska"
            case .nbNO: return "Norsk (Bokmål)"
            case .fiFI: return "Suomi"
        }
    }
}

struct YunaUserSettings: Codable, Equatable {
    var avatar: YunaAvatar
    var costume: Int

    var answerLanguage: YunaLanguage

    var assistantName: String

    var persona: YunaPersonaConfig

    static let `default` = YunaUserSettings(
        avatar: .yuna,
        costume: 0,
        answerLanguage: .auto,
        assistantName: "Yuna",
        persona: .default
    )
}
