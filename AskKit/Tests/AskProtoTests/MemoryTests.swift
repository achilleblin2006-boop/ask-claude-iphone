import Foundation
import Testing
@testable import AskProto

/// proto/memory-cases.json (fabriqué par host/make_memory_cases.py depuis host/memory.py) : les commandes jouées dans
/// l'ordre sur une mémoire vide doivent rendre exactement les mêmes textes qu'en Python.
@Test func memoryMatchesThePythonReference() throws {
    let url = Bundle.module.url(forResource: "memory-cases", withExtension: "json")!
    let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
    #expect(cases.count >= 41)
    let store = tempStore()
    for (i, c) in cases.enumerated() {
        let (out, err) = store.run(c["input"] as! [String: Any])
        #expect(out == c["out"] as! String, "commande \(i)")
        #expect(err == c["error"] as! Bool, "commande \(i)")
    }
}

@Test func memoryForTheApp() {
    let store = tempStore()
    #expect(store.files() == [])
    #expect(store.save("Prénom : Achille\n", as: "profil.md"))
    #expect(store.save("x", as: "sujets/physique.md"))
    #expect(!store.save("x", as: "../hors.md"))
    #expect(!store.save(String(repeating: "x", count: MemoryStore.maxFile + 1), as: "gros.md"))
    #expect(store.files() == ["profil.md", "sujets/physique.md"])
    #expect(store.text(of: "profil.md") == "Prénom : Achille\n")
    store.remove("sujets/physique.md")
    #expect(store.files() == ["profil.md"])
    store.removeAll()
    #expect(store.files() == [])
}

@Test func indexReadsReadme() {
    let store = tempStore()
    #expect(store.index() == nil)
    #expect(store.save("profil.md : qui je suis\n", as: "README.md"))
    #expect(store.index() == "profil.md : qui je suis\n")
}

@Test func fileNamesTypedInTheApp() {
    #expect(MemoryStore.fileName(" Maths ") == "Maths.md")
    #expect(MemoryStore.fileName("notes.txt") == "notes.txt")
    #expect(MemoryStore.fileName("") == nil)
    #expect(MemoryStore.fileName("a/b") == nil)
    #expect(MemoryStore.fileName(".cache") == nil)
    #expect(MemoryStore.fileName("100%") == nil)
    #expect(MemoryStore.bytes("é") == 2)
}
