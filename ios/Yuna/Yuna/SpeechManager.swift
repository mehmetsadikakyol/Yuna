import Foundation
import Speech
import AVFoundation

final class SpeechManager {

    // MARK: - Config (tunable)
    /// UI text update throttle (partial results). 0 = update every change.
    private let uiUpdateDebounce: TimeInterval

    /// Soft silence window: user may pause briefly; DO NOT finalize here.
    private let softSilenceWindow: TimeInterval

    /// Hard silence window: finalize + send after this much silence since last speech activity.
    private let hardSilenceWindow: TimeInterval

    /// Max time to keep one utterance open.
    private let maxUtterance: TimeInterval

    /// Prevent back-to-back sends too frequently (your existing guard).
    private let minSecondsBetweenFinalSends: TimeInterval

    // MARK: - Dependencies (UnityBridge’e bağlanmak için)
    var isAwaitingUnityTTS: (() -> Bool)?
    var setAwaitingUnityTTS: ((Bool) -> Void)?

    var setMicUI: ((Bool) -> Void)?
    /// UI overlay: in this version it's used BOTH for live partial updates and final.
    var showHeardOverlay: ((String) -> Void)?
    var hideHeardOverlay: (() -> Void)?
    var prepareForPlayback: (() -> Void)?
    var sendChatToBackend: ((String) -> Void)?
    var stopUnityTTSForBargeIn: (() -> Void)?
    
    // MARK: - Barge-in lite (TTS playing while user interrupts)
    private let bargeInEnabled = true

    /// Unity TTS çalarken barge-in dinlemesini aç/kapat
    private var bargeInArmed = false

    /// VAD-lite: kısa süreli enerji eşiği takibi
    private var vadHotFrames = 0
    private var vadCooldownUntil: Date = .distantPast

    /// "Konuşma başladı" diye Unity'yi sadece 1 kez durdur
    private var didStopUnityForBargeIn = false

    // MARK: - State
    private var ttsStartedAt: Date = .distantPast
    
    private var userMutedListening = false

    private var hasDetectedSpeech = false
    private var speechStartedAt: Date?
    private var sttMonitorTimer: Timer?

    private var lastSpeechActivityAt: Date = .distantPast
    private var lastPartialText: String = ""

    /// Last time we actually updated the UI overlay (for debounce).
    private var lastUIUpdateAt: Date = .distantPast

    private var isStoppingGracefully = false
    private var didFinalizeCurrentUtterance = false

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer: SFSpeechRecognizer?

    private var isListening = false
    public var lastFinalTextAt: Date = .distantPast

    init(
        locale: Locale = Locale(identifier: "en-US"),

        // ✅ Tunables you asked for:
        uiUpdateDebounce: TimeInterval = 0.05,      // UI Update Time (very fast)
        softSilenceWindow: TimeInterval = 1.1,      // Soft Silence Window (do NOT send)
        hardSilenceWindow: TimeInterval = 2.2,      // Hard Silence Window (send)
        maxUtterance: TimeInterval = 15.0,
        minSecondsBetweenFinalSends: TimeInterval = 1.2
    ) {
        self.uiUpdateDebounce = uiUpdateDebounce
        self.softSilenceWindow = softSilenceWindow
        self.hardSilenceWindow = hardSilenceWindow
        self.maxUtterance = maxUtterance
        self.minSecondsBetweenFinalSends = minSecondsBetweenFinalSends
        self.speechRecognizer = SFSpeechRecognizer(locale: locale)
    }

    // MARK: - Public API

    func setUserMuted(_ muted: Bool) {
        userMutedListening = muted
    }

    func getUserMuted() -> Bool { userMutedListening }
    func getIsListening() -> Bool { isListening }

    func notifyTTSStarted() {
        ttsStartedAt = Date()
    }
    
    func autoStartListeningIfPermitted() {
        if userMutedListening {
            setMicUI?(false)
            return
        }

        // ✅ Barge-in açıkken, Unity TTS çalıyor olsa bile dinlemeyi başlatabiliriz.
        if isAwaitingUnityTTS?() == true {
            if bargeInEnabled {
                // mic UI istersen kapalı kalsın, ama engine dinlesin
                Task { await startListeningFlow() }
            } else {
                setMicUI?(false)
            }
            return
        }

        if isListening { return }

        if SFSpeechRecognizer.authorizationStatus() == .authorized {
            Task { await startListeningFlow() }
        } else {
            setMicUI?(false)
        }
    }

    func toggleMic() {
        if isAwaitingUnityTTS?() == true { return }

        if isListening {
            userMutedListening = true
            stopListening()
            setMicUI?(false)
        } else {
            userMutedListening = false
            Task { await startListeningFlow() }
        }
    }

