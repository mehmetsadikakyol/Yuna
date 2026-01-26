import Foundation

extension YunaIdentity {
    private static let settingsKey = "yuna_user_settings"

    static func getSettings() -> YunaUserSettings {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let s = try? JSONDecoder().decode(YunaUserSettings.self, from: data) {
            return s
        }
        return .default
    }

    static func setSettings(_ s: YunaUserSettings) {
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
        // Persona config’in senin eski key’ine de yaz (geriye uyumluluk)
        setPersonaConfig(s.persona)
    }

    static func setAssistantName(_ name: String) {
        var s = getSettings()
        s.assistantName = name
        setSettings(s)
    }

    static func getAssistantName() -> String {
        getSettings().assistantName
    }

    static func setPersona(_ cfg: YunaPersonaConfig) {
        var s = getSettings()
        s.persona = cfg
        setSettings(s)
    }

    static func setAvatar(_ avatar: YunaAvatar) {
        var s = getSettings()
        s.avatar = avatar
        setSettings(s)
    }

    static func setCostume(_ costume: YunaCostume) {
        var s = getSettings()
        s.costume = costume
        setSettings(s)
    }

    static func setCountry(_ c: YunaCountry) {
        var s = getSettings()
        s.resultsCountry = c
        setSettings(s)
    }

    static func setLanguage(_ l: YunaLanguage) {
        var s = getSettings()
        s.answerLanguage = l
        setSettings(s)
    }
}
