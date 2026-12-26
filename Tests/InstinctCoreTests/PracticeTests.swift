import Foundation
import Testing
@testable import InstinctCore

/// The lesson the app opens with, end to end, on real PDF files.
@Suite struct PracticeTests {
    @Test func typingOneNameTeachesTheFolder() throws {
        let s = try Sandbox(); try Practice.write(Practice.documents, to: s.inbox)
        let scan = FileScanner(s.inbox), files = try scan.scan(), records = scan.records(files, contents: true)
        let i = files.firstIndex { $0.name == "scan_0231.pdf" }!
        #expect(records[i]["text.From"] == "Northwind Paper", "text is read from the PDF")
        var edits: [Int: String?] = [i: "Invoices/2026-03 Northwind Paper.pdf"], answered: Set<Int> = []
        var d = try s.studio.draftFiles(root: s.inbox, files: files, records: records, edits: edits)
        let right: (Int) -> String? = { i in Practice.documents.first { $0.name == files[i].name }.flatMap { $0.lines[0] == "Invoice" ? "Invoices/\($0.lines[2].dropFirst(6).prefix(7)) \($0.lines[1].dropFirst(6)).pdf" : nil } }
        while let q = d.question, answered.count < 4 {
            edits[q.index] = right(q.index); answered.insert(q.index)
            d = try s.studio.draftFiles(root: s.inbox, files: files, records: records, edits: edits, answered: answered) }
        #expect(answered.count <= 2, "asked \(answered.count) questions")
        let skill = try s.studio.approve(d), plan = try s.studio.planner.plan(files: skill)
        for x in plan.items { #expect(x.status == .leave ? right(x.id) == nil : x.after == right(x.id), "\(x.before) became \(x.after)") }
        let run = try s.studio.runner.run(plan); #expect(run.done == 9); #expect(s.has("recipe lentil soup.pdf"))
        // New arrivals it has never seen.
        try Practice.write(Practice.later, to: s.inbox)
        let r2 = try s.studio.runner.run(s.studio.planner.plan(files: skill))
        #expect(r2.done == 4); #expect(s.has("Invoices/2026-10 Bright Harbour Dental.pdf")); #expect(s.has("Lease addendum.pdf"))
        #expect(try s.studio.runner.undo(r2.id).isEmpty); #expect(try s.studio.runner.undo(run.id).isEmpty)
        #expect(Set(s.files) == Set((Practice.documents + Practice.later).map(\.name)))
    }

    @Test func typingOneCellFillsTheColumn() throws {
        let s = try Sandbox(), t = try Table(parsing: Practice.table)
        let d = try s.studio.draftTable(t, newColumns: ["Invoice total"], edits: ["Contact": [0: "Maja Lindqvist"], "Invoice total": [0: "1140"]], path: nil)
        guard case .table(let k) = d.skill.body else { return }
        let r = try k.apply(t); #expect(r.table.rows[1][1] == "Remi Okafor"); #expect(r.table.rows[3].last == "1680")
    }

    @Test func skippingIsForOneRunOnly() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices()), plan = try s.studio.planner.plan(files: skill), i = plan.items.first { $0.before == "scan_0232.txt" }!
        #expect(try s.studio.runner.run(plan.skipping([i.id])).done == plan.ready.filter { $0.operation != nil }.count - 1); #expect(s.has("scan_0232.txt"))
        #expect(try s.studio.planner.plan(files: skill).items.first { $0.before == "scan_0232.txt" }?.status == .ready)
    }

    /// Someone teaches in Numbers and saves: the file on disk already holds the first finished row.
    @Test func aTableTaughtInAnotherAppIsNotWorkedOnTwice() throws {
        let s = try Sandbox(), u = s.inbox.appendingPathComponent("t.csv"), before = try Table(parsing: "Name,Qty,Price\nBolt,4,2.50\nNut,10,0.20\nCog,3,7.00\n")
        try Data("Name,Qty,Price,Total\nBolt,4,2.50,10.00\nNut,10,0.20,\nCog,3,7.00,\n".utf8).write(to: u)
        let skill = try s.studio.approve(s.studio.teachTable(path: u, before: before)), p = try s.studio.planner.plan(table: skill, path: u.path, source: before).0
        _ = try s.studio.runner.run(p, accepting: Set(p.items.map(\.id)))
        #expect(s.text("t.csv") == "Name,Qty,Price,Total\nBolt,4,2.50,10.00\nNut,10,0.20,2.00\nCog,3,7.00,21.00\n")
    }

    /// "Everything goes to Bills, except what comes from Globex."
    @Test func aBroadRuleCanHaveExceptions() throws {
        func r(_ n: String, _ from: String, _ d: String) -> Record { Record(["name": n, "ext": "txt", "text.From": from, "text.Date": d]) }
        let all = [r("a", "Acme", "2026-01-05"), r("b", "Globex", "2026-02-09"), r("c", "Initech", "2025-11-30"), r("d", "Globex", "2026-04-01"), r("e", "Umbra", "2026-05-01")]
        let two = [Example(all[0], "Bills/2026-01 Acme.txt"), Example(all[2], "Bills/2025-11 Initech.txt")]
        let moved = Learner().learn(two + [Example(all[1], "Partners/2026-02 Globex.txt"), Example(all[3], "Partners/2026-04 Globex.txt")], universe: all)
        #expect(moved.unexplained.isEmpty); #expect(moved.predict(all[4]).output == "Bills/2026-05 Umbra.txt")
        #expect(moved.predict(r("z", "Globex", "2026-07-01")).output == "Partners/2026-07 Globex.txt")
        let left = Learner().learn(two + [Example(all[1], nil), Example(all[3], nil)], universe: all)
        #expect(left.unexplained.isEmpty); #expect(left.predict(all[4]).output == "Bills/2026-05 Umbra.txt"); #expect(left.predict(r("z", "Globex", "2026-07-01")).output == nil)
    }

    @Test func runningATableSkillAgainOnlyFillsGaps() throws {
        let s = try Sandbox(), t = try Table(parsing: "Name,Qty,Price\nBolt,4,2.50\nNut,10,0.20\n")
        guard case .table(let k) = try s.studio.draftTable(t, newColumns: ["Total"], edits: ["Total": [0: "10.00"]], path: nil).skill.body else { return }
        let once = try k.apply(t).table; #expect(try k.apply(once).table == once)
        let mine = try Table(parsing: "Name,Qty,Price,Total\nBolt,4,2.50,9.99\nNut,10,0.20,\n"), r = try k.apply(mine)
        #expect(r.table.rows.map(\.last) == ["9.99", "2.00"], "a value someone wrote is kept"); #expect(r.problems.count == 1)
    }

    @Test func buttonsWithConsequencesAlwaysAsk() {
        func ask(_ l: String) -> Bool { if case .confirm = Policy.judge(.press(ElementPrint(role: "AXButton", label: l)), app: "com.example.app") { true } else { false } }
        for l in ["Send", "Pay now", "Delete", "Accept", "I agree", "Sign", "Senden", "Löschen", "Envoyer", "Supprimer", "Enviar", "Elimina", "Betalen"] { #expect(ask(l), "\(l) must ask") }
        for l in ["Save draft", "Next", "Design", "Search"] { #expect(!ask(l), "\(l) is harmless") }
    }
}
