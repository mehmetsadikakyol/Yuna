import UIKit
import UnityFramework
import Security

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

    // ✅ Worker artık bunları da döndürüyor
    let conversationId: String?
    let assistantName: String?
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

enum YunaVibe: String, CaseIterable, Codable {
    case cool
    case balanced
    case warm
}

enum YunaExpressiveness: String, CaseIterable, Codable {
    case calm
    case medium
    case energetic
}

enum YunaVerbosity: String, CaseIterable, Codable {
    case brief
    case normal
    case talkative
}

enum YunaPlayfulness: String, CaseIterable, Codable {
    case serious
    case neutral
    case playful
}

enum YunaAction {
    static let onlyTalk = "OnlyTalk"
    static let searchInternet = "SearchInternet"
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

    /// Backend'in beklediği payload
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

enum YunaIdentity {
    private static let keychainService = "com.coreapps.yuna"
    private static let keychainAccount = "yuna_user_id"
    private static let convoKey = "yuna_conversation_id"

    // ✅ USER ID (Keychain)
    static func getOrCreateUserId() -> String {
        if let existing = readKeychain(service: keychainService, account: keychainAccount),
           !existing.isEmpty {
            return existing
        }

        let fresh = UUID().uuidString
        _ = writeKeychain(service: keychainService, account: keychainAccount, value: fresh)
        return fresh
    }

    // ✅ Conversation ID (UserDefaults) — istersen "New Chat" ile sıfırlarsın
    static func getConversationId() -> String? {
        UserDefaults.standard.string(forKey: convoKey)
    }

    static func setConversationId(_ id: String) {
        UserDefaults.standard.set(id, forKey: convoKey)
    }

    static func clearConversationId() {
        UserDefaults.standard.removeObject(forKey: convoKey)
    }

    // MARK: - Keychain helpers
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

        // önce sil, sonra ekle (en sorunsuz yol)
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
    static func newEventId() -> String {
        UUID().uuidString
    }
}

final class UnityBridge: NSObject {
    
    static let shared = UnityBridge()
    
    private var ufw: UnityFramework?
    private var hostWindow: UIWindow?
    private var hostRootVC: UIViewController?
    
    public static var unityReady: Bool = false
    
    // ✅ Close overlay refs
    private weak var closeButtonContainer: UIView?
    private weak var closeButton: UIButton?
    
    // ✅ New Chat button refs
    private weak var newChatButton: UIButton?
    
    // ✅ Test button refs
    private weak var testButton: UIButton?
    
    private var isInitialized: Bool { ufw != nil }
    
    // ✅ Bottom chat bar refs
    private weak var chatBarContainer: UIView?
    private weak var micButton: UIButton?
    private weak var textButton: UIButton?
    
    // ✅ Conversation gate (TTS playing while we should NOT listen)
    fileprivate var isAwaitingUnityTTS = false
    fileprivate var autoRestartListeningAfterUnity = true
    
    // ✅ “User said …” overlay
    private weak var heardOverlay: UIView?
    private weak var heardLabel: UILabel?
    private var heardHideTimer: Timer?
    
    private var heardOverlayPinned: Bool = false
    
    // ✅ SearchInternet follow-up queue
    private var pendingFollowup: YunaResponse? = nil
    private var isFetchingSearchFollowup: Bool = false
    
    private let numberOfAvatars = 2 // release’te 2. Sonra 4 yaparsın.

    private var activeAvatarId: Int {
        AvatarConfigRepo.shared.getSelectedAvatarId()
    }

    private var activeAvatarConfig: AvatarConfig {
        AvatarConfigRepo.shared.getConfig(avatarId: activeAvatarId, numberOfAvatars: numberOfAvatars)
    }
    
    public func setActiveAvatarId(_ avatarId: Int) {
        AvatarConfigRepo.shared.setSelectedAvatarId(avatarId)
    }
    
