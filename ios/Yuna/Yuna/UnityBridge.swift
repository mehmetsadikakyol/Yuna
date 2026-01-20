import UIKit
import UnityFramework
import Speech
import AVFoundation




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
}


func speakInUnity(from decoded: YunaResponse) {
    // Unity tarafındaki SpeakPayload ile aynı alan adları olmalı
    let payload: [String: Any] = [
        "text": decoded.text,
        "emotion": decoded.emotion,
        "speed": decoded.speed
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



final class UnityBridge: NSObject {

    static let shared = UnityBridge()

    private var ufw: UnityFramework?
    private var hostWindow: UIWindow?
    private var hostRootVC: UIViewController?

    public static var unityReady: Bool = false

    // ✅ Close overlay refs (touch bozmasın diye sadece buton alanı kadar)
    private weak var closeButtonContainer: UIView?
    private weak var closeButton: UIButton?

    // ✅ Test button refs
    private weak var testButton: UIButton?

    private var isInitialized: Bool { ufw != nil }


   
    // ✅ Stop conditions
    private let silenceTimeout: TimeInterval = 2.0   // 1.0 ~ 1.3 önerdin
    private let maxUtterance: TimeInterval = 15.0     // 10-15s önerdin

    // ✅ User toggle: kullanıcı manuel olarak dinlemeyi kapattı mı?
    private var userMutedListening = false
    
    // ✅ Stop-condition state
    private var hasDetectedSpeech = false      // konuşma başladı mı?
    private var speechStartedAt: Date? = nil   // konuşma başladıysa başlangıç zamanı
    
    private var sttMonitorTimer: Timer?
    private var lastSpeechActivityAt: Date = .distantPast
    private var lastPartialText: String = ""
    private var isStoppingGracefully = false
    
    // ✅ Bottom chat bar refs
    private weak var chatBarContainer: UIView?
    private weak var micButton: UIButton?
    private weak var textButton: UIButton?
    
    // ✅ Conversation gate (TTS playing while we should NOT listen)
    private var isAwaitingUnityTTS = false
    private var autoRestartListeningAfterUnity = true   // istersen kapat

    // ✅ “User said …” overlay
    private weak var heardOverlay: UIView?
    private weak var heardLabel: UILabel?
    private var heardHideTimer: Timer?

    // ✅ Speech-to-text
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) // istersen en-US / tr-TR
    private var isListening = false
    private var lastFinalTextAt: Date = .distantPast

    // “Final transcript gelince gönder” eşiği (spam olmasın)
    private let minSecondsBetweenFinalSends: TimeInterval = 1.2
    
    
    // MARK: - Public

    /// Unity'yi aç (SwiftUI üstüne PRESENT etme; root VC swap yap)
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

        // ✅ root VC'yi sakla (geri dönebilmek için)
        if hostRootVC == nil {
            hostRootVC = window.rootViewController
        }

        // ✅ Unity view gerçekten touch alabilsin
        unityVC.view.isUserInteractionEnabled = true
        unityVC.view.isMultipleTouchEnabled = true


        // ✅ X butonu overlay + Test butonu
        installCloseButton(on: unityVC)
        installTestButton(on: unityVC)
        installChatBar(on: unityVC)
        
     
        if UnityBridge.unityReady {
            setCloseVisible(true)
        }

        // ✅ Ekranı Unity'ye çevir
        window.rootViewController = unityVC
        window.makeKeyAndVisible()

        print("✅ UnityBridge: rootViewController -> Unity")
        
        // ✅ Eğer izinler daha önce verilmişse otomatik dinleme başlat
        autoStartListeningIfPermitted()
    }
    
    private func autoStartListeningIfPermitted() {
        // Kullanıcı manuel kapattıysa otomatik açma
        if userMutedListening {
            setMicUI(listening: false)
            return
        }

        // TTS çalıyorken açma
        if isAwaitingUnityTTS {
            setMicUI(listening: false)
            return
        }

        // Zaten dinliyorsak bir şey yapma
        if isListening { return }

        // ✅ Speech izni daha önce verilmişse direkt başlat (popup göstermeden)
        if SFSpeechRecognizer.authorizationStatus() == .authorized {
            Task { await startListeningFlow() }
        } else {
            // İlk açılış → kullanıcı basınca izin isteyecek; UI'ı kapalı göster
            setMicUI(listening: false)
        }
    }

    /// Unity'den çık (native'e dön)
    func hideUnity() {
        guard let window = hostWindow else { return }
        guard let hostRootVC = hostRootVC else { return }

        stopListening()
        chatBarContainer?.removeFromSuperview()
        chatBarContainer = nil
        micButton = nil
        textButton = nil
        
        
        // (opsiyonel) Unity üstündeki butonları kaldır
        closeButtonContainer?.removeFromSuperview()
        closeButtonContainer = nil
        closeButton = nil

        testButton?.removeFromSuperview()
        testButton = nil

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

        // Unity export'ta genelde bu kalır:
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
        let framework = principalClass.getInstance()
        return framework
    }

    // MARK: - Close Button (touch bozmasın)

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

        // ✅ BAŞTA GİZLE
        container.alpha = 0
        container.isHidden = true

        self.closeButtonContainer = container
        self.closeButton = button
    }

    /// Unity sahne hazır olunca çağıracağız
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

    // MARK: - Test Button (Cloudflare Worker request)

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
            btn.trailingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.trailingAnchor, constant: -12 - 44 - 10), // X'in soluna
            btn.heightAnchor.constraint(equalToConstant: 32),
            btn.widthAnchor.constraint(equalToConstant: 60),
        ])

        self.testButton = btn
    }

    @objc private func testRequestTapped() {
        Task {
            do {
                let response = try await callBackendTest(message: "Hello from iOS 👋", history: [
                    ["role": "user", "content": "Hi Yuna"],
                    ["role": "assistant", "content": "Hi! I'm here 💛"]
                ])
               
                print("✅ BACKEND RESPONSE:", response)

                // İstersen Unity'ye de yolla:
                // sendToUnity(jsonString: response.rawJSON)

            } catch {
                print("❌ BACKEND ERROR:", error)
            }
        }
    }
    
    private func installChatBar(on unityVC: UIViewController) {
        if chatBarContainer != nil { return }

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        container.layer.cornerRadius = 18
        container.clipsToBounds = true
        container.isUserInteractionEnabled = true

        // Mic button (toggle)
        let mic = UIButton(type: .system)
        mic.translatesAutoresizingMaskIntoConstraints = false
        mic.tintColor = .white
        mic.setImage(UIImage(systemName: "mic.fill"), for: .normal)
        mic.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        mic.layer.cornerRadius = 18
        mic.clipsToBounds = true
        mic.addTarget(self, action: #selector(micTapped), for: .touchUpInside)

        // Text button
        let text = UIButton(type: .system)
        text.translatesAutoresizingMaskIntoConstraints = false
        text.tintColor = .white
        text.setTitle("Text", for: .normal)
        text.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        text.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        text.layer.cornerRadius = 18
        text.clipsToBounds = true
        text.addTarget(self, action: #selector(textTapped), for: .touchUpInside)

        container.addSubview(mic)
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

            text.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            text.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            text.widthAnchor.constraint(equalToConstant: 90),
            text.heightAnchor.constraint(equalToConstant: 44),
        ])

        self.chatBarContainer = container
        self.micButton = mic
        self.textButton = text
        
        // ✅ Heard overlay (input bar'ın üstünde)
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
    }
    
    private func showHeardOverlay(_ text: String) {
        DispatchQueue.main.async {
            self.heardHideTimer?.invalidate()
            self.heardHideTimer = nil

            self.heardLabel?.text = text

            guard let v = self.heardOverlay else { return }
            v.isHidden = false
            UIView.animate(withDuration: 0.18) { v.alpha = 1 }

            // 2.5 sn sonra kendi kendine gizle
            self.heardHideTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
                self?.hideHeardOverlay()
            }
            if let t = self.heardHideTimer {
                RunLoop.main.add(t, forMode: .common)
            }
        }
    }

    private func hideHeardOverlay() {
        DispatchQueue.main.async {
            self.heardHideTimer?.invalidate()
            self.heardHideTimer = nil

            guard let v = self.heardOverlay else { return }
            UIView.animate(withDuration: 0.18, animations: { v.alpha = 0 }) { _ in
                v.isHidden = true
            }
        }
    }
    
    @objc private func micTapped() {
        if isAwaitingUnityTTS {
            // TTS bitmeden mic açma
            return
        }

        if isListening {
            // ✅ kullanıcı manuel kapattı
            userMutedListening = true
            stopListening()
            setMicUI(listening: false)
        } else {
            // ✅ kullanıcı manuel açtı
            userMutedListening = false
            Task { await startListeningFlow() }
        }
    }
    
    private func prepareForPlayback() {
        do {
            let s = AVAudioSession.sharedInstance()

            // Session'ı temizle
            /*try s.setActive(false, options: .notifyOthersOnDeactivation)

            // ✅ Playback sırasında bile .playAndRecord'ta kal (Unity için daha stabil)
            try s.setCategory(.playAndRecord,
                              mode: .default,
                              options: [.duckOthers, .allowBluetooth, .defaultToSpeaker, .mixWithOthers])

            // ✅ Route'u garantiye al
            try s.overrideOutputAudioPort(.speaker)

            try s.setActive(true, options: .notifyOthersOnDeactivation)*/
            
            try s.overrideOutputAudioPort(.speaker)
            try s.setCategory(.playback, mode: .default, options: [.duckOthers])
            try s.setActive(true)
            

            // Debug istersen:
            // print("🔊 category:", s.category, "mode:", s.mode, "route:", s.currentRoute.outputs)
        } catch {
            print("⚠️ prepareForPlayback error:", error)
        }
    }
    private func setMicUI(listening: Bool) {
        DispatchQueue.main.async {
            guard let mic = self.micButton else { return }

            if listening {
                mic.setImage(UIImage(systemName: "mic.fill"), for: .normal)
                mic.backgroundColor = UIColor.systemRed.withAlphaComponent(0.45)
            } else {
                // ✅ kapalı: çizgili ikon
                mic.setImage(UIImage(systemName: "mic.slash.fill"), for: .normal)
                mic.backgroundColor = UIColor.black.withAlphaComponent(0.35)
            }
        }
    }

    private func startListeningFlow() async {
        // 1) permission
        let speechAuth = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status)
            }
        }

        guard speechAuth == .authorized else {
            print("❌ Speech auth not authorized:", speechAuth.rawValue)
            return
        }
        
        // mic permission (AVAudioSession)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .allowBluetooth, .defaultToSpeaker, .mixWithOthers])
            try session.overrideOutputAudioPort(.speaker)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            print("❌ AVAudioSession error:", error)
            return
        }

        startListening()
    }

    private func startListening() {
        if isListening { return }

        recognitionTask?.cancel()
        recognitionTask = nil
        
        // ✅ stop-condition state init (KONUŞMA başlayana kadar timer kuralı işlemeyecek)
        hasDetectedSpeech = false
        speechStartedAt = nil
        lastSpeechActivityAt = .distantPast
        lastPartialText = ""
        isStoppingGracefully = false
        startSTTMonitorTimer()

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let request = recognitionRequest else { return }

        request.shouldReportPartialResults = true

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            print("❌ audioEngine start error:", error)
            return
        }

        isListening = true
        setMicUI(listening: true)

        recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            if let error {
                print("❌ STT error:", error)
                self.stopListening()
                return
            }

            guard let result else { return }

            let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return }

            // İstersen partial text’i sadece logla
            // print("🎙 partial:", text)
            
            if text != self.lastPartialText {
                self.lastPartialText = text

                let now = Date()

                // ✅ İlk kez anlamlı konuşma algılandıysa: timer'ı ARM et
                if !self.hasDetectedSpeech {
                    self.hasDetectedSpeech = true
                    self.speechStartedAt = now
                    // İlk konuşma anı aynı zamanda aktivitedir
                    self.lastSpeechActivityAt = now
                } else {
                    // konuşma devam ediyorsa aktiviteyi güncelle
                    self.lastSpeechActivityAt = now
                }
            }
            

            if result.isFinal {
                          // Final geldi → timer stop + cleanup
                          self.stopSTTMonitorTimer()
                self.finishListeningCleanup(cancelTask: false, deactivateSession: false)
                
                // ✅ UI: kullanıcının söylediğini göster
                                self.showHeardOverlay(text)

                                // ✅ Artık Unity TTS başlayacak: auto listen kapalı
                                self.isAwaitingUnityTTS = true

                                // ✅ Ses çalma için audio session'ı playback moduna çek (mikrofon kapandıktan hemen sonra)
                                self.prepareForPlayback()

                          let now = Date()
                          if now.timeIntervalSince(self.lastFinalTextAt) >= self.minSecondsBetweenFinalSends {
                              self.lastFinalTextAt = now
                              self.sendChatToBackend(text)
                          }
                      }
        }
    }

    private func startSTTMonitorTimer() {
        stopSTTMonitorTimer()

        sttMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.isListening else { return }
            guard !self.isStoppingGracefully else { return }

            let now = Date()

            // ✅ Konuşma başlamadan timeout yok: 50 sn sessiz kalsa da dinlemeye devam
            guard self.hasDetectedSpeech else { return }

            // 1) Max utterance (konuşma başlangıcından itibaren)
            if let start = self.speechStartedAt, now.timeIntervalSince(start) >= self.maxUtterance {
                self.stopListeningGracefully()
                return
            }

            // 2) Silence timeout (son aktiviteden itibaren)
            if now.timeIntervalSince(self.lastSpeechActivityAt) >= self.silenceTimeout {
                self.stopListeningGracefully()
                return
            }
        }

        // Timer'ın runloop'a girmesi için:
        RunLoop.main.add(sttMonitorTimer!, forMode: .common)
    }

    private func stopSTTMonitorTimer() {
        sttMonitorTimer?.invalidate()
        sttMonitorTimer = nil
    }

    /// ✅ Silence/maxUtterance için: cancel etmeden "final" bekleyen stop
    private func stopListeningGracefully() {
        guard isListening else { return }
        guard !isStoppingGracefully else { return }
        isStoppingGracefully = true

        // Mic kapat + request'e "audio bitti" de (final üretmesi için)
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()

        // UI state: artık dinlemiyoruz gibi göster
        isListening = false
        setMicUI(listening: false)

        // Timer'ı durdur
        stopSTTMonitorTimer()

        // Güvenlik: bazen final gelmezse task'i bir süre sonra cancel edelim
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            if self.recognitionTask != nil {
                // print("⚠️ Final gelmedi -> force cancel")
                self.finishListeningCleanup(cancelTask: true)
            }
        }
    }

    /// Cleanup helper (cancelTask true ise task cancel)
    private func finishListeningCleanup(cancelTask: Bool, deactivateSession: Bool = true) {
        // ✅ Audio engine / tap mutlaka kapansın (isFinal bazen kendiliğinden geliyor)
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)

        recognitionRequest?.endAudio()

        if cancelTask {
            recognitionTask?.cancel()
        }
        recognitionTask = nil
        recognitionRequest = nil

        hasDetectedSpeech = false
        speechStartedAt = nil
        lastSpeechActivityAt = .distantPast
        lastPartialText = ""
        isStoppingGracefully = false

        if deactivateSession {
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            } catch { }
        }
    }
    
    private func stopListening() {
            if !isListening { return }

            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
            recognitionRequest?.endAudio()

            isListening = false
            setMicUI(listening: false)

            stopSTTMonitorTimer()
            finishListeningCleanup(cancelTask: true)
        }
    
    public func onUnityTTSFinished() {
           // Unity "ses bitti" dedi
           isAwaitingUnityTTS = false
           hideHeardOverlay()

        if autoRestartListeningAfterUnity && !userMutedListening {
            Task { await startListeningFlow() }
        } else {
            setMicUI(listening: false)
        }
       }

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
            self.sendChatToBackend(text)
        })

        topVC.present(alert, animated: true)
    }
    
    private func sendChatToBackend(_ message: String) {
        Task {
            do {
                let response = try await callBackendTest(message: message, history: [])
                print("✅ BACKEND RESPONSE:", response.rawJSON)
                // Unity’ye konuşmayı zaten speakInUnity(from:) içinde yolluyorsun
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

    /// Cloudflare Worker'a POST /chat atar, schema JSON alır
    private func callBackendTest(message: String, history: [[String: String]] = []) async throws -> BackendDebugResult {

        // ✅ BURAYI KENDİ WORKER URL'inle değiştir
        // Örn: https://yuna-worker.<sen>.workers.dev/chat
        let endpoint = "https://yuna-api.example.workers.dev/chat"

        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad endpoint URL"])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // ✅ Worker auth
        // APP_AUTH_TOKEN'ı iOS'ta bir yerden ver (şimdilik hardcode)
        
        request.setValue("Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "message": message,
            "history": history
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

        let decoded = try JSONDecoder().decode(YunaResponse.self, from: data)
        
        // Unity'ye konuşmayı gönder
        speakInUnity(from: decoded)
        
        
        return BackendDebugResult(parsed: decoded, rawJSON: raw)
    }

    // (Opsiyonel) Unity'ye JSON string yollama iskeleti
    // private func sendToUnity(jsonString: String) {
    //     // Unity tarafında bir GameObject + method hazır olmalı:
    //     // UnitySendMessage("Bridge", "OnBackendResponse", jsonString)
    // }

 
}
