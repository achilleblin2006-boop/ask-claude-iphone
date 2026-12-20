import Foundation
import WireKit

// Écho de la phase 4 (PROTOCOL.md, « Écho ») : même déroulé que host/echo_host.py, la référence testée dans
// l'émulateur. Aucune modification de l'appli montre.

public struct EchoResult: Sendable, Equatable {
    /// Aller-retour de chaque essai, en millisecondes.
    public let rtts: [Double]

    public init(rtts: [Double]) { self.rtts = rtts }

    public var median: Double {
        let s = rtts.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// Le texte de l'écran final, comme `result_text` de echo_host.py.
    public func text(who: String) -> String {
        let f = { (x: Double) in String(format: "%.0f", x) }
        return "Écho \(who) OK: \(f(median)) ms (min \(f(rtts.min() ?? 0)), max \(f(rtts.max() ?? 0)), \(rtts.count) essais)"
    }
}

public enum Echo {
    /// La sonde : une page hors d'une réponse, à laquelle la montre répond aussitôt par `a1R`.
    public static let probe = A1.encode(.page(seq: 0, i: 0, text: "?"))!

    /// Attend la prochaine demande `a1R` de l'appli (les autres messages sont ignorés).
    public static func nextRequest(_ ch: Channel, timeout: Duration) async throws {
        let deadline = ContinuousClock.now + timeout
        while true {
            let left = deadline - ContinuousClock.now
            guard left > .zero else { throw WireError.timeout("no a1R") }
            if try await ch.recv(timeout: left) == A1.request { return }
        }
    }

    public static func run(_ ch: Channel, who: String, n: Int, wait: Duration = .seconds(600),
                           log: @Sendable (String) -> Void = { _ in }) async throws -> EchoResult {
        var seq: UInt8 = 0
        func status(_ text: String) async throws {
            seq &+= 1
            try await ch.send(A1.encode(.status(seq: seq, text: text))!)
        }
        let clock = ContinuousClock()
        log("En attente de l'appli Ask Claude sur la montre")
        try await nextRequest(ch, timeout: wait)
        var start = clock.now
        try await status("Écho \(who): début")
        log("Demande reçue ; écran accepté par la montre en \(String(format: "%.0f", ms(clock.now - start))) ms")
        var rtts: [Double] = []
        for k in 1...max(n, 1) {
            try await status("Écho \(who): essai \(k)/\(n)")
            start = clock.now
            try await ch.send(probe)
            try await nextRequest(ch, timeout: .seconds(5))
            rtts.append(ms(clock.now - start))
            log("Essai \(k): \(String(format: "%.0f", rtts[rtts.count - 1])) ms")
        }
        let result = EchoResult(rtts: rtts)
        try await status(result.text(who: who))
        log(result.text(who: who))
        return result
    }

    static func ms(_ d: Duration) -> Double {
        Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }
}
