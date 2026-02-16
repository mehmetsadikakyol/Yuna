import Foundation
import Speech
import AVFoundation
import Accelerate
import AudioToolbox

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
    private var smoothedDb: Float = -80.0
    private let suppressionDbThreshold: Float = -45.0   // (drop yok; sadece referans)
    private let bargeInDbThreshold: Float = -42.0       // normal sohbet eşiği
    
    private var smoothedZcr: Float = 0.0
    private let bargeInZcrMin: Float = 0.06   // başlangıç önerisi (0.04–0.09 arası ayarlanır)

    // ✅ Short command barge-in (toggleable)
    // Komut beklediğin case'de true yapacaksın.
    private var allowShortCommandBargeIn: Bool = false
    private let shortCommandDbBoost: Float = 8.0        // eşiği 6 dB daha "kolay" yapar
    
    private var enableHardPenaltyBargeIn: Bool = false
    private let hardPenaltyDb: Float = -16.0        // eşiği 6 dB daha "kolay" yapar
    

    // ✅ Pre-roll (TTS sırasında ilk heceleri kaybetmemek için)
    private var preRoll: [AVAudioPCMBuffer] = []
    private var preRollDuration: TimeInterval = 0
    private let preRollMaxSeconds: TimeInterval = 0.9

    // ✅ Generation / dedupe (double-send fix)
    private var listenGeneration: UInt64 = 0
    private var lastSentText: String = ""
    private var lastSentAt: Date = .distantPast
    private let dedupeWindow: TimeInterval = 2.0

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
        
       /* let supported = SFSpeechRecognizer.supportedLocales()

        for locale in supported {
            print(locale.identifier)
        }*/
        
        self.speechRecognizer = SFSpeechRecognizer(locale: locale)
    }

    // MARK: - Public API

    func setUserMuted(_ muted: Bool) {
        userMutedListening = muted
        if muted { stopListening() }
    }

    func getUserMuted() -> Bool { userMutedListening }
    func getIsListening() -> Bool { isListening }

    // ✅ Short-command barge-in toggle setter (başka dosyadan set edeceksin)
    func setAllowShortCommandBargeIn(_ enabled: Bool) {
        allowShortCommandBargeIn = enabled
    }

    func getAllowShortCommandBargeIn() -> Bool {
        allowShortCommandBargeIn
    }
    
    func setEnableHardPenaltyBargeIn(_ enabled: Bool) {
        enableHardPenaltyBargeIn = enabled
        
        if (enableHardPenaltyBargeIn)
        {
            print("❌ BargeIn PENALTY var")
        }
        else
        {
            print("✅ BargeIn PENALTY yok")
        }
    }

    func getEnableHardPenaltyBargeIn() -> Bool {
        enableHardPenaltyBargeIn
    }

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

    func configureAudioSessionForRecording(force: Bool = false) throws {
        if sessionInited && !force { return }
        sessionInited = true

        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .voiceChat, options: [.duckOthers, .allowBluetooth, .defaultToSpeaker])
        try s.overrideOutputAudioPort(.speaker)
        try s.setActive(true, options: .notifyOthersOnDeactivation)
    }
    
    func configureAudioSessionForOthers() throws {
     
        let s = AVAudioSession.sharedInstance()
        try s.overrideOutputAudioPort(.speaker)
        try s.setCategory(.playback, mode: .default, options: [.duckOthers])
        try s.setActive(true)
    }

    func configureAudioSessionForPlayback() throws {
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

        // ✅ generation bump (ignore old callbacks)
        listenGeneration &+= 1
        let myGen = listenGeneration

        // ✅ reset pre-roll
        preRoll.removeAll()
        preRollDuration = 0

        // ✅ Enable Voice Processing (AEC) if available
        do {
            try audioEngine.inputNode.setVoiceProcessingEnabled(true)
        } catch {
            // print("⚠️ voiceProcessing not enabled:", error)
        }

        // ✅ VPIO output'u kapat (element 0 = output) -> spam log fix
        if let au = audioEngine.inputNode.audioUnit {
            var zero: UInt32 = 0
            _ = AudioUnitSetProperty(
                au,
                kAudioOutputUnitProperty_EnableIO,
                kAudioUnitScope_Output,
                0,
                &zero,
                UInt32(MemoryLayout.size(ofValue: zero))
            )
        }

        startSTTMonitorTimer()

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let request = recognitionRequest else { return }
        request.shouldReportPartialResults = true

        let inputNode = audioEngine.inputNode
        let format = inputNode.inputFormat(forBus: 0)

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak request] buffer, _ in
            guard let self, let request else { return }
            if myGen != self.listenGeneration { return } // ✅ ignore old tap callbacks

            self.updateLevel(with: buffer)

            let awaitingTTS = (self.isAwaitingUnityTTS?() == true)
            let bargeAlready = self.didTriggerBargeInForThisUtterance

            // ✅ Dynamic threshold: short command modunda eşiği düşür
            // (dbThreshold daha negatif oldukça tetiklemek zorlaşır; biz "boost" ile kolaylaştırıyoruz)
            var effectiveBargeThreshold: Float = self.allowShortCommandBargeIn
                ? (self.bargeInDbThreshold - self.shortCommandDbBoost) // örn: -42 -> -50
                : self.bargeInDbThreshold

            
            if (enableHardPenaltyBargeIn == true)
            {
                effectiveBargeThreshold = effectiveBargeThreshold - hardPenaltyDb
            }

            // ✅ TTS sırasında: drop yok, pre-roll'a sakla
            if awaitingTTS && !bargeAlready {
                self.pushPreRoll(buffer)

                // ✅ barge-in tetik
                let zcrOk = self.smoothedZcr >= self.bargeInZcrMin

                if self.smoothedDb >= effectiveBargeThreshold && zcrOk {
                    self.didTriggerBargeInForThisUtterance = true

                    // pre-roll + current buffer -> recognizer
                    self.flushPreRoll(into: request)
                    request.append(buffer)

                    self.onBargeIn?()
                    return
                }
                

                return
            }

            // ✅ Normal: recognizer’a ver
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
            if myGen != self.listenGeneration { return } // ✅ ignore old task callbacks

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

            if text != self.lastPartialText {
                self.lastPartialText = text

                let now = Date()
                if !self.hasDetectedSpeech {
                    self.hasDetectedSpeech = true
                    self.speechStartedAt = now
                }

                self.lastSpeechActivityAt = now
                self.maybeUpdateHeardOverlay(now: now, text: text)
            }
        }
    }

    // MARK: - Level + Pre-roll

    private func updateLevel(with buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        if n <= 1 { return }

        var rms: Float = 0
        vDSP_rmsqv(channelData, 1, &rms, vDSP_Length(n))

        var db = 20.0 * log10f(max(rms, 0.000_000_1))
        if db.isNaN || db.isInfinite { db = -80.0 }

        // ZCR: sign change oranı
        var zc: Int = 0
        var prev = channelData[0]
        for i in 1..<n {
            let x = channelData[i]
            if (prev >= 0 && x < 0) || (prev < 0 && x >= 0) { zc += 1 }
            prev = x
        }
        let zcr = Float(zc) / Float(n - 1)

        let alpha: Float = allowShortCommandBargeIn ? 0.25 : 0.15
        smoothedDb = ((1.0 - alpha) * smoothedDb) + (alpha * db)
        smoothedZcr = ((1.0 - alpha) * smoothedZcr) + (alpha * zcr)
    }

    private func cloneBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let format = buffer.format
        guard format.commonFormat == .pcmFormatFloat32 else { return nil }
        guard let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameCapacity) else { return nil }
        copy.frameLength = buffer.frameLength

        let channels = Int(format.channelCount)
        let frames = Int(buffer.frameLength)

        guard let src = buffer.floatChannelData, let dst = copy.floatChannelData else { return nil }
        for ch in 0..<channels {
            dst[ch].assign(from: src[ch], count: frames)
        }
        return copy
    }

    private func pushPreRoll(_ buffer: AVAudioPCMBuffer) {
        guard let c = cloneBuffer(buffer) else { return }
        preRoll.append(c)

        let seconds = Double(c.frameLength) / c.format.sampleRate
        preRollDuration += seconds

        while preRollDuration > preRollMaxSeconds, !preRoll.isEmpty {
            let first = preRoll.removeFirst()
            preRollDuration -= Double(first.frameLength) / first.format.sampleRate
        }
    }

    private func flushPreRoll(into request: SFSpeechAudioBufferRecognitionRequest) {
        guard !preRoll.isEmpty else { return }
        for b in preRoll { request.append(b) }
        preRoll.removeAll()
        preRollDuration = 0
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

        stopListeningGracefully()
        showHeardOverlay?(textToSend)

        let now = Date()

        // ✅ same-text dedupe (double send fix)
        if textToSend == lastSentText && now.timeIntervalSince(lastSentAt) <= dedupeWindow {
            // no-op
        } else if now.timeIntervalSince(lastFinalTextAt) >= minSecondsBetweenFinalSends {
            lastFinalTextAt = now
            lastSentText = textToSend
            lastSentAt = now
            sendChatToBackend?(textToSend)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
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

        preRoll.removeAll()
        preRollDuration = 0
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