    // ✅ Speech manager (all STT logic moved there)
    private lazy var speechManager: SpeechManager = {
        let sm = SpeechManager(
            //locale: Locale(identifier: "en-US"),
            locale: Locale(identifier: "tr-TR")
        )
        
        // Gate state
        sm.isAwaitingUnityTTS = { [weak self] in
            return self?.isAwaitingUnityTTS ?? false
        }
        sm.setAwaitingUnityTTS = { [weak self] v in
            self?.isAwaitingUnityTTS = v
        }
        
        // UI hooks
        sm.setMicUI = { [weak self] listening in
            self?.setMicUI(listening: listening)
        }
        sm.showHeardOverlay = { [weak self] text in
            self?.showHeardOverlay(text)
        }
        sm.hideHeardOverlay = { [weak self] in
            self?.hideHeardOverlay()
        }
        
        // Audio session switch for playback
        sm.prepareForPlayback = { [weak self] in
            self?.prepareForPlayback()
        }
        
        // Backend send
        sm.sendChatToBackend = { [weak self] text in
            self?.sendChatToBackend(text)
        }
        
        return sm
    }()
    
    // MARK: - Public
    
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
        installTestButton(on: unityVC)
        installChatBar(on: unityVC)
        
        if UnityBridge.unityReady {
            setCloseVisible(true)
        }
        
        window.rootViewController = unityVC
        window.makeKeyAndVisible()
        
        print("✅ UnityBridge: rootViewController -> Unity")
        
        // ✅ Auto start STT if permitted
        speechManager.autoStartListeningIfPermitted()
    }
    
    func hideUnity() {
        guard let window = hostWindow else { return }
        guard let hostRootVC = hostRootVC else { return }
        
        speechManager.stop()
        
        chatBarContainer?.removeFromSuperview()
        chatBarContainer = nil
        micButton = nil
        textButton = nil
        
        closeButtonContainer?.removeFromSuperview()
        closeButtonContainer = nil
        closeButton = nil
        
        testButton?.removeFromSuperview()
        testButton = nil
        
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

    /// New Chat = sadece mevcut conversation akışını sıfırlar (memory kalır)
    public func resetConversation() {
        YunaIdentity.clearConversationId()
        print("🧼 ResetConversation: conversationId cleared (local). Next message will create a new conversation.")
    }

    /// Forget Me = server’da memory + message history sil, sonra conversationId sıfırla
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
        
        // cloudflare
        //let endpoint = "https://yuna-api.example.workers.dev/user/forget"
        // AWS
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

        // İstersen JSON parse edip ok:true doğrulayabilirsin.
        print("✅ ForgetMe backend OK:", raw)
    }
    
