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

enum YunaCostume: String, CaseIterable, Codable, Identifiable {
    case defaultOutfit
    case hoodie

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .defaultOutfit: return "Default"
        case .hoodie: return "Hoodie"
        }
    }
}

/// Basit country listesi (istersen büyütürüz)
enum YunaCountry: String, CaseIterable, Codable, Identifiable {
    case auto
    case TR
    case US
    case DE
    case GB
    case FR
    case ES
    case IT

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .TR: return "Turkey"
        case .US: return "United States"
        case .DE: return "Germany"
        case .GB: return "United Kingdom"
        case .FR: return "France"
        case .ES: return "Spain"
        case .IT: return "Italy"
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
    var costume: YunaCostume

    var resultsCountry: YunaCountry
    var answerLanguage: YunaLanguage

    var assistantName: String

    var persona: YunaPersonaConfig

    static let `default` = YunaUserSettings(
        avatar: .yunaClassic,
        costume: .defaultOutfit,
        resultsCountry: .auto,
        answerLanguage: .auto,
        assistantName: "Yuna",
        persona: .default
    )
}
