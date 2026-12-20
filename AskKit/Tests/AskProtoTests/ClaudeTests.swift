import Foundation
import Testing
@testable import AskProto

@Test func requestCarriesTheKeyOnlyInItsHeader() throws {
    let body = try JSONSerialization.data(withJSONObject: Claude.body(model: "claude-haiku-5-5", maxTokens: 1024,
                                                                       now: .now, memory: nil))
    let r = Claude.request(body: body, key: "test-key")
    #expect(r.httpMethod == "POST")
    #expect(r.value(forHTTPHeaderField: "x-api-key") == "test-key")
    #expect(r.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
    let json = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
    #expect(json["model"] as? String == "claude-haiku-5-5")
    #expect(json["max_tokens"] as? Int == 1024)
    #expect((json["system"] as? String)?.hasPrefix(Claude.system + " Nous sommes le ") == true)
    #expect(json["tools"] == nil)
    #expect(!String(decoding: r.httpBody!, as: UTF8.self).contains("test-key"))
}

/// Mêmes cas que host/test_ask_host.py.
@Test func systemCarriesDateAndTime() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Paris")!
    let d1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 18, minute: 7))!
    #expect(Claude.system(now: d1, calendar: cal) == Claude.system + " Nous sommes le dimanche 20 décembre 2026, il est 18 h 07.")
    let d2 = cal.date(from: DateComponents(year: 2026, month: 6, day: 1))!
    #expect(Claude.system(now: d2, calendar: cal).hasSuffix("lundi 1 juin 2026, il est 0 h 00."))
}

@Test func parseJoinsTextBlocks() throws {
    let ok = #"{"content":[{"type":"text","text":" Bonjour. "},{"type":"tool_use"},{"type":"text","text":"Oui."}]}"#
    #expect(try Claude.parse(status: 200, body: Data(ok.utf8)) == "Bonjour. Oui.")
}

@Test func parseErrorsLikeThePythonHost() {
    let e = #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#
    #expect(throws: Claude.Failure(reason: "Clé API invalide (authentication_error)")) {
        try Claude.parse(status: 401, body: Data(e.utf8))
    }
    #expect(throws: Claude.Failure(reason: "Erreur API 500")) {
        try Claude.parse(status: 500, body: Data())
    }
}

// MARK: boucle de l'outil memory (mêmes cas que LoopTest de host/test_ask_host.py)

/// Tient lieu de l'API : rend les tours prévus (JSON) et garde les corps de requête.
actor FakeAPI {
    var turns: [String]
    var sent: [Data] = []
    var texts: [String] = []

    init(_ turns: [String]) {
        self.turns = turns
    }

    func next(_ body: Data) -> Data {
        sent.append(body)
        return Data(turns.removeFirst().utf8)
    }

    func early(_ text: String) {
        texts.append(text)
    }

    nonisolated var send: Claude.Send { { [self] in await next($0) } }
}

/// Les corps de requête reçus par FakeAPI, décodés.
func decoded(_ sent: [Data]) -> [[String: Any]] {
    sent.map { try! JSONSerialization.jsonObject(with: $0) as! [String: Any] }
}

func turn(_ stop: String, _ blocks: String...) -> String {
    #"{"stop_reason":"\#(stop)","content":[\#(blocks.joined(separator: ","))]}"#
}

