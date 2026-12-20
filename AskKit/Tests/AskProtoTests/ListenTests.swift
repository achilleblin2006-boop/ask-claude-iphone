import Foundation
import Testing
@testable import AskProto

/// Mêmes cas que host/test_listen.py.
func msg(_ s: String, _ id: UInt8? = nil) -> Data {
    Data(s.utf8) + (id.map { Data([$0]) } ?? Data())
}

func step(_ h: inout Listen, _ m: Data, _ ready: Bool = true) -> [String] {
    let r = h.step(m, micReady: ready)
    return r.screens + [r.action.map { "\($0)" } ?? "-"]
}

@Test func questionRound() {
    var h = Listen()
    #expect(step(&h, msg("a1R")) == ["resend"])
    #expect(step(&h, msg("a1L", 1)) == [Listen.listening, "start(1)"])
    #expect(step(&h, msg("a1F", 1)) == [Listen.transcribing, "stop(1)"])
    #expect(step(&h, msg("a1F", 1)) == ["-"])
}

@Test func micNotReady() {
    var h = Listen()
    #expect(step(&h, msg("a1L", 7), false) == [Listen.notReady, "-"])
    #expect(step(&h, msg("a1F", 7)) == ["-"])
}

@Test func newListenReplacesALostEnd() {
    var h = Listen()
    _ = step(&h, msg("a1L", 1))
    #expect(step(&h, msg("a1L", 2)) == [Listen.listening, "start(2)"])
    #expect(step(&h, msg("a1F", 1)) == ["-"])
    #expect(step(&h, msg("a1F", 2)) == [Listen.transcribing, "stop(2)"])
}

@Test func foreignMessagesIgnored() {
    var h = Listen()
    for m in [msg("zz"), msg("a1L"), msg("a1F", 1) + Data([0]), msg("a1S", 0) + Data("x".utf8)] {
        #expect(step(&h, m) == ["-"])
    }
}

@Test func screensFitAndUseTheFont() {
    for t in [Listen.idle, Listen.notReady, Listen.listening, Listen.transcribing, Listen.nothingHeard, Listen.noKey] {
        #expect(t.utf8.count <= A1.statusMax)
        #expect(ScreenText.status(t) == t)
    }
}

@Test func thinkingAndError() {
    #expect(Listen.thinking("  Quelle  heure est-il ? ") == "Réflexion…\n«Quelle heure est-il?»")
    #expect(Listen.thinking(String(repeating: "é", count: 200)).utf8.count
        == "Réflexion…\n«".utf8.count + 80 + "»".utf8.count)
    #expect(Listen.error("Clé API invalide (authentication_error)")
        == "Erreur: Clé API invalide (authentication_error). Appuie sur la couronne pour réessayer.")
}

@Test func wavHeader() {
    let d = Wav.encode([0, 1, -1], rate: 16000)
    #expect(d.count == 44 + 6)
    #expect(String(decoding: d[0..<4], as: UTF8.self) == "RIFF")
    #expect(String(decoding: d[8..<16], as: UTF8.self) == "WAVEfmt ")
    #expect([UInt8](d[24..<28]) == [0x80, 0x3E, 0, 0]) // 16000
    #expect([UInt8](d[40..<44]) == [6, 0, 0, 0])
    #expect([UInt8](d[44...]) == [0, 0, 1, 0, 0xFF, 0xFF])
    #expect(Wav.peakDb([]) == -.infinity)
    #expect(abs(Wav.peakDb([16384]) - -6.02) < 0.01)
}
