import Foundation
import Testing
@testable import AskProto

/// proto/pages.json, fabriqué par host/make_page_cases.py avec askproto.py : mêmes pages et mêmes écrans d'état.
struct PageCases: Decodable {
    struct Answer: Decodable {
        let `in`: String
        let pages: [String]
    }
    struct Status: Decodable {
        let `in`: String
        let out: String
    }
    let answers: [Answer]
    let statuses: [Status]
}

func pageCases() throws -> PageCases {
    let url = Bundle.module.url(forResource: "pages", withExtension: "json")!
    return try JSONDecoder().decode(PageCases.self, from: Data(contentsOf: url))
}

@Test func sharedPageCases() throws {
    let c = try pageCases()
    #expect(c.answers.count == 8)
    for a in c.answers {
        #expect(ScreenText.answerPages(a.in) == a.pages, "\(a.in.prefix(40))")
        for p in a.pages { #expect((1...A1.pageMax).contains(p.utf8.count)) }
    }
    for s in c.statuses {
        #expect(ScreenText.status(s.in) == s.out)
    }
}

@Test func foldTableLoads() {
    #expect(ScreenText.foldTable.count >= 10)
    #expect(ScreenText.fold("œuf 3 €") == "oeuf 3 EUR")
}

@Test func answerMessages() {
    var seq: UInt8 = 254
    let m = A1.answer(["Un.", "Deux."], seq: &seq)
    #expect(m.count == 4)
    #expect(m[0] == Data([0x61, 0x31, 0x42, 255, 2]))
    #expect(A1.decode(m[1]) == .page(seq: 0, i: 0, text: "Un."))
    #expect(A1.decode(m[2]) == .page(seq: 1, i: 1, text: "Deux."))
    #expect(A1.decode(m[3]) == .end(seq: 2, n: 2)) // 255, puis 0, 1, 2 : le numéro fait le tour
    #expect(seq == 2)
}