func textBlock(_ t: String) -> String { #"{"type":"text","text":"\#(t)"}"# }

func toolUse(_ id: String, _ input: String) -> String { #"{"type":"tool_use","id":"\#(id)","name":"memory","input":\#(input)}"# }

func tempStore() -> MemoryStore {
    MemoryStore(base: FileManager.default.temporaryDirectory.appendingPathComponent("mem-\(UUID().uuidString)")
        .appendingPathComponent("memories"))
}

@Test func loopWithoutMemory() async throws {
    let fake = FakeAPI([turn("end_turn", textBlock("Bonjour."))])
    let r = try await Claude.converse("Salut", model: "m", maxTokens: 1024, memory: nil, send: fake.send)
    #expect(r == Claude.Reply(text: "Bonjour.", trace: []))
    let b = decoded(await fake.sent)
    #expect(b[0]["tools"] == nil)
    #expect((b[0]["system"] as! String).contains("outil memory") == false)
}

@Test func loopViewAnswerThenWrite() async throws {
    let store = tempStore()
    let fake = FakeAPI([
        turn("tool_use", textBlock("Je regarde ma mémoire."), toolUse("t1", #"{"command":"view","path":"/memories"}"#)),
        turn("tool_use", textBlock("Tu fais de la physique."),
             toolUse("t2", #"{"command":"create","path":"/memories/moi.md","file_text":"Physique\n"}"#)),
        turn("end_turn"),
    ])
    let r = try await Claude.converse("Je fais de la physique", model: "m", maxTokens: 1024, memory: store,
                                      onText: { await fake.early($0) }, send: fake.send)
    #expect(r == Claude.Reply(text: "Tu fais de la physique.", trace: ["view /memories", "create /memories/moi.md"]))
    #expect(await fake.texts == ["Tu fais de la physique."])
    #expect(store.text(of: "moi.md") == "Physique\n")
    let b = decoded(await fake.sent)
    #expect((b[0]["tools"] as! [[String: String]]) == [["type": "memory_20250818", "name": "memory"]])
    #expect((b[0]["system"] as! String).hasSuffix(Claude.memoryHint + Claude.indexPart(nil)))
    let m2 = b[2]["messages"] as! [[String: Any]]
    #expect(m2.map { $0["role"] as! String } == ["user", "assistant", "user", "assistant", "user"])
    let r1 = ((b[1]["messages"] as! [[String: Any]])[2]["content"] as! [[String: Any]])[0]
    #expect(r1["type"] as? String == "tool_result" && r1["tool_use_id"] as? String == "t1")
    #expect((r1["content"] as! String).hasPrefix("Here're the files"))
    let r2 = (m2[4]["content"] as! [[String: Any]])[0]
    #expect(r2["tool_use_id"] as? String == "t2" && r2["content"] as? String == "File created successfully at: /memories/moi.md")
    #expect(r2["is_error"] == nil)
}

@Test func loopErrorsAndLastTextWins() async throws {
    let fake = FakeAPI([
        turn("tool_use", toolUse("t1", #"{"command":"view","path":"/memories/rien.md"}"#)),
        turn("tool_use", textBlock("Je note."), toolUse("t2", #"{"command":"delete","path":"/memories"}"#)),
        turn("end_turn", textBlock("C'est noté, Achille.")),
    ])
    let r = try await Claude.converse("Retiens mon prénom", model: "m", maxTokens: 1024, memory: tempStore(),
                                      onText: { await fake.early($0) }, send: fake.send)
    #expect(r == Claude.Reply(text: "C'est noté, Achille.",
                              trace: ["view /memories/rien.md (erreur)", "delete /memories (erreur)"]))
    #expect(await fake.texts == ["Je note."])
    let b = decoded(await fake.sent)
    let r1 = ((b[1]["messages"] as! [[String: Any]])[2]["content"] as! [[String: Any]])[0]
    #expect(r1["is_error"] as? Bool == true)
}

@Test func loopRoundsAreCapped() async throws {
    let fake = FakeAPI((0..<3).map { turn("tool_use", toolUse("t\($0)", #"{"command":"view","path":"/memories"}"#)) })
    let r = try await Claude.converse("x", model: "m", maxTokens: 1024, memory: tempStore(), maxRounds: 3, send: fake.send)
    #expect(r.text == "")
    #expect(await fake.sent.count == 3)
}

@Test func loopUnreadableAnswer() async {
    let fake = FakeAPI(["pas du JSON"])
    await #expect(throws: Claude.Failure(reason: "Réponse illisible")) {
        try await Claude.converse("x", model: "m", maxTokens: 1024, memory: nil, send: fake.send)
    }
}

// MARK: sommaire joint à la consigne (mêmes cas que IndexTest de host/test_ask_host.py)

@Test func indexPartMatchesThePythonHost() {
    #expect(Claude.indexPart(nil) == " Ta mémoire n'a pas encore de sommaire.")
    #expect(Claude.indexPart(" \n ") == " Ta mémoire n'a pas encore de sommaire.")
    #expect(Claude.indexPart("\nmaths.md : cours de maths\n") ==
        " Sommaire actuel de ta mémoire (README.md, déjà lu : ouvre directement les fichiers utiles à la question) :\n"
        + "maths.md : cours de maths")
    let long = Claude.indexPart(String(repeating: "é", count: 3001))
    #expect(long.hasSuffix(":\n" + String(repeating: "é", count: 3000) + "…"))
}

@Test func loopReminderWaitsBeforeAnswer() async throws {
    let fake = FakeAPI([
        turn("tool_use", #"{"type":"tool_use","id":"t1","name":"create_reminder","input":{"title":"Appeler Paul"}}"#),
        turn("end_turn", textBlock("C'est noté.")),
    ])
    let r = try await Claude.converse("Rappelle-moi d'appeler Paul", model: "m", maxTokens: 1024, memory: nil,
                                      shortcuts: [], onText: { await fake.early($0) }, send: fake.send)
    #expect(r == Claude.Reply(text: "C'est noté.", trace: ["create_reminder Appeler Paul"]))
    #expect(await fake.texts == [])
    let b = decoded(await fake.sent)
    #expect((b[1]["messages"] as! [[String: Any]]).count >= 3)
    let result = ((b[1]["messages"] as! [[String: Any]])[2]["content"] as! [[String: Any]])[0]
    #expect(result["content"] as? String == "Rappel créé : Appeler Paul")
    let names = (b[0]["tools"] as! [[String: Any]]).compactMap { $0["name"] as? String }
    #expect(names.contains("create_reminder") && !names.contains("run_shortcut"))
    #expect((b[0]["system"] as! String).hasSuffix(DeviceAction.hint([])))
}

@Test func indexInSystem() async throws {
    let store = tempStore()
    let fake = FakeAPI([turn("end_turn", textBlock("Ok.")), turn("end_turn", textBlock("Ok."))])
    _ = try await Claude.converse("x", model: "m", maxTokens: 1024, memory: store, send: fake.send)
    let b = decoded(await fake.sent)
    #expect((b[0]["system"] as! String).hasSuffix(Claude.memoryHint + Claude.indexPart(nil)))
    #expect(store.save("profil.md : qui je suis\n", as: "README.md"))
    _ = try await Claude.converse("x", model: "m", maxTokens: 1024, memory: store, send: fake.send)
    let b2 = decoded(await fake.sent)
    #expect((b2[1]["system"] as! String).hasSuffix(":\nprofil.md : qui je suis"))
}
