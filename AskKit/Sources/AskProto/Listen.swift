import Foundation

// Écoute (phase 5) et écrans de la chaîne complète (phase 6) : mêmes règles et mêmes textes que host/listen.py
// (référence testée dans l'émulateur avec host/listen_host.py).

public struct Listen: Sendable {
    public static let idle = "Appuie sur la couronne pour parler."
    public static let notReady =
        "Micro de l'iPhone pas prêt: ouvre Ask Claude sur l'iPhone et touche Activer l'écoute."
    public static let listening = "L'iPhone écoute… Appuie sur la couronne pour finir."
    public static let transcribing = "Transcription…"
    public static let nothingHeard = "Je n'ai rien entendu. Appuie sur la couronne pour reparler."
    public static let noKey = "Clé API absente: ajoute-la dans Ask Claude sur l'iPhone."

    public static func thinking(_ question: String) -> String {
        let q = ScreenText.words(question).joined(separator: " ")
        return ScreenText.status("Réflexion…\n« " + ScreenText.clip(q, 80) + " »")
    }

    public static func error(_ reason: String) -> String {
        ScreenText.status("Erreur: \(reason). Appuie sur la couronne pour réessayer.")
    }

    public enum Action: Equatable, Sendable {
        case start(UInt8)
        case stop(UInt8)
        /// Renvoyer l'écran en cours (ou `notReady` si le micro n'est pas ouvert).
        case resend
    }

    public private(set) var current: UInt8?

    public init() {}

    /// Les écrans à envoyer tout de suite, et ce que l'hôte doit faire.
    public mutating func step(_ m: Data, micReady: Bool) -> (screens: [String], action: Action?) {
        switch A1.decodeUp(m) {
        case nil:
            return ([], nil)
        case .request:
            return ([], .resend)
        case let .listen(id):
            guard micReady else {
                current = nil
                return ([Self.notReady], nil)
            }
            current = id
            return ([Self.listening], .start(id))
        case let .done(id):
            guard current == id else { return ([], nil) }
            current = nil
            return ([Self.transcribing], .stop(id))
        }
    }
}
