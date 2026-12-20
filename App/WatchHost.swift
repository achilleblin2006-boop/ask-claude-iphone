import AskProto
import AVFoundation
import UIKit
import WireKit

/// L'iPhone hôte de l'appli montre, comme host/listen_host.py (référence testée dans l'émulateur) : écoute entre
/// « écoute » et « fin » (phase 5), puis transcription, Claude et réponse en pages (phase 6).
@MainActor final class WatchHost: ObservableObject {
    @Published var active = false
    @Published var watch: String?
    @Published var lines: [String] = []
    @Published var recordings: [URL] = []
    @Published var hasKey = Keychain.apiKey != nil

    private let recorder = Recorder()
    private let transcriber = Transcriber()
    private var task: Task<Void, Never>?
    private var listen = Listen()
    private var seq: UInt8 = 0
    private var shown: Shown = .status(Listen.idle)
    private var background = false
    private var early: (text: String, at: ContinuousClock.Instant)?
    private var player: AVAudioPlayer?

    private enum Shown {
        case status(String)
        case answer([String])
    }

    static var folder: URL { URL.documentsDirectory }
    static let defaults = UserDefaults.standard
    var model: String { Self.defaults.string(forKey: "model") ?? Claude.defaultModel }
    var maxTokens: Int { (Self.defaults.object(forKey: "answerTokens") as? Int) ?? Claude.defaultMaxTokens }
    var memoryOn: Bool { (Self.defaults.object(forKey: "memory") as? Bool) ?? true }
    /// La mémoire de Claude (outil memory), hors du dossier partagé avec Fichiers.
    static let memory = MemoryStore(base: URL.applicationSupportDirectory.appending(path: "memories"))
    var keepRecordings: Bool { Self.defaults.bool(forKey: "keepRecordings") }
    /// nil : actions coupées ; liste (éventuellement vide) : rappels, calendrier, Plans, appel, SMS, plus ces raccourcis.
    var actionShortcuts: [String]? {
        guard (Self.defaults.object(forKey: "actions") as? Bool) ?? true else { return nil }
        return DeviceAction.names(DeviceAction.lines(Self.defaults.string(forKey: "shortcuts") ?? ""))
    }

    init() {
        recorder.onStop = { [weak self] text in self?.add(text) }
        let t = transcriber
        recorder.onBuffer = { t.append($0) }
        refresh()
    }

    func saveKey(_ key: String) {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        add(Keychain.setApiKey(k.isEmpty ? nil : k) ? (k.isEmpty ? "Clé API effacée." : "Clé API enregistrée dans le trousseau.")
            : "Impossible d'enregistrer la clé.")
        hasKey = Keychain.apiKey != nil
    }

