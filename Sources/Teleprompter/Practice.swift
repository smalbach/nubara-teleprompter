import AVFoundation
import Foundation
import Speech

/// Plays the correct pronunciation of a word with the system voice.
final class Pronouncer {
    static let shared = Pronouncer()

    private let synth = AVSpeechSynthesizer()

    /// Playback speeds offered in the UI (1.0 = normal speaking rate).
    static let speeds: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5]

    func say(_ word: String, localeID: String, speed: Double = 1.0) {
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: word)
        u.voice = AVSpeechSynthesisVoice(language: localeID)
        let rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        u.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        synth.speak(u)
    }
}

/// Listens to a single word and grades it against the expected one.
final class WordPractice: ObservableObject {
    enum Grade: Equatable {
        case listening
        /// Recognized exactly.
        case good(heard: String)
        /// Recognized as something similar, or only as a second guess.
        case close(heard: String)
        /// Recognized as something else.
        case bad(heard: String)
        case error(String)
    }

    /// Grade per item id (script word index).
    @Published private(set) var grades: [Int: Grade] = [:]
    @Published private(set) var activeID: Int?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timeout: DispatchWorkItem?
    private var target = ""
    private var lastResult: SFSpeechRecognitionResult?

    func practice(id: Int, word: String, localeID: String) {
        finish(grade: nil) // cancel any running attempt
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)), recognizer.isAvailable else {
            grades[id] = .error("Reconocimiento no disponible")
            return
        }
        target = normalize(word)
        lastResult = nil
        activeID = id
        grades[id] = .listening

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = false
        request.requiresOnDeviceRecognition = false
        self.request = request

        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            grades[id] = .error("No se pudo usar el micrófono")
            activeID = nil
            return
        }

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.activeID == id else { return }
                if let result {
                    self.lastResult = result
                    // Said it right: no need to wait for the timeout.
                    if result.bestTranscription.segments.contains(where: { normalize($0.substring) == self.target }) {
                        self.finish(grade: self.grade())
                        return
                    }
                    // Something was heard: give a moment to finish, then grade.
                    self.schedule(after: 1.2)
                }
                if error != nil || (result?.isFinal ?? false) {
                    self.finish(grade: self.grade())
                }
            }
        }
        schedule(after: 4)
    }

    // MARK: - Private

    private func schedule(after seconds: Double) {
        timeout?.cancel()
        let id = activeID
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.activeID == id else { return }
            self.finish(grade: self.grade())
        }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func grade() -> Grade {
        guard let result = lastResult else { return .bad(heard: "") }
        let best = result.bestTranscription.segments.map { normalize($0.substring) }
        let heard = result.bestTranscription.formattedString
        if best.contains(target) { return .good(heard: heard) }
        if best.contains(where: { similar($0, target) }) { return .close(heard: heard) }
        let alternatives = result.transcriptions.dropFirst().flatMap { $0.segments.map { normalize($0.substring) } }
        if alternatives.contains(target) { return .close(heard: heard) }
        return .bad(heard: heard)
    }

    private func finish(grade: Grade?) {
        timeout?.cancel()
        timeout = nil
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        if let id = activeID {
            if let grade { grades[id] = grade } else if grades[id] == .listening { grades[id] = nil }
        }
        activeID = nil
    }
}
