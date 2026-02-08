import Foundation

enum YunaAvatar: String, CaseIterable, Codable, Identifiable {
    case yunaClassic
    case yunaNeo

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .yunaClassic: return "Yuna Classic"
        case .yunaNeo: return "Yuna Neo"
        }
    }

    /// Buraya asset isimlerini bağlayacaksın (Image("..."))
    /// Şimdilik placeholder kullanacağız.
    var imageAssetName: String {
        switch self {
        case .yunaClassic: return "avatar_yuna_classic"
        case .yunaNeo: return "avatar_yuna_neo"
        }
    }
}



/// Cevap dili (UI dilinden ayrı)
enum YunaLanguage: String, CaseIterable, Codable, Identifiable {
    case auto
    case en
    case tr
    case de
    case fr
    case es
    case it

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .en: return "English"
        case .tr: return "Türkçe"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .es: return "Español"
        case .it: return "Italiano"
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
        avatar: .yunaClassic,
        costume: 0,
        answerLanguage: .auto,
        assistantName: "Yuna",
        persona: .default
    )
}
