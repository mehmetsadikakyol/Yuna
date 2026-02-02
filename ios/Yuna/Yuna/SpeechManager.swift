import Foundation
import Speech
import AVFoundation
import Accelerate

final class SpeechManager {

    // MARK: - Config (tunable)
    private let uiUpdateDebounce: TimeInterval
    private let softSilenceWindow: TimeInterval
    private let hardSilenceWindow: TimeInterval
    private let maxUtterance: TimeInterval
    private let minSecondsBetweenFinalSends: TimeInterval

    // MARK: - Dependencies (UnityBridge’e bağlanmak için)
    var isAwaitingUnityTTS: (() -> Bool)?
    var setAwaitingUnityTTS: ((Bool) -> Void)?

    var setMicUI: ((Bool) -> Void)?
    var showHeardOverlay: ((String) -> Void)?
    var hideHeardOverlay: (() -> Void)?
    var prepareForPlayback: (() -> Void)?
    var sendChatToBackend: ((String) -> Void)?

    // ✅ BARGE-IN callback (Unity TTS stop)
    var onBargeIn: (() -> Void)?

    // MARK: - State
    private var userMutedListening = false

    private var hasDetectedSpeech = false
    private var speechStartedAt: Date?
    private var sttMonitorTimer: Timer?

    private var lastSpeechActivityAt: Date = .distantPast
    private var lastPartialText: String = ""
    private var lastUIUpdateAt: Date = .distantPast

    private var isStoppingGracefully = false
    private var didFinalizeCurrentUtterance = false

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer: SFSpeechRecognizer?

    private var isListening = false
    public var lastFinalTextAt: Date = .distantPast

    // ✅ Barge-in per-utterance guard
    private var didTriggerBargeInForThisUtterance = false

    // ✅ Simple input level tracking for “TTS leak suppression”
    // (AEC iyi çalışınca Unity TTS mic’te düşük kalır; user konuşunca yükselir)
    private var smoothedDb: Float = -80.0
    private let suppressionDbThreshold: Float = -45.0   // TTS konuşurken bu altındaysa buffer’ı recognizer’a vermeyiz
    private let bargeInDbThreshold: Float = -38.0       // bu üstüne çıkınca “user konuşuyor” varsay

    init(
        locale: Locale = Locale(identifier: "en-US"),
        uiUpdateDebounce: TimeInterval = 0.05,
        softSilenceWindow: TimeInterval = 1.1,
        hardSilenceWindow: TimeInterval = 2.2,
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
        if muted { stopListening() }
    }

    func getUserMuted() -> Bool { userMutedListening }
    func getIsListening() -> Bool { isListening }

    func autoStartListeningIfPermitted() {
        if userMutedListening {
            setMicUI?(false)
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

        // ✅ STT always-on mantığında: user mute değilse dinleme devam etsin
        if autoRestart && !userMutedListening {
            if !isListening {
                Task { await startListeningFlow() }
            }
        } else {
            setMicUI?(isListening)
        }
    }

    // MARK: - Audio session (AEC/Voice Processing)

    private var sessionInited = false

    func configureAudioSessionForRecording() throws {
        if sessionInited { return }
        sessionInited = true

        let s = AVAudioSession.sharedInstance()

        // ✅ AEC için: playAndRecord + voiceChat
        // defaultToSpeaker: Unity TTS speaker’dan gelsin
        // allowBluetooth: kulaklık/mik kullanımına izin
        try s.setCategory(.playAndRecord, mode: .voiceChat, options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])

        // Not: istersen speaker'a force edebilirsin:
        // try s.overrideOutputAudioPort(.speaker)

        try s.setActive(true, options: .notifyOthersOnDeactivation)
    }

