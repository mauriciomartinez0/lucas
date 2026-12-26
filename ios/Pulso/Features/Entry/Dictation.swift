import AVFAudio
import Observation
import PulsoCore
import Speech

/// Live speech-to-text, on the device only. Neither the audio nor the text is stored.
@MainActor
@Observable
final class Dictation {
    enum Problem: Equatable {
        case microphoneDenied, speechDenied
        /// No Spanish model on this iPhone, or no microphone.
        case unavailable
        case interrupted
        case noSpeech
        case failed
    }

    enum State: Equatable {
        case preparing, listening
        /// The user finished; the last words are being recognized.
        case finishing
        /// The microphone stopped by itself, but there is a transcript to use.
        case stopped
        case problem(Problem)
    }

    private(set) var state = State.preparing
    private(set) var transcript = ""

    @ObservationIgnored private var assembler = TranscriptAssembler()
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    @ObservationIgnored private var hasEnded = false

    /// In order of preference.
    private static let locales = ["es-CO", "es-MX", "es-US", "es-ES"]

    /// Asks for permission if needed and starts listening. `vocabulary` are words to expect.
    func start(vocabulary: [String]) async {
        stop()
        state = .preparing
        transcript = ""
        assembler = TranscriptAssembler()
        hasEnded = false

        guard await SpeechBridge.requestSpeechAuthorization() == .authorized else {
            return report(.speechDenied)
        }
        guard await AVAudioApplication.requestRecordPermission() else { return report(.microphoneDenied) }
        // The screen may have closed while the system asked.
        guard !Task.isCancelled else { return }

        let recognizer = Self.locales.lazy
            .compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
            .first { $0.supportsOnDeviceRecognition && $0.isAvailable }
        guard let recognizer else { return report(.unavailable) }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        // The recognizer accepts at most 100 phrases.
        request.contextualStrings = Array((["mil", "pesos", "millones"] + vocabulary).prefix(100))

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            // The start of the dictation is confirmed with a haptic.
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true)
            let engine = AVAudioEngine()
            self.engine = engine
            // Without an input, `installTap` raises an exception that can't be caught.
            guard SpeechBridge.installTap(on: engine.inputNode, feeding: request) else {
                stop()
                return report(.unavailable)
            }
            engine.prepare()
            try engine.start()
        } catch {
            stop()
            return report(.failed)
        }

        self.request = request
        self.recognizer = recognizer
        let (events, task) = SpeechBridge.recognize(request, with: recognizer)
        recognition = task
        state = .listening
        listeners = [
            Task { [weak self] in
                for await event in events { self?.receive(event) }
            },
            Task { [weak self] in
                for await change in SpeechBridge.audioChanges() { self?.receive(change) }
            },
        ]
    }

    /// Stops listening and returns everything said, or `nil` (with `state` saying why) if nothing was.
    func finish() async -> String? {
        if state == .listening {
            state = .finishing
            stopAudio()
            request?.endAudio()
            // The last words arrive shortly after the audio ends.
            for _ in 0..<15 where !hasEnded {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stop()
        if text.isEmpty {
            state = .problem(.noSpeech)
            return nil
        }
        state = .stopped
        return text
    }

    /// The app went to the background: iOS stops the microphone.
    func suspend() {
        if state == .listening { audioWasInterrupted() }
    }

    /// Releases the microphone and cancels the recognition. Safe to call at any time.
    func stop() {
        stopAudio()
        listeners.forEach { $0.cancel() }
        listeners = []
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        request = nil
    }

    #if DEBUG
    /// For the CI screenshots.
    func showSample() { state = .listening }
    #endif

    // MARK: Private

    private func stopAudio() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func report(_ problem: Problem) {
        guard !Task.isCancelled else { return }
        state = .problem(problem)
    }

    private func receive(_ event: SpeechBridge.Event) {
        switch event {
        case .text(let text, let endsUtterance, let isFinal):
            assembler.update(with: text, endsUtterance: endsUtterance)
            transcript = assembler.text
            if isFinal { ended(with: .noSpeech) }
        case .failure(let isSilence):
            ended(with: isSilence ? .noSpeech : .failed)
        }
    }

    private func receive(_ change: SpeechBridge.AudioChange) {
        guard state == .listening else { return }
        switch change {
        case .interrupted:
            audioWasInterrupted()
        case .inputChanged:
            // The engine stopped because the microphone changed: go on with the new one.
            guard let engine, let request else { return audioWasInterrupted() }
            engine.inputNode.removeTap(onBus: 0)
            guard SpeechBridge.installTap(on: engine.inputNode, feeding: request) else { return audioWasInterrupted() }
            engine.prepare()
            do { try engine.start() } catch { audioWasInterrupted() }
        }
    }

    private func ended(with problem: Problem) {
        hasEnded = true
        // While finishing, `finish()` decides.
        guard state == .listening else { return }
        stop()
        state = transcript.isEmpty ? .problem(problem) : .stopped
    }

    private func audioWasInterrupted() {
        guard state == .listening else { return }
        stop()
        state = transcript.isEmpty ? .problem(.interrupted) : .stopped
    }
}

/// The callbacks of Speech and AVFAudio run on their own threads. Their closures are created here,
/// outside the main actor: one created in a main-actor method would crash when called.
enum SpeechBridge {
    enum Event: Sendable {
        case text(String, endsUtterance: Bool, isFinal: Bool)
        case failure(isSilence: Bool)
    }

    /// `append` may be called from any thread.
    private struct AudioSink: @unchecked Sendable {
        let request: SFSpeechAudioBufferRecognitionRequest
    }

    nonisolated static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in continuation.resume(returning: status) }
        }
    }

    /// Returns false if there is no usable input.
    nonisolated static func installTap(on node: AVAudioInputNode, feeding request: SFSpeechAudioBufferRecognitionRequest) -> Bool {
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        let sink = AudioSink(request: request)
        // `nil` = the format of the hardware right now. Another one raises an exception, for example when
        // headphones connect between the check and this line.
        node.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable buffer, _ in
            sink.request.append(buffer)
        }
        return true
    }

    nonisolated static func recognize(
        _ request: SFSpeechAudioBufferRecognitionRequest,
        with recognizer: SFSpeechRecognizer
    ) -> (events: AsyncStream<Event>, task: SFSpeechRecognitionTask) {
        let (events, continuation) = AsyncStream.makeStream(of: Event.self)
        let task = recognizer.recognitionTask(with: request) { @Sendable result, error in
            if let result {
                continuation.yield(.text(
                    result.bestTranscription.formattedString,
                    endsUtterance: result.speechRecognitionMetadata != nil,
                    isFinal: result.isFinal
                ))
                if result.isFinal { continuation.finish() }
            } else if let error = error as NSError? {
                // 1110: "No speech detected".
                continuation.yield(.failure(isSilence: error.domain == "kAFAssistantErrorDomain" && error.code == 1110))
                continuation.finish()
            }
        }
        return (events, task)
    }

    enum AudioChange: Sendable {
        /// A call or another app took the microphone.
        case interrupted
        /// For example, headphones were unplugged.
        case inputChanged
    }

    nonisolated static func audioChanges() -> AsyncStream<AudioChange> {
        AsyncStream { continuation in
            let center = NotificationCenter.default
            let interruption = center.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
            ) { @Sendable notification in
                let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if type == AVAudioSession.InterruptionType.began.rawValue { continuation.yield(.interrupted) }
            }
            let configuration = center.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil
            ) { @Sendable _ in continuation.yield(.inputChanged) }
            let tokens = ObserverTokens(values: [interruption, configuration])
            continuation.onTermination = { @Sendable _ in
                tokens.values.forEach(NotificationCenter.default.removeObserver)
            }
        }
    }

    /// Only used to remove the observers, once.
    private struct ObserverTokens: @unchecked Sendable {
        let values: [any NSObjectProtocol]
    }
}
