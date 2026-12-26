import Testing
import Foundation
@testable import InstinctCore

func rec(_ d: [String: String]) -> Record { Record(d) }

@Suite struct SynthesisTests {
    let learner = Learner(alwaysCost: 0)

    @Test func everyKeptProgramReproducesItsExample() {
        let r = rec(["name": "scan_0231", "ext": "pdf", "text.Vendor": "Acme Corp", "text.Date": "2026-03-14"])
        let out = "Invoices/Acme Corp/2026-03 Acme Corp.pdf"
        let programs = VersionSpace(r, out).best(200, CostModel())
        #expect(programs.count == 200)
        for (p, _) in programs { #expect(p.evaluate(r) == out) }
    }

    @Test func oneDemonstrationGeneralisesToUnseenInput() {
        let set = learner.learn([Example(rec(["name": "scan_0231", "ext": "pdf", "text.Vendor": "Acme Corp", "text.Date": "2026-03-14"]),
                                         "Invoices/Acme Corp/2026-03 Acme Corp.pdf")])
        let p = set.predict(rec(["name": "IMG 77", "ext": "pdf", "text.Vendor": "Globex", "text.Date": "2025-11-02"]))
        #expect(p.output == "Invoices/Globex/2025-11 Globex.pdf")
    }

    @Test func intersectionOnlyShrinks() {
        let a = rec(["name": "John Smith"]), b = rec(["name": "Ada Lovelace"])
        let s1 = VersionSpace(a, "Smith, J"), s2 = s1.intersecting(VersionSpace(b, "Lovelace, A"), example: b, output: "Lovelace, A")
        #expect(s2.log10Size < s1.log10Size)
        for (p, _) in s2.best(50, CostModel()) { #expect(p.evaluate(a) == "Smith, J"); #expect(p.evaluate(b) == "Lovelace, A") }
    }

    @Test func ambiguousDatesAreDoubtedUntilAnswered() {
        let first = Example(rec(["col.When": "04/04/2026"]), "2026-04-04")
        let set = learner.learn([first])
        let tricky = rec(["col.When": "03/05/2026"])
        #expect(set.predict(tricky).confidence < 0.9)
        #expect(Learner.question(set, [tricky]) != nil)
        let fixed = learner.learn([first, Example(tricky, "2026-05-03", source: .answer)])
        let p = fixed.predict(rec(["col.When": "01/02/2027"]))
        #expect(p.output == "2027-02-01"); #expect(p.confidence > 0.95)
    }

    @Test func arithmetic() {
        let set = learner.learn([Example(rec(["col.Qty": "3", "col.Price": "$14.50"]), "$43.50")])
        #expect(set.predict(rec(["col.Qty": "7", "col.Price": "$9.99"])).output == "$69.93")
    }

    @Test func branchesByKind() {
        let l = Learner()
        let set = l.learn([Example(rec(["name": "a report", "ext": "pdf"]), "Documents/a report.pdf"),
                           Example(rec(["name": "beach", "ext": "png"]), "Pictures/beach.png")])
        #expect(set.unexplained.isEmpty)
        #expect(set.predict(rec(["name": "zebra", "ext": "png"])).output == "Pictures/zebra.png")
        #expect(set.predict(rec(["name": "tax", "ext": "pdf"])).output == "Documents/tax.pdf")
        #expect(set.predict(rec(["name": "song", "ext": "mp3"])).output == nil)
    }

    @Test func negativesAreRespected() {
        let l = Learner()
        let keep = rec(["name": "invoice acme", "ext": "pdf"]), leave = rec(["name": "resume final", "ext": "pdf"])
        let set = l.learn([Example(keep, "Invoices/invoice acme.pdf"), Example(leave, nil, source: .correction)],
                          universe: ["invoice acme", "invoice initech", "resume final", "invoice hooli", "lease"].map { rec(["name": $0, "ext": "pdf"]) })
        #expect(set.predict(leave).output == nil)
        #expect(set.predict(rec(["name": "invoice globex", "ext": "pdf"])).output == "Invoices/invoice globex.pdf")
    }

    @Test func thresholdsAreRound() {
        #expect(Condition.round(between: 87, 120) == 100)
        #expect(Condition.round(between: 990, 1200) == 1000)
    }

    @Test func clearingIsLearnable() {
        let set = learner.learn([Example(rec(["col.A": "x"]), "")])
        #expect(set.unexplained.isEmpty)
    }
}
