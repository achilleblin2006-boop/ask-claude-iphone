import AVFoundation
import Speech

/// Transcription Apple Speech (fr-FR), sur l'iPhone quand il le permet. Alimentée pendant l'écoute (`append`), elle
/// n'a plus qu'à se finaliser à la « fin » : c'est ce qui garde la chaîne rapide.
final class Transcriber: @unchecked Sendable {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var best = ""
    private var final: String?
    private var waiter: CheckedContinuation<String, Never>?
    private var generation = 0

    var onDevice: Bool { recognizer?.supportsOnDeviceRecognition ?? false }

    static func authorize() async -> Bool {
        await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
    }

    /// Nil, ou la raison pour laquelle la transcription ne peut pas démarrer.
    func begin() -> String? {
        guard let recognizer, recognizer.isAvailable else { return "Reconnaissance vocale indisponible" }
        task?.cancel()
        let r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true
        r.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        r.taskHint = .dictation
        r.addsPunctuation = true
        let g: Int = lock.withLock {
            request = r
            best = ""
            final = nil
            generation += 1
            return generation
        }
        task = recognizer.recognitionTask(with: r) { [weak self] result, error in
            self?.update(result, error, g)
        }
        return nil
    }

    /// Appelé depuis le fil audio pendant l'écoute.
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock { request }?.append(buffer)
    }

    /// Ferme l'audio et rend le texte final ; au bout de `timeout`, le meilleur texte partiel.
    func finish(timeout: Duration = .seconds(4)) async -> String {
        lock.withLock {
            request?.endAudio()
            request = nil
        }
        let guardTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            self?.settle(nil)
        }
        defer { guardTask.cancel() }
        return await withCheckedContinuation { c in
            let ready: String? = lock.withLock {
                if let final { return final }
                waiter = c
                return nil
            }
            if let ready { c.resume(returning: ready) }
        }
    }

    func cancel() {
        task?.cancel()
        settle("")
    }

    private func update(_ result: SFSpeechRecognitionResult?, _ error: Error?, _ g: Int) {
        var text: String?
        lock.withLock {
            guard g == generation else { return } // une tâche annulée qui répond en retard
            if let result { best = result.bestTranscription.formattedString }
            if result?.isFinal == true { text = best } else if error != nil { text = best }
        }
        if let text { settle(text) }
    }

    /// Fixe le texte final une seule fois (nil : le meilleur partiel) et réveille `finish`.
    private func settle(_ text: String?) {
        let (w, value): (CheckedContinuation<String, Never>?, String) = lock.withLock {
            if final == nil { final = text ?? best }
            let w = waiter
            waiter = nil
            return (w, final ?? "")
        }
        w?.resume(returning: value)
    }
}
