import AVFoundation
import Foundation
import Speech

/// Thread-safe holder so the audio tap (audio thread) can feed the current request.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _request: SFSpeechAudioBufferRecognitionRequest?
    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.lock(); defer { lock.unlock() }; return _request }
        set { lock.lock(); _request = newValue; lock.unlock() }
    }
}

final class SpeechListener: ObservableObject {
    @Published var isListening = false
    @Published var heard = ""
    @Published var errorMessage: String?

    /// Called on the main thread with (task id, full transcript of that recognition task).
    var onTranscript: ((Int, String) -> Void)?

    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var configObserver: NSObjectProtocol?

    func start(localeID: String) {
        errorMessage = nil
        requestPermissions { [weak self] ok in
            guard let self else { return }
            guard ok else {
                self.errorMessage = "Sin permiso de micrófono o reconocimiento de voz. Actívalo en Ajustes del Sistema › Privacidad."
                return
            }
            self.begin(localeID: localeID)
        }
    }

    func stop() {
        isListening = false
        generation += 1
        task?.cancel()
        task = nil
        box.request?.endAudio()
        box.request = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    // MARK: - Private

    private func requestPermissions(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async { done(false) }
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { done(granted) }
            }
        }
    }

    private func begin(localeID: String) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)), recognizer.isAvailable else {
            errorMessage = "Reconocimiento de voz no disponible para \(localeID)."
            return
        }
        self.recognizer = recognizer
        guard startAudio() else { return }
        isListening = true
        startTask()
    }

    /// (Re)connects the microphone tap. Bluetooth headsets switch audio profile when the
    /// mic opens, which changes the input format and silently stops the engine.
    @discardableResult
    private func startAudio() -> Bool {
        if engine.isRunning { engine.stop() }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        debugLog("AUDIO start format=%@", format.description)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            errorMessage = "El micrófono no está disponible."
            return false
        }
        let box = self.box
        var count = 0
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            box.request?.append(buffer)
            count += 1
            if count % 600 == 1, let ch = buffer.floatChannelData?[0] {
                var peak: Float = 0
                for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(ch[i])) }
                debugLog("AUDIO buffer #%d peak=%.3f", count, peak)
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            errorMessage = "No se pudo iniciar el micrófono: \(error.localizedDescription)"
            debugLog("AUDIO start failed: %@", String(describing: error))
            input.removeTap(onBus: 0)
            return false
        }
        if configObserver == nil {
            configObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                guard let self, self.isListening else { return }
                debugLog("AUDIO configuration changed, restarting")
                if self.startAudio() { self.startTask() }
            }
        }
        return true
    }

    /// Recognition tasks end on their own (silence / time limits), so we keep restarting them.
    private func startTask() {
        guard isListening, let recognizer else { return }
        task?.cancel()
        generation += 1
        let gen = generation

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = false
        // On-device recognition returns "No speech detected" on some setups; use Apple's server.
        request.requiresOnDeviceRecognition = false
        box.request = request
        debugLog("TASK start %d", gen)

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let finished = error != nil || (result?.isFinal ?? false)
            if let error { debugLog("Speech error: %@", String(describing: error)) }
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                if let text, !text.isEmpty {
                    self.heard = text
                    self.onTranscript?(gen, text)
                }
                if finished && self.isListening {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                        guard let self, gen == self.generation else { return }
                        self.startTask()
                    }
                }
            }
        }
    }
}
