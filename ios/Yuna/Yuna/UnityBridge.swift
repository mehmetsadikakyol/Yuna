import UIKit
import AVFAudio
import UnityFramework
import Security
import WebKit
import PhotosUI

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
    let userId = YunaIdentity.getOrCreateUserId()

    let lang = YunaIdentity.getSettings().answerLanguage
    let langCode: String = {
        switch lang {
        case .tr:   return "tr"
        case .en:   return "en"
        case .es:   return "es"
        case .ptBR: return "pt"
        case .de:   return "de"
        case .fr:   return "fr"
        case .it:   return "it"
        case .ruRU: return "ru"
        case .zhCN: return "zh"
        case .jaJP: return "ja"
        case .koKR: return "ko"
        case .arSA: return "ar"
        case .nlNL: return "nl"
        case .svSE: return "sv"
        case .nbNO: return "no"
        case .fiFI: return "fi"
        case .auto: return "en"
        }
    }()

    let payload: [String: Any] = [
        "text": decoded.text,
        "emotion": decoded.emotion,
        "speed": decoded.speed,
        "action": decoded.action,
        "userId": userId,
        "language": langCode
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
    static let dance = "Dance"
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

enum YunaCreditMode: String, Codable {
    case voice   // voice chat path (NO text credits)
    case text    // text-only chat overlay (YES text credits)
}

// MARK: - Identity

enum YunaIdentity {
    private static let keychainService = "com.coreapps.yuna"
    private static let keychainAccount = "yuna_user_id"
    private static let convoKey = "yuna_conversation_id"

    static func getOrCreateUserId() -> String {
        if let existing = readKeychain(service: keychainService, account: keychainAccount),
           !existing.isEmpty {

            // ✅ UUID mi? öyleyse aynen kullan
            if UUID(uuidString: existing) != nil {
                return existing
            }

            // ✅ Değilse migrate: yeni UUID üret, overwrite et
            let migrated = UUID().uuidString
            _ = writeKeychain(service: keychainService, account: keychainAccount, value: migrated)
            return migrated
        }

        // ✅ İlk kez: UUID üret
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

final class UnityBridge: NSObject, UITextFieldDelegate, UITextViewDelegate, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate  {

    struct BackendLimitError: Decodable {
        let error: String
        let plan: String?
        let day: String?
    }
    
    static let shared = UnityBridge()

    private var ufw: UnityFramework?
    private var hostWindow: UIWindow?
    private var hostRootVC: UIViewController?

    public static var unityReady: Bool = false

    private weak var closeButtonContainer: UIView?
    private weak var closeButton: UIButton?
    private weak var resetButton: UIButton?
    
    private var dismissKeyboardTapGR: UITapGestureRecognizer?
  
    private var isInitialized: Bool { ufw != nil }

    private weak var chatBarContainer: UIView?
    private weak var micButton: UIButton?

    // ✅ Main screen "Ask anything" pill
    private weak var chatInputPillView: UIView?
    private weak var chatTextPlaceholderLabel: UILabel?
    
    private var chatTextViewHeightConstraint: NSLayoutConstraint?
  
    private var wasMutedAtChatOpen: Bool = false
    
  
    
    // ✅ Loading overlay
    private weak var loadingOverlay: UIView?
    private weak var loadingBgImageView: UIImageView?
    private weak var loadingOutImageView: UIImageView?
    
    
    private weak var askPillView: UIView?
    // ✅ Main screen Ask (multiline)
    private weak var askTextView: UITextView?
    private weak var askPlaceholderLabel: UILabel?
    private var askTextViewHeightConstraint: NSLayoutConstraint?
    private weak var askPillBackgroundView: UIView? // pill container referansı
    
    private var pillLeadingToMic: NSLayoutConstraint?
    private var pillLeadingToContainer: NSLayoutConstraint?
    private var pillTrailingToChat: NSLayoutConstraint?
    private var pillTrailingToContainer: NSLayoutConstraint?

    // ✅ Main bar keyboard lift
    private var mainBarBottomConstraint: NSLayoutConstraint?
    private var isMainKeyboardObserving: Bool = false
    
    private weak var askSendButton: UIButton?

    // ✅ Main screen "Chat" button (opens chat overlay)
    private weak var chatOpenButton: UIButton?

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

    // ✅ Speech manager lifecycle (created on showUnity, destroyed on hideUnity)
    private var speechManager: SpeechManager?
    
    // MARK: - Chat Overlay (text-only)

    public enum ChatRole { case user, assistant }

    public struct ChatMessage {
        let role: ChatRole
        let text: String
        let time: Date
    }

    func playDanceMP3() {
        initDanceMP3()
        
        self.speechManager?.dancing = true
       
        self.speechManager?.stopSTTMonitorTimer()

        self.speechManager?.stopListeningGracefully()
            
        
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 22.0) {
            self.speechManager?.dancing = false
            Task { await self.speechManager?.startListeningFlow() }
        }
        
        
        audioPlayer?.currentTime = 0
        audioPlayer?.play()
    }
    
    func initDanceMP3() {
        if (audioPlayer == nil )
        {
            if let url = Bundle.main.url(forResource: "dance", withExtension: "mp3") {
                do {
                    audioPlayer = try AVAudioPlayer(contentsOf: url)
                    audioPlayer?.prepareToPlay() // önbelleğe alıyor
                } catch {
                    print("Audio player oluşturulamadı: \(error.localizedDescription)")
                }
            } else {
                print("MP3 dosyası bulunamadı!")
            }
            
            NotificationCenter.default.addObserver(
                       self,
                       selector: #selector(handleAppDidEnterBackground),
                       name: UIApplication.didEnterBackgroundNotification,
                       object: nil
                   )
            
        }
    }
    
    @objc private func handleAppDidEnterBackground() {
        stopDanceMP3()
    }
    
    func stopDanceMP3() {
        // hard bug
        if (self.speechManager?.dancing == true)
        {
            self.speechManager?.dancing = false
            Task { await self.speechManager?.startListeningFlow() }
        }
        
        audioPlayer?.stop()
        audioPlayer = nil
    }
    
    private weak var chatOverlayDim: UIVisualEffectView?
    private weak var chatOverlayCard: UIView?
    private weak var chatCloseButton: UIButton?
    private weak var chatTableView: UITableView?
    private weak var chatInputBar: UIView?
    private weak var chatTextView: UITextView?
    private weak var chatSendButton: UIButton?
    
    // ✅ Chat overlay keyboard handling
    private var chatCardBottomConstraint: NSLayoutConstraint?
    private var chatInputBarBottomConstraint: NSLayoutConstraint?
    private var isKeyboardObserving: Bool = false

    private var chatMessages: [ChatMessage] = []
    private var isChatOverlayOpen: Bool = false
    private var isChatSending: Bool = false

    // ✅ Photo Ask state
    private var selectedPhotoBase64: String?
    private var selectedPhotoMimeType: String = "image/jpeg"
    private var selectedPhotoImage: UIImage?
    private enum PhotoAttachContext { case askPill, chatOverlay }
    private var photoSourceContext: PhotoAttachContext = .askPill
    private weak var askPhotoThumbView: UIView?
    private weak var chatPhotoThumbView: UIView?
    private weak var askAttachButton: UIButton?
    private weak var chatAttachButton: UIButton?

    // MARK: - Public
    func loadAvatar(_ avatarId: String) {
        avatarId.withCString { cStr in
            UnitySendMessage("AvatarManager", "LoadAvatar", cStr)
        }
        print("✅ iOS -> Unity LoadAvatar(\(avatarId))")
    }

    private var audioPlayer: AVAudioPlayer?
    
    func showUnity() {
        if !isInitialized {
            initUnity()
        }
        
        // ✅ recreate speechManager every time Unity is shown
        if speechManager == nil {
            speechManager = createSpeechManagerFromSettings()
        }
        
        initDanceMP3()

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
        installChatBar(on: unityVC)     // ✅ main screen bar (mic/newchat/ask/chat)
        installKeyboardDismissTap(on: unityVC)
        
        installLoadingOverlay(on: unityVC)

        window.rootViewController = unityVC
        window.makeKeyAndVisible()

        print("✅ UnityBridge: rootViewController -> Unity")

        // ✅ STT always-on (unless user muted)
     
        let avatarId = AvatarConfigRepo.shared.getSelectedAvatarId()
        let avatarConf = AvatarConfigRepo.shared.getConfig(avatarId: avatarId, numberOfAvatars: 2)
        
        if (avatarId == 0) // inori
        {
            if (avatarConf.costume == 0)
            {
                loadAvatar("yuna_c1")
            }
            else {
                loadAvatar("yuna_c2")
            }
        }
        else{
            if (avatarConf.costume == 0)
            {
                loadAvatar("kevin_c1")
            }
            else {
                loadAvatar("kevin_c2")
            }
        }
        
        
    
    }

    private func installKeyboardDismissTap(on unityVC: UIViewController) {
        // tekrar ekleme
        if dismissKeyboardTapGR != nil { return }

        let gr = UITapGestureRecognizer(target: self, action: #selector(handleGlobalTapToDismissKeyboard(_:)))
        gr.cancelsTouchesInView = false // ✅ Unity touchları bozulmasın
        gr.delegate = self              // ✅ filtreleyeceğiz
        unityVC.view.addGestureRecognizer(gr)

        dismissKeyboardTapGR = gr
    }

    private func createSpeechManagerFromSettings() -> SpeechManager {
        let lang = YunaIdentity.getSettings().answerLanguage
        print("✅ Saved Language -> \(lang.rawValue)")

        let locale = YunaLocaleResolver.resolveLocale(for: lang)
        print("✅ STT Locale Language-> \(locale.identifier)")
        print("✅ preferredLanguages -> \(Array(Locale.preferredLanguages.prefix(5)))")

        let sm = SpeechManager(locale: locale)

        sm.isAwaitingUnityTTS = { [weak self] in self?.isAwaitingUnityTTS ?? false }
        sm.setAwaitingUnityTTS = { [weak self] v in self?.isAwaitingUnityTTS = v }

        sm.setMicUI = { [weak self] listening in self?.setMicUI(listening: listening) }
        sm.showHeardOverlay = { [weak self] text in self?.showHeardOverlay(text) }
        sm.hideHeardOverlay = { [weak self] in self?.hideHeardOverlay() }

        sm.prepareForPlayback = { [weak self] in self?.prepareForPlayback() }
        sm.sendChatToBackend = { [weak self] text in
            guard let self else { return }
            if let base64 = self.selectedPhotoBase64 {
                let mimeType = self.selectedPhotoMimeType
                self.clearPhotoAttachment()
                self.askPhotoThumbView?.removeFromSuperview()
                self.askPhotoThumbView = nil
                Task { [weak self] in
                    guard let self else { return }
                    do {
                        let response = try await self.callBackendAskPhoto(message: text, imageBase64: base64, mimeType: mimeType)
                        DispatchQueue.main.async { speakInUnity(from: response) }
                    } catch {
                        print("❌ askPhoto (voice) error:", error)
                    }
                }
            } else {
                self.handleUserText(text)
            }
        }

        sm.onBargeIn = { [weak self] in
            guard let self else { return }
            self.handleBargeInStopTTS()
        }

        return sm
    }
    
    @objc private func handleGlobalTapToDismissKeyboard(_ gr: UITapGestureRecognizer) {
        // chat overlay açıksa onun kendi tap’leri zaten var; burada dokunma
        if isChatOverlayOpen { return }

        // webview varsa dokunma
        if currentWebVC != nil { return }

        // ✅ klavyeyi kapat
        hostWindow?.endEditing(true)
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // sadece bizim global tap ise filtrele
        if gestureRecognizer === dismissKeyboardTapGR {
            // chat overlay açık => hiç devreye girmesin
            if isChatOverlayOpen { return false }

            // Eğer kullanıcı input pill, mic/chat butonları, send butonu üstüne bastıysa kapatma
            if let v = touch.view {
                if v.isDescendant(of: askPillBackgroundView ?? UIView()) { return false }
                if v.isDescendant(of: chatBarContainer ?? UIView()) { return false }
                if v.isDescendant(of: closeButtonContainer ?? UIView()) { return false }
            }

            // aksi halde: boş alana dokundu -> klavye kapansın
            return true
        }

        // diğer gesture’lar (chat overlay vs) için default
        return true
    }
    
    func hideUnity() {
        guard let window = hostWindow else { return }
        guard let hostRootVC = hostRootVC else { return }

        stopDanceMP3()
        closeVideoIfOpen()
        closeChatOverlayIfOpen(animated: false, isTearingDown: true)
      
        chatMessages.removeAll()
        chatTableView?.reloadData()

        speechManager?.stop()
        speechManager = nil
        isAwaitingUnityTTS = false
        autoRestartListeningAfterUnity = true

        chatBarContainer?.removeFromSuperview()
        chatBarContainer = nil
        micButton = nil
        
        askPillView = nil
        askTextView = nil
        askSendButton = nil
        chatOpenButton = nil

        resetButton?.removeFromSuperview()
        resetButton = nil
        closeButtonContainer?.removeFromSuperview()
        closeButtonContainer = nil
        closeButton = nil
        
        if let gr = dismissKeyboardTapGR, let unityVC = ufw?.appController()?.rootViewController {
            unityVC.view.removeGestureRecognizer(gr)
        }
        dismissKeyboardTapGR = nil
        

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
            
            print("✅ UnityBridge: YunaUnityReady")
            
            //DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self] in
                self?.resetButton?.alpha = 1.0
                self?.resetButton?.isHidden = false
                
                self?.closeButton?.alpha = 1.0
                self?.closeButton?.isHidden = false
                
                self?.closeButtonContainer?.alpha = 1.0
                self?.closeButtonContainer?.isHidden = false
                
                self?.chatBarContainer?.alpha = 1.0
                self?.chatBarContainer?.isHidden = false
                
                
                self?.speechManager?.autoStartListeningIfPermitted()
            //}
           

            
            self?.hideLoadingOverlay(animated: true)
            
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
        if isAwaitingUnityTTS {
            stopUnityTTSForBargeIn()

            isAwaitingUnityTTS = false
            speechManager?.setAwaitingUnityTTS?(false)
            speechManager?.setAllowShortCommandBargeIn(false)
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

   /* private func applyButtonStyle(_ button: UIButton)  {
        button.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        button.layer.borderWidth = 0.5
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
       
    }*/
    
    private func applyButtonStyle(_ button: UIButton) {

        button.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        button.layer.borderWidth = 0.5
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.15).cgColor

    }
    
   // MARK: - Close Button
    private func installLoadingOverlay(on unityVC: UIViewController) {
        if loadingOverlay != nil { return }

        let overlay = UIView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.alpha = 1.0
        overlay.isHidden = false
        overlay.isUserInteractionEnabled = true // tüm ekranı kilitlesin

        // ✅ BG image (sen sonra asset’ini değiştirirsin)
        let bg = UIImageView()
        bg.translatesAutoresizingMaskIntoConstraints = false
        bg.contentMode = .scaleAspectFill
        bg.clipsToBounds = true
        bg.image = UIImage(named: "loadingBG") // <-- bunu sen seçeceksin
        overlay.addSubview(bg)

        // Eğer bg image yoksa fallback
        overlay.backgroundColor = UIColor.black

        // ✅ Center stack
        let center = UIView()
        center.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(center)

        // ✅ Icon stack (in sabit, out sonsuz rotate)
        let iconBox = UIView()
        iconBox.translatesAutoresizingMaskIntoConstraints = false
        center.addSubview(iconBox)

        let inIV = UIImageView(image: UIImage(named: "appIconIn"))
        inIV.translatesAutoresizingMaskIntoConstraints = false
        inIV.contentMode = .scaleAspectFit

        let outIV = UIImageView(image: UIImage(named: "appIconOut"))
        outIV.translatesAutoresizingMaskIntoConstraints = false
        outIV.contentMode = .scaleAspectFit

        iconBox.addSubview(inIV)
        iconBox.addSubview(outIV)

        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = NSLocalizedString("Loading", comment: "")
        label.textColor = .white
        label.font = .systemFont(ofSize: 24, weight: .semibold)
        label.textAlignment = .center
        center.addSubview(label)

        unityVC.view.addSubview(overlay)
        unityVC.view.bringSubviewToFront(overlay)

        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: unityVC.view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: unityVC.view.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: unityVC.view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: unityVC.view.bottomAnchor),

            bg.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            bg.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            bg.topAnchor.constraint(equalTo: overlay.topAnchor),
            bg.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),

            center.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            center.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),

            iconBox.centerXAnchor.constraint(equalTo: center.centerXAnchor),
            iconBox.topAnchor.constraint(equalTo: center.topAnchor),
            iconBox.widthAnchor.constraint(equalToConstant: 90),
            iconBox.heightAnchor.constraint(equalToConstant: 90),

            inIV.leadingAnchor.constraint(equalTo: iconBox.leadingAnchor),
            inIV.trailingAnchor.constraint(equalTo: iconBox.trailingAnchor),
            inIV.topAnchor.constraint(equalTo: iconBox.topAnchor),
            inIV.bottomAnchor.constraint(equalTo: iconBox.bottomAnchor),

            outIV.leadingAnchor.constraint(equalTo: iconBox.leadingAnchor),
            outIV.trailingAnchor.constraint(equalTo: iconBox.trailingAnchor),
            outIV.topAnchor.constraint(equalTo: iconBox.topAnchor),
            outIV.bottomAnchor.constraint(equalTo: iconBox.bottomAnchor),

            label.topAnchor.constraint(equalTo: iconBox.bottomAnchor, constant: 14),
            label.leadingAnchor.constraint(equalTo: center.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: center.trailingAnchor),
            label.bottomAnchor.constraint(equalTo: center.bottomAnchor),
        ])

        // ✅ Infinite rotation (out)
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = CGFloat.pi * 2
        spin.duration = 1.0
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        outIV.layer.add(spin, forKey: "spin")

        self.loadingOverlay = overlay
        self.loadingBgImageView = bg
        self.loadingOutImageView = outIV
    }
    
    private func hideLoadingOverlay(animated: Bool = true) {
        guard let overlay = loadingOverlay else { return }

        let cleanup = { [weak self] in
            self?.loadingOutImageView?.layer.removeAnimation(forKey: "spin")
            overlay.removeFromSuperview()
            self?.loadingOverlay = nil
            self?.loadingBgImageView = nil
            self?.loadingOutImageView = nil
        }

        if animated {
            UIView.animate(withDuration: 0.4, animations: {
                overlay.alpha = 0.0
            }, completion: { _ in
                cleanup()
            })
        } else {
            cleanup()
        }
    }
    
    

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
        button.layer.cornerRadius = 16
        button.clipsToBounds = true
        button.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        
        applyButtonStyle(button)
      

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
        
        let reset = UIButton(type: .system)
        reset.translatesAutoresizingMaskIntoConstraints = false
        reset.tintColor = .white
        reset.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        reset.layer.cornerRadius = 16
        reset.clipsToBounds = true
        reset.addTarget(self, action: #selector(newChatTapped), for: .touchUpInside)

        unityVC.view.addSubview(reset)
        unityVC.view.bringSubviewToFront(reset)
        
        applyButtonStyle(reset)
      

        NSLayoutConstraint.activate([
            reset.topAnchor.constraint(equalTo: container.bottomAnchor, constant: 10),
            reset.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            reset.widthAnchor.constraint(equalToConstant: 44),
            reset.heightAnchor.constraint(equalToConstant: 44),
        ])
        
        container.alpha = 0
        container.isHidden = true
        
        reset.alpha = 0
        reset.isHidden = true

        self.closeButtonContainer = container
        self.closeButton = button
        self.resetButton = reset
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

    // MARK: - Chat Bar (Main Unity Screen)

    private func installChatBar(on unityVC: UIViewController) {
        if chatBarContainer != nil { return }

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = UIColor.black.withAlphaComponent(0.2)
        container.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
        container.layer.borderWidth = 0.5
        container.layer.cornerRadius = 18
        container.clipsToBounds = true
        container.isUserInteractionEnabled = true

        // 1) Mic (existing)
        let mic = UIButton(type: .system)
        mic.translatesAutoresizingMaskIntoConstraints = false
        mic.tintColor = .white
        mic.setImage(UIImage(systemName: "mic.fill"), for: .normal)
        mic.layer.cornerRadius = 18
        mic.clipsToBounds = true
        mic.addTarget(self, action: #selector(micTapped), for: .touchUpInside)
        
        mic.backgroundColor = UIColor.black.withAlphaComponent(0.2)
        mic.layer.borderWidth = 0.5
        mic.layer.borderColor = UIColor.white.withAlphaComponent(0.15).cgColor

    
        // 3) Ask Anything pill (NEW)
        let pill = UIView()
        pill.translatesAutoresizingMaskIntoConstraints = false
        pill.backgroundColor = UIColor.black.withAlphaComponent(0.2)
        pill.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
        pill.layer.borderWidth = 0.5
        pill.layer.cornerRadius = 18
        pill.clipsToBounds = true
        pill.isUserInteractionEnabled = true

        // ✅ Multiline ask input (UITextView)
        let tv = UITextView()
        tv.translatesAutoresizingMaskIntoConstraints = false
        tv.backgroundColor = .clear
        tv.textColor = .white
        tv.tintColor = .white
        tv.font = .systemFont(ofSize: 16)
        tv.isScrollEnabled = false
        tv.keyboardAppearance = .dark
        tv.autocapitalizationType = .sentences
        tv.autocorrectionType = .yes
        tv.textContainerInset = UIEdgeInsets(top: 7, left: 0, bottom: 7, right: 0)
        tv.textContainer.lineFragmentPadding = 0
        tv.delegate = self

        let ph = UILabel()
        ph.translatesAutoresizingMaskIntoConstraints = false
        ph.text = NSLocalizedString("Ask anything", comment: "")
        ph.textColor = UIColor.white.withAlphaComponent(0.55)
        ph.font = tv.font
        ph.numberOfLines = 1
        ph.isUserInteractionEnabled = false
        tv.addSubview(ph)

        NSLayoutConstraint.activate([
            ph.leadingAnchor.constraint(equalTo: tv.leadingAnchor, constant: tv.textContainerInset.left + 2),
            ph.trailingAnchor.constraint(lessThanOrEqualTo: tv.trailingAnchor, constant: -(tv.textContainerInset.right + 2)),
            ph.topAnchor.constraint(equalTo: tv.topAnchor, constant: tv.textContainerInset.top),
        ])

        // height constraint (1 satır)
        let h = tv.heightAnchor.constraint(equalToConstant: oneLineHeightForAsk(tv))
        h.priority = .defaultHigh
        h.isActive = true
        self.askTextViewHeightConstraint = h
        
        ph.isHidden = !(tv.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        let send = UIButton(type: .system)
        send.translatesAutoresizingMaskIntoConstraints = false
        send.tintColor = .white
        send.setImage(UIImage(systemName: "paperplane.fill"), for: .normal)
        send.addTarget(self, action: #selector(askSendTapped), for: .touchUpInside)
        
        send.alpha = 0
        send.isHidden = true
        send.isEnabled = false
        
        send.layer.cornerRadius = 16
        send.clipsToBounds = true
        
        applyButtonStyle(send)
        
        let purple = UIColor(red: 0.62, green: 0.45, blue: 0.95, alpha: 1.0) // soft purple

       // let accent = UIColor(red: 0.68, green: 0.50, blue: 1.00, alpha: 1.0)

        send.backgroundColor = purple
        
        send.setPreferredSymbolConfiguration(
            UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold),
            forImageIn: .normal
        )

        // Paperclip attach button (left side of pill)
        let askAttach = UIButton(type: .system)
        askAttach.translatesAutoresizingMaskIntoConstraints = false
        askAttach.tintColor = UIColor.white.withAlphaComponent(0.75)
        askAttach.setImage(UIImage(systemName: "paperclip", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)), for: .normal)
        askAttach.addTarget(self, action: #selector(askAttachTapped), for: .touchUpInside)
        self.askAttachButton = askAttach

        pill.addSubview(askAttach)
        pill.addSubview(tv)
        pill.addSubview(send)

        // 4) Chat open button (NEW) => your "3"
        let chat = UIButton(type: .system)
        chat.translatesAutoresizingMaskIntoConstraints = false
        chat.tintColor = .white
        chat.setImage(UIImage(systemName: "message.fill"), for: .normal)
        chat.layer.cornerRadius = 18
        chat.clipsToBounds = true
        chat.addTarget(self, action: #selector(chatOpenTapped), for: .touchUpInside)
        
        chat.backgroundColor = UIColor.black.withAlphaComponent(0.2)
        chat.layer.borderWidth = 0.5
        chat.layer.borderColor = UIColor.white.withAlphaComponent(0.15).cgColor

    
        container.addSubview(mic)
        container.addSubview(pill)
        container.addSubview(chat)

        unityVC.view.addSubview(container)
        unityVC.view.bringSubviewToFront(container)
        
        if #available(iOS 15.0, *) {
            let bottom = container.bottomAnchor.constraint(equalTo: unityVC.view.keyboardLayoutGuide.topAnchor, constant: -14)
            self.mainBarBottomConstraint = bottom
            bottom.isActive = true
        } else {
            let bottom = container.bottomAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.bottomAnchor, constant: -14)
            self.mainBarBottomConstraint = bottom
            bottom.isActive = true
        }

        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            container.trailingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            container.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),

            mic.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            mic.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            mic.widthAnchor.constraint(equalToConstant: 44),
            mic.heightAnchor.constraint(equalToConstant: 44),

            chat.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            chat.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            chat.widthAnchor.constraint(equalToConstant: 44),
            chat.heightAnchor.constraint(equalToConstant: 44),

            pill.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            pill.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
            pill.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            askAttach.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
            askAttach.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            askAttach.widthAnchor.constraint(equalToConstant: 28),
            askAttach.heightAnchor.constraint(equalToConstant: 28),

            tv.leadingAnchor.constraint(equalTo: askAttach.trailingAnchor, constant: 6),
            tv.trailingAnchor.constraint(equalTo: send.leadingAnchor, constant: -8),
            tv.topAnchor.constraint(equalTo: pill.topAnchor, constant: 4),
            tv.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -4),

            send.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10),
            send.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            send.widthAnchor.constraint(equalToConstant: 48),
            send.heightAnchor.constraint(equalToConstant: 40),
           
        ])
        
        let leadToMic = pill.leadingAnchor.constraint(equalTo: mic.trailingAnchor, constant: 10)
        let leadToContainer = pill.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10)

        let trailToChat = pill.trailingAnchor.constraint(equalTo: chat.leadingAnchor, constant: -10)
        let trailToContainer = pill.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10)

        // default: keyboard kapalı => mic + chat görünüyor, pill arada
        leadToMic.isActive = true
        trailToChat.isActive = true

        // keyboard açık => pill tüm genişliği alsın
        leadToContainer.isActive = false
        trailToContainer.isActive = false

        self.pillLeadingToMic = leadToMic
        self.pillLeadingToContainer = leadToContainer
        self.pillTrailingToChat = trailToChat
        self.pillTrailingToContainer = trailToContainer

        self.chatBarContainer = container
        self.micButton = mic
        self.askTextView = tv
        self.askPlaceholderLabel = ph
        self.askPillBackgroundView = pill
        self.chatOpenButton = chat
        self.askSendButton = send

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

        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.2)
        overlay.layer.borderWidth = 0.5
        overlay.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
      
        
        self.heardOverlay = overlay
        self.heardLabel = lbl
        
        addSoftShadow(container)
        addSoftShadow(pill)
        addSoftShadow(mic)
        addSoftShadow(chat)
        addSoftShadow(send)
        
        
       
        self.setMainBarKeyboardMode(false) // ilk açılış
        
        chatBarContainer?.isHidden = true
        chatBarContainer?.alpha = 0.0
    }


    private func setMainBarKeyboardMode(_ keyboardVisible: Bool) {

        guard chatBarContainer != nil,
              askPillBackgroundView != nil,
              pillLeadingToMic != nil,
              pillTrailingToChat != nil,
              pillLeadingToContainer != nil,
              pillTrailingToContainer != nil
        else { return }
        
        guard let pill = askPillBackgroundView,
              pill.window != nil
        else { return }
        
        let hideSideButtons = {
            self.micButton?.isHidden = true
            self.chatOpenButton?.isHidden = true
            self.micButton?.isEnabled = false
            self.chatOpenButton?.isEnabled = false
        }

        let showSideButtons = {
            self.micButton?.isHidden = false
            self.chatOpenButton?.isHidden = false
            self.micButton?.isEnabled = true
            self.chatOpenButton?.isEnabled = true
        }

        if keyboardVisible {

            // ✅ constraint swap: pill full width
            pillLeadingToMic?.isActive = false
            pillTrailingToChat?.isActive = false
            pillLeadingToContainer?.isActive = true
            pillTrailingToContainer?.isActive = true

            // ✅ side buttons hidden
            UIView.animate(withDuration: 0.12, animations: {
                self.micButton?.alpha = 0
                self.chatOpenButton?.alpha = 0
            }, completion: { _ in
                hideSideButtons()
            })

            // ✅ send show
            self.askSendButton?.isHidden = false
            self.askSendButton?.isEnabled = true
            UIView.animate(withDuration: 0.12) { self.askSendButton?.alpha = 1.0 }

            UIView.animate(withDuration: 0.12) {
                self.chatBarContainer?.superview?.layoutIfNeeded()
            }

        } else {

            // ✅ constraint swap: pill between buttons
            pillLeadingToContainer?.isActive = false
            pillTrailingToContainer?.isActive = false
            pillLeadingToMic?.isActive = true
            pillTrailingToChat?.isActive = true

            // ✅ side buttons show
            showSideButtons()
            UIView.animate(withDuration: 0.12) {
                self.micButton?.alpha = 1
                self.chatOpenButton?.alpha = 1
            }

            // ✅ send hide
            UIView.animate(withDuration: 0.12, animations: {
                self.askSendButton?.alpha = 0.0
            }, completion: { _ in
                self.askSendButton?.isHidden = true
                self.askSendButton?.isEnabled = false
            })

            UIView.animate(withDuration: 0.12) {
                self.chatBarContainer?.superview?.layoutIfNeeded()
            }
        }
    }
    
    
    @objc private func newChatTapped() {
        if isAwaitingUnityTTS {
            handleBargeInStopTTS()
        }
        
        DispatchQueue.main.async {
            AppRepo.showMessage(question: NSLocalizedString("New Chat", comment: ""), text: NSLocalizedString("Start a new chat? Your long-term memory will stay, but the current conversation context will reset.", comment: ""), showCancel: true, completion:  { (result) in
                
               if (result)
               {
                 
                   self.resetConversation()
                   self.lastVideoLinks = []
                   self.isVideoPickerActive = false

                   self.chatMessages.removeAll() // also clear local text chat history
                   self.chatTableView?.reloadData()

                   self.showHeardOverlay("✅ " + NSLocalizedString("New chat started", comment: ""))

                   DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                       self?.hideHeardOverlay()
                   }
               }
                
                
                
            })
        }
        
       
    }

    @objc private func micTapped() {
        speechManager?.toggleMic()
    }

    @objc private func askSendTapped() {
        sendAskAnythingIfNeeded()
    }

    private func sendAskAnythingIfNeeded() {
        let raw = askTextView?.text ?? ""
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || selectedPhotoBase64 != nil else { return }

        askTextView?.text = ""
        askPlaceholderLabel?.isHidden = false
        resetAskInputToSingleLine(animated: true)
        askTextView?.resignFirstResponder()

        if let base64 = selectedPhotoBase64 {
            let mimeType = selectedPhotoMimeType
            clearPhotoAttachment()
            askPhotoThumbView?.removeFromSuperview()
            askPhotoThumbView = nil
            Task { [weak self] in
                guard let self else { return }
                do {
                    let response = try await self.callBackendAskPhoto(message: text, imageBase64: base64, mimeType: mimeType)
                    DispatchQueue.main.async { speakInUnity(from: response) }
                } catch {
                    print("❌ askPhoto (ask pill) error:", error)
                }
            }
        } else {
            handleUserText(text)
        }
    }

    func addSoftShadow(_ v: UIView) {
        v.layer.shadowColor = UIColor.black.cgColor
        v.layer.shadowOpacity = 0.35
        v.layer.shadowRadius = 10
        v.layer.shadowOffset = CGSize(width: 0, height: 6)
        v.layer.masksToBounds = false
    }
    

    @objc private func chatOpenTapped() {
        // Chat overlay: text-only (no mic/call). Open as overlay within Unity VC.
        openChatOverlay()
    }

    // MARK: - Chat Overlay UI

    private func openChatOverlay() {
        guard !isChatOverlayOpen else { return }
        guard let topVC = topMostViewController() else { return }

        // If a WebView is open, ignore (keeps your existing rule)
        if currentWebVC != nil { return }
        
        // ✅ Chat overlay açılınca mic/listening otomatik mute
        if let sm = speechManager
        {
            self.wasMutedAtChatOpen = sm.getUserMuted()
        }
 
        if wasMutedAtChatOpen == false {
            speechManager?.toggleMic() // mute
        }
        

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.alpha = 0

        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor.black.withAlphaComponent(0.22)
        card.layer.borderWidth = 0.5
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        card.layer.cornerRadius = 22
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.35
        card.layer.shadowRadius = 20
        card.layer.shadowOffset = CGSize(width: 0, height: 10)
        card.layer.masksToBounds = false
        card.clipsToBounds = false

        let close = UIButton(type: .system)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.tintColor = .white
        close.setImage(UIImage(systemName: "xmark"), for: .normal)
        close.backgroundColor = UIColor.black.withAlphaComponent(0.30)
        close.layer.cornerRadius = 16
        close.clipsToBounds = true
        close.addTarget(self, action: #selector(chatOverlayCloseTapped), for: .touchUpInside)

        let table = UITableView(frame: .zero, style: .plain)
        table.translatesAutoresizingMaskIntoConstraints = false
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.keyboardDismissMode = .interactive
        table.dataSource = self
        table.delegate = self
        table.register(ChatBubbleCell.self, forCellReuseIdentifier: "ChatBubbleCell")
        
        let tableTap = UITapGestureRecognizer(target: self, action: #selector(chatOverlayTableTapped(_:)))
        tableTap.cancelsTouchesInView = false
        table.addGestureRecognizer(tableTap)
        
        

        let inputBar = UIView()
        inputBar.translatesAutoresizingMaskIntoConstraints = false
        inputBar.backgroundColor = UIColor.black.withAlphaComponent(0.18)

        let inputPill = UIView()
        inputPill.translatesAutoresizingMaskIntoConstraints = false
        inputPill.backgroundColor = UIColor.white.withAlphaComponent(0.10)
        inputPill.layer.borderWidth = 0.5
        inputPill.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        inputPill.layer.cornerRadius = 18
        inputPill.clipsToBounds = true
        inputPill.layer.cornerCurve = .continuous

        let tv = UITextView()
        tv.delegate = self
        tv.returnKeyType = .default // Enter = newline
        tv.translatesAutoresizingMaskIntoConstraints = false
        tv.backgroundColor = .clear
        tv.textColor = .white
        tv.tintColor = .white
        tv.font = .systemFont(ofSize: 16)
        tv.isScrollEnabled = false
        tv.keyboardAppearance = .dark
        tv.autocapitalizationType = .sentences
        tv.autocorrectionType = .yes
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        tv.textContainer.lineFragmentPadding = 0
        
        let h = tv.heightAnchor.constraint(equalToConstant: oneLineHeight(for: tv)) // ✅ gerçek 1 satır
        h.priority = .defaultHigh
        h.isActive = true
        self.chatTextViewHeightConstraint = h
        
        // ✅ Placeholder label (UITextView için)
        
        // ✅ Placeholder label (UITextView içine)
        let ph = UILabel()
        ph.translatesAutoresizingMaskIntoConstraints = false
        ph.text = NSLocalizedString("Message", comment: "")
        ph.textColor = UIColor.white.withAlphaComponent(0.45)
        ph.font = tv.font
        ph.numberOfLines = 1
        ph.isUserInteractionEnabled = false

        tv.addSubview(ph)

        NSLayoutConstraint.activate([
            ph.leadingAnchor.constraint(equalTo: tv.leadingAnchor, constant: tv.textContainerInset.left + 2),
            ph.trailingAnchor.constraint(lessThanOrEqualTo: tv.trailingAnchor, constant: -(tv.textContainerInset.right + 2)),
            ph.topAnchor.constraint(equalTo: tv.topAnchor, constant: tv.textContainerInset.top),
        ])

        self.chatTextPlaceholderLabel = ph
        ph.isHidden = !(tv.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        
        
        

        let purple = UIColor(red: 0.62, green: 0.45, blue: 0.95, alpha: 1.0) // soft purple

        
        let send = UIButton(type: .system)
        send.translatesAutoresizingMaskIntoConstraints = false
        send.tintColor = .white
        send.setTitle(NSLocalizedString("Send", comment: ""), for: .normal)
        send.backgroundColor = purple.withAlphaComponent(0.62)
        
        send.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        send.setTitleColor(.white, for: .normal)
        send.layer.cornerRadius = 16
        send.clipsToBounds = true
        send.layer.cornerCurve = .continuous
        
        send.layer.shadowColor = purple.cgColor
        send.layer.shadowOpacity = 0.35
        send.layer.shadowRadius = 8
        send.layer.shadowOffset = .zero
        
      
        send.layer.borderWidth = 0.5
        send.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor
      
        
        
        send.addTarget(self, action: #selector(chatOverlaySendTapped), for: .touchUpInside)
        
        // Paperclip attach button inside inputPill (left side)
        let chatAttach = UIButton(type: .system)
        chatAttach.translatesAutoresizingMaskIntoConstraints = false
        chatAttach.tintColor = UIColor.white.withAlphaComponent(0.75)
        chatAttach.setImage(UIImage(systemName: "paperclip", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)), for: .normal)
        chatAttach.addTarget(self, action: #selector(chatAttachTapped), for: .touchUpInside)
        self.chatAttachButton = chatAttach

        inputPill.addSubview(chatAttach)
        inputPill.addSubview(tv)
        inputBar.addSubview(inputPill)
        inputBar.addSubview(send)

        card.addSubview(table)
        card.addSubview(inputBar)
        card.addSubview(close)

        blur.contentView.addSubview(card)
        topVC.view.addSubview(blur)
        
        let tap = UITapGestureRecognizer(target: self, action: #selector(chatOverlayBackgroundTapped(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        blur.addGestureRecognizer(tap)
        
        topVC.view.bringSubviewToFront(blur)

        let cardBottom = card.bottomAnchor.constraint(equalTo: blur.contentView.safeAreaLayoutGuide.bottomAnchor, constant: -18)
        self.chatCardBottomConstraint = cardBottom
        
        let inputBottom = inputBar.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: 0)
        self.chatInputBarBottomConstraint = inputBottom
        
        // input bar: pill + send dikey padding ile büyüsün
        let inputPillMinH = inputPill.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        inputPillMinH.priority = .required
        
        // Layout
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: topVC.view.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: topVC.view.trailingAnchor),
            blur.topAnchor.constraint(equalTo: topVC.view.topAnchor),
            blur.bottomAnchor.constraint(equalTo: topVC.view.bottomAnchor),

            card.leadingAnchor.constraint(equalTo: blur.contentView.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: blur.contentView.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            card.topAnchor.constraint(equalTo: blur.contentView.safeAreaLayoutGuide.topAnchor, constant: 18),
            cardBottom,

            close.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            close.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            close.widthAnchor.constraint(equalToConstant: 44),
            close.heightAnchor.constraint(equalToConstant: 44),

            inputBar.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            inputBar.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            inputBottom,
            inputBar.topAnchor.constraint(greaterThanOrEqualTo: inputPill.topAnchor, constant: -15),

            inputPill.leadingAnchor.constraint(equalTo: inputBar.leadingAnchor, constant: 12),
            inputPill.topAnchor.constraint(equalTo: inputBar.topAnchor, constant: 15),
            inputPill.bottomAnchor.constraint(equalTo: inputBar.bottomAnchor, constant: -15),
            inputPillMinH,
            inputPill.trailingAnchor.constraint(equalTo: send.leadingAnchor, constant: -10),

            chatAttach.leadingAnchor.constraint(equalTo: inputPill.leadingAnchor, constant: 10),
            chatAttach.centerYAnchor.constraint(equalTo: inputPill.centerYAnchor),
            chatAttach.widthAnchor.constraint(equalToConstant: 28),
            chatAttach.heightAnchor.constraint(equalToConstant: 28),

            tv.leadingAnchor.constraint(equalTo: chatAttach.trailingAnchor, constant: 6),
            tv.trailingAnchor.constraint(equalTo: inputPill.trailingAnchor, constant: -14),
            tv.topAnchor.constraint(equalTo: inputPill.topAnchor, constant: 6),
            tv.bottomAnchor.constraint(equalTo: inputPill.bottomAnchor, constant: -6),
          
            // Send dikey padding ile inputBar’ı “tanımlar”
            send.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -12),
            send.widthAnchor.constraint(equalToConstant: 88),
            send.centerYAnchor.constraint(equalTo: inputPill.centerYAnchor),
            send.heightAnchor.constraint(equalToConstant: 44),
          
            table.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            table.topAnchor.constraint(equalTo: close.bottomAnchor, constant: 8),
            table.bottomAnchor.constraint(equalTo: inputBar.topAnchor),
        ])

        self.startObservingKeyboardIfNeeded()
        
        self.chatOverlayDim = blur
        self.chatOverlayCard = card
        self.chatCloseButton = close
        self.chatTableView = table
        self.chatInputBar = inputBar
        self.chatTextView = tv
        self.chatSendButton = send
        self.chatInputPillView = inputPill

        self.isChatOverlayOpen = true

        // initial content
        DispatchQueue.main.async {
            table.reloadData()
            self.scrollChatToBottom(animated: false)

            UIView.animate(withDuration: 0.20) {
                blur.alpha = 1.0
            }
        }
    }

    func textViewDidChange(_ textView: UITextView) {

        // ✅ MAIN ASK
        if textView === askTextView,
           let h = askTextViewHeightConstraint {

            askPlaceholderLabel?.isHidden = !textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            if textView.bounds.width <= 1 {
                DispatchQueue.main.async { [weak self] in
                    self?.textViewDidChange(textView)
                }
                return
            }

            let maxLines: CGFloat = 8
            let lineH = textView.font?.lineHeight ?? 18
            let insets = textView.textContainerInset.top + textView.textContainerInset.bottom

            let maxH = ceil(lineH * maxLines + insets)
            let fitH = ceil(textView.sizeThatFits(CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)).height)

            let minH = oneLineHeightForAsk(textView)
            let newH = min(maxH, max(minH, fitH))
            h.constant = newH

            textView.isScrollEnabled = fitH > maxH

            UIView.animate(withDuration: 0.12) {
                self.chatBarContainer?.superview?.layoutIfNeeded()
            }
            return
        }

        // ✅ CHAT OVERLAY
        if textView === chatTextView,
           let h = chatTextViewHeightConstraint {

            chatTextPlaceholderLabel?.isHidden = !textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            if textView.bounds.width <= 1 {
                DispatchQueue.main.async { [weak self] in
                    self?.textViewDidChange(textView)
                }
                return
            }

            let maxLines: CGFloat = 8
            let lineH = textView.font?.lineHeight ?? 18
            let insets = textView.textContainerInset.top + textView.textContainerInset.bottom

            let maxH = ceil(lineH * maxLines + insets)
            let fitH = ceil(textView.sizeThatFits(CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)).height)

            let minH = oneLineHeight(for: textView)
            let newH = min(maxH, max(minH, fitH))
            h.constant = newH

            textView.isScrollEnabled = fitH > maxH

            UIView.animate(withDuration: 0.12) {
                self.chatOverlayDim?.layoutIfNeeded()
            }

            if let table = chatTableView, let inputBar = chatInputBar {
                let extra: CGFloat = 10
                table.contentInset.bottom = inputBar.bounds.height + extra
                table.scrollIndicatorInsets.bottom = inputBar.bounds.height + extra
            }

            scrollChatToBottom(animated: false)
            return
        }
    }
    
    
    private func oneLineHeightForAsk(_ tv: UITextView) -> CGFloat {
        let lineH = tv.font?.lineHeight ?? 18
        let insets = tv.textContainerInset.top + tv.textContainerInset.bottom
        return ceil(lineH + insets) + 1
    }

    private func resetAskInputToSingleLine(animated: Bool) {
        guard let tv = askTextView,
              let h = askTextViewHeightConstraint
        else { return }

        tv.isScrollEnabled = false
        tv.setContentOffset(.zero, animated: false)
        h.constant = oneLineHeightForAsk(tv)

        let apply = { [weak self] in
            self?.chatBarContainer?.superview?.layoutIfNeeded()
            return
        }

        if animated {
            UIView.animate(withDuration: 0.12, animations: apply)
        } else {
            apply()
        }
    }
    
    private func resetChatInputToSingleLine(animated: Bool = true) {
        guard let tv = chatTextView,
              let h = chatTextViewHeightConstraint
        else { return }

        tv.isScrollEnabled = false
        tv.text = ""                   // zaten boşaltıyorsun ama burada garanti olsun
        chatTextPlaceholderLabel?.isHidden = false
        tv.setContentOffset(.zero, animated: false)

        // 1 satır hedefi (senin başlangıç gibi)
        h.constant = oneLineHeight(for: tv)

        // inset'leri de eski haline çek
        if let table = chatTableView {
            let inputHeight: CGFloat = chatInputBar?.bounds.height ?? 74
            let extra: CGFloat = 10
            table.contentInset.bottom = inputHeight + extra
            table.scrollIndicatorInsets.bottom = inputHeight + extra
        }

        let apply: () -> Void = { [weak self] in
            self?.chatOverlayDim?.layoutIfNeeded()
            return // ✅ also forces Void
        }

        if animated {
            UIView.animate(withDuration: 0.12, animations: apply)
        } else {
            apply()
        }
    }
    
    private func oneLineHeight(for tv: UITextView) -> CGFloat {
        let lineH = tv.font?.lineHeight ?? 18
        let insets = tv.textContainerInset.top + tv.textContainerInset.bottom
        // 1px safety ile “ilk harf büyümesi” biter
        return ceil(lineH + insets) + 1
    }
    
    
    private func startObservingKeyboardIfNeeded() {
        guard !isKeyboardObserving else { return }
        isKeyboardObserving = true

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(onKeyboardWillChangeFrame(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification,
                                               object: nil)
    }

   
    @objc private func chatOverlayTableTapped(_ gr: UITapGestureRecognizer) {
        // ✅ Card içinde sadece tap olunca klavye kapansın
        chatOverlayDim?.endEditing(true)
    }
    
    private func stopObservingKeyboard() {
        guard isKeyboardObserving else { return }
        isKeyboardObserving = false
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    @objc private func onKeyboardWillChangeFrame(_ n: Notification) {
        guard isChatOverlayOpen,
              let topVC = topMostViewController(),
              let inputBottom = chatInputBarBottomConstraint
        else { return }

        let userInfo = n.userInfo ?? [:]
        let duration = (userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
        let curveRaw = (userInfo[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.intValue ?? 7
        let options = UIView.AnimationOptions(rawValue: UInt(curveRaw << 16))

        // keyboard frame in view coords
        let endFrameScreen = (userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
        let endFrame = topVC.view.convert(endFrameScreen, from: nil)

        // overlap amount
        let overlap = max(0, topVC.view.bounds.maxY - endFrame.minY)

        // safe area bottom (home indicator)
        let safeBottom = topVC.view.safeAreaInsets.bottom

        // card’ın default bottom offset’i (seninki -18)
        let cardBaseBottom: CGFloat = 18

        // ✅ inputBar bottom’unu keyboard top’a hizalamak için
        let lift = max(0, overlap - safeBottom - cardBaseBottom)

        inputBottom.constant = -lift

        // ✅ Also keep messages visible above input
        if let table = chatTableView {
            let inputHeight: CGFloat = self.chatInputBar?.bounds.height ?? 74
            let extra: CGFloat = 10
            // ✅ Card zaten sabit, input bar yukarı kalkıyor; inset sadece input yüksekliği kadar olmalı
            table.contentInset.bottom = inputHeight + extra
            table.scrollIndicatorInsets.bottom = inputHeight + extra
        }

        UIView.animate(withDuration: duration, delay: 0, options: options, animations: {
            topVC.view.layoutIfNeeded()
        }, completion: { _ in
            self.scrollChatToBottom(animated: false)
        })
    }
    
    @objc private func chatOverlayCloseTapped() {
        closeChatOverlayIfOpen(animated: true)
    }
    func textViewDidBeginEditing(_ textView: UITextView) {
        // ✅ MAIN ASK: keyboard event gelmese bile UI'yi keyboard moduna al
        if textView === askTextView {
            setMainBarKeyboardMode(true)
            return
        }

        // mevcut chat overlay highlight
        UIView.animate(withDuration: 0.15) {
            self.chatInputBar?.backgroundColor = UIColor.black.withAlphaComponent(0.24)
            self.chatInputPillView?.backgroundColor = UIColor.white.withAlphaComponent(0.14)
            self.chatInputPillView?.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        }
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        // ✅ MAIN ASK: editing bitti -> geri dön
        if textView === askTextView {
            setMainBarKeyboardMode(false)
            return
        }

        UIView.animate(withDuration: 0.15) {
            self.chatInputBar?.backgroundColor = UIColor.black.withAlphaComponent(0.18)
            self.chatInputPillView?.backgroundColor = UIColor.white.withAlphaComponent(0.10)
            self.chatInputPillView?.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        }
    }
    
    private func closeChatOverlayIfOpen(animated: Bool, isTearingDown: Bool = false) {
        stopObservingKeyboard()
        
        guard isChatOverlayOpen else { return }
        isChatOverlayOpen = false

        chatTextView?.resignFirstResponder()
        
        // ✅ Chat kapanınca mic state eski haline dönsün
        if wasMutedAtChatOpen == false && speechManager?.getUserMuted() == true {
            speechManager?.toggleMic()
        }

        let cleanup = { [weak self] in
            self?.chatOverlayDim?.removeFromSuperview()
            self?.chatOverlayDim = nil
            self?.chatOverlayCard = nil
            self?.chatCloseButton = nil
            self?.chatTableView = nil
            self?.chatInputBar = nil
            self?.chatTextView = nil
            self?.chatSendButton = nil
        }

        if animated, let v = chatOverlayDim {
            UIView.animate(withDuration: 0.20, animations: {
                v.alpha = 0
            }, completion: { _ in
                cleanup()
            })
        } else {
            cleanup()
        }
        
        if !isTearingDown {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // chatBar hâlâ hayattaysa toggle yap
                guard self.chatBarContainer != nil else { return }
                self.setMainBarKeyboardMode(false)
                self.chatBarContainer?.superview?.layoutIfNeeded()
            }
        }
    }

    @objc private func chatOverlaySendTapped() {
        sendChatOverlayIfNeeded()
    }

    private func sendChatOverlayIfNeeded() {
        guard !isChatSending else { return }
        let raw = chatTextView?.text ?? ""
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || selectedPhotoBase64 != nil else { return }

        let photoBase64 = selectedPhotoBase64
        let photoMime = selectedPhotoMimeType
        if photoBase64 != nil {
            clearPhotoAttachment()
            chatPhotoThumbView?.removeFromSuperview()
            chatPhotoThumbView = nil
        }

        chatTextView?.text = ""
        chatTextPlaceholderLabel?.isHidden = false
        resetChatInputToSingleLine(animated: true)

        // ✅ Chat overlay: DO NOT send to Unity TTS. Show in UI + fetch backend + show assistant text.
        let userDisplayText = photoBase64 != nil
            ? (text.isEmpty ? "📷" : "📷 \(text)")
            : text
        appendChat(.user, userDisplayText)
        setChatSending(true)

        Task { [weak self] in
            guard let self else { return }
            do {
                
                var wontOpenVideo = false
                if isVideoPickerActive, !lastVideoLinks.isEmpty {
                    
                    Task { [weak self] in
                        guard let self else { return }
                        do {
                            let r = try await self.callBackendCommandVideo(
                                userMessage: text,
                                conversationId: YunaIdentity.getConversationId(),
                                candidates: self.lastVideoLinks
                            )
                            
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
                                    wontOpenVideo = true
                                default:
                                    wontOpenVideo = true
                                }
                            }
                            
                        } catch {
                            wontOpenVideo = true
                        }
                    }
                        
                }
                
                if (!isVideoPickerActive || wontOpenVideo)
                {
                    if let base64 = photoBase64 {
                        // ✅ Photo ask path
                        let response = try await self.callBackendAskPhoto(message: text, imageBase64: base64, mimeType: photoMime, creditMode: "text")
                        let assistantText = self.resolveText(response)
                        DispatchQueue.main.async { [weak self] in
                            guard let self else { return }
                            self.appendChat(.assistant, assistantText)
                            self.setChatSending(false)
                        }
                    } else {
                        // ✅ Normal text chat path
                        let out = try await self.callBackendChatTextOnly(message: text)
                        let assistantText = self.resolveText(out.parsed)
                        DispatchQueue.main.async { [weak self] in
                            guard let self else { return }
                            self.appendChat(.assistant, assistantText)
                            self.handleTextChatActionsIfNeeded(userMessage: text, decoded: out.parsed)
                            self.setChatSending(false)
                        }
                    }
                }
                
               
            } catch {
                DispatchQueue.main.async { [weak self] in
                    //self?.appendChat(.assistant, NSLocalizedString("Something went wrong. Please try again.", comment: ""))
                    self?.setChatSending(false)
                }
                print("❌ chatTextOnly error:", error)
            }
        }
    }

    @objc private func chatOverlayBackgroundTapped(_ gr: UITapGestureRecognizer) {
        guard isChatOverlayOpen,
              let blur = chatOverlayDim,
              let card = chatOverlayCard
        else { return }

        let pInBlur = gr.location(in: blur)

        // Card dışına tap => klavyeyi kapat
        if !card.frame.contains(pInBlur) {
            blur.endEditing(true)
            return
        }

        // Card içindeyiz. InputBar'a / TextView'a / Send'e tap ise kapatma
        if let inputBar = chatInputBar {
            let pInInput = gr.location(in: inputBar)
            if inputBar.bounds.contains(pInInput) {
                return
            }
        }

        // Card içi ama input değil => klavyeyi kapat
        blur.endEditing(true)
    }
    
    private func setChatSending(_ sending: Bool) {
        isChatSending = sending
        DispatchQueue.main.async {
            self.chatSendButton?.isEnabled = !sending
            self.chatSendButton?.alpha = sending ? 0.6 : 1.0
            self.chatSendButton?.layer.shadowOpacity = sending ? 0.0 : 0.35
        }
    }

    private func appendChat(_ role: ChatRole, _ text: String) {
        chatMessages.append(ChatMessage(role: role, text: text, time: Date()))
         chatTableView?.reloadData()
         scrollChatToBottom(animated: true)
    }

    private func scrollChatToBottom(animated: Bool) {
        guard let table = chatTableView else { return }
        let n = chatMessages.count
        guard n > 0 else { return }
        let idx = IndexPath(row: n - 1, section: 0)
        table.scrollToRow(at: idx, at: .bottom, animated: animated)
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
            try speechManager?.configureAudioSessionForPlayback()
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
            speechManager?.setAwaitingUnityTTS?(true)
            speechManager?.prepareForPlayback?()
            delayedHideHeardOverlay(for: follow.text)
            speakInUnity(from: follow)
            autoRestartListeningAfterUnity = true
            return
        }

        // 2) SearchVideo follow-up
        if let follow = pendingVideoFollowup {
            pendingVideoFollowup = nil
            speechManager?.setAwaitingUnityTTS?(true)
            speechManager?.prepareForPlayback?()
            delayedHideHeardOverlay(for: follow.text)
            speakInUnity(from: follow)
            autoRestartListeningAfterUnity = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self else { return }
                speechManager?.setAllowShortCommandBargeIn(true)
            }
            return
        }

        speechManager?.onUnityTTSFinished(autoRestart: autoRestartListeningAfterUnity)
    }

    // MARK: - Video auto-close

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

            if (self?.wasMutedAtVideoStart == false) {
                self?.speechManager?.toggleMic()
            }
            do {
                try self?.speechManager?.configureAudioSessionForRecording(force: true)
            } catch {
                print("❌ AVAudioSession error:", error)
            }
            
            
            self?.setChatSending(false)
        }

        web.onUserInteraction = { [weak self] in
            self?.cancelVideoAutoCloseTimer()
            print("AUTO CLOSE TIMER DISABLED")
        }

        if let sm = speechManager
        {
            self.wasMutedAtVideoStart = sm.getUserMuted()
        }
        
        if (self.wasMutedAtVideoStart == false) {
            speechManager?.toggleMic()
        }
        self.speechManager?.setAwaitingUnityTTS?(false)
        do {
            try self.speechManager?.configureAudioSessionForOthers()
        } catch {
            print("❌ AVAudioSession error:", error)
        }

        currentWebVC = web
        isVideoPickerActive = false

        topVC.present(web, animated: true)
    }

    // MARK: - Send pipeline (voice + main ask pill) => Unity TTS path

    private func forwardToChat(_ message: String) {
        speechManager?.setAwaitingUnityTTS?(true)
        speechManager?.prepareForPlayback?()
        speechManager?.lastFinalTextAt = Date()
        sendChatToBackend(message)
    }

    fileprivate func handleUserText(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return }

        if isAwaitingUnityTTS {
            handleBargeInStopTTS()
        }

        // Video picker command mode
        if isVideoPickerActive, !lastVideoLinks.isEmpty {
            showHeardOverlayPinned("✅ " + NSLocalizedString("Understood", comment: ""))
            speechManager?.setAllowShortCommandBargeIn(false)

            Task { [weak self] in
                guard let self else { return }
                do {
                    let r = try await self.callBackendCommandVideo(
                        userMessage: trimmed,
                        conversationId: YunaIdentity.getConversationId(),
                        candidates: self.lastVideoLinks
                    )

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
        if self.currentWebVC != nil { return }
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

    // MARK: - UITableViewDataSource / Delegate (Chat Overlay)

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return chatMessages.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "ChatBubbleCell", for: indexPath) as? ChatBubbleCell else {
            return UITableViewCell()
        }
        let msg = chatMessages[indexPath.row]
        cell.configure(role: msg.role, text: msg.text)
        return cell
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
        var gender = "female"
        if (activeAvatarId == 1)
        {
            gender = "male"
        }
        let cfg = activeAvatarConfig.persona
        var persona: [String: Any] = [
            "assistantName": activeAvatarConfig.assistantName,
            "assistantGender": gender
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
            "timezone": TimeZone.current.identifier,
        ]
        
        body["creditMode"] = YunaCreditMode.voice.rawValue

        if let cid = existingConversationId, !cid.isEmpty {
            body["conversationId"] = cid
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, resp) = try await URLSession.shared.data(for: request)

        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "UnityBridge", code: -2, userInfo: [NSLocalizedDescriptionKey: "No HTTP response"])
        }

        let raw = String(data: data, encoding: .utf8) ?? ""
        
        //MSATODO
        if http.statusCode == 429 {
            if let limit = try? JSONDecoder().decode(BackendLimitError.self, from: data),
               limit.error == "VOICE_LIMIT_REACHED" {

                
                AppRepo.showMessage(question: NSLocalizedString("Daily Limit Reached", comment: ""), text: NSLocalizedString("You’ve reached your daily voice limit. Upgrade your plan to continue chatting without interruptions.", comment: ""), showCancel: false, completion:  { (result) in
                  
                    DispatchQueue.main.async {
                        self.hideUnity()
                        
                        if (AppRepo.cachedPlan() != .ultra)
                        {
                            self.onShowPaywall?()
                        }
                    }
                })
                // ✅ burada mutlaka çık
                throw NSError(domain: "UnityBridge", code: 429,
                              userInfo: [NSLocalizedDescriptionKey: "VOICE_LIMIT_REACHED"])
                
            }
        }
        
        

        let decoded = try JSONDecoder().decode(YunaResponse.self, from: data)

        if let newCid = decoded.conversationId, !newCid.isEmpty {
            YunaIdentity.setConversationId(newCid)
        }

        fireAndForgetMemoryWrite(userMessage: message, conversationId: decoded.conversationId)

        // ✅ Unity konuşmaya başlıyor (voice mode)
        speechManager?.setAwaitingUnityTTS?(true)
        speechManager?.prepareForPlayback?()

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

        // ✅ IMPORTANT: only speak ONCE
        speakInUnity(from: resolved)
        
        if decoded.action == YunaAction.dance
        {
            self.playDanceMP3()
        }
        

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
                                self.speechManager?.setAwaitingUnityTTS?(true)
                                self.speechManager?.prepareForPlayback?()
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
                                self.speechManager?.setAwaitingUnityTTS?(true)
                                self.speechManager?.prepareForPlayback?()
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
                                self.speechManager?.setAwaitingUnityTTS?(true)
                                self.speechManager?.prepareForPlayback?()
                                self.delayedHideHeardOverlay(for: follow.text)
                                speakInUnity(from: follow)
                                self.autoRestartListeningAfterUnity = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                                    guard let self else { return }
                                    speechManager?.setAllowShortCommandBargeIn(true)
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
                                fallbackCode: "SEARCH_VIDEO_FAILED",
                                fallbackArgs: nil
                            )

                            if self.isAwaitingUnityTTS == false {
                                self.speechManager?.setAwaitingUnityTTS?(true)
                                self.speechManager?.prepareForPlayback?()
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

    var onShowPaywall: (() -> Void)?
    // ✅ Text-only variant for chat overlay (NO Unity TTS)
    private func callBackendChatTextOnly(message: String) async throws -> BackendDebugResult {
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

        var gender = "female"
        if (activeAvatarId == 1)
        {
            gender = "male"
        }
        let cfg = activeAvatarConfig.persona
        var persona: [String: Any] = [
            "assistantName": activeAvatarConfig.assistantName,
            "assistantGender": gender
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

        body["creditMode"] = YunaCreditMode.text.rawValue
        
        if let cid = existingConversationId, !cid.isEmpty {
            body["conversationId"] = cid
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, resp) = try await URLSession.shared.data(for: request)

        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "UnityBridge", code: -2, userInfo: [NSLocalizedDescriptionKey: "No HTTP response"])
        }

        let raw = String(data: data, encoding: .utf8) ?? ""
        
        if http.statusCode == 429 {
            if let limit = try? JSONDecoder().decode(BackendLimitError.self, from: data),
               limit.error == "TEXT_LIMIT_REACHED" {

                
                AppRepo.showMessage(question: NSLocalizedString("Daily Limit Reached", comment: ""), text: NSLocalizedString("You’ve reached your daily message limit. Upgrade your plan to continue chatting without interruptions.", comment: ""), showCancel: false, completion:  { (result) in
                  
                    DispatchQueue.main.async {
                        self.hideUnity()
                        
                        if (AppRepo.cachedPlan() != .ultra)
                        {
                            self.onShowPaywall?()
                        }
                    }
                })
                // ✅ burada mutlaka çık
                throw NSError(domain: "UnityBridge", code: 429,
                              userInfo: [NSLocalizedDescriptionKey: "TEXT_LIMIT_REACHED"])
                
            }
        }
        

        let decoded = try JSONDecoder().decode(YunaResponse.self, from: data)

        if let newCid = decoded.conversationId, !newCid.isEmpty {
            YunaIdentity.setConversationId(newCid)
        }

        fireAndForgetMemoryWrite(userMessage: message, conversationId: decoded.conversationId)

        return BackendDebugResult(parsed: decoded, rawJSON: raw)
    }

    // ✅ Chat overlay followups (text-only)
    private func handleTextChatActionsIfNeeded(userMessage: String, decoded: YunaResponse) {
        if decoded.action == YunaAction.searchInternet {
            Task { [weak self] in
                guard let self else { return }
                do {
                    let follow = try await self.callBackendSearchInternet(
                        userMessage: userMessage,
                        conversationId: decoded.conversationId
                    )
                    let t = self.resolveText(follow)
                    DispatchQueue.main.async { [weak self] in
                        self?.appendChat(.assistant, t)
                    }
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        self?.appendChat(.assistant, NSLocalizedString("I tried to look it up online, but something went wrong.", comment: ""))
                    }
                }
            }
        } else if decoded.action == YunaAction.searchVideo {
            Task { [weak self] in
                guard let self else { return }
                do {
                    let out = try await self.callBackendSearchVideo(
                        userMessage: userMessage,
                        conversationId: decoded.conversationId
                    )
                    self.lastVideoLinks = Array(out.links.prefix(5))
                    self.isVideoPickerActive = !self.lastVideoLinks.isEmpty

                    let msg = self.resolveSearchVideoMessage(out)
                    DispatchQueue.main.async { [weak self] in
                        self?.appendChat(.assistant, msg)
                    }
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        self?.appendChat(.assistant, NSLocalizedString("There was a problem searching on YouTube. We can try again.", comment: ""))
                    }
                }
            }
        }
    }

    // MARK: - Photo Ask

    @objc private func askAttachTapped() {
        photoSourceContext = .askPill
        guard let btn = askAttachButton else { return }
        showPhotoPickerOptions(from: btn)
    }

    @objc private func chatAttachTapped() {
        photoSourceContext = .chatOverlay
        guard let btn = chatAttachButton else { return }
        showPhotoPickerOptions(from: btn)
    }

    private func showPhotoPickerOptions(from sourceView: UIView) {
        guard let vc = topMostViewController() else { return }
        let alert = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Camera", comment: ""), style: .default) { [weak self] _ in
            self?.presentCamera(from: vc)
        })
        alert.addAction(UIAlertAction(title: NSLocalizedString("Photo Library", comment: ""), style: .default) { [weak self] _ in
            self?.presentPhotoPicker(from: vc)
        })
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        if let popover = alert.popoverPresentationController {
            popover.sourceView = sourceView
            popover.sourceRect = sourceView.bounds
        }
        vc.present(alert, animated: true)
    }

    private func presentPhotoPicker(from vc: UIViewController) {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        vc.present(picker, animated: true)
    }

    private func presentCamera(from vc: UIViewController) {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = self
        vc.present(picker, animated: true)
    }

    private func handlePickedImage(_ image: UIImage) {
        let (base64, mimeType) = processSelectedImage(image)
        selectedPhotoBase64 = base64
        selectedPhotoMimeType = mimeType
        selectedPhotoImage = image
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch self.photoSourceContext {
            case .askPill:
                self.showAskPhotoThumbnail(image)
            case .chatOverlay:
                self.showChatPhotoThumbnail(image)
            }
        }
    }

    private func processSelectedImage(_ image: UIImage) -> (base64: String, mimeType: String) {
        let maxDim: CGFloat = 1024
        let scale = min(maxDim / max(image.size.width, 1), maxDim / max(image.size.height, 1), 1.0)
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        UIGraphicsBeginImageContextWithOptions(newSize, false, 1.0)
        image.draw(in: CGRect(origin: .zero, size: newSize))
        let resized = UIGraphicsGetImageFromCurrentImageContext() ?? image
        UIGraphicsEndImageContext()
        let data = resized.jpegData(compressionQuality: 0.70) ?? Data()
        return (data.base64EncodedString(), "image/jpeg")
    }

    private func showAskPhotoThumbnail(_ image: UIImage) {
        askPhotoThumbView?.removeFromSuperview()
        askPhotoThumbView = nil
        guard let container = chatBarContainer, let superview = container.superview else { return }
        let thumb = makeThumbnailView(image: image, removeAction: #selector(removeAskPhoto))
        thumb.translatesAutoresizingMaskIntoConstraints = false
        superview.addSubview(thumb)
        superview.bringSubviewToFront(thumb)
        NSLayoutConstraint.activate([
            thumb.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            thumb.bottomAnchor.constraint(equalTo: container.topAnchor, constant: -8),
            thumb.widthAnchor.constraint(equalToConstant: 60),
            thumb.heightAnchor.constraint(equalToConstant: 60),
        ])
        self.askPhotoThumbView = thumb
    }

    private func showChatPhotoThumbnail(_ image: UIImage) {
        chatPhotoThumbView?.removeFromSuperview()
        chatPhotoThumbView = nil
        guard let inputBar = chatInputBar, let superview = inputBar.superview else { return }
        let thumb = makeThumbnailView(image: image, removeAction: #selector(removeChatPhoto))
        thumb.translatesAutoresizingMaskIntoConstraints = false
        superview.addSubview(thumb)
        superview.bringSubviewToFront(thumb)
        NSLayoutConstraint.activate([
            thumb.trailingAnchor.constraint(equalTo: inputBar.trailingAnchor, constant: -12),
            thumb.bottomAnchor.constraint(equalTo: inputBar.topAnchor, constant: -8),
            thumb.widthAnchor.constraint(equalToConstant: 60),
            thumb.heightAnchor.constraint(equalToConstant: 60),
        ])
        self.chatPhotoThumbView = thumb
    }

    private func makeThumbnailView(image: UIImage, removeAction: Selector) -> UIView {
        let container = UIView()
        container.layer.cornerRadius = 8
        container.layer.shadowColor = UIColor.black.cgColor
        container.layer.shadowOpacity = 0.3
        container.layer.shadowRadius = 4
        container.layer.shadowOffset = CGSize(width: 0, height: 2)
        let iv = UIImageView(image: image)
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.layer.cornerRadius = 8
        container.addSubview(iv)
        let xBtn = UIButton(type: .system)
        xBtn.translatesAutoresizingMaskIntoConstraints = false
        xBtn.tintColor = .white
        xBtn.backgroundColor = UIColor.black.withAlphaComponent(0.65)
        xBtn.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .bold)), for: .normal)
        xBtn.layer.cornerRadius = 9
        xBtn.clipsToBounds = true
        xBtn.addTarget(self, action: removeAction, for: .touchUpInside)
        container.addSubview(xBtn)
        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            iv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            iv.topAnchor.constraint(equalTo: container.topAnchor),
            iv.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            xBtn.topAnchor.constraint(equalTo: container.topAnchor, constant: -5),
            xBtn.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: 5),
            xBtn.widthAnchor.constraint(equalToConstant: 18),
            xBtn.heightAnchor.constraint(equalToConstant: 18),
        ])
        return container
    }

    @objc private func removeAskPhoto() {
        clearPhotoAttachment()
        askPhotoThumbView?.removeFromSuperview()
        askPhotoThumbView = nil
    }

    @objc private func removeChatPhoto() {
        clearPhotoAttachment()
        chatPhotoThumbView?.removeFromSuperview()
        chatPhotoThumbView = nil
    }

    private func clearPhotoAttachment() {
        selectedPhotoBase64 = nil
        selectedPhotoMimeType = "image/jpeg"
        selectedPhotoImage = nil
    }

    private func callBackendAskPhoto(message: String, imageBase64: String, mimeType: String, creditMode: String = "voice") async throws -> YunaResponse {
        let endpoint = "https://yuna-api.coreapps.co/askPhoto"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad askPhoto endpoint URL"])
        }
        let userId = YunaIdentity.getOrCreateUserId()
        let existingConversationId = YunaIdentity.getConversationId()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd", forHTTPHeaderField: "Authorization")
        var gender = "female"
        if activeAvatarId == 1 { gender = "male" }
        let cfg = activeAvatarConfig.persona
        var persona: [String: Any] = [
            "assistantName": activeAvatarConfig.assistantName,
            "assistantGender": gender
        ]
        for (k, v) in cfg.asPayload() { persona[k] = v }
        if let style = UserDefaults.standard.string(forKey: "yuna_persona_style")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !style.isEmpty {
            persona["style"] = String(style.prefix(120))
        }
        var body: [String: Any] = [
            "userId": userId,
            "message": message,
            "imageBase64": imageBase64,
            "mimeType": mimeType,
            "creditMode": creditMode,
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
        if http.statusCode == 429 {
            if let limit = try? JSONDecoder().decode(BackendLimitError.self, from: data),
               limit.error == "TEXT_LIMIT_REACHED" || limit.error == "VOICE_LIMIT_REACHED" {
                AppRepo.showMessage(
                    question: NSLocalizedString("Daily Limit Reached", comment: ""),
                    text: NSLocalizedString("You've reached your daily message limit. Upgrade your plan to continue chatting without interruptions.", comment: ""),
                    showCancel: false,
                    completion: { _ in
                        DispatchQueue.main.async {
                            self.hideUnity()
                            if AppRepo.cachedPlan() != .ultra { self.onShowPaywall?() }
                        }
                    }
                )
                throw NSError(domain: "UnityBridge", code: 429, userInfo: [NSLocalizedDescriptionKey: limit.error])
            }
        }
        let decoded = try JSONDecoder().decode(YunaResponse.self, from: data)
        if let newCid = decoded.conversationId, !newCid.isEmpty {
            YunaIdentity.setConversationId(newCid)
        }
        return decoded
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

// MARK: - Photo Picker Delegates

extension UnityBridge: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider,
              provider.canLoadObject(ofClass: UIImage.self) else { return }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let self, let image = object as? UIImage else { return }
            self.handlePickedImage(image)
        }
    }
}

