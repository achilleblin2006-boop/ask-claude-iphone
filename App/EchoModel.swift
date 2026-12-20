import AskProto
import Foundation
import WireKit

/// Phase 4 : écho montre <-> iPhone par le canal K (PROTOCOL.md, « Écho »).
@MainActor final class EchoModel: ObservableObject {
    @Published var running = false
    @Published var lines: [String] = []
    @Published var result: String?

    private var link: BLELink?

    func start(n: Int = 10) {
        guard !running else { return }
        running = true
        result = nil
        lines = []
        Task {
            defer { running = false }
            do {
                let link = BLELink()
                self.link = link
                add("Connexion à la montre…")
                try await link.connect(scan: true)
                add("Montre : \(link.watchName ?? "?")")
                let (session, _) = try await KSession.open(link: link)
                add("Canal K ouvert")
                let r = try await Echo.run(session, who: "iPhone", n: n) { line in
                    Task { @MainActor in self.add(line) }
                }
                result = r.text(who: "iPhone")
            } catch {
                add("Erreur : \(error.localizedDescription)")
            }
        }
    }

    private func add(_ line: String) {
        let t = Date().formatted(date: .omitted, time: .standard)
        lines.append("\(t)  \(line)")
    }
}
