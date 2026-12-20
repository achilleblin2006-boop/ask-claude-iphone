import AVFoundation

/// Micro de l'iPhone pour la phase 5 (DECISIONS.md D3, option b) : la session audio s'ouvre au premier plan et le
/// moteur tourne en continu, y compris en arrière-plan (mode `audio`) ; seuls les échantillons entre `begin` et `end`
/// sont gardés, convertis en 16 kHz mono 16 bits.
final class Recorder: NSObject, @unchecked Sendable {
    static let rate = 16_000

    private let engine = AVAudioEngine()
    private let out = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(rate), channels: 1,
                                    interleaved: true)!
    private var converter: AVAudioConverter?
    private let lock = NSLock()
    private var capturing = false
    private var samples: [Int16] = []

    /// Chaque tampon du micro pendant une écoute, au format d'origine (pour la transcription), sur le fil audio.
    var onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?

    /// Appelé (sur la file principale) quand iOS coupe le micro : appel, Siri, autre appli audio.
    var onStop: (@MainActor (String) -> Void)?

    var running: Bool { engine.isRunning }

    func start() async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw RecorderError.denied
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
        try session.setActive(true)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, let conv = AVAudioConverter(from: format, to: out) else {
            throw RecorderError.noInput
        }
        converter = conv
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            self?.feed(buffer)
        }
        engine.prepare()
        try engine.start()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification,
                           object: session)
        center.addObserver(self, selector: #selector(reconfigured), name: .AVAudioEngineConfigurationChange,
                           object: engine)
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        _ = end()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func begin() {
        lock.withLock {
            samples.removeAll(keepingCapacity: true)
            capturing = true
        }
    }

    func end() -> [Int16] {
        lock.withLock {
            capturing = false
            defer { samples = [] }
            return samples
        }
    }

    private func feed(_ buffer: AVAudioPCMBuffer) {
        guard lock.withLock({ capturing }), let conv = converter else { return }
        onBuffer?(buffer)
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * out.sampleRate / buffer.format.sampleRate) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: out, frameCapacity: capacity) else { return }
        var given = false
        var error: NSError?
        conv.convert(to: converted, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let data = converted.int16ChannelData else { return }
        let chunk = UnsafeBufferPointer(start: data[0], count: Int(converted.frameLength))
        lock.withLock {
            if capturing { samples.append(contentsOf: chunk) }
        }
    }

    @objc private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
        report("Micro coupé par iOS (appel, Siri ou autre appli audio). Retouche Activer l'écoute.")
    }

    @objc private func reconfigured(_ n: Notification) {
        if !engine.isRunning { report("Micro arrêté (changement d'entrée audio). Retouche Activer l'écoute.") }
    }

    private func report(_ text: String) {
        Task { @MainActor in self.onStop?(text) }
    }
}

enum RecorderError: LocalizedError {
    case denied, noInput
    var errorDescription: String? {
        switch self {
        case .denied: "Ask Claude n'a pas accès au micro : autorise-le dans Réglages > Ask Claude."
        case .noInput: "Aucune entrée micro disponible."
        }
    }
}