    func configureAudioSessionForPlayback() throws {
        // Bu projede Unity audio zaten playAndRecord altında çalışıyor.
        // Barge-in için session’ı sürekli aynı tutmak daha stabil.
        return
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

        // reset utterance state
        hasDetectedSpeech = false
        didFinalizeCurrentUtterance = false
        didTriggerBargeInForThisUtterance = false
        speechStartedAt = nil
        lastSpeechActivityAt = .distantPast
        lastPartialText = ""
        lastUIUpdateAt = .distantPast
        isStoppingGracefully = false
        smoothedDb = -80.0

        // ✅ Enable Voice Processing (AEC) if available
        // iOS 13+ : inputNode.setVoiceProcessingEnabled(true)
        do {
            if audioEngine.inputNode.responds(to: Selector(("setVoiceProcessingEnabled:error:"))) {
                // private selector check is unreliable; just call public API in do/catch
            }
            try audioEngine.inputNode.setVoiceProcessingEnabled(true)
        } catch {
            // Bazı cihaz/konfig’de desteklenmeyebilir.
            // print("⚠️ voiceProcessing not enabled:", error)
        }

        startSTTMonitorTimer()

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let request = recognitionRequest else { return }
        request.shouldReportPartialResults = true

        let inputNode = audioEngine.inputNode
        let format = inputNode.inputFormat(forBus: 0)
        
        // ✅ Force a stable output graph when VPIO/voiceProcessing is enabled
        let outputNode = audioEngine.outputNode
        let mainMixer = audioEngine.mainMixerNode

        // (İsteğe bağlı) daha önce farklı bağlantı kaldıysa temizle
        audioEngine.disconnectNodeOutput(mainMixer)

        // Output formatını output node’dan al
        let outFormat = outputNode.outputFormat(forBus: 0)

        // Mixer -> Output bağlantısını explicit kur
        audioEngine.connect(mainMixer, to: outputNode, format: outFormat)

        // Output'u tamamen kıs (mic monitoring / feedback olmasın ama render "pull" devam etsin)
        mainMixer.outputVolume = 0.0

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak request] buffer, _ in
            guard let self, let request else { return }

            // update input level
            self.updateLevel(with: buffer)

            // ✅ TTS leak suppression:
            // Unity konuşurken ve henüz barge-in yokken, input seviyesi düşükse buffer’ı recognizer’a hiç verme.
            if (self.isAwaitingUnityTTS?() == true) && !self.didTriggerBargeInForThisUtterance {
                if self.smoothedDb < self.suppressionDbThreshold {
                    return
                }
            }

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
        setMicUI?(true)

        recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            if let error {
                if !self.didFinalizeCurrentUtterance {
                    print("❌ STT error:", error)
                    self.stopListening()
                }
                return
            }

            guard let result else { return }

            let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return }

            // Only when text changes
            if text != self.lastPartialText {
                self.lastPartialText = text

                let now = Date()
                if !self.hasDetectedSpeech {
                    self.hasDetectedSpeech = true
                    self.speechStartedAt = now

                    // ✅ BARGE-IN trigger: Unity konuşurken user voice başladığını düşünürsek TTS stop
                    if (self.isAwaitingUnityTTS?() == true) && !self.didTriggerBargeInForThisUtterance {
                        if self.smoothedDb >= self.bargeInDbThreshold {
                            self.didTriggerBargeInForThisUtterance = true
                            self.onBargeIn?()
                        }
                    }
                }

                self.lastSpeechActivityAt = now
                self.maybeUpdateHeardOverlay(now: now, text: text)
            }
        }
    }

    private func updateLevel(with buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameLength = Int(buffer.frameLength)
        if frameLength <= 0 { return }

        var rms: Float = 0
        vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(frameLength))

        // Convert to dBFS-ish
        var db = 20.0 * log10f(max(rms, 0.000_000_1))
        if db.isNaN || db.isInfinite { db = -80.0 }

        // Smooth
        smoothedDb = (0.85 * smoothedDb) + (0.15 * db)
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

            if let start = self.speechStartedAt, now.timeIntervalSince(start) >= self.maxUtterance {
                self.finalizeAndSend(reason: "maxUtterance")
                return
            }

            let silence = now.timeIntervalSince(self.lastSpeechActivityAt)

            if silence >= self.softSilenceWindow && silence < self.hardSilenceWindow {
                return
            }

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

        let textToSend = lastPartialText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textToSend.isEmpty else {
            stopListeningGracefully()
            hideHeardOverlay?()
            return
        }

        // Stop STT briefly to avoid double-send / glitches, then restart (always-on)
        stopListeningGracefully()
        showHeardOverlay?(textToSend)

        let now = Date()
        if now.timeIntervalSince(lastFinalTextAt) >= minSecondsBetweenFinalSends {
            lastFinalTextAt = now
            sendChatToBackend?(textToSend)
        }

        // ✅ Restart listening quickly (barge-in ready even during next TTS)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            if !self.userMutedListening {
                Task { await self.startListeningFlow() }
            }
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

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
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
        // didFinalizeCurrentUtterance will reset on next startListening()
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
