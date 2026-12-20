import Foundation
import Testing
import WireKit
@testable import AskProto

/// L'appli montre telle que proto.rs la décrit : `a1R` à l'ouverture, `a1R` aussitôt pour une page hors réponse,
/// et les écrans d'état gardés pour vérification.
actor FakeWatch: Channel {
    var queue: [Data] = [A1.request]
    var statuses: [String] = []
    var building = false

    func send(_ data: Data) async throws {
        switch A1.decode(data) {
        case let .status(_, text)?:
            building = false
            statuses.append(text)
        case .begin?:
            building = true
        case .page?, .end?:
            if !building { queue.append(A1.request) }
        case nil:
            break
        }
    }

    func recv(timeout: Duration) async throws -> Data {
        let deadline = ContinuousClock.now + timeout
        while queue.isEmpty {
            guard ContinuousClock.now < deadline else { throw WireError.timeout("no message") }
            try await Task.sleep(for: .milliseconds(1))
        }
        return queue.removeFirst()
    }
}

@Test func echoMeasuresEveryProbe() async throws {
    let watch = FakeWatch()
    let result = try await Echo.run(watch, who: "iPhone", n: 3, wait: .seconds(2))
    #expect(result.rtts.count == 3)
    let shown = await watch.statuses
    #expect(shown.first == "Écho iPhone: début")
    #expect(Array(shown.dropFirst().prefix(3)) == ["Écho iPhone: essai 1/3", "Écho iPhone: essai 2/3", "Écho iPhone: essai 3/3"])
    #expect(shown.last == result.text(who: "iPhone"))
}

@Test func echoWaitsForTheApp() async {
    let watch = FakeWatch()
    _ = try? await watch.recv(timeout: .milliseconds(10)) // l'appli n'est pas ouverte : pas de demande
    await #expect(throws: WireError.self) { try await Echo.run(watch, who: "iPhone", n: 1, wait: .milliseconds(50)) }
}

/// Même texte que result_text de host/echo_host.py pour les mesures de l'émulateur (docs/phase4-emu).
@Test func resultTextMatchesThePythonHost() {
    let r = EchoResult(rtts: [60, 60, 61, 71, 71, 60, 70, 70, 71, 69])
    #expect(r.text(who: "PC") == "Écho PC OK: 70 ms (min 60, max 71, 10 essais)")
    #expect(EchoResult(rtts: [10, 30, 20]).median == 20)
}

@Test func probeIsAPageOutsideAnAnswer() {
    #expect(Echo.probe == Data("a1T".utf8) + Data([0, 0]) + Data("?".utf8))
}
