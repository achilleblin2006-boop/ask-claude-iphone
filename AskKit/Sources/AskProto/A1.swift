import Foundation

// Protocole « a1 » (proto/PROTOCOL.md du projet) : même comportement que host/askproto.py et que
// watch/ask-claude/src/proto.rs ; vecteurs communs dans vectors.txt.

public enum A1 {
    public static let request = Data("a1R".utf8)
    public static let maxPages = 16
    public static let pageMax = 123
    public static let statusMax = 124

    public enum Msg: Equatable {
        case status(seq: UInt8, text: String)
        case begin(seq: UInt8, n: UInt8)
        case page(seq: UInt8, i: UInt8, text: String)
        case end(seq: UInt8, n: UInt8)
    }

    /// Le plus long début de `text` qui tient en `maxBytes` octets UTF-8, sans couper un caractère.
    public static func clip(_ text: String, _ maxBytes: Int) -> String {
        ScreenText.clip(text, maxBytes)
    }

    /// Les messages d'une réponse en pages : `B`, les `T`, `E`, numérotés à partir de `seq`.
    public static func answer(_ pages: [String], seq: inout UInt8) -> [Data] {
        let n = UInt8(pages.count)
        var out: [Data] = []
        seq &+= 1
        out.append(encode(.begin(seq: seq, n: n))!)
        for (i, p) in pages.enumerated() {
            seq &+= 1
            out.append(encode(.page(seq: seq, i: UInt8(i), text: p))!)
        }
        seq &+= 1
        out.append(encode(.end(seq: seq, n: n))!)
        return out
    }

    public static func encode(_ m: Msg) -> Data? {
        switch m {
        case let .status(seq, text):
            return Data("a1S".utf8) + Data([seq]) + Data(clip(text, statusMax).utf8)
        case let .begin(seq, n):
            guard (1...maxPages).contains(Int(n)) else { return nil }
            return Data([0x61, 0x31, 0x42, seq, n])
        case let .end(seq, n):
            guard (1...maxPages).contains(Int(n)) else { return nil }
            return Data([0x61, 0x31, 0x45, seq, n])
        case let .page(seq, i, text):
            let bytes = Data(text.utf8)
            guard (1...pageMax).contains(bytes.count) else { return nil }
            return Data("a1T".utf8) + Data([seq, i]) + bytes
        }
    }

    /// Messages montre -> hôte.
    public enum Up: Equatable, Sendable {
        case request
        case listen(UInt8)
        case done(UInt8)
    }

    /// Comme `decode_up` de host/askproto.py : nil pour un message à ignorer.
    public static func decodeUp(_ m: Data) -> Up? {
        let b = [UInt8](m)
        if m == request { return .request }
        guard b.count == 4, b[0] == 0x61, b[1] == 0x31 else { return nil }
        switch b[2] {
        case 0x4C: return .listen(b[3])
        case 0x46: return .done(b[3])
        default: return nil
        }
    }

    /// Comme `proto::decode` côté montre : nil pour un message à ignorer.
    public static func decode(_ m: Data) -> Msg? {
        let b = [UInt8](m)
        guard b.count >= 4, b[0] == 0x61, b[1] == 0x31 else { return nil }
        let seq = b[3]
        let rest = Array(b[4...])
        switch b[2] {
        case 0x53 where rest.count <= statusMax:
            return String(bytes: rest, encoding: .utf8).map { .status(seq: seq, text: $0) }
        case 0x42 where rest.count == 1:
            return .begin(seq: seq, n: rest[0])
        case 0x45 where rest.count == 1:
            return .end(seq: seq, n: rest[0])
        case 0x54 where rest.count >= 2 && rest.count <= pageMax + 1:
            return String(bytes: rest.dropFirst(), encoding: .utf8).map { .page(seq: seq, i: rest[0], text: $0) }
        default:
            return nil
        }
    }
}
