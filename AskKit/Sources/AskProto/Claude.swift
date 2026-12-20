import Foundation

/// Appel à l'API Messages d'Anthropic, comme `ask_claude` de host/ask_host.py (même consigne système, même boucle de
/// l'outil memory). La clé ne sort jamais d'ici : ni journal, ni message d'erreur (seuls le code HTTP et le type
/// d'erreur sont gardés).
public enum Claude {
    public static let url = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let defaultModel = "claude-haiku-5-5"
    public static let models = ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-haiku-4-5-20251001"]
    public static let defaultMaxTokens = 1024
    public static let system =
        "Tu réponds sur le petit écran rond d'une montre (une vingtaine de caractères par ligne). "
        + "Réponds en français, de façon claire et directe, aussi longuement que la question le demande mais en moins "
        + "de 1 500 caractères. "
        + "Texte brut uniquement : pas de markdown, pas de liste, pas de titre, pas d'emoji."
    public static let memoryHint =
        " Ta mémoire (outil memory) sert à retenir ce que tu apprends sur l'utilisateur et sur ses sujets : note-le "
        + "brièvement, en français, dans peu de fichiers bien rangés. N'y écris jamais de données de santé, de mots de "
        + "passe ni de clés. Tiens à jour le sommaire /memories/README.md : une ligne courte par fichier (ce qu'il contient, "
        + "quand l'ouvrir), à modifier dès que tu crées, renommes ou supprimes un fichier."
    public static let indexMax = 3000
    static var memoryTool: [String: Any] { ["type": "memory_20250818", "name": "memory"] }

