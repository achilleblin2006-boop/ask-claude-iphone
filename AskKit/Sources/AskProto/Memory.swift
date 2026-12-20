import Foundation

/// Côté client de l'outil « memory » d'Anthropic (memory_20250818), comme host/memory.py : les fichiers de Claude
/// sous /memories, rangés dans `base`. Mêmes garde-fous et mêmes textes de retour (cas communs : memory-cases.json).
/// Comme en Python : lecture et écriture en octets UTF-8, sans conversion de fins de ligne, et comparaisons sur les
/// points de code (pas sur les caractères Swift, où « \r\n » n'en fait qu'un).
public struct MemoryStore: Sendable {
    public static let root = "/memories"
    public static let maxFile = 20_000
    public static let maxFiles = 100

    public let base: URL

    public init(base: URL) {
        self.base = base
    }

    struct Failed: Error {}

    private var fm: FileManager { .default }

    /// (texte du tool_result, is_error).
    public func run(_ cmd: [String: Any]) -> (text: String, isError: Bool) {
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        do {
            switch cmd["command"] as? String {
            case "view": return try view(cmd)
            case "create": return try create(cmd)
            case "str_replace": return try strReplace(cmd)
            case "insert": return try insert(cmd)
            case "delete": return try delete(cmd)
            case "rename": return try rename(cmd)
            default: return ("Error: unknown command \(show(cmd["command"]))", true)
            }
        } catch {
            return ("Error: the operation failed", true)
        }
    }

