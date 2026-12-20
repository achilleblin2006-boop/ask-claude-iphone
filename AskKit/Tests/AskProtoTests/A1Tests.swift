import Foundation
import Testing
@testable import AskProto

/// proto/vectors.txt, lus comme dans watch/ask-claude/src/proto.rs et host/test_askproto.py.
func bytes(_ s: String) -> Data {
    if s == "0" { return Data() }
    var d = Data()
    var i = s.startIndex
    while i < s.endIndex {
        let j = s.index(i, offsetBy: 2)
        d.append(UInt8(s[i..<j], radix: 16)!)
        i = j
    }
    return d
}

@Test func sharedVectors() throws {
    let url = Bundle.module.url(forResource: "vectors", withExtension: "txt")!
    var n = 0
    for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
        if line.hasPrefix("#") || line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
        let f = line.split(separator: " ").map(String.init)
        #expect(f.count == 5, "\(line)")
        let msg = bytes(f[4])
        let text = f[3] == "-" ? "" : String(decoding: bytes(f[3]), as: UTF8.self)
        let num = { (s: String) in UInt8(s)! }
        let want: A1.Msg?
        switch f[0] {
        case "R":
            #expect(msg == A1.request)
            #expect(A1.decodeUp(msg) == .request)
            n += 1
            continue
        case "L", "F":
            #expect(A1.decodeUp(msg) == (f[0] == "L" ? .listen(num(f[1])) : .done(num(f[1]))), "\(line)")
            #expect(A1.decode(msg) == nil, "\(line)")
            n += 1
            continue
        case "S": want = .status(seq: num(f[1]), text: text)
        case "B": want = .begin(seq: num(f[1]), n: num(f[2]))
        case "T": want = .page(seq: num(f[1]), i: num(f[2]), text: text)
        case "E": want = .end(seq: num(f[1]), n: num(f[2]))
        case "X": want = nil
        default: Issue.record("genre inconnu \(f[0])"); continue
        }
        #expect(A1.decode(msg) == want, "\(line)")
        if let want { #expect(A1.encode(want) == msg, "\(line)") } else { #expect(A1.decodeUp(msg) == nil, "\(line)") }
        n += 1
    }
    #expect(n == 16)
}

@Test func clipKeepsWholeCharacters() {
    #expect(A1.clip("éé", 3) == "é")
    #expect(A1.clip("abc", 3) == "abc")
    let long = String(repeating: "é", count: 70)
    #expect(A1.encode(.status(seq: 1, text: long))!.count == 4 + A1.statusMax)
}

@Test func encodeRefusesOutOfRange() {
    #expect(A1.encode(.begin(seq: 0, n: 0)) == nil)
    #expect(A1.encode(.end(seq: 0, n: 17)) == nil)
    #expect(A1.encode(.page(seq: 0, i: 0, text: "")) == nil)
    #expect(A1.encode(.page(seq: 0, i: 0, text: String(repeating: "x", count: 124))) == nil)
}
