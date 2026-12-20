import Foundation

/// Appel à l'API Messages d'Anthropic, comme `ask_claude` de host/ask_host.py (même consigne système). La clé ne
/// sort jamais d'ici : ni journal, ni message d'erreur (seuls le code HTTP et le type d'erreur sont gardés).
public enum Claude {
    public static let url = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let defaultModel = "claude-haiku-5-5"
    public static let models = ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-haiku-4-5-20251001"]
    public static let system =
        "Tu réponds sur le petit écran rond d'une montre (une vingtaine de caractères par ligne). "
        + "Réponds en français, en 2 à 4 phrases courtes et directes. "
        + "Texte brut uniquement : pas de markdown, pas de liste, pas de titre, pas d'emoji."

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

    public static func request(question: String, key: String, model: String, maxTokens: Int,
                               now: Date = .now) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 30)
        r.httpMethod = "POST"
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": model, "max_tokens": maxTokens, "system": system(now: now),
            "messages": [["role": "user", "content": question]],
        ]
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return r
    }

    /// Le texte de la réponse, ou `Failure` avec une raison lisible sur la montre.
    public static func parse(status: Int, body: Data) throws -> String {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        guard status == 200 else {
            let kind = (json?["error"] as? [String: Any])?["type"] as? String
            let base = [401: "Clé API invalide", 403: "Accès refusé", 429: "Trop de requêtes", 529: "API surchargée"][status]
                ?? "Erreur API \(status)"
            throw Failure(reason: base + (kind.map { " (\($0))" } ?? ""))
        }
        let blocks = json?["content"] as? [[String: Any]] ?? []
        return blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
            .joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func ask(_ question: String, key: String, model: String, maxTokens: Int) async throws -> String {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(
                for: request(question: question, key: key, model: model, maxTokens: maxTokens))
        } catch {
            throw Failure(reason: "Pas de réseau")
        }
        return try parse(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
    }
}
