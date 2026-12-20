import AskProto
import AVFoundation
import UIKit
import WireKit

/// Phase 5 : l'iPhone hôte de l'appli montre. Répond à ses messages comme host/listen_host.py (référence testée dans
/// l'émulateur) et enregistre la question entre « écoute » et « fin » (PROTOCOL.md, « Écoute »).
@MainActor final class WatchHost: ObservableObject {
    @Published var active = false
    @Published var watch: String?
    @Published var lines: [String] = []
    @Published var recordings: [URL] = []

    private let recorder = Recorder()
    private var task: Task<Void, Never>?
    private var listen = Listen()
    private var seq: UInt8 = 0
    private var background = false
    private var player: AVAudioPlayer?

    static var folder: URL { URL.documentsDirectory }

    init() {
        recorder.onStop = { [weak self] text in self?.add(text) }
        refresh()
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
            task = Task { await serve() }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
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

    private func handle(_ data: Data, _ session: KSession) async throws {
        let (screens, action) = listen.step(data, now: ProcessInfo.processInfo.systemUptime, micReady: recorder.running)
        var samples: [Int16]?
        switch action {
        case let .start(id)?:
            recorder.begin()
            background = UIApplication.shared.applicationState != .active
            add("Question \(id) : écoute (appli \(background ? "en arrière-plan" : "au premier plan")).")
        case .stop?:
            samples = recorder.end()
        case nil:
            switch A1.decodeUp(data) {
            case .request?: add("La montre demande l'écran.")
            case .listen?: add("Appui sur la montre, mais le micro n'est pas ouvert.")
            default: break
            }
        }
        for text in screens {
            seq &+= 1
            try await session.send(A1.encode(.status(seq: seq, text: text))!)
        }
        if let samples, case let .stop(id)? = action { save(samples, id) }
    }

    private func save(_ samples: [Int16], _ id: UInt8) {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let name = "question-\(f.string(from: .now))-\(background ? "arriere-plan" : "premier-plan").wav"
        let seconds = String(format: "%.1f", Double(samples.count) / Double(Recorder.rate))
        let peak = Wav.peakDb(samples)
        let level = peak.isFinite ? "crête \(Int(peak.rounded())) dBFS" : "silence total"
        do {
            try Wav.encode(samples, rate: Recorder.rate).write(to: Self.folder.appending(path: name))
            add("Question \(id) : \(seconds) s, \(level) -> \(name)")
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