    func stop() {
        stopListening()
    }

    func onUnityTTSFinished(autoRestart: Bool) {
        setAwaitingUnityTTS?(false)

        if autoRestart && !userMutedListening {
            Task { await startListeningFlow() }
        } else {
            setMicUI?(false)
        }
    }

    // MARK: - Audio session
    // ❗ DO NOT CHANGE these (per your request)
    var sessionInited = false
    func configureAudioSessionForRecording() throws {
        if (sessionInited)
        {
            return
        }
        sessionInited = true
        let s = AVAudioSession.sharedInstance()
        
        //try s.setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker, .mixWithOthers])
        //try s.overrideOutputAudioPort(.speaker)
        // CLEAN AFTER CAR TEST
        
        try s.setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker])
        //try s.overrideOutputAudioPort(.speaker)
        try s.setActive(true, options: .notifyOthersOnDeactivation)
    }

    func configureAudioSessionForPlayback() throws {
        return
        /*let s = AVAudioSession.sharedInstance()
        try s.overrideOutputAudioPort(.speaker)
        try s.setCategory(.playback, mode: .default, options: [.duckOthers])
        try s.setActive(true)*/
    }

    // MARK: - Listening

    private func startListeningFlow() async {
        let speechAuth = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status)
            }
        }

        guard speechAuth == .authorized else {
            print("❌ Speech auth not authorized:", speechAuth.rawValue)
            return
        }

        do {
            try configureAudioSessionForRecording()
        } catch {
            print("❌ AVAudioSession error:", error)
            return
        }

        startListening()
    }

    private func startListening() {
        if isListening { return }

        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.reset()

        recognitionTask?.cancel()
        recognitionTask = nil

        // reset state
        hasDetectedSpeech = false
        didFinalizeCurrentUtterance = false
        speechStartedAt = nil
        lastSpeechActivityAt = .distantPast
        lastPartialText = ""
        lastUIUpdateAt = .distantPast
        isStoppingGracefully = false
        bargeInArmed = (isAwaitingUnityTTS?() == true)
        didStopUnityForBargeIn = false
        vadHotFrames = 0
        vadCooldownUntil = .distantPast

        startSTTMonitorTimer()

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let request = recognitionRequest else { return }

        request.shouldReportPartialResults = true

        let inputNode = audioEngine.inputNode

           // ✅ IMPORTANT FIX: use INPUT format, not outputFormat
        let format = inputNode.inputFormat(forBus: 0)

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak request] buffer, _ in
            guard let self else {
                request?.append(buffer)
                return
            }

            // ✅ VAD-lite: enerji ölç (çok ucuz)
            if self.bargeInEnabled, self.bargeInArmed, Date() > self.vadCooldownUntil {
                let rms = self.computeRMS(buffer)
                // eşiği cihazına göre oynarsın (0.01–0.03 arası genelde işe yarar)
                if rms > 0.018 {
                    self.vadHotFrames += 1
                } else {
                    self.vadHotFrames = max(0, self.vadHotFrames - 1)
                }
            }

            request?.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            print("❌ audioEngine start error:", error)
            return
        }

        isListening = true
        setMicUI?(true)

        recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            if let error {
                // If we already finalized (hard silence) we don't want random STT errors to cause extra actions.
                if !self.didFinalizeCurrentUtterance {
                    print("❌ STT error:", error)
                    self.stopListening()
                }
                return
            }

            guard let result else { return }

            let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return }

            // Update "speech activity" only when text actually changes.
            if text != self.lastPartialText {
                self.lastPartialText = text

                let now = Date()
                if !self.hasDetectedSpeech {
                    self.hasDetectedSpeech = true
                    self.speechStartedAt = now
                }
                self.lastSpeechActivityAt = now

                // ✅ UI updates fast, but optionally debounced
                self.maybeUpdateHeardOverlay(now: now, text: text)
            }

            // ✅ Barge-in trigger:
            // - Unity TTS çalarken (awaiting=true)
            // - VAD birkaç frame “hot” olmuşsa (user gerçekten konuşuyor ihtimali)
            // - ilk kez tetikleniyorsa
            if self.bargeInEnabled,
               self.bargeInArmed,
               (self.isAwaitingUnityTTS?() == true),
               !self.didStopUnityForBargeIn,
               Date() > self.vadCooldownUntil
            {
                let ttsAge = Date().timeIntervalSince(self.ttsStartedAt)
                if ttsAge < 1.0 { return } // ilk 1sn asla barge-in yapma
                
                // "vadHotFrames" 3-6 arası iyi başlar (1024 buffer ile ~0.1-0.2sn)
                if self.vadHotFrames >= 4 && text.count >= 2 {
                    self.didStopUnityForBargeIn = true
                    self.bargeInArmed = false

                    // Unity stop çağrısı
                    self.stopUnityTTSForBargeIn?()

                    // küçük cooldown: Unity’nin kalan ses kuyrukları false trigger yapmasın
                    self.vadCooldownUntil = Date().addingTimeInterval(0.8)
                    self.vadHotFrames = 0

                    // artık awaiting değiliz (Unity duruyor)
                    self.setAwaitingUnityTTS?(false)
                }
            }
            // ✅ IMPORTANT:
            // Do NOT immediately send on result.isFinal.
            // We finalize based on our silence windows to allow natural pauses.
            // (STT "final" often arrives early/late depending on endAudio.)
        }
    }

    private func computeRMS(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let ch = buffer.floatChannelData?[0] else { return 0 }
        let n = Int(buffer.frameLength)
        if n <= 0 { return 0 }

        var sum: Float = 0
        for i in 0..<n {
            let x = ch[i]
            sum += x * x
        }
        return sqrt(sum / Float(n))
    }
    
    private func maybeUpdateHeardOverlay(now: Date, text: String) {
        if uiUpdateDebounce <= 0 {
            showHeardOverlay?(text)
            lastUIUpdateAt = now
            return
        }

        if now.timeIntervalSince(lastUIUpdateAt) >= uiUpdateDebounce {
            showHeardOverlay?(text)
            lastUIUpdateAt = now
        }
    }

    // MARK: - Timer (Soft vs Hard silence)

    public func startSTTMonitorTimer() {
        stopSTTMonitorTimer()

        sttMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.isListening else { return }
            guard !self.isStoppingGracefully else { return }

            let now = Date()
            guard self.hasDetectedSpeech else { return }
            guard !self.didFinalizeCurrentUtterance else { return }

            // Hard cap
            if let start = self.speechStartedAt, now.timeIntervalSince(start) >= self.maxUtterance {
                self.finalizeAndSend(reason: "maxUtterance")
                return
            }

            let silence = now.timeIntervalSince(self.lastSpeechActivityAt)

            // Soft silence: do nothing (just keep listening)
            // This is where user can pause and continue naturally.
            if silence >= self.softSilenceWindow && silence < self.hardSilenceWindow {
                return
            }

            // Hard silence: finalize + send
            if silence >= self.hardSilenceWindow {
                self.finalizeAndSend(reason: "hardSilence")
                return
            }
        }

        if let t = sttMonitorTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    public func stopSTTMonitorTimer() {
        sttMonitorTimer?.invalidate()
        sttMonitorTimer = nil
    }

    private func finalizeAndSend(reason: String) {
        guard hasDetectedSpeech else { return }
        guard !didFinalizeCurrentUtterance else { return }

        didFinalizeCurrentUtterance = true
        stopSTTMonitorTimer()

        // capture best available text
        let textToSend = lastPartialText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textToSend.isEmpty else {
            stopListeningGracefully()
            hideHeardOverlay?()
            return
        }

        // Stop listening now; we already have the final aggregated transcript.
        stopListeningGracefully()

        // UI already shows aggregated text; keep it visible until we send.
        showHeardOverlay?(textToSend)

        // Now trigger playback pipeline
        setAwaitingUnityTTS?(true)
        prepareForPlayback?()

        // Send (rate-guard)
        let now = Date()
        if now.timeIntervalSince(lastFinalTextAt) >= minSecondsBetweenFinalSends {
            lastFinalTextAt = now
            sendChatToBackend?(textToSend)
        } else {
            // If throttled, you can choose to keep overlay or hide; I'll keep it.
            // print("⚠️ throttled send (\(reason))")
        }
    }

    // MARK: - Stop / Cleanup

    private func stopListeningGracefully() {
        guard isListening else { return }
        guard !isStoppingGracefully else { return }
        isStoppingGracefully = true

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()

        isListening = false
        setMicUI?(false)

        stopSTTMonitorTimer()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            if self.recognitionTask != nil {
                self.finishListeningCleanup(cancelTask: true)
            }
        }
    }

    public func finishListeningCleanup(cancelTask: Bool) {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.reset()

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
        lastUIUpdateAt = .distantPast
        isStoppingGracefully = false
        // NOTE: didFinalizeCurrentUtterance stays as-is until next startListening().
    }

    private func stopListening() {
        if !isListening { return }

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)

        isListening = false
        setMicUI?(false)

        stopSTTMonitorTimer()
        finishListeningCleanup(cancelTask: true)

        hideHeardOverlay?()
    }
}
