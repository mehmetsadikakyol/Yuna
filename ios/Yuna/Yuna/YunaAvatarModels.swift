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
    case de
    case fr
    case it
    case ptPT  // Português (Portugal)
    case ruRU
    case zhCN
    case jaJP
    case koKR
    case arSA
    case nlNL

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .en:   return "English"
        case .es:   return "Español"
        case .de:   return "Deutsch"
        case .fr:   return "Français"
        case .it:   return "Italiano"
        case .ptPT: return "Português (Portugal)"
        case .ruRU: return "Русский"
        case .zhCN: return "中文 (简体)"
        case .jaJP: return "日本語"
        case .koKR: return "한국어"
        case .arSA: return "العربية"
        case .nlNL: return "Nederlands"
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