extension UnityBridge: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage
        if let image { handlePickedImage(image) }
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }
}

// MARK: - Chat Bubble Cell (simple, no extra files)

final class ChatBubbleCell: UITableViewCell {

    private let bubble = UIView()
    private let label = UILabel()

    private var leading: NSLayoutConstraint!
    private var trailing: NSLayoutConstraint!

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        bubble.translatesAutoresizingMaskIntoConstraints = false
        bubble.layer.cornerRadius = 16
        bubble.clipsToBounds = true

        label.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 0
        label.font = .systemFont(ofSize: 16, weight: .regular)
        label.textColor = .white

        contentView.addSubview(bubble)
        bubble.addSubview(label)

        leading = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14)
        trailing = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14)

        NSLayoutConstraint.activate([
            bubble.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),

            bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.82),

            label.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -10),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(role: UnityBridge.ChatRole, text: String) {
        label.text = text

        // Align + color
        if role == .user {
            bubble.backgroundColor = UIColor.white.withAlphaComponent(0.18)
            bubble.layer.cornerRadius = 16
            bubble.layer.cornerCurve = .continuous
            bubble.layer.maskedCorners = [
                .layerMinXMinYCorner,
                .layerMinXMaxYCorner,
                .layerMaxXMinYCorner
            ]
            leading.isActive = false
            trailing.isActive = true
        } else {
            bubble.backgroundColor = UIColor.black.withAlphaComponent(0.30)
            bubble.layer.cornerRadius = 16
            bubble.layer.cornerCurve = .continuous
            bubble.layer.maskedCorners = [
                .layerMaxXMinYCorner,
                .layerMaxXMaxYCorner,
                .layerMinXMinYCorner
            ]
            trailing.isActive = false
            leading.isActive = true
        }
    }
}
