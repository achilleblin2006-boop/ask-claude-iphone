import Foundation

// Écoute de la phase 5 (PROTOCOL.md, « Écoute ») : ce que l'hôte répond aux messages de la montre. Mêmes règles et
// mêmes textes que host/listen.py (testé dans l'émulateur avec host/listen_host.py). Les textes sont déjà au format
// de l'écran (tidy/fold n'y changent rien : test Python).

public struct Listen: Sendable {
    public static let idle = "Appuie sur la couronne pour parler."
    public static let notReady =
        "Micro de l'iPhone pas prêt: ouvre Ask Claude sur l'iPhone et touche Activer l'écoute."
    public static let listening = "L'iPhone écoute… Appuie sur la couronne pour finir."

    public static func saved(_ seconds: Double) -> String {
        let s = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), seconds)
        return "Enregistré: \(s.replacingOccurrences(of: ".", with: ",")) s. \(idle)"
    }

    public enum Action: Equatable, Sendable {
        case start(UInt8)
        case stop(UInt8)
    }

    public private(set) var current: UInt8?
    private var started = 0.0

    public init() {}

    /// Les écrans à envoyer, et ce que l'hôte doit faire du micro.
    public mutating func step(_ m: Data, now: Double, micReady: Bool) -> (screens: [String], action: Action?) {
        switch A1.decodeUp(m) {
        case nil:
            return ([], nil)
        case .request:
            return ([micReady ? Self.idle : Self.notReady], nil)
        case let .listen(id):
            guard micReady else {
                current = nil
                return ([Self.notReady], nil)
            }
            (current, started) = (id, now)
            return ([Self.listening], .start(id))
        case let .done(id):
            guard current == id else { return ([], nil) }
            current = nil
            return ([Self.saved(now - started)], .stop(id))
        }
    }
}