    static let days = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"] // weekday 1 = dimanche
    static let months = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre",
                         "octobre", "novembre", "décembre"]

    /// La consigne, avec la date et l'heure locales : Claude ne les connaît pas autrement (Python : `ask_host.system`).
    public static func system(now: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.weekday, .day, .month, .year, .hour, .minute], from: now)
        let minute = String(format: "%02d", c.minute!)
        return system + " Nous sommes le \(days[c.weekday! - 1]) \(c.day!) \(months[c.month! - 1]) \(c.year!), "
            + "il est \(c.hour!) h \(minute)."
    }

    public struct Failure: Error, Equatable, Sendable {
        public let reason: String
    }

    /// Ce que rend `ask` : le dernier texte écrit par Claude, et les commandes mémoire jouées (pour le journal).
    public struct Reply: Sendable, Equatable {
        public let text: String
        public let trace: [String]
    }

    /// Un échange avec l'API : corps JSON envoyé -> corps JSON d'une réponse 200 (sinon `Failure`).
    public typealias Send = @Sendable (Data) async throws -> Data

    /// Le sommaire de la mémoire, joint à la consigne : Claude sait d'avance quels fichiers ouvrir, sans aller-retour
    /// de plus. Coupé à `indexMax` caractères (Python : `ask_host.index_part`).
    public static func indexPart(_ readme: String?) -> String {
        var text = (readme ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return " Ta mémoire n'a pas encore de sommaire." }
        if text.unicodeScalars.count > indexMax {
            text = String(String.UnicodeScalarView(text.unicodeScalars.prefix(indexMax))) + "…"
        }
        return " Sommaire actuel de ta mémoire (README.md, déjà lu : ouvre directement les fichiers utiles à la "
            + "question) :\n" + text
    }

    /// Le corps de requête, sans les messages. `shortcuts` nil : pas d'outils d'action ; `[]` : outils système sans raccourci.
    static func body(model: String, maxTokens: Int, now: Date, memory: MemoryStore?,
                     shortcuts: [String]? = nil) -> [String: Any] {
        var extra = ""
        var tools: [[String: Any]] = []
        if let memory {
            extra += memoryHint + indexPart(memory.index())
            tools.append(memoryTool)
        }
        if let shortcuts {
            extra += DeviceAction.hint(shortcuts)
            tools += DeviceAction.definitions(shortcuts: shortcuts)
        }
        var b: [String: Any] = ["model": model, "max_tokens": maxTokens, "system": system(now: now) + extra]
        if !tools.isEmpty { b["tools"] = tools }
        return b
    }

    public static func request(body: Data, key: String) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 30)
        r.httpMethod = "POST"
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = body
        return r
    }

    /// Le corps d'une réponse 200, ou `Failure` avec une raison lisible sur la montre.
    public static func check(status: Int, body: Data) throws -> Data {
        guard status == 200 else {
            let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            let kind = (json?["error"] as? [String: Any])?["type"] as? String
            let base = [401: "Clé API invalide", 403: "Accès refusé", 429: "Trop de requêtes", 529: "API surchargée"][status]
                ?? "Erreur API \(status)"
            throw Failure(reason: base + (kind.map { " (\($0))" } ?? ""))
        }
        return body
    }

    /// Les blocs texte d'une réponse, joints.
    static func text(of content: [[String: Any]]) -> String {
        content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
            .joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Le texte d'une réponse (sans outil).
    public static func parse(status: Int, body: Data) throws -> String {
        let ok = try check(status: status, body: body)
        let json = (try? JSONSerialization.jsonObject(with: ok)) as? [String: Any]
        return text(of: json?["content"] as? [[String: Any]] ?? [])
    }

    /// Le vrai réseau.
    public static func http(key: String) -> Send {
        { body in
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for: request(body: body, key: key))
            } catch {
                throw Failure(reason: "Pas de réseau")
            }
            return try check(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
        }
    }

    public static func ask(_ question: String, key: String, model: String, maxTokens: Int, memory: MemoryStore? = nil,
                           shortcuts: [String]? = nil,
                           execute: (@Sendable (DeviceAction) async -> (String, Bool))? = nil,
                           onText: (@Sendable (String) async -> Void)? = nil) async throws -> Reply {
        try await converse(question, model: model, maxTokens: maxTokens, memory: memory, shortcuts: shortcuts,
                           execute: execute, onText: onText, send: http(key: key))
    }

    /// La boucle de `ask_claude` (Python). `memory` : outil memory. `shortcuts` nil : pas d'actions ; `[]` : actions
    /// sans raccourci. Quand une étape n'est plus que des écritures mémoire (aucun « view », aucune action), `onText`
    /// reçoit le texte tout de suite.
    public static func converse(_ question: String, model: String, maxTokens: Int, memory: MemoryStore?,
                                shortcuts: [String]? = nil,
                                execute: (@Sendable (DeviceAction) async -> (String, Bool))? = nil,
                                now: Date = .now, maxRounds: Int = 8, onText: (@Sendable (String) async -> Void)? = nil,
                                send: Send) async throws -> Reply {
        let base = body(model: model, maxTokens: maxTokens, now: now, memory: memory, shortcuts: shortcuts)
        let enabled = memory != nil || shortcuts != nil
        var messages: [[String: Any]] = [["role": "user", "content": question]]
        var said = "", early = false, trace: [String] = []
        for _ in 0..<maxRounds {
            var b = base
            b["messages"] = messages
            let json: [String: Any]
            do {
                let out = try await send(try JSONSerialization.data(withJSONObject: b))
                guard let j = try JSONSerialization.jsonObject(with: out) as? [String: Any] else { throw Failed() }
                json = j
            } catch let f as Failure {
                throw f
            } catch {
                throw Failure(reason: "Réponse illisible")
            }
            let content = json["content"] as? [[String: Any]] ?? []
            let t = text(of: content)
            if !t.isEmpty { said = t }
            let uses = content.filter { $0["type"] as? String == "tool_use" }
            guard enabled, json["stop_reason"] as? String == "tool_use", !uses.isEmpty else { break }
            let writes = uses.allSatisfy {
                $0["name"] as? String == "memory" && ($0["input"] as? [String: Any])?["command"] as? String != "view"
            }
            if !said.isEmpty, !early, writes {
                early = true
                await onText?(said)
            }
            var results: [[String: Any]] = []
            for u in uses {
                let cmd = u["input"] as? [String: Any] ?? [:]
                let name = u["name"] as? String ?? ""
                let out: String
                let err: Bool
                let line: String
                if name == "memory", let memory {
                    (out, err) = memory.run(cmd)
                    let target = (cmd["path"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (cmd["old_path"] as? String ?? "")
                    line = "\(memory.show(cmd["command"])) \(target)" + (err ? " (erreur)" : "")
                } else if let shortcuts {
                    (out, err) = await DeviceAction.run(name: name, input: cmd, shortcuts: shortcuts, execute: execute)
                    line = DeviceAction.trace(name: name, input: cmd, isError: err)
                } else {
                    (out, err, line) = ("Error: unknown tool", true, "unknown")
                }
                trace.append(line)
                var r: [String: Any] = ["type": "tool_result", "tool_use_id": u["id"] ?? NSNull(), "content": out]
                if err { r["is_error"] = true }
                results.append(r)
            }
            messages += [["role": "assistant", "content": content], ["role": "user", "content": results]]
        }
        return Reply(text: said, trace: trace)
    }

    struct Failed: Error {}
}
