import Foundation

/// Outils pour agir sur l'iPhone (raccourcis, rappels, calendrier, Plans, appel, SMS), comme host/actions.py.
/// Cas communs : proto/action-cases.json. L'exécution réelle (EventKit, openURL) est dans l'appli, pas ici.
public enum DeviceAction: Equatable, Sendable {
    public static let shortcutMax = 20
    public static let nameMax = 80
    public static let titleMax = 200
    public static let preamble =
        " Tu peux agir sur l'iPhone seulement si l'utilisateur le demande clairement "
        + "(rappel, rendez-vous, itinéraire, appel, message, raccourci). "
        + "Pour une simple question, réponds sans outil. "
        + "N'invente pas de numéro : s'il manque, demande-le. "
        + "N'utilise run_shortcut qu'avec un nom de la liste."

    case shortcut(name: String, input: String)
    case reminder(title: String, due: String)
    case event(title: String, start: String, end: String)
    case maps(query: String)
    case call(number: String)
    case message(to: String, body: String)

    public static func names(_ shortcuts: [String]) -> [String] {
        var out: [String] = []
        for raw in shortcuts {
            let n = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let clipped = String(n.prefix(nameMax))
            if !clipped.isEmpty, !out.contains(clipped) { out.append(clipped) }
            if out.count >= shortcutMax { break }
        }
        return out
    }

    public static func hint(_ shortcuts: [String]) -> String {
        let n = names(shortcuts)
        return preamble + (n.isEmpty ? " Aucun raccourci n'est configuré." : " Raccourcis disponibles : \(n.joined(separator: ", ")).")
    }

    public static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map(String.init)
    }

    /// (texte du tool_result, is_error) après parse ; `execute` fait le vrai travail (iPhone) ou rend `done`.
    public static func run(name: String, input: [String: Any], shortcuts: [String],
                           execute: ((DeviceAction) async -> (String, Bool))? = nil) async -> (text: String, isError: Bool) {
        let (action, err) = parse(name: name, input: input, shortcuts: shortcuts)
        if let err { return (err, true) }
        if let execute { return await execute(action!) }
        return (action!.done, false)
    }

    public static func trace(name: String, input: [String: Any], isError: Bool) -> String {
        let detail = (input["name"] as? String) ?? (input["title"] as? String) ?? (input["query"] as? String)
            ?? (input["number"] as? String) ?? ""
        return "\(name) \(detail)".trimmingCharacters(in: .whitespaces) + (isError ? " (erreur)" : "")
    }

    public var done: String {
        switch self {
        case let .shortcut(name, _): return "Raccourci « \(name) » lancé."
        case let .reminder(title, _): return "Rappel créé : \(title)"
        case let .event(title, _, _): return "Événement créé : \(title)"
        case let .maps(query): return "Plans ouvert : \(query)"
        case let .call(number): return "Appel : \(number)"
        case .message: return "Message préparé."
        }
    }

    public static func parse(name: String, input: [String: Any], shortcuts: [String]) -> (DeviceAction?, String?) {
        switch name {
        case "run_shortcut":
            guard let n = str(input, "name"), !n.isEmpty else { return (nil, "Error: missing shortcut name") }
            guard let match = names(shortcuts).first(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) else {
                return (nil, "Error: unknown shortcut \(n)")
            }
            return (.shortcut(name: match, input: str(input, "input") ?? ""), nil)
        case "create_reminder":
            let (t, err) = title(input)
            return err == nil ? (.reminder(title: t!, due: str(input, "due") ?? ""), nil) : (nil, err)
        case "create_event":
            let (t, err) = title(input)
            if let err { return (nil, err) }
            guard let start = str(input, "start"), !start.isEmpty else { return (nil, "Error: missing event start") }
            return (.event(title: t!, start: start, end: str(input, "end") ?? ""), nil)
        case "open_maps":
            guard let q = str(input, "query"), !q.isEmpty else { return (nil, "Error: missing query") }
            return (.maps(query: String(q.prefix(titleMax))), nil)
        case "place_call":
            guard let n = str(input, "number"), n.filter(\.isNumber).count >= 3 else { return (nil, "Error: invalid number") }
            return (.call(number: n), nil)
        case "draft_message":
            let to = str(input, "number") ?? ""
            if !to.isEmpty, to.filter(\.isNumber).count < 3 { return (nil, "Error: invalid number") }
            return (.message(to: to, body: String((str(input, "body") ?? "").prefix(1000))), nil)
        default:
            return (nil, "Error: unknown tool \(name)")
        }
    }

    public static func definitions(shortcuts: [String]) -> [[String: Any]] {
        var out: [[String: Any]] = [
            tool("create_reminder", "Crée un rappel dans l'app Rappels de l'iPhone.",
                 ["title": ["type": "string"], "due": ["type": "string",
                  "description": "Date et heure locales ISO, ex. 2026-12-20T18:00 ; vide si aucun horaire."]],
                 ["title"]),
            tool("create_event", "Ajoute un rendez-vous au calendrier de l'iPhone (sans le lire).",
                 ["title": ["type": "string"],
                  "start": ["type": "string", "description": "Début local ISO, ex. 2026-12-21T09:00"],
                  "end": ["type": "string"]],
                 ["title", "start"]),
            tool("open_maps", "Ouvre Plans sur une recherche ou une adresse.",
                 ["query": ["type": "string"]], ["query"]),
            tool("place_call", "Lance un appel vers ce numéro. Ne pas inventer le numéro.",
                 ["number": ["type": "string"]], ["number"]),
            tool("draft_message", "Ouvre Messages avec un brouillon. L'utilisateur envoie lui-même.",
                 ["number": ["type": "string"], "body": ["type": "string"]], []),
        ]
        if !names(shortcuts).isEmpty {
            out.insert(tool("run_shortcut", "Lance un raccourci iOS dont le nom est dans la liste fournie.",
                            ["name": ["type": "string"], "input": ["type": "string"]], ["name"]), at: 0)
        }
        return out
    }

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any],
                             _ required: [String]) -> [String: Any] {
        ["name": name, "description": description,
         "input_schema": ["type": "object", "additionalProperties": false, "properties": properties, "required": required]]
    }

    private static func str(_ input: [String: Any], _ key: String) -> String? {
        guard input[key] != nil, !(input[key] is NSNull) else { return "" }
        return (input[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func title(_ input: [String: Any]) -> (String?, String?) {
        guard let t = str(input, "title"), !t.isEmpty else { return (nil, "Error: missing title") }
        return (String(t.prefix(titleMax)), nil)
    }
}
