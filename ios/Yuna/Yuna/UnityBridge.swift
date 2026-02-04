import UIKit
import UnityFramework
import Security
import WebKit

@_silgen_name("UnitySendMessage")
func UnitySendMessage(
    _ obj: UnsafePointer<CChar>,
    _ method: UnsafePointer<CChar>,
    _ msg: UnsafePointer<CChar>
)

struct YunaResponse: Codable {
    let text: String
    let action: String
    let emotion: String
    let speed: Float

    let conversationId: String?
    let assistantName: String?
    
    // ✅ NEW
    let fallbackCode: String?
    let fallbackArgs: [String: String]?
}

struct CommandVideoResponse: Codable {
    let command: String  // Open, Open_1, Open_2, Open_3, Close, Nothing
}

struct CommandVideoRequest: Encodable {
    let userId: String
    let message: String
    let timezone: String
    let conversationId: String?
    let candidates: [YunaVideoLink]   // {title,url,videoId}
}

// MARK: - SearchVideo models

struct YunaVideoLink: Codable {
    let title: String
    let url: String
    let videoId: String?

    // ✅ NEW (backend optional / fallback)
    let durationSec: Int?
    let durationIso: String?
}

/// /searchVideo endpoint response’u (client tarafı)
struct SearchVideoResponse: Codable {
    let message: String
    let links: [YunaVideoLink]
    let conversationId: String?
    let debugQuery: String?
    
    // ✅ NEW
    let fallbackCode: String?
    let fallbackArgs: [String: String]?
}

func speakInUnity(from decoded: YunaResponse) {
    let payload: [String: Any] = [
        "text": decoded.text,
        "emotion": decoded.emotion,
        "speed": decoded.speed,
        "action": decoded.action
    ]

    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
          let json = String(data: data, encoding: .utf8)
    else {
        print("❌ speakInUnity: JSON serialize failed")
        return
    }

    json.withCString { msg in
        "YunaUnityBridge".withCString { obj in
            "SpeakFromiOS".withCString { method in
                UnitySendMessage(obj, method, msg)
            }
        }
    }
}

// MARK: - Persona (User-selected personality)

enum YunaVibe: String, CaseIterable, Codable { case cool, balanced, warm }
enum YunaExpressiveness: String, CaseIterable, Codable { case calm, medium, energetic }
enum YunaVerbosity: String, CaseIterable, Codable { case brief, normal, talkative }
enum YunaPlayfulness: String, CaseIterable, Codable { case serious, neutral, playful }

enum YunaAction {
    static let onlyTalk = "OnlyTalk"
    static let searchInternet = "SearchInternet"
    static let searchVideo = "SearchVideo"
}

struct YunaPersonaConfig: Codable, Equatable {
    var vibe: YunaVibe
    var expressiveness: YunaExpressiveness
    var verbosity: YunaVerbosity
    var playfulness: YunaPlayfulness

    static let `default` = YunaPersonaConfig(
        vibe: .balanced,
        expressiveness: .medium,
        verbosity: .normal,
        playfulness: .neutral
    )

    func asPayload() -> [String: Any] {
        return [
            "vibe": vibe.rawValue,
            "expressiveness": expressiveness.rawValue,
            "verbosity": verbosity.rawValue,
            "playfulness": playfulness.rawValue
        ]
    }
}

extension YunaIdentity {
    private static let personaKey = "yuna_persona_config"

    static func getPersonaConfig() -> YunaPersonaConfig {
        if let data = UserDefaults.standard.data(forKey: personaKey),
           let cfg = try? JSONDecoder().decode(YunaPersonaConfig.self, from: data) {
            return cfg
        }
        return .default
    }

    static func setPersonaConfig(_ cfg: YunaPersonaConfig) {
        if let data = try? JSONEncoder().encode(cfg) {
            UserDefaults.standard.set(data, forKey: personaKey)
        }
    }
}

// MARK: - Identity

enum YunaIdentity {
    private static let keychainService = "com.coreapps.yuna"
    private static let keychainAccount = "yuna_user_id"
    private static let convoKey = "yuna_conversation_id"

    static func getOrCreateUserId() -> String {
        if let existing = readKeychain(service: keychainService, account: keychainAccount),
           !existing.isEmpty {
            return existing
        }

        let fresh = UUID().uuidString
        _ = writeKeychain(service: keychainService, account: keychainAccount, value: fresh)
        return fresh
    }

    static func getConversationId() -> String? {
        UserDefaults.standard.string(forKey: convoKey)
    }

    static func setConversationId(_ id: String) {
        UserDefaults.standard.set(id, forKey: convoKey)
    }

    static func clearConversationId() {
        UserDefaults.standard.removeObject(forKey: convoKey)
    }

    private static func readKeychain(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8)
        else { return nil }

        return str
    }

    private static func writeKeychain(service: String, account: String, value: String) -> Bool {
        let data = Data(value.utf8)

        let delQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(delQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data
        ]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        return status == errSecSuccess
    }
}

extension YunaIdentity {
    static func newEventId() -> String { UUID().uuidString }
}

// MARK: - Video command classifier (client-side, iOS16+)

enum VideoCommand: Equatable {
    case openDefault
    case openIndex(Int) // 0..2
    case close
    case nothing
}

final class UnityBridge: NSObject {

    static let shared = UnityBridge()

