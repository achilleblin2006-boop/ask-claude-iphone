import Foundation
import Testing
@testable import AskProto

/// proto/action-cases.json (fabriqué par host/make_action_cases.py) : parse + texte `done`, identiques à Python.
@Test func actionsMatchThePythonReference() async throws {
    let url = Bundle.module.url(forResource: "action-cases", withExtension: "json")!
    let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
    #expect(cases.count >= 16)
    for (i, c) in cases.enumerated() {
        let (out, err) = await DeviceAction.run(name: c["name"] as! String,
                                                input: c["input"] as? [String: Any] ?? [:],
                                                shortcuts: c["shortcuts"] as? [String] ?? [])
        #expect(out == c["out"] as! String, "commande \(i)")
        #expect(err == c["error"] as! Bool, "commande \(i)")
        #expect(DeviceAction.trace(name: c["name"] as! String, input: c["input"] as? [String: Any] ?? [:],
                                   isError: err) == c["trace"] as! String, "trace \(i)")
    }
}

@Test func actionHintListsShortcuts() {
    #expect(DeviceAction.hint(["Courses", "Maison"]).contains("Courses, Maison"))
    #expect(DeviceAction.hint([]).contains("Aucun raccourci"))
    #expect(DeviceAction.names(["  Courses  ", "Courses", ""]) == ["Courses"])
    #expect(DeviceAction.definitions(shortcuts: []).contains { $0["name"] as? String == "run_shortcut" } == false)
    #expect(DeviceAction.definitions(shortcuts: ["Courses"]).contains { $0["name"] as? String == "run_shortcut" })
}
