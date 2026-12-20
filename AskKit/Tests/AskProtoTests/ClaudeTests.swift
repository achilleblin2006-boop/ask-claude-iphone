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
    #expect(body["system"] as? String == Claude.system)
    #expect(!String(decoding: r.httpBody!, as: UTF8.self).contains("test-key"))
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
