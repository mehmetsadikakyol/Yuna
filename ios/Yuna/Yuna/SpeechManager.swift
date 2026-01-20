import Foundation
import Speech
import AVFoundation

final class SpeechManager {

    // MARK: - Config
    private let silenceTimeout: TimeInterval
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

    // MARK: - State
    private var userMutedListening = false

    private var hasDetectedSpeech = false
    private var speechStartedAt: Date?
    private var sttMonitorTimer: Timer?
    private var lastSpeechActivityAt: Date = .distantPast
    private var lastPartialText: String = ""
    private var isStoppingGracefully = false

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer: SFSpeechRecognizer?
    private var isListening = false
    private var lastFinalTextAt: Date = .distantPast

    init(
        locale: Locale = Locale(identifier: "en-US"),
        silenceTimeout: TimeInterval = 1.1,
        maxUtterance: TimeInterval = 15.0,
        minSecondsBetweenFinalSends: TimeInterval = 1.2
    ) {
        self.silenceTimeout = silenceTimeout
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

    func autoStartListeningIfPermitted() {
        if userMutedListening {
            setMicUI?(false)
            return
        }

        if isAwaitingUnityTTS?() == true {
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
        if isAwaitingUnityTTS?() == true {
            return
        }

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
        hideHeardOverlay?()

        if autoRestart && !userMutedListening {
            Task { await startListeningFlow() }
        } else {
            setMicUI?(false)
        }
    }

    // MARK: - Audio session

    func configureAudioSessionForRecording() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .allowBluetooth, .defaultToSpeaker, .mixWithOthers])
        try s.overrideOutputAudioPort(.speaker)
        try s.setActive(true, options: .notifyOthersOnDeactivation)
    }

    func configureAudioSessionForPlayback() throws {
        let s = AVAudioSession.sharedInstance()
        try s.overrideOutputAudioPort(.speaker)
        try s.setCategory(.playback, mode: .default, options: [.duckOthers])
        try s.setActive(true)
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
        setMicUI?(true)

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

            if text != self.lastPartialText {
                self.lastPartialText = text

                let now = Date()

                if !self.hasDetectedSpeech {
                    self.hasDetectedSpeech = true
                    self.speechStartedAt = now
                    self.lastSpeechActivityAt = now
                } else {
                    self.lastSpeechActivityAt = now
                }
            }

            if result.isFinal {
                self.stopSTTMonitorTimer()
                self.finishListeningCleanup(cancelTask: false)

                self.showHeardOverlay?(text)

                self.setAwaitingUnityTTS?(true)
                self.prepareForPlayback?()

                let now = Date()
                if now.timeIntervalSince(self.lastFinalTextAt) >= self.minSecondsBetweenFinalSends {
                    self.lastFinalTextAt = now
                    self.sendChatToBackend?(text)
                }
            }
        }
    }

    private func startSTTMonitorTimer() {
        stopSTTMonitorTimer()

        sttMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.isListening else { return }
            guard !self.isStoppingGracefully else { return }

            let now = Date()

            guard self.hasDetectedSpeech else { return }

            if let start = self.speechStartedAt, now.timeIntervalSince(start) >= self.maxUtterance {
                self.stopListeningGracefully()
                return
            }

            if now.timeIntervalSince(self.lastSpeechActivityAt) >= self.silenceTimeout {
                self.stopListeningGracefully()
                return
            }
        }

        if let t = sttMonitorTimer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    private func stopSTTMonitorTimer() {
        sttMonitorTimer?.invalidate()
        sttMonitorTimer = nil
    }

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

    private func finishListeningCleanup(cancelTask: Bool) {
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
        isStoppingGracefully = false
    }

    private func stopListening() {
        if !isListening { return }

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)

        isListening = false
        setMicUI?(false)

        stopSTTMonitorTimer()
        finishListeningCleanup(cancelTask: true)
    }
}