    func start() {
        guard !active else { return }
        active = true
        Task {
            do {
                try await recorder.start()
                add("Micro ouvert (pastille orange) : tu peux quitter l'appli, l'écoute continue.")
            } catch {
                add("Erreur micro : \(error.localizedDescription)")
            }
            if await Transcriber.authorize() {
                add("Transcription : \(transcriber.onDevice ? "sur l'iPhone" : "par les serveurs d'Apple").")
            } else {
                add("Transcription refusée : autorise-la dans Réglages > Ask Claude.")
            }
            task = Task { await serve() }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        transcriber.cancel()
        recorder.stop()
        active = false
        watch = nil
        add("Écoute arrêtée.")
    }

    private func serve() async {
        while !Task.isCancelled {
            let link = BLELink()
            do {
                add("Connexion à la montre…")
                try await link.connect(scan: true)
                let (session, _) = try await KSession.open(link: link)
                watch = link.watchName
                add("Canal K ouvert (\(link.watchName ?? "montre")). Ouvre Ask Claude sur la montre.")
                while !Task.isCancelled {
                    let data: Data
                    do {
                        data = try await session.recv(timeout: .seconds(5))
                    } catch WireError.timeout(_) {
                        guard link.connected else { throw BLEError.failed("La montre s'est déconnectée.") }
                        continue
                    }
                    try await handle(data, session)
                }
            } catch {
                if !Task.isCancelled { add("Erreur : \(error.localizedDescription) Nouvel essai dans 5 s.") }
            }
            watch = nil
            link.disconnect()
            if Task.isCancelled { break }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    // MARK: écrans

    private func show(_ s: Shown, _ session: KSession) async throws {
        shown = s
        switch s {
        case let .status(text):
            seq &+= 1
            try await session.send(A1.encode(.status(seq: seq, text: ScreenText.status(text)))!)
        case let .answer(pages):
            for m in A1.answer(pages, seq: &seq) { try await session.send(m) }
        }
    }

    private func status(_ text: String, _ session: KSession) async throws {
        try await show(.status(text), session)
    }

    // MARK: messages de la montre

    private func handle(_ data: Data, _ session: KSession) async throws {
        let (screens, action) = listen.step(data, micReady: recorder.running)
        switch action {
        case let .start(id)?:
            if let why = transcriber.begin() { add("Question \(id) : \(why).") }
            recorder.begin()
            background = UIApplication.shared.applicationState != .active
            add("Question \(id) : écoute (appli \(background ? "en arrière-plan" : "au premier plan")).")
        case .resend?:
            add("La montre demande l'écran.")
            try await show(recorder.running ? shown : .status(Listen.notReady), session)
        case .stop?, nil:
            if case .listen? = A1.decodeUp(data) { add("Appui sur la montre, mais le micro n'est pas ouvert.") }
        }
        if case let .stop(id)? = action {
            try await answer(id, screens, session)
            return
        }
        for text in screens { try await status(text, session) }
    }

    /// Phase 6 : de la « fin » à la réponse affichée, chaque étape chronométrée.
    private func answer(_ id: UInt8, _ screens: [String], _ session: KSession) async throws {
        let clock = ContinuousClock()
        let t0 = clock.now
        let samples = recorder.end()
        let heard = Task { await transcriber.finish() }
        for text in screens { try await status(text, session) } // « Transcription… » pendant la finalisation
        let question = await heard.value.trimmingCharacters(in: .whitespacesAndNewlines)
        let tText = clock.now
        if keepRecordings { save(samples, id) }
        let seconds = String(format: "%.1f", Double(samples.count) / Double(Recorder.rate))
        guard !question.isEmpty else {
            add("Question \(id) : \(seconds) s d'audio, rien de reconnu.")
            try await status(Listen.nothingHeard, session)
            return
        }
        add("Question \(id) : « \(question) » (\(seconds) s d'audio, texte en \(s(tText - t0)) s).")
        guard let key = Keychain.apiKey else {
            try await status(Listen.noKey, session)
            return
        }
        try await status(Listen.thinking(question), session)
        let tAsk = clock.now
        early = nil
        let reply: Claude.Reply
        do {
            reply = try await Claude.ask(question, key: key, model: model, maxTokens: maxTokens,
                                         memory: memoryOn ? Self.memory : nil,
                                         shortcuts: actionShortcuts,
                                         execute: { await PhoneActions.perform($0) },
                                         onText: { [weak self] text in await self?.showEarly(text, session) })
        } catch let f as Claude.Failure {
            add("Question \(id) : \(f.reason).")
            try await status(Listen.error(f.reason), session)
            return
        }
        let tReply = clock.now
        if !reply.trace.isEmpty { add("Question \(id) : outils : \(reply.trace.joined(separator: ", ")).") }
        let pages = ScreenText.answerPages(reply.text)
        guard !pages.isEmpty else {
            try await status(Listen.error("réponse vide"), session)
            return
        }
        var shownAt = ""
        if let e = early, e.text == reply.text {
            shownAt = ", affichée à \(s(e.at - t0)) s (avant l'écriture en mémoire)"
        } else {
            try await show(.answer(pages), session)
        }
        let tEnd = clock.now
        add("Question \(id) : réponse en \(pages.count) page(s)\(shownAt). Texte \(s(tText - t0)) s, Claude \(s(tReply - tAsk)) s "
            + "(\(model)), envoi \(s(tEnd - tReply)) s : total \(s(tEnd - t0)) s depuis la fin.")
    }

    /// La réponse est prête et Claude ne fait plus qu'écrire en mémoire : la montre l'affiche sans attendre.
    private func showEarly(_ text: String, _ session: KSession) async {
        let pages = ScreenText.answerPages(text)
        guard !pages.isEmpty else { return }
        try? await show(.answer(pages), session)
        early = (text, ContinuousClock.now)
    }

    private func s(_ d: Duration) -> String {
        String(format: "%.2f", Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18)
    }

    // MARK: enregistrements

    private func save(_ samples: [Int16], _ id: UInt8) {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let name = "question-\(f.string(from: .now))-\(background ? "arriere-plan" : "premier-plan").wav"
        do {
            try Wav.encode(samples, rate: Recorder.rate).write(to: Self.folder.appending(path: name))
            refresh()
        } catch {
            add("Erreur d'écriture : \(error.localizedDescription)")
        }
    }

    func refresh() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        recordings = urls.filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func play(_ url: URL) {
        if !active {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }

    func delete(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        refresh()
    }

    private func add(_ line: String) {
        let t = Date().formatted(date: .omitted, time: .standard)
        lines.append("\(t)  \(line)")
        if lines.count > 200 { lines.removeFirst(lines.count - 200) }
    }
}