    private var ufw: UnityFramework?
    private var hostWindow: UIWindow?
    private var hostRootVC: UIViewController?

    public static var unityReady: Bool = false

    private weak var closeButtonContainer: UIView?
    private weak var closeButton: UIButton?

    private weak var newChatButton: UIButton?

    private var isInitialized: Bool { ufw != nil }

    private weak var chatBarContainer: UIView?
    private weak var micButton: UIButton?
    private weak var textButton: UIButton?

    fileprivate var isAwaitingUnityTTS = false
    fileprivate var autoRestartListeningAfterUnity = true

    private weak var heardOverlay: UIView?
    private weak var heardLabel: UILabel?
    private var heardHideTimer: Timer?
    private var heardOverlayPinned: Bool = false
    
    private var wasMutedAtVideoStart: Bool = false

    private var pendingFollowup: YunaResponse? = nil
    private var isFetchingSearchFollowup: Bool = false

    // ✅ SearchVideo state
    private var pendingVideoFollowup: YunaResponse? = nil
    private var isFetchingVideoFollowup: Bool = false
    private var lastVideoLinks: [YunaVideoLink] = []
    private var isVideoPickerActive: Bool = false

    // ✅ WebView
    private weak var currentWebVC: YouTubeWebViewController?
    
    // ✅ Auto-close timer for WebView
    private var videoAutoCloseTimer: Timer?
    

    private let numberOfAvatars = 2

    private var activeAvatarId: Int {
        AvatarConfigRepo.shared.getSelectedAvatarId()
    }

    private var activeAvatarConfig: AvatarConfig {
        AvatarConfigRepo.shared.getConfig(avatarId: activeAvatarId, numberOfAvatars: numberOfAvatars)
    }

    public func setActiveAvatarId(_ avatarId: Int) {
        AvatarConfigRepo.shared.setSelectedAvatarId(avatarId)
    }

    // ✅ Speech manager (BARGE-IN enabled)
    private lazy var speechManager: SpeechManager = {
        let sm = SpeechManager(locale: Locale(identifier: "tr-TR"))

        sm.isAwaitingUnityTTS = { [weak self] in self?.isAwaitingUnityTTS ?? false }
        sm.setAwaitingUnityTTS = { [weak self] v in self?.isAwaitingUnityTTS = v }

        sm.setMicUI = { [weak self] listening in self?.setMicUI(listening: listening) }
        sm.showHeardOverlay = { [weak self] text in self?.showHeardOverlay(text) }
        sm.hideHeardOverlay = { [weak self] in self?.hideHeardOverlay() }

        sm.prepareForPlayback = { [weak self] in self?.prepareForPlayback() }
        sm.sendChatToBackend = { [weak self] text in self?.handleUserText(text) }

        // ✅ BARGE-IN hook: user konuşmaya başlayınca Unity TTS stop
        sm.onBargeIn = { [weak self] in
            guard let self else { return }
            self.handleBargeInStopTTS()
        }

        return sm
    }()

    // MARK: - Public
    func loadAvatar(_ avatarId: String) {
        
        avatarId.withCString { cStr in
            UnitySendMessage("AvatarManager", "LoadAvatar", cStr)
        }

        print("✅ iOS -> Unity LoadAvatar(\(avatarId))")
    }
    
    func showUnity() {
        if !isInitialized {
            initUnity()
        }

        guard let ufw = ufw else {
            print("❌ UnityBridge: ufw nil")
            return
        }

        guard let window = hostWindow else {
            print("❌ UnityBridge: hostWindow nil")
            return
        }

        guard let unityVC = ufw.appController()?.rootViewController else {
            print("❌ UnityBridge: unityVC nil")
            return
        }

        if hostRootVC == nil {
            hostRootVC = window.rootViewController
        }

        unityVC.view.isUserInteractionEnabled = true
        unityVC.view.isMultipleTouchEnabled = true

        installCloseButton(on: unityVC)
        installChatBar(on: unityVC)

        if UnityBridge.unityReady {
            setCloseVisible(true)
        }

        window.rootViewController = unityVC
        window.makeKeyAndVisible()

        print("✅ UnityBridge: rootViewController -> Unity")

        // ✅ STT always-on (unless user muted)
        speechManager.autoStartListeningIfPermitted()
        
        loadAvatar("yuna_c1"); // default avatar
        //kevin_c1
        //kevin_c2
        //yuna_c1
        //yuna_c2
    }

    func hideUnity() {
        guard let window = hostWindow else { return }
        guard let hostRootVC = hostRootVC else { return }

        closeVideoIfOpen()
        speechManager.stop()

        chatBarContainer?.removeFromSuperview()
        chatBarContainer = nil
        micButton = nil
        textButton = nil

        closeButtonContainer?.removeFromSuperview()
        closeButtonContainer = nil
        closeButton = nil

        newChatButton?.removeFromSuperview()
        newChatButton = nil

        window.rootViewController = hostRootVC
        window.makeKeyAndVisible()

        print("✅ UnityBridge: rootViewController -> Host")
    }

    // MARK: - Init Unity

