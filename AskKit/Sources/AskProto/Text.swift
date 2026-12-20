import Foundation

// Mise en forme du texte pour l'écran de la montre : même comportement que plain, fold, tidy et paginate de
// host/askproto.py (référence testée dans l'émulateur). Cas communs : pages.json (proto/pages.json du projet).
// Comme en Python, on travaille sur les points de code (unicodeScalars), pas sur les graphèmes.

public enum ScreenText {
    public static let ellipsis = "…"

    /// Le plus long début de `text` qui tient en `maxBytes` octets UTF-8, sans couper un point de code.
    public static func clip(_ text: String, _ maxBytes: Int) -> String {
        var out = String.UnicodeScalarView()
        var size = 0
        for s in text.unicodeScalars {
            let n = String(s).utf8.count
            if size + n > maxBytes { break }
            out.append(s)
            size += n
        }
        return String(out)
    }

    // MARK: fold (proto/fold.txt)

    static let foldTable: [Unicode.Scalar: String] = {
        guard let url = Bundle.module.url(forResource: "fold", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var table: [Unicode.Scalar: String] = [:]
        for line in text.components(separatedBy: .newlines) where !line.isEmpty && !line.hasPrefix("#") {
            let parts = line.components(separatedBy: "\t")
            guard parts.count == 2, parts[0].unicodeScalars.count == 1 else { continue }
            table[parts[0].unicodeScalars.first!] = parts[1]
        }
        return table
    }()

    /// Remplace les caractères que la police de la montre n'a pas.
    public static func fold(_ text: String) -> String {
        var out = ""
        for s in text.unicodeScalars {
            if let r = foldTable[s] { out += r } else { out.unicodeScalars.append(s) }
        }
        return out
    }

    // MARK: plain

    nonisolated(unsafe) private static let markdown: [(NSRegularExpression, String)] = [
        (#"^\s{0,3}#{1,6}\s*"#, ""), // titres
        (#"^\s*[-*+]\s+"#, "- "), // puces
        (#"(\*\*|__|`)"#, ""), // gras, code
        (#"(?<!\w)[*_](\S[^*_]*?)[*_](?!\w)"#, "$1"), // italique
    ].map { (try! NSRegularExpression(pattern: $0.0, options: [.anchorsMatchLines]), $0.1) }

    /// Retire le markdown courant.
    public static func plain(_ text: String) -> String {
        var t = text
        for (re, repl) in markdown {
            t = re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: repl)
        }
        return t
    }

    // MARK: tidy, paginate

    nonisolated(unsafe) private static let closing = try! NSRegularExpression(pattern: #"^[?!:;»%)\]]+[.,]?$"#)
    private static let sentenceEnd = [".", "!", "?", "…", ":", ";", ".»", "!»", "?»", ".\"", ".)"]

    /// Comme `str.split()` de Python : coupe sur les blancs, sans morceaux vides.
    static func words(_ text: String) -> [String] {
        var out: [String] = []
        var cur = String.UnicodeScalarView()
        for s in text.unicodeScalars {
            if s.properties.isWhitespace || (0x1C...0x1F).contains(s.value) {
                if !cur.isEmpty { out.append(String(cur)); cur = String.UnicodeScalarView() }
            } else {
                cur.append(s)
            }
        }
        if !cur.isEmpty { out.append(String(cur)) }
        return out
    }

    static func tokens(_ text: String) -> [String] {
        var out: [String] = []
        for w in words(text) {
            let isClosing = closing.firstMatch(in: w, range: NSRange(w.startIndex..., in: w)) != nil
            if let last = out.last, isClosing || last.hasSuffix("«") {
                out[out.count - 1] = last + w
            } else {
                out.append(w)
            }
        }
        return out
    }

    /// Espaces simples, ponctuation collée : pour les écrans d'état.
    public static func tidy(_ text: String) -> String {
        text.components(separatedBy: "\n").map { tokens($0).joined(separator: " ") }.joined(separator: "\n")
    }

    private static func size(_ words: [String]) -> Int {
        words.joined(separator: " ").utf8.count
    }

    /// Coupe `text` en pages de 1 à `pageMax` octets UTF-8 : entre deux mots, de préférence après une fin de phrase
    /// passée la moitié de la page. Au-delà de `maxPages`, la dernière page finit par « … ».
    public static func paginate(_ text: String, pageMax: Int = A1.pageMax, maxPages: Int = A1.maxPages) -> [String] {
        var pages: [String] = []
        var cur: [String] = []
        for token in tokens(text) {
            var w = token
            while w.utf8.count > pageMax {
                if !cur.isEmpty {
                    pages.append(cur.joined(separator: " "))
                    cur = []
                }
                let head = clip(w, pageMax)
                pages.append(head)
                w = String(String.UnicodeScalarView(w.unicodeScalars.dropFirst(head.unicodeScalars.count)))
            }
            while !cur.isEmpty && size(cur + [w]) > pageMax {
                var cut: Int?
                for k in stride(from: cur.count - 2, through: 0, by: -1)
                where sentenceEnd.contains(where: { cur[k].hasSuffix($0) }) && size(Array(cur[...k])) >= pageMax / 2 {
                    cut = k
                    break
                }
                if let cut {
                    pages.append(cur[...cut].joined(separator: " "))
                    cur = Array(cur[(cut + 1)...])
                } else {
                    pages.append(cur.joined(separator: " "))
                    cur = []
                }
            }
            if !w.isEmpty { cur.append(w) }
        }
        if !cur.isEmpty { pages.append(cur.joined(separator: " ")) }
        if pages.count > maxPages {
            pages = Array(pages[..<maxPages])
            var ws = pages[maxPages - 1].components(separatedBy: " ")
            while ws.count > 1 && size(ws + [ellipsis]) > pageMax { ws.removeLast() }
            let last = ws.joined(separator: " ")
            pages[maxPages - 1] = clip(last, pageMax - ellipsis.utf8.count - 1) + " " + ellipsis
        }
        return pages
    }

    /// La réponse de Claude telle que la montre l'affiche.
    public static func answerPages(_ text: String) -> [String] {
        paginate(fold(plain(text)))
    }

    /// Un écran d'état tel que la montre l'affiche.
    public static func status(_ text: String) -> String {
        tidy(fold(text))
    }
}