    /// Le sommaire /memories/README.md, joint à la consigne (`Claude.indexPart`) ; nil s'il n'existe pas.
    public func index() -> String? {
        let u = base.appendingPathComponent("README.md")
        guard !isDir(u), let d = try? Data(contentsOf: u) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    // MARK: chemins

    /// Les éléments du chemin sous /memories ([] : la racine), ou nil s'il en sort.
    func parts(_ path: Any?) -> [String]? {
        guard let path = path as? String else { return nil }
        let s = Array(path.unicodeScalars), r = Array(Self.root.unicodeScalars)
        guard s.starts(with: r), s.count == r.count || s[r.count] == "/" else { return nil }
        let parts = s[r.count...].split(separator: "/").map { String(String.UnicodeScalarView($0)) }
        if parts.contains(where: { $0.unicodeScalars.first == "." || $0.unicodeScalars.contains("\\")
            || $0.unicodeScalars.contains("%") }) { return nil }
        return parts
    }

    /// Le fichier ou dossier réel ; nil hors de /memories.
    public func url(_ path: Any?) -> URL? {
        parts(path).map { $0.reduce(base) { $0.appendingPathComponent($1) } }
    }

    private func exists(_ u: URL) -> Bool { fm.fileExists(atPath: u.path) }

    private func isDir(_ u: URL) -> Bool {
        var d: ObjCBool = false
        return fm.fileExists(atPath: u.path, isDirectory: &d) && d.boolValue
    }

    private func file(_ path: Any?) -> URL? {
        guard let u = url(path), exists(u), !isDir(u) else { return nil }
        return u
    }

    // MARK: valeurs (mêmes refus que Python)

    /// Comme str() en Python pour les messages : None si absent.
    func show(_ v: Any?) -> String {
        guard let v, !(v is NSNull) else { return "None" }
        return "\(v)"
    }

    /// Texte facultatif : "" si absent, échec si ce n'est pas du texte.
    private func string(_ cmd: [String: Any], _ key: String) throws -> String {
        guard let v = cmd[key] else { return "" }
        guard let s = v as? String else { throw Failed() }
        return s
    }

    /// Un entier JSON strict (ni booléen, ni nombre à virgule), comme `type(x) is int`.
    func int(_ v: Any?) -> Int? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), !CFNumberIsFloatType(n) else { return nil }
        return n.intValue
    }

    private func read(_ u: URL) throws -> String {
        guard let s = String(data: try Data(contentsOf: u), encoding: .utf8) else { throw Failed() }
        return s
    }

    private func write(_ text: String, _ u: URL) throws {
        try Data(text.utf8).write(to: u)
    }

    private func size(_ n: Int) -> String { String(format: "%.1fK", max(Double(n) / 1024, 0.1)) }

    private func fileCount() -> Int {
        ((try? fm.subpathsOfDirectory(atPath: base.path)) ?? []).filter { !isDir(base.appendingPathComponent($0)) }.count
    }

    private func missing(_ path: Any?) -> (String, Bool) {
        ("The path \(show(path)) does not exist. Please provide a valid path.", true)
    }

    // MARK: commandes

    private func view(_ cmd: [String: Any]) throws -> (String, Bool) {
        guard let path = cmd["path"] as? String, let u = url(path), exists(u) else { return missing(cmd["path"]) }
        if isDir(u) {
            var lines = ["\(size(4096))\t\(path)"]
            var shown = path
            while shown.unicodeScalars.last == "/" { shown.unicodeScalars.removeLast() }
            let subs = try fm.subpathsOfDirectory(atPath: u.path)
                .sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
            for rel in subs {
                let comps = rel.split(separator: "/")
                if comps.count > 2 || comps.contains(where: { $0.unicodeScalars.first == "." }) { continue }
                let child = u.appendingPathComponent(rel)
                var n = 4096
                if !isDir(child) {
                    let attributes = try fm.attributesOfItem(atPath: child.path)
                    n = (attributes[.size] as? NSNumber)?.intValue ?? 0
                }
                lines.append("\(size(n))\t\(shown)/\(rel)")
            }
            return ("Here're the files and directories up to 2 levels deep in \(path), excluding hidden items and "
                + "node_modules:\n" + lines.joined(separator: "\n"), false)
        }
        let text = try read(u)
        var lines = Self.lines(text)
        if text.unicodeScalars.last == "\n" { lines.removeLast() }
        var start = 1, end = lines.count
        if let vr = cmd["view_range"], !(vr is NSNull) {
            guard let a = vr as? [Any], a.count == 2, let s = int(a[0]), let e = int(a[1]) else {
                return ("Error: Invalid `view_range` parameter", true)
            }
            start = s
            end = e == -1 ? lines.count : min(e, lines.count)
        }
        let body = stride(from: max(start, 1), through: end, by: 1).map { i -> String in
            let n = String(i)
            return String(repeating: " ", count: max(0, 6 - n.count)) + n + "\t" + lines[i - 1]
        }.joined(separator: "\n")
        return ("Here's the content of \(path) with line numbers:\n\(body)", false)
    }

    private func create(_ cmd: [String: Any]) throws -> (String, Bool) {
        let path = cmd["path"]
        guard let p = parts(path), !p.isEmpty, let u = url(path) else { return missing(path) }
        let text = try string(cmd, "file_text")
        if text.utf8.count > Self.maxFile { return ("Error: File \(show(path)) is larger than \(Self.maxFile) bytes", true) }
        if !exists(u) && fileCount() >= Self.maxFiles { return ("Error: memory is full (\(Self.maxFiles) files)", true) }
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(text, u)
        return ("File created successfully at: \(show(path))", false)
    }

    private func strReplace(_ cmd: [String: Any]) throws -> (String, Bool) {
        let path = cmd["path"]
        guard let u = file(path) else { return ("Error: The path \(show(path)) does not exist. Please provide a valid path.", true) }
        let old = try string(cmd, "old_str"), new = try string(cmd, "new_str")
        let text = try read(u)
        let hay = Array(text.unicodeScalars), needle = Array(old.unicodeScalars)
        let found = Self.find(needle, in: hay)
        if found.isEmpty {
            return ("No replacement was performed, old_str `\(old)` did not appear verbatim in \(show(path)).", true)
        }
        if found.count > 1 {
            let at = Self.lines(text).enumerated().filter { !Self.find(needle, in: Array($0.element.unicodeScalars)).isEmpty }
                .map { String($0.offset + 1) }
            return ("No replacement was performed. Multiple occurrences of old_str `\(old)` in lines: "
                + "\(at.joined(separator: ", ")). Please ensure it is unique", true)
        }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: hay[..<found[0]])
        out.append(contentsOf: new.unicodeScalars)
        out.append(contentsOf: hay[(found[0] + needle.count)...])
        let result = String(out)
        if result.utf8.count > Self.maxFile { return ("Error: File \(show(path)) is larger than \(Self.maxFile) bytes", true) }
        try write(result, u)
        return ("The memory file has been edited.", false)
    }

    private func insert(_ cmd: [String: Any]) throws -> (String, Bool) {
        let path = cmd["path"]
        guard let u = file(path) else { return ("Error: The path \(show(path)) does not exist", true) }
        var lines = Self.lines(try read(u))
        guard let n = int(cmd["insert_line"]), 0 <= n, n <= lines.count else {
            return ("Error: Invalid `insert_line` parameter: \(show(cmd["insert_line"])). It should be within the range "
                + "of lines of the file: [0, \(lines.count)]", true)
        }
        var add = try string(cmd, "insert_text")
        if add.unicodeScalars.last == "\n" { add.unicodeScalars.removeLast() }
        lines.insert(add, at: n)
        let text = lines.joined(separator: "\n")
        if text.utf8.count > Self.maxFile { return ("Error: File \(show(path)) is larger than \(Self.maxFile) bytes", true) }
        try write(text, u)
        return ("The file \(show(path)) has been edited.", false)
    }

    private func delete(_ cmd: [String: Any]) throws -> (String, Bool) {
        let path = cmd["path"]
        if parts(path)?.isEmpty == true { return ("Error: Cannot delete the \(Self.root) directory itself", true) }
        guard let u = url(path), exists(u) else { return ("Error: The path \(show(path)) does not exist", true) }
        try fm.removeItem(at: u)
        return ("Successfully deleted \(show(path))", false)
    }

    private func rename(_ cmd: [String: Any]) throws -> (String, Bool) {
        let old = cmd["old_path"], new = cmd["new_path"]
        if parts(old)?.isEmpty == true { return ("Error: Cannot rename the \(Self.root) directory itself", true) }
        guard let src = url(old), exists(src) else { return ("Error: The path \(show(old)) does not exist", true) }
        guard let p = parts(new), !p.isEmpty, let dst = url(new) else { return ("Error: The path \(show(new)) does not exist", true) }
        if exists(dst) { return ("Error: The destination \(show(new)) already exists", true) }
        try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: src, to: dst)
        return ("Successfully renamed \(show(old)) to \(show(new))", false)
    }

    // MARK: texte en points de code

    /// Comme `text.split("\n")` en Python.
    static func lines(_ text: String) -> [String] {
        Array(text.unicodeScalars).split(separator: "\n", omittingEmptySubsequences: false)
            .map { String(String.UnicodeScalarView($0)) }
    }

    /// Débuts des occurrences sans chevauchement, comme `str.count` en Python ; aucune pour un motif vide.
    static func find(_ needle: [Unicode.Scalar], in hay: [Unicode.Scalar]) -> [Int] {
        guard !needle.isEmpty, needle.count <= hay.count else { return [] }
        var out: [Int] = [], i = 0
        while i <= hay.count - needle.count {
            if hay[i..<(i + needle.count)].elementsEqual(needle) {
                out.append(i)
                i += needle.count
            } else {
                i += 1
            }
        }
        return out
    }

    // MARK: pour l'appli (lecture, correction, effacement par l'utilisateur)

    /// Les fichiers de la mémoire, chemins relatifs triés (fichiers cachés exclus).
    public func files() -> [String] {
        ((try? fm.subpathsOfDirectory(atPath: base.path)) ?? [])
            .filter { p in !isDir(base.appendingPathComponent(p)) && !p.split(separator: "/").contains { $0.hasPrefix(".") } }
            .sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
    }

    public func text(of relative: String) -> String {
        url(Self.root + "/" + relative).flatMap { try? read($0) } ?? ""
    }

    /// Écrit (ou crée) un fichier ; false si le chemin ou la taille est refusé.
    public func save(_ text: String, as relative: String) -> Bool {
        !run(["command": "create", "path": Self.root + "/" + relative, "file_text": text]).isError
    }

    /// Un nom de fichier saisi dans l'appli : « Maths » -> « Maths.md » ; nil s'il est refusé (dossier, caché,
    /// caractères interdits).
    public static func fileName(_ typed: String) -> String? {
        var name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix("."), !name.contains("\\"), !name.contains("%") else {
            return nil
        }
        if !name.contains(".") { name += ".md" }
        return name
    }

    /// Taille d'un texte telle que comptée par la limite d'un fichier.
    public static func bytes(_ text: String) -> Int { text.utf8.count }

    public func remove(_ relative: String) {
        _ = run(["command": "delete", "path": Self.root + "/" + relative])
    }

    public func removeAll() {
        try? fm.removeItem(at: base)
    }
}