    private func initUnity() {
        hostWindow = UIApplication.shared
            .connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })

        guard hostWindow != nil else {
            print("❌ UnityBridge: hostWindow bulunamadı")
            return
        }

        guard let framework = loadUnityFramework() else {
            print("❌ UnityBridge: UnityFramework load edilemedi")
            return
        }

        self.ufw = framework
        framework.setDataBundleId("com.unity3d.framework")

        framework.runEmbedded(
            withArgc: CommandLine.argc,
            argv: CommandLine.unsafeArgv,
            appLaunchOpts: nil
        )

        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("YunaUnityReady"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.setCloseVisible(true)
        }

        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("YunaUnityTTSFinished"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.onUnityTTSFinished()
        }

        print("✅ UnityBridge: runEmbedded OK")
    }

    private func unityFrameworkURL() -> URL? {
        Bundle.main.privateFrameworksURL?.appendingPathComponent("UnityFramework.framework")
    }

    private func loadUnityFramework() -> UnityFramework? {
        if let ufw { return ufw }

        guard let fwURL = unityFrameworkURL() else { return nil }
        guard let bundle = Bundle(url: fwURL) else { return nil }

        if !bundle.isLoaded {
            do { try bundle.load() } catch { return nil }
        }

        guard let principalClass = bundle.principalClass as? UnityFramework.Type else { return nil }
        return principalClass.getInstance()
    }

    // MARK: - BARGE-IN

    private func handleBargeInStopTTS() {
        // Unity TTS konuşuyorsa: stop et
        if isAwaitingUnityTTS {
            stopUnityTTSForBargeIn()
            

            // iOS state’i de indir (Unity "finished" eventini atmayabilir)
            isAwaitingUnityTTS = false
            speechManager.setAwaitingUnityTTS?(false)
            speechManager.setAllowShortCommandBargeIn(false)
        }
    }

    private func stopUnityTTSForBargeIn() {
        "".withCString { msg in
            "YunaUnityBridge".withCString { obj in
                "StopTTSForBargeIn".withCString { method in
                    UnitySendMessage(obj, method, msg)
                }
            }
        }

        showHeardOverlayPinned("⏭️ " + NSLocalizedString("Listening...", comment: ""))
        
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.hideHeardOverlay()
        }
    }

    // MARK: - Backend fallback localization

    private func localizedFallback(code: String?) -> String {
        switch code ?? "" {
        case "CHAT_GENERIC":
            return NSLocalizedString("I’m here with you. Tell me more.", comment: "")
        case "SEARCH_INTERNET_FAILED":
            return NSLocalizedString("I tried to look it up online, but something went wrong.", comment: "")
        case "SEARCH_INTERNET_EMPTY":
            return NSLocalizedString("I searched online but couldn’t extract a reliable answer.", comment: "")
        case "SEARCH_VIDEO_FAILED":
            return NSLocalizedString("There was a problem searching on YouTube. We can try again.", comment: "")
        case "SEARCH_VIDEO_HEADER_FALLBACK":
            return NSLocalizedString("I found some videos. Do you want me to open one of them?", comment: "")
        default:
            // last resort
            return NSLocalizedString("I’m here with you. Tell me more.", comment: "")
        }
    }

    private func resolveText(_ r: YunaResponse) -> String {
        let t = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return r.text }
        return localizedFallback(code: r.fallbackCode)
    }

    private func resolveSearchVideoMessage(_ r: SearchVideoResponse) -> String {
        let t = r.message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return r.message }
        return localizedFallback(code: r.fallbackCode)
    }
    
    
    // MARK: - Close Button

    private func installCloseButton(on unityVC: UIViewController) {
        if closeButtonContainer != nil { return }

        let container = UIView()
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = true
        container.translatesAutoresizingMaskIntoConstraints = false

        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.tintColor = .white
        button.setImage(UIImage(systemName: "xmark"), for: .normal)
        button.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        button.layer.cornerRadius = 16
        button.clipsToBounds = true
        button.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        container.addSubview(button)
        unityVC.view.addSubview(container)
        unityVC.view.bringSubviewToFront(container)

        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.topAnchor, constant: 12),
            container.trailingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            container.widthAnchor.constraint(equalToConstant: 44),
            container.heightAnchor.constraint(equalToConstant: 44),

            button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            button.topAnchor.constraint(equalTo: container.topAnchor),
            button.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        container.alpha = 0
        container.isHidden = true

        self.closeButtonContainer = container
        self.closeButton = button
    }

    func setCloseVisible(_ visible: Bool) {
        DispatchQueue.main.async {
            guard let c = self.closeButtonContainer else { return }
            if visible {
                UnityBridge.unityReady = true
                c.isHidden = false
                UIView.animate(withDuration: 0.25) { c.alpha = 1 }
            } else {
                c.alpha = 0
                c.isHidden = true
            }
        }
    }

    @objc private func closeTapped() {
        hideUnity()
    }

    // MARK: - Public Chat Controls

    public func resetConversation() {
        YunaIdentity.clearConversationId()
        print("🧼 ResetConversation: conversationId cleared (local). Next message will create a new conversation.")
    }

    public func forgetMe() {
        Task {
            do {
                try await callBackendForgetMe()
                YunaIdentity.clearConversationId()
                print("🧨 ForgetMe: server cleared (memory+history), local conversationId cleared.")
            } catch {
                print("❌ ForgetMe error:", error)
            }
        }
    }

    // MARK: - Backend: Forget Me

    private func callBackendForgetMe() async throws {
        let endpoint = "https://yuna-api.coreapps.co/user/forget"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad endpoint URL"])
        }

        let userId = YunaIdentity.getOrCreateUserId()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd",
            forHTTPHeaderField: "Authorization"
        )

        let body: [String: Any] = [
            "userId": userId
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, resp) = try await URLSession.shared.data(for: request)

        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "UnityBridge", code: -2, userInfo: [NSLocalizedDescriptionKey: "No HTTP response"])
        }

        let raw = String(data: data, encoding: .utf8) ?? ""
        if !(200...299).contains(http.statusCode) {
            throw NSError(domain: "UnityBridge", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "HTTP \(http.statusCode) - \(raw)"
            ])
        }

        print("✅ ForgetMe backend OK:", raw)
    }

    private func fireAndForgetMemoryWrite(userMessage: String, conversationId: String?) {
        let endpoint = "https://yuna-api.coreapps.co/memorywrite"
        guard let url = URL(string: endpoint) else { return }

        let userId = YunaIdentity.getOrCreateUserId()
        let eventId = YunaIdentity.newEventId()

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd", forHTTPHeaderField: "Authorization")

        var body: [String: Any] = [
            "userId": userId,
            "message": userMessage,
            "eventId": eventId,
            "displayName": UIDevice.current.name,
            "locale": Locale.current.identifier,
            "timezone": TimeZone.current.identifier
        ]
        if let cid = conversationId, !cid.isEmpty {
            body["conversationId"] = cid
        }

        req.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])

        URLSession.shared.dataTask(with: req) { data, resp, err in
            if let err = err {
                print("⚠️ memorywrite error:", err)
                return
            }
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                print("⚠️ memorywrite http \(http.statusCode): \(raw)")
            }
        }.resume()
    }

    // MARK: - Chat Bar

    private func installChatBar(on unityVC: UIViewController) {
        if chatBarContainer != nil { return }

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        container.layer.cornerRadius = 18
        container.clipsToBounds = true
        container.isUserInteractionEnabled = true

        let mic = UIButton(type: .system)
        mic.translatesAutoresizingMaskIntoConstraints = false
        mic.tintColor = .white
        mic.setImage(UIImage(systemName: "mic.fill"), for: .normal)
        mic.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        mic.layer.cornerRadius = 18
        mic.clipsToBounds = true
        mic.addTarget(self, action: #selector(micTapped), for: .touchUpInside)

        let text = UIButton(type: .system)
        text.translatesAutoresizingMaskIntoConstraints = false
        text.tintColor = .white
        text.setTitle("Text", for: .normal)
        text.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        text.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        text.layer.cornerRadius = 18
        text.clipsToBounds = true
        text.addTarget(self, action: #selector(textTapped), for: .touchUpInside)

        let newChat = UIButton(type: .system)
        newChat.translatesAutoresizingMaskIntoConstraints = false
        newChat.tintColor = .white
        newChat.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        newChat.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        newChat.layer.cornerRadius = 18
        newChat.clipsToBounds = true
        newChat.addTarget(self, action: #selector(newChatTapped), for: .touchUpInside)

        container.addSubview(mic)
        container.addSubview(newChat)
        container.addSubview(text)

        unityVC.view.addSubview(container)
        unityVC.view.bringSubviewToFront(container)

        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            container.trailingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            container.bottomAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.bottomAnchor, constant: -14),
            container.heightAnchor.constraint(equalToConstant: 56),

            mic.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            mic.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            mic.widthAnchor.constraint(equalToConstant: 44),
            mic.heightAnchor.constraint(equalToConstant: 44),

            newChat.leadingAnchor.constraint(equalTo: mic.trailingAnchor, constant: 10),
            newChat.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            newChat.widthAnchor.constraint(equalToConstant: 44),
            newChat.heightAnchor.constraint(equalToConstant: 44),

            text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            text.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            text.widthAnchor.constraint(equalToConstant: 90),
            text.heightAnchor.constraint(equalToConstant: 44),
        ])

        self.chatBarContainer = container
        self.micButton = mic
        self.textButton = text
        self.newChatButton = newChat

        // Heard overlay
        let overlay = UIView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        overlay.layer.cornerRadius = 14
        overlay.clipsToBounds = true
        overlay.isHidden = true
        overlay.alpha = 0

        let lbl = UILabel()
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.textColor = .white
        lbl.font = .systemFont(ofSize: 14, weight: .semibold)
        lbl.numberOfLines = 3
        lbl.textAlignment = .left

        overlay.addSubview(lbl)
        unityVC.view.addSubview(overlay)
        unityVC.view.bringSubviewToFront(overlay)

        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            overlay.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            overlay.bottomAnchor.constraint(equalTo: container.topAnchor, constant: -10),
            overlay.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            lbl.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 12),
            lbl.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -12),
            lbl.topAnchor.constraint(equalTo: overlay.topAnchor, constant: 10),
            lbl.bottomAnchor.constraint(equalTo: overlay.bottomAnchor, constant: -10),
        ])

        self.heardOverlay = overlay
        self.heardLabel = lbl
    }

    @objc private func newChatTapped() {
        // ✅ TTS sürerken de izin verelim; gerekirse barge-in ile stop edelim
        if isAwaitingUnityTTS {
            handleBargeInStopTTS()
        }

        guard let topVC = topMostViewController() else { return }

        let alert = UIAlertController(
            title: "New Chat",
            message: "Start a new chat? Your long-term memory will stay, but the current conversation context will reset.",
            preferredStyle: .alert
        )

        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Start", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.resetConversation()
            self.lastVideoLinks = []
            self.isVideoPickerActive = false
            
            self.showHeardOverlay("✅ " + NSLocalizedString("New chat started", comment: ""))
            
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.hideHeardOverlay()
            }
        })

        topVC.present(alert, animated: true)
    }

    @objc private func micTapped() {
        // ✅ TTS sırasında mic toggle: user isterse mute edebilsin.
        // Konuşursa zaten STT barge-in ile TTS stop edecektir.
        speechManager.toggleMic()
    }

    // MARK: - Heard overlay

    private func showHeardOverlay(_ text: String) {
        DispatchQueue.main.async {
            if self.heardOverlayPinned {
                self.heardLabel?.text = text
                guard let v = self.heardOverlay else { return }
                if v.isHidden {
                    v.isHidden = false
                    UIView.animate(withDuration: 0.18) { v.alpha = 1 }
                }
                return
            }

            self.heardHideTimer?.invalidate()
            self.heardHideTimer = nil

            self.heardLabel?.text = text

            guard let v = self.heardOverlay else { return }
            v.isHidden = false
            UIView.animate(withDuration: 0.18) { v.alpha = 1 }

            self.heardHideTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: false) { [weak self] _ in
                self?.hideHeardOverlay()
            }
            if let t = self.heardHideTimer {
                RunLoop.main.add(t, forMode: .common)
            }
        }
    }

    private func showHeardOverlayPinned(_ text: String) {
        DispatchQueue.main.async {
            self.heardOverlayPinned = true
            self.heardHideTimer?.invalidate()
            self.heardHideTimer = nil

            self.heardLabel?.text = text
            guard let v = self.heardOverlay else { return }
            v.isHidden = false
            UIView.animate(withDuration: 0.18) { v.alpha = 1 }
        }
    }

    private func overlayHideDelay(for ttsText: String) -> TimeInterval {
        let n = ttsText.count
        let base: TimeInterval = 0.75
        let perChar: TimeInterval = 0.0010
        let minD: TimeInterval = 0.60
        let maxD: TimeInterval = 2.10
        let d = base + (TimeInterval(n) * perChar)
        return max(minD, min(maxD, d))
    }

    private func delayedHideHeardOverlay(for ttsText: String) {
        let d = overlayHideDelay(for: ttsText)
        DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
            self?.hideHeardOverlay()
        }
    }

    private func hideHeardOverlay() {
        DispatchQueue.main.async {
            self.heardOverlayPinned = false
            self.heardHideTimer?.invalidate()
            self.heardHideTimer = nil

            guard let v = self.heardOverlay else { return }
            UIView.animate(withDuration: 0.18, animations: { v.alpha = 0 }) { _ in
                v.isHidden = true
            }
        }
    }

    // MARK: - Mic UI

    fileprivate func setMicUI(listening: Bool) {
        DispatchQueue.main.async {
            guard let mic = self.micButton else { return }

            if listening {
                mic.setImage(UIImage(systemName: "mic.fill"), for: .normal)
                mic.backgroundColor = UIColor.systemRed.withAlphaComponent(0.45)
            } else {
                mic.setImage(UIImage(systemName: "mic.slash.fill"), for: .normal)
                mic.backgroundColor = UIColor.black.withAlphaComponent(0.35)
            }
        }
    }

    // MARK: - Playback switch

    fileprivate func prepareForPlayback() {
        do {
            try speechManager.configureAudioSessionForPlayback()
        } catch {
            print("⚠️ prepareForPlayback error:", error)
        }
    }

    // MARK: - Unity callback

    public func onUnityTTSFinished() {
        isAwaitingUnityTTS = false

        // 1) SearchInternet follow-up
        if let follow = pendingFollowup {
            pendingFollowup = nil
            speechManager.setAwaitingUnityTTS?(true)
            speechManager.prepareForPlayback?()
            delayedHideHeardOverlay(for: follow.text)
            speakInUnity(from: follow)
            autoRestartListeningAfterUnity = true
            return
        }

        // 2) SearchVideo follow-up
        if let follow = pendingVideoFollowup {
            pendingVideoFollowup = nil
            speechManager.setAwaitingUnityTTS?(true)
            speechManager.prepareForPlayback?()
            delayedHideHeardOverlay(for: follow.text)
            speakInUnity(from: follow)
            autoRestartListeningAfterUnity = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self else { return }
                speechManager.setAllowShortCommandBargeIn(true)
            }
            return
        }

        // ✅ Barge-in sisteminde STT zaten açık; burada sadece state'i indiriyoruz.
        speechManager.onUnityTTSFinished(autoRestart: autoRestartListeningAfterUnity)
    }

    // MARK: - Text input

    @objc private func textTapped() {
        // TTS sırasında text göndermek istenirse: önce stop et (opsiyonel ama doğru)
        if isAwaitingUnityTTS {
            handleBargeInStopTTS()
        }

        guard let topVC = topMostViewController() else { return }

        let alert = UIAlertController(title: "Message", message: nil, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = "Type…"
            tf.autocapitalizationType = .sentences
        }

        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Send", style: .default) { [weak alert, weak self] _ in
            guard let self else { return }
            let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { return }

            self.handleUserText(text)
        })

        topVC.present(alert, animated: true)
    }

    private func cancelVideoAutoCloseTimer() {
        DispatchQueue.main.async {
            self.videoAutoCloseTimer?.invalidate()
            self.videoAutoCloseTimer = nil
        }
    }

    private func scheduleVideoAutoClose(durationSec: Int) {
        guard durationSec > 0 else { return }

        let buffer: TimeInterval = 5.0
        let total = TimeInterval(durationSec) + buffer

        DispatchQueue.main.async {
            
            let t = Timer.scheduledTimer(withTimeInterval: total, repeats: false) { [weak self] _ in
                guard let self else { return }
                if self.currentWebVC != nil {
                    self.closeVideoIfOpen()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            self.videoAutoCloseTimer = t
        }
    }
    
    private func openVideoAtIndex(_ idx: Int) {
        guard idx >= 0, idx < lastVideoLinks.count else { return }
        guard let topVC = topMostViewController() else { return }
  
        let link = lastVideoLinks[idx]
        guard let url = URL(string: link.url) else { return }
        
        let duration = link.durationSec ?? 0
        if duration > 0 {
            scheduleVideoAutoClose(durationSec: duration)
            print("WILL AUTO CLOSE AFTER: ", duration)
        }

        let web = YouTubeWebViewController(url: url, titleText: link.title)
        web.onClose = { [weak self] in
            self?.cancelVideoAutoCloseTimer()
            self?.currentWebVC = nil
            
            if (self?.wasMutedAtVideoStart == false)
            {
                self?.speechManager.toggleMic()
            }
            do {
                try self?.speechManager.configureAudioSessionForRecording(force: true)
            } catch {
                print("❌ AVAudioSession error:", error)
            }
        }
        
        web.onUserInteraction = { [weak self] in
            // ✅ user touched the webview => disable auto-close
            self?.cancelVideoAutoCloseTimer()
            print("AUTO CLOSE TIMER DISABLED")
        }
        
        self.wasMutedAtVideoStart = speechManager.getUserMuted()
        if (self.wasMutedAtVideoStart == false)
        {
            speechManager.toggleMic()
        }
        self.speechManager.setAwaitingUnityTTS?(false)
        do {
            try self.speechManager.configureAudioSessionForOthers()
        } catch {
            print("❌ AVAudioSession error:", error)
        }
        
       

        currentWebVC = web
        isVideoPickerActive = false

        topVC.present(web, animated: true)
    }

    private func forwardToChat(_ message: String) {
        // ✅ Turn-based STT cleanup kaldırıldı.
        // SpeechManager finalization sırasında zaten kısa stop/restart yapıyor.
        speechManager.setAwaitingUnityTTS?(true)
        speechManager.prepareForPlayback?()
        speechManager.lastFinalTextAt = Date()
        sendChatToBackend(message)
    }

    fileprivate func handleUserText(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return }

        // ✅ Eğer Unity konuşuyorsa ve kullanıcı text gönderiyorsa, önce stop et
        if isAwaitingUnityTTS {
            handleBargeInStopTTS()
        }

        // ✅ Video seçim modundayken: komutu backend classifier’dan al
        if isVideoPickerActive, !lastVideoLinks.isEmpty {
          
            showHeardOverlayPinned("✅ " + NSLocalizedString("Understood", comment: ""))
            
            speechManager.setAllowShortCommandBargeIn(false)

            Task { [weak self] in
                guard let self else { return }
                do {
                    let r = try await self.callBackendCommandVideo(
                        userMessage: trimmed,
                        conversationId: YunaIdentity.getConversationId(),
                        candidates: self.lastVideoLinks
                    )

                    print("✅ COMMAND RESPONSE:", r)
                    
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.hideHeardOverlay()

                        switch r.command {
                        
                        case "Open", "Open_1":
                            self.openVideoAtIndex(0)

                        case "Open_2":
                            self.openVideoAtIndex(1)

                        case "Open_3":
                            self.openVideoAtIndex(2)

                        case "Open_4":
                            self.openVideoAtIndex(3)

                        case "Open_5":
                            self.openVideoAtIndex(4)

                        case "Nothing":
                            self.forwardToChat(trimmed)

                        default:
                            self.forwardToChat(trimmed)
                        }
                
                    }

                } catch {
                    DispatchQueue.main.async { [weak self] in
                        self?.hideHeardOverlay()
                        self?.forwardToChat(trimmed)
                    }
                    print("⚠️ commandVideo error:", error)
                }
            }

            return
        }

        forwardToChat(trimmed)
    }

    fileprivate func sendChatToBackend(_ message: String) {
        if let web = self.currentWebVC {
            return
        }
        print("✅ SENDING TO BACKEND:", message)
        Task {
            do {
                let response = try await callBackendChat(message: message, history: [])
                print("✅ BACKEND RESPONSE:", response.rawJSON)
            } catch {
                print("❌ BACKEND ERROR:", error)
            }
        }
    }

    private func topMostViewController() -> UIViewController? {
        guard let window = hostWindow else { return nil }
        var top = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    // MARK: - WebView open/close

    private func closeVideoIfOpen() {
        DispatchQueue.main.async {
            self.cancelVideoAutoCloseTimer()
            if let web = self.currentWebVC {
                web.dismiss(animated: true)
                self.currentWebVC = nil
            }
        }
    }

    // MARK: - Networking

    private struct BackendDebugResult {
        let parsed: YunaResponse
        let rawJSON: String
    }

    private func callBackendSearchInternet(userMessage: String, conversationId: String?) async throws -> YunaResponse {
        let endpoint = "https://yuna-api.coreapps.co/search"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad search endpoint URL"])
        }

        let userId = YunaIdentity.getOrCreateUserId()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd",
            forHTTPHeaderField: "Authorization"
        )

        var body: [String: Any] = [
            "userId": userId,
            "message": userMessage,
            "timezone": TimeZone.current.identifier,
            "region": Locale.current.region?.identifier ?? "US"
        ]
        if let cid = conversationId, !cid.isEmpty {
            body["conversationId"] = cid
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, resp) = try await URLSession.shared.data(for: request)

        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "UnityBridge", code: -2, userInfo: [NSLocalizedDescriptionKey: "No HTTP response (search)"])
        }

        let raw = String(data: data, encoding: .utf8) ?? ""
        if !(200...299).contains(http.statusCode) {
            throw NSError(domain: "UnityBridge", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "Search HTTP \(http.statusCode) - \(raw)"
            ])
        }

        return try JSONDecoder().decode(YunaResponse.self, from: data)
    }

    private func callBackendSearchVideo(userMessage: String, conversationId: String?) async throws -> SearchVideoResponse {
        let endpoint = "https://yuna-api.coreapps.co/searchVideo"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad searchVideo endpoint URL"])
        }

        let userId = YunaIdentity.getOrCreateUserId()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd",
            forHTTPHeaderField: "Authorization"
        )

        var body: [String: Any] = [
            "userId": userId,
            "message": userMessage,
            "timezone": TimeZone.current.identifier,
            "region": Locale.current.region?.identifier ?? "US"
        ]
        if let cid = conversationId, !cid.isEmpty {
            body["conversationId"] = cid
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, resp) = try await URLSession.shared.data(for: request)

        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "UnityBridge", code: -2, userInfo: [NSLocalizedDescriptionKey: "No HTTP response (searchVideo)"])
        }

        let raw = String(data: data, encoding: .utf8) ?? ""
        if !(200...299).contains(http.statusCode) {
            throw NSError(domain: "UnityBridge", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "SearchVideo HTTP \(http.statusCode) - \(raw)"
            ])
        }

        return try JSONDecoder().decode(SearchVideoResponse.self, from: data)
    }

    private func callBackendChat(message: String, history: [[String: String]] = []) async throws -> BackendDebugResult {

        let endpoint = "https://yuna-api.coreapps.co/chat"

        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad endpoint URL"])
        }

        let userId = YunaIdentity.getOrCreateUserId()
        let existingConversationId = YunaIdentity.getConversationId()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd",
            forHTTPHeaderField: "Authorization"
        )

        let cfg = activeAvatarConfig.persona
        var persona: [String: Any] = [
            "assistantName": activeAvatarConfig.assistantName,
            "gender": "female"
        ]
        for (k, v) in cfg.asPayload() {
            persona[k] = v
        }

        if let style = (UserDefaults.standard.string(forKey: "yuna_persona_style")?.trimmingCharacters(in: .whitespacesAndNewlines)),
           !style.isEmpty {
            persona["style"] = String(style.prefix(120))
        }

        var body: [String: Any] = [
            "userId": userId,
            "message": message,
            "persona": persona,
            "timezone": TimeZone.current.identifier
        ]

        if let cid = existingConversationId, !cid.isEmpty {
            body["conversationId"] = cid
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, resp) = try await URLSession.shared.data(for: request)

        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "UnityBridge", code: -2, userInfo: [NSLocalizedDescriptionKey: "No HTTP response"])
        }

        let raw = String(data: data, encoding: .utf8) ?? ""
        if !(200...299).contains(http.statusCode) {
            throw NSError(domain: "UnityBridge", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "HTTP \(http.statusCode) - \(raw)"
            ])
        }

        let decoded = try JSONDecoder().decode(YunaResponse.self, from: data)

        if let newCid = decoded.conversationId, !newCid.isEmpty {
            YunaIdentity.setConversationId(newCid)
        }

        fireAndForgetMemoryWrite(userMessage: message, conversationId: decoded.conversationId)

        // ✅ Unity konuşmaya başlıyor: isAwaitingUnityTTS true ama STT çalışmaya devam edecek.
        speechManager.setAwaitingUnityTTS?(true)
        speechManager.prepareForPlayback?()
        
        let resolved = YunaResponse(
            text: resolveText(decoded),
            action: decoded.action,
            emotion: decoded.emotion,
            speed: decoded.speed,
            conversationId: decoded.conversationId,
            assistantName: decoded.assistantName,
            fallbackCode: decoded.fallbackCode,
            fallbackArgs: decoded.fallbackArgs
        )

        speakInUnity(from: resolved)
        
        
        speakInUnity(from: decoded)

        // --- Handle actions ---

        if decoded.action == YunaAction.searchInternet {
            autoRestartListeningAfterUnity = false
            showHeardOverlayPinned("🔎 " + NSLocalizedString("Searching...", comment: ""))
            

            if !isFetchingSearchFollowup {
                isFetchingSearchFollowup = true
                Task { [weak self] in
                    guard let self else { return }
                    defer { self.isFetchingSearchFollowup = false }

                    do {
                        let follow = try await self.callBackendSearchInternet(
                            userMessage: message,
                            conversationId: decoded.conversationId
                        )

                        DispatchQueue.main.async { [weak self] in
                            guard let self else { return }

                            if self.isAwaitingUnityTTS == false {
                                self.speechManager.setAwaitingUnityTTS?(true)
                                self.speechManager.prepareForPlayback?()
                                self.delayedHideHeardOverlay(for: follow.text)
                                speakInUnity(from: follow)
                                self.autoRestartListeningAfterUnity = true
                            } else {
                                self.pendingFollowup = follow
                            }
                        }
                    } catch {
                        DispatchQueue.main.async { [weak self] in
                            guard let self else { return }
                            let fallback = YunaResponse(
                                text: NSLocalizedString("I tried to look it up online, but something went wrong.", comment: ""),
                                action: YunaAction.onlyTalk,
                                emotion: "Neutral",
                                speed: 1.0,
                                conversationId: decoded.conversationId,
                                assistantName: decoded.assistantName,
                                fallbackCode: "SEARCH_INTERNET_FAILED",
                                fallbackArgs: nil
                            )

                            if self.isAwaitingUnityTTS == false {
                                self.speechManager.setAwaitingUnityTTS?(true)
                                self.speechManager.prepareForPlayback?()
                                speakInUnity(from: fallback)
                                self.autoRestartListeningAfterUnity = true
                                self.hideHeardOverlay()
                            } else {
                                self.pendingFollowup = fallback
                            }
                        }
                    }
                }
            }

        } else if decoded.action == YunaAction.searchVideo {
            autoRestartListeningAfterUnity = false
            showHeardOverlayPinned("▶️ " + NSLocalizedString("I'm searching on YouTube...", comment: ""))

            if !isFetchingVideoFollowup {
                isFetchingVideoFollowup = true
                Task { [weak self] in
                    guard let self else { return }
                    defer { self.isFetchingVideoFollowup = false }

                    do {
                        let out = try await self.callBackendSearchVideo(
                            userMessage: message,
                            conversationId: decoded.conversationId
                        )

                        let links = Array(out.links.prefix(5))
                        self.lastVideoLinks = links
                        self.isVideoPickerActive = !links.isEmpty

                        let msg = resolveSearchVideoMessage(out)

                        let follow = YunaResponse(
                            text: msg,
                            action: YunaAction.onlyTalk,
                            emotion: "Neutral",
                            speed: 1.0,
                            conversationId: out.conversationId ?? decoded.conversationId,
                            assistantName: decoded.assistantName,
                            fallbackCode: out.fallbackCode,
                            fallbackArgs: out.fallbackArgs
                        )

                        DispatchQueue.main.async { [weak self] in
                            guard let self else { return }

                            if self.isAwaitingUnityTTS == false {
                                self.speechManager.setAwaitingUnityTTS?(true)
                                self.speechManager.prepareForPlayback?()
                                self.delayedHideHeardOverlay(for: follow.text)
                                speakInUnity(from: follow)
                                self.autoRestartListeningAfterUnity = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                                    guard let self else { return }
                                    speechManager.setAllowShortCommandBargeIn(true)
                                }
                                
                            } else {
                                self.pendingVideoFollowup = follow
                            }
                        }
                    } catch {
                        DispatchQueue.main.async { [weak self] in
                            guard let self else { return }
                            self.lastVideoLinks = []
                            self.isVideoPickerActive = false

                            let fallback = YunaResponse(
                                text: NSLocalizedString("There was a problem searching on YouTube. We can try again.", comment: ""),
                                action: YunaAction.onlyTalk,
                                emotion: "Neutral",
                                speed: 1.0,
                                conversationId: decoded.conversationId,
                                assistantName: decoded.assistantName,
                                fallbackCode: "SEARCH_INTERNET_FAILED",
                                fallbackArgs: nil
                            )

                            if self.isAwaitingUnityTTS == false {
                                self.speechManager.setAwaitingUnityTTS?(true)
                                self.speechManager.prepareForPlayback?()
                                speakInUnity(from: fallback)
                                self.autoRestartListeningAfterUnity = true
                                self.hideHeardOverlay()
                            } else {
                                self.pendingVideoFollowup = fallback
                            }
                        }
                    }
                }
            }

        } else {
            autoRestartListeningAfterUnity = true
        }

        return BackendDebugResult(parsed: decoded, rawJSON: raw)
    }

    private func callBackendCommandVideo(
        userMessage: String,
        conversationId: String?,
        candidates: [YunaVideoLink]
    ) async throws -> CommandVideoResponse {

        let endpoint = "https://yuna-api.coreapps.co/commandVideo"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad commandVideo endpoint URL"])
        }

        let userId = YunaIdentity.getOrCreateUserId()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd", forHTTPHeaderField: "Authorization")

        let body = CommandVideoRequest(
            userId: userId,
            message: userMessage,
            timezone: TimeZone.current.identifier,
            conversationId: conversationId,
            candidates: Array(candidates.prefix(3))
        )

        request.httpBody = try JSONEncoder().encode(body)

        let (data, resp) = try await URLSession.shared.data(for: request)

        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "UnityBridge", code: -2, userInfo: [NSLocalizedDescriptionKey: "No HTTP response (commandVideo)"])
        }

        let raw = String(data: data, encoding: .utf8) ?? ""
        if !(200...299).contains(http.statusCode) {
            throw NSError(domain: "UnityBridge", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "CommandVideo HTTP \(http.statusCode) - \(raw)"
            ])
        }

        return try JSONDecoder().decode(CommandVideoResponse.self, from: data)
    }
}