    private func fireAndForgetMemoryWrite(userMessage: String, conversationId: String?) {
        // Endpoint
        let endpoint = "https://yuna-api.coreapps.co/memorywrite"
        guard let url = URL(string: endpoint) else { return }

        let userId = YunaIdentity.getOrCreateUserId()
        let eventId = YunaIdentity.newEventId()

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd", forHTTPHeaderField: "Authorization")

        // displayName / locale / timezone gönderirsen extractor daha iyi karar verir
        var body: [String: Any] = [
            "userId": userId,
            "message": userMessage,
            "eventId": eventId,
            "displayName": UIDevice.current.name, // istersen kaldır/degistir
            "locale": Locale.current.identifier,
            "timezone": TimeZone.current.identifier
        ]
        if let cid = conversationId, !cid.isEmpty {
            body["conversationId"] = cid
        }

        req.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])

        // Fire-and-forget (await yok)
        URLSession.shared.dataTask(with: req) { data, resp, err in
            if let err = err {
                print("⚠️ memorywrite error:", err)
                return
            }
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                print("⚠️ memorywrite http \(http.statusCode): \(raw)")
            } else {
                // 202 de gelebilir, sorun değil
                // print("✅ memorywrite accepted")
            }
        }.resume()
    }
    
    
    // MARK: - Test Button
    
    private func installTestButton(on unityVC: UIViewController) {
        if testButton != nil { return }
        
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.setTitle("Test", for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        btn.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        btn.layer.cornerRadius = 12
        btn.clipsToBounds = true
        btn.addTarget(self, action: #selector(testRequestTapped), for: .touchUpInside)
        
        unityVC.view.addSubview(btn)
        unityVC.view.bringSubviewToFront(btn)
        
        NSLayoutConstraint.activate([
            btn.topAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.topAnchor, constant: 12),
            btn.trailingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.trailingAnchor, constant: -12 - 44 - 10),
            btn.heightAnchor.constraint(equalToConstant: 32),
            btn.widthAnchor.constraint(equalToConstant: 60),
        ])
        
        self.testButton = btn
    }
    
    @objc private func testRequestTapped() {
        Task {
            do {
                let response = try await callBackendChat(message: "Hello from iOS 👋", history: [
                ])
                print("✅ BACKEND RESPONSE:", response)
            } catch {
                print("❌ BACKEND ERROR:", error)
            }
        }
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
        
        // ✅ Heard overlay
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
        lbl.numberOfLines = 2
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
        self.newChatButton = newChat
    }
    
    @objc private func newChatTapped() {
        if isAwaitingUnityTTS { return }
        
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

            // opsiyonel: kullanıcıya küçük bir feedback ver
            self.showHeardOverlay("✅ New chat started")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.hideHeardOverlay()
            }
        })

        topVC.present(alert, animated: true)
    }
    
    @objc private func micTapped() {
        if isAwaitingUnityTTS { return }
           speechManager.toggleMic()
    }
    
    // MARK: - Heard overlay
    
    private func showHeardOverlay(_ text: String) {
        DispatchQueue.main.async {
            // Eğer pinned ise: sadece text güncelle, timer kurma
            if self.heardOverlayPinned {
                self.heardLabel?.text = text
                guard let v = self.heardOverlay else { return }
                if v.isHidden {
                    v.isHidden = false
                    UIView.animate(withDuration: 0.18) { v.alpha = 1 }
                }
                return
            }

            // Normal davranış (4sn sonra hide)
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

        // Base: kısa cevaplar için hızlı his
        let base: TimeInterval = 0.75

        // Her 100 karakterde +0.10s gibi düşün (senin gözlemlerine yakın)
        let perChar: TimeInterval = 0.0010  // 100 char -> +0.10s

        // Clamp: aşırı uzamasın / çok kısa kalmasın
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
        // Unity "ses bitti" dedi
        isAwaitingUnityTTS = false

        // ✅ Eğer SearchInternet follow-up hazırsa, şimdi okut
        if let follow = pendingFollowup {
            pendingFollowup = nil

            // ikinci konuşmada da dinlemeyi kapalı tut
            speechManager.setAwaitingUnityTTS?(true)
            speechManager.prepareForPlayback?()

            // ✅ Konuşma başlayacağı an kapat
            delayedHideHeardOverlay(for: follow.text)
            // follow-up’ı okut
            speakInUnity(from: follow)

            // follow-up bittikten sonra yeniden dinlemeye dönmek istiyoruz
            autoRestartListeningAfterUnity = true

            return
        }

        // Normal akış
        speechManager.onUnityTTSFinished(autoRestart: autoRestartListeningAfterUnity)
    }
    
    // MARK: - Text input
    
    @objc private func textTapped() {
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
            
            speechManager.stopSTTMonitorTimer()
            speechManager.finishListeningCleanup(cancelTask: false)

            speechManager.setAwaitingUnityTTS?(true)
            speechManager.prepareForPlayback?()

            speechManager.lastFinalTextAt = Date()
            
            self.sendChatToBackend(text)
        })
        
        topVC.present(alert, animated: true)
    }
    
    fileprivate func sendChatToBackend(_ message: String) {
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
    
    // MARK: - Networking
    
    private struct BackendDebugResult {
        let parsed: YunaResponse
        let rawJSON: String
    }
    
    private func callBackendSearchInternet(userMessage: String, conversationId: String?) async throws -> YunaResponse {

        // ✅ AWS (senin koyacağın endpoint)
        // Örn: /search veya /searchinternet — hangisini yazdıysan onu kullan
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
    
    private func callBackendChat(message: String, history: [[String: String]] = []) async throws -> BackendDebugResult {
        
        // cloudflare
        //let endpoint = "https://yuna-api.example.workers.dev/chat"
        
        // AWS
        let endpoint = "https://yuna-api.coreapps.co/chat"
        
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad endpoint URL"])
        }
        
        // ✅ IDs
        let userId = YunaIdentity.getOrCreateUserId()
        let existingConversationId = YunaIdentity.getConversationId() // nil olabilir
        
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
            "gender": "female"   // ✅ hardcoded now
        ]

        for (k, v) in cfg.asPayload() {
            persona[k] = v
        }

        // İstersen style da ekle (opsiyonel)
        if let style = (UserDefaults.standard.string(forKey: "yuna_persona_style")?.trimmingCharacters(in: .whitespacesAndNewlines)),
           !style.isEmpty {
            persona["style"] = String(style.prefix(120))
        }

       
        
        // ✅ Worker artık history’yi DB’den çekiyor.
        // history alanını göndermesen de olur. Şimdilik göndermiyorum.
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
        
        // ✅ conversationId geri geldiyse kaydet
        if let newCid = decoded.conversationId, !newCid.isEmpty {
            YunaIdentity.setConversationId(newCid)
        }
        
        // ✅ Memory write (async fire-and-forget)
        fireAndForgetMemoryWrite(userMessage: message, conversationId: decoded.conversationId)

        
        // ✅ Unity'ye konuşmayı gönder (Unity TTS akışı devam)
        speechManager.setAwaitingUnityTTS?(true)
        speechManager.prepareForPlayback?()
        speakInUnity(from: decoded)
        
        // ✅ SearchInternet flow
        if decoded.action == YunaAction.searchInternet {
            // İlk TTS bitince dinlemeyi tekrar başlatma; follow-up okutacağız
            autoRestartListeningAfterUnity = false

            // UI feedback istersen
            showHeardOverlayPinned("🔎 Searching…")

            // Aynı anda follow-up’ı çek
            if !isFetchingSearchFollowup {
                isFetchingSearchFollowup = true
                Task { [weak self] in
                    guard let self else { return }
                   
                    do {
                        let follow = try await self.callBackendSearchInternet(
                            userMessage: message,
                            conversationId: decoded.conversationId
                        )
                        
                       
                        print("✅ SEARCH RESPONSE:", follow)

                        DispatchQueue.main.async { [weak self] in
                            guard let self else { return }

                            // Eğer ilk TTS zaten bittiyse (onUnityTTSFinished çoktan geçtiyse),
                            // follow-up’ı HAVADA bırakma → hemen okut.
                            if self.isAwaitingUnityTTS == false {
                                self.speechManager.setAwaitingUnityTTS?(true)
                                self.speechManager.prepareForPlayback?()

                                // ✅ Konuşma başlayacağı an kapat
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
                                text: "I tried to look it up online, but something went wrong. We can try again in a moment.",
                                action: YunaAction.onlyTalk,
                                emotion: "Neutral",
                                speed: 1.0,
                                conversationId: decoded.conversationId,
                                assistantName: decoded.assistantName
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

                        print("⚠️ Search follow-up error:", error)
                    }
                    self.isFetchingSearchFollowup = false
                   
                }
            }
        } else {
            // Normal sohbet: TTS bitince STT auto-restart
            autoRestartListeningAfterUnity = true
        }
        
        return BackendDebugResult(parsed: decoded, rawJSON: raw)
    }
}
