import Foundation
import Testing
@testable import AskProto

@Test func requestCarriesTheKeyOnlyInItsHeader() throws {
    let r = Claude.request(question: "Pourquoi ?", key: "test-key", model: "claude-haiku-5-5", maxTokens: 300)
    #expect(r.httpMethod == "POST")
    #expect(r.value(forHTTPHeaderField: "x-api-key") == "test-key")
    let body = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
    #expect(body["model"] as? String == "claude-haiku-5-5")
    #expect(body["max_tokens"] as? Int == 300)
    #expect((body["system"] as? String)?.hasPrefix(Claude.system + " Nous sommes le ") == true)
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
