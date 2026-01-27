import Foundation


// Avatar başına saklanacak veri
struct AvatarConfig: Codable, Equatable {
    var assistantName: String
    var resultsCountry: YunaCountry
    var answerLanguage: YunaLanguage
    var persona: YunaPersonaConfig
    var costume: YunaCostume   // Unity tarafında kullanacaksın; backend'e gitmez

    static let `default` = AvatarConfig(
        assistantName: "Yuna",
        resultsCountry: .TR,     // sende hangi case varsa ona göre değiştir
        answerLanguage: .tr,    // sende hangi case varsa ona göre değiştir
        persona: .default,
        costume: .defaultOutfit     // sende hangi case varsa ona göre değiştir
    )
}

/// Local-only repo (UserDefaults)
final class AvatarConfigRepo {
    static let shared = AvatarConfigRepo()

    private init() {}

    private let storageKey = "yuna_avatar_configs_v1"

    // MARK: - Public bootstrap
    private let selectedAvatarKey = "yuna_selected_avatar_id_v1"

    func getSelectedAvatarId() -> Int {
        UserDefaults.standard.integer(forKey: selectedAvatarKey) // default 0
    }

    func setSelectedAvatarId(_ avatarId: Int) {
        UserDefaults.standard.set(avatarId, forKey: selectedAvatarKey)
    }
    
    /// App açılışında bir kez çağır (veya MainView onAppear'da)
    /// numberOfAvatars koddan gelir. Repo kendini buna göre büyütür.
    func bootstrap(numberOfAvatars: Int) {
        guard numberOfAvatars > 0 else { return }
        var arr = loadArray()

        if arr.count < numberOfAvatars {
            let missing = numberOfAvatars - arr.count
            arr.append(contentsOf: Array(repeating: .default, count: missing))
            saveArray(arr)
        } else if arr.count > numberOfAvatars {
            // İstersen kırp (ben kırpmayı önermiyorum; ileride geri gelir)
            // arr = Array(arr.prefix(numberOfAvatars))
            // saveArray(arr)
        }
    }

    // MARK: - Core Get/Set

    func getConfig(avatarId: Int, numberOfAvatars: Int) -> AvatarConfig {
        bootstrap(numberOfAvatars: numberOfAvatars)
        let arr = loadArray()
        let idx = clampIndex(avatarId, max: max(arr.count - 1, 0))
        return arr[idx]
    }

    func setConfig(_ config: AvatarConfig, avatarId: Int, numberOfAvatars: Int) {
        bootstrap(numberOfAvatars: numberOfAvatars)
        var arr = loadArray()
        let idx = clampIndex(avatarId, max: max(arr.count - 1, 0))
        arr[idx] = config
        saveArray(arr)
    }

    // MARK: - Convenience APIs (senin istediğin tarz)

    func getAvatarName(_ avatarId: Int, numberOfAvatars: Int) -> String {
        getConfig(avatarId: avatarId, numberOfAvatars: numberOfAvatars).assistantName
    }

    func setAvatarName(_ avatarId: Int, _ name: String, numberOfAvatars: Int) {
        var cfg = getConfig(avatarId: avatarId, numberOfAvatars: numberOfAvatars)
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        cfg.assistantName = n.isEmpty ? "Yuna" : String(n.prefix(24))
        setConfig(cfg, avatarId: avatarId, numberOfAvatars: numberOfAvatars)
    }

    // MARK: - Private

    private func loadArray() -> [AvatarConfig] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([AvatarConfig].self, from: data)) ?? []
    }

    private func saveArray(_ arr: [AvatarConfig]) {
        guard let data = try? JSONEncoder().encode(arr) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    private func clampIndex(_ i: Int, max: Int) -> Int {
        if max <= 0 { return 0 }
        return Swift.max(0, Swift.min(i, max))
    }
}
