import Testing
import Foundation
@testable import InstinctCore

/// A throwaway folder with its own INSTINCT home, removed afterwards.
final class Sandbox {
    let base: URL, inbox: URL, studio: Studio
    init() throws {
        base = FileManager.default.temporaryDirectory.real.appendingPathComponent("instinct-test-" + UUID().uuidString)
        inbox = base.appendingPathComponent("Inbox")
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        studio = try Studio(home: base.appendingPathComponent("home"))
    }
    deinit { try? FileManager.default.removeItem(at: base) }
    func add(_ n: String, _ t: String = "x") throws {
        let u = inbox.appendingPathComponent(n); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(t.utf8).write(to: u) }
    func move(_ a: String, _ b: String) throws {
        let u = inbox.appendingPathComponent(b); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: inbox.appendingPathComponent(a), to: u) }
    func has(_ n: String) -> Bool { FileManager.default.fileExists(atPath: inbox.appendingPathComponent(n).path) }
    var files: [String] { (try? FileScanner(inbox).scan().map(\.path)) ?? [] }
    func text(_ n: String) -> String { (try? String(contentsOf: inbox.appendingPathComponent(n), encoding: .utf8)) ?? "" }

    func invoices() throws {
        try add("scan_0231.txt", "INVOICE\nVendor: Acme Corp\nDate: 2026-03-14\nTotal: $120.00")
        try add("scan_0232.txt", "INVOICE\nVendor: Globex\nDate: 2026-04-02\nTotal: $80.10")
        try add("IMG-9.txt", "INVOICE\nVendor: Initech\nDate: 2025-12-30\nTotal: $9.99")
        try add("notes.txt", "Shopping list\nmilk, eggs")
    }
    /// One demonstration: file a single invoice.
    func teachInvoices() throws -> Studio.Draft {
        try invoices()
        let before = try FileScanner(inbox).scan()
        try move("scan_0231.txt", "Invoices/Acme Corp/2026-03 Acme Corp.txt")
        return try studio.teachFiles(root: inbox, before: before)
    }
}

@Suite struct FileSkillTests {
    @Test func oneFileTeachesTheRest() throws {
        let s = try Sandbox(), d = try s.teachInvoices(), skill = try s.studio.approve(d)
        let plan = try s.studio.planner.plan(files: skill)
        #expect(plan.items.first { $0.before == "scan_0232.txt" }?.after == "Invoices/Globex/2026-04 Globex.txt")
        #expect(s.has("scan_0232.txt"), "a dry run must not touch anything")
        let r = try s.studio.runner.run(plan)
        #expect(r.done == 2); #expect(r.outcome == .completed)
        #expect(s.has("Invoices/Initech/2025-12 Initech.txt")); #expect(s.has("notes.txt"))
    }

    @Test func undoRestoresEverything() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices()), before = s.files
        let r = try s.studio.runner.run(s.studio.planner.plan(files: skill))
        #expect(s.files != before)
        #expect(try s.studio.runner.undo(r.id).isEmpty); #expect(s.files == before)
        #expect(!s.has("Invoices/Globex"), "folders the run made are removed again")
        #expect(throws: InstinctError.self) { try s.studio.runner.undo(r.id) }
    }

    @Test func undoLeavesLaterEditsAlone() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices())
        let r = try s.studio.runner.run(s.studio.planner.plan(files: skill))
        try s.move("Invoices/Globex/2026-04 Globex.txt", "elsewhere.txt"); try s.add("Invoices/Globex/2026-04 Globex.txt", "a different file")
        let problems = try s.studio.runner.undo(r.id)
        #expect(problems.count == 1); #expect(s.has("elsewhere.txt")); #expect(s.text("Invoices/Globex/2026-04 Globex.txt") == "a different file")
    }

    @Test func neverOverwrites() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices())
        try s.add("Invoices/Globex/2026-04 Globex.txt", "precious")
        let plan = try s.studio.planner.plan(files: skill), item = plan.items.first { $0.before == "scan_0232.txt" }!
        guard case .blocked = item.status else { Issue.record("expected a block"); return }
        _ = try s.studio.runner.run(plan, accepting: Set(plan.items.map(\.id)))
        #expect(s.text("Invoices/Globex/2026-04 Globex.txt") == "precious"); #expect(s.has("scan_0232.txt"))
    }

    @Test func overwriteRaceIsCaughtByTheFileSystem() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices()), plan = try s.studio.planner.plan(files: skill)
        try s.add("Invoices/Globex/2026-04 Globex.txt", "arrived after the preview")
        let r = try s.studio.runner.run(plan)
        #expect(r.failures.count == 1); #expect(s.text("Invoices/Globex/2026-04 Globex.txt") == "arrived after the preview")
    }

    @Test func twoFilesOneNameBlocksBoth() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices())
        try s.add("dup.txt", "INVOICE\nVendor: Globex\nDate: 2026-04-20\nTotal: $1.00")
        let blocked = try s.studio.planner.plan(files: skill).items.filter { if case .blocked = $0.status { true } else { false } }
        #expect(blocked.count == 2)
    }

    @Test func documentsCannotEscapeTheFolder() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices())
        try s.add("evil.txt", "INVOICE\nVendor: ../../../../tmp/pwned\nDate: 2026-04-20\nTotal: $1.00")
        try s.add("dots.txt", "INVOICE\nVendor: ..\nDate: 2026-04-21\nTotal: $1.00")
        _ = try s.studio.runner.run(s.studio.planner.plan(files: skill))
        #expect(s.has("dots.txt"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: s.base.path).sorted() == ["Inbox", "home"])
    }

    @Test func symlinksCannotEscapeTheFolder() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices()), out = s.base.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: s.inbox.appendingPathComponent("Invoices/Globex"), withDestinationURL: out)
        let r = try s.studio.runner.run(s.studio.planner.plan(files: skill))
        #expect(r.failures.count == 1); #expect(try FileManager.default.contentsOfDirectory(atPath: out.path).isEmpty)
    }

    @Test func emergencyStop() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices())
        let r = try s.studio.runner.run(s.studio.planner.plan(files: skill), progress: { n, _ in if n == 1 { s.studio.runner.stopSwitch.stop() } })
        #expect(r.outcome == .stopped); #expect(r.done == 1)
    }

    @Test func crashMidRunIsFoundAndReversible() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices()), before = s.files
        let r = try s.studio.runner.run(s.studio.planner.plan(files: skill))
        // Cut the journal the way a power failure would: the last "done", "end", and half a line are missing.
        let j = s.studio.runner.runs.appendingPathComponent(r.id + "/journal.jsonl"), lines = try String(contentsOf: j, encoding: .utf8).split(separator: "\n")
        try (lines.dropLast(2).joined(separator: "\n") + "\n" + lines.last!.prefix(20)).write(to: j, atomically: true, encoding: .utf8)
        #expect(s.studio.runner.interrupted().map(\.id) == [r.id])
        #expect(try s.studio.runner.undo(r.id).isEmpty); #expect(s.files == before)
    }

    @Test func correctionPersistsAndForgetsNothing() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices())
        try s.add("quote.txt", "QUOTE\nVendor: Hooli\nDate: 2026-05-01\nTotal: $5")
        let (files, records) = try { guard case .files(let f) = skill.body else { throw InstinctError.cancelled }; return try f.pending() }()
        let i = files.firstIndex { $0.path == "quote.txt" }!
        let c = try s.studio.correct(skill.id, record: records[i], output: "Quotes/Hooli/2026-05 Hooli.txt", universe: records)
        #expect(c.skill.version == 2)
        let again = try Studio(home: s.base.appendingPathComponent("home"))   // as if the app were restarted
        try s.add("q2.txt", "QUOTE\nVendor: Umbrella\nDate: 2026-06-09\nTotal: $7")
        let plan = try again.planner.plan(files: again.store.head(skill.id))
        #expect(plan.items.first { $0.before == "q2.txt" }?.after == "Quotes/Umbrella/2026-06 Umbrella.txt")
        #expect(plan.items.first { $0.before == "scan_0232.txt" }?.after == "Invoices/Globex/2026-04 Globex.txt")
    }

    @Test func rollbackAddsAVersion() throws {
        let s = try Sandbox(), a = try s.studio.approve(s.teachInvoices())
        _ = try s.studio.rename(a.id, name: "New name", phrases: ["go"])
        let c = try s.studio.store.rollback(a.id, to: 1)
        #expect(c.version == 3); #expect(c.name == a.name); #expect(s.studio.store.versions(a.id).count == 3)
    }

    @Test func unapprovedSkillsDoNotRun() throws {
        let s = try Sandbox(), d = try s.teachInvoices(), plan = try s.studio.planner.plan(files: d.skill)
        #expect(throws: InstinctError.self) { try s.studio.runner.run(plan) }
    }

    @Test func exportLeavesExamplesBehind() throws {
        let s = try Sandbox(), skill = try s.studio.approve(s.teachInvoices())
        let text = String(decoding: try s.studio.store.export(skill.id, includingExamples: false), as: UTF8.self)
        for secret in ["Acme", "scan_0231", s.base.lastPathComponent, "120.00"] { #expect(!text.contains(secret), "\(secret) leaked") }
        let back = try s.studio.store.importSkill(Data(text.utf8))
        #expect(!back.approved); #expect(back.permissions == Permissions())
        let ok = try s.studio.grant(back.id, root: s.inbox)
        #expect(try s.studio.planner.plan(files: ok).ready.count == 2)
    }

    @Test func deletionsAreNotLearned() throws {
        let s = try Sandbox(); try s.invoices(); let before = try FileScanner(s.inbox).scan()
        try FileManager.default.removeItem(at: s.inbox.appendingPathComponent("notes.txt"))
        #expect(throws: InstinctError.self) { try s.studio.teachFiles(root: s.inbox, before: before) }
    }
}

@Suite struct TableSkillTests {
    let before = try! Table(parsing: "Name,Qty,Price,When\nSmith John,3,14.50,2026-03-04\nLee Ann,2,10.00,2026-05-06\nDoe Jane,5,2.20,2026-07-08\n")

    @Test func csvRoundTrips() throws {
        let raw = "\u{FEFF}a;b\r\n\"x;1\";\"say \"\"hi\"\"\"\r\n;\"two\r\nlines\"\r\n"
        let t = try Table(parsing: raw)
        #expect(t.delimiter == ";"); #expect(t.rows[0] == ["x;1", "say \"hi\""]); #expect(t.text == raw)
    }
    @Test func newColumnFromOneRow() throws {
        let after = try Table(parsing: "Name,Qty,Price,When,Total\nSmith John,3,14.50,2026-03-04,43.50\nLee Ann,2,10.00,2026-05-06,\nDoe Jane,5,2.20,2026-07-08,\n")
        let r = try TableSkill.learn(before: before, after: after).apply(before)
        #expect(r.table.rows.map(\.last) == ["43.50", "20.00", "11.00"])
    }
    @Test func editDropRenameReorder() throws {
        let after = try Table(parsing: "Client,When,Qty\n\"John Smith\",Mar 2026,3\nLee Ann,2026-05-06,2\nDoe Jane,2026-07-08,5\n")
        let t = try TableSkill.learn(before: before, after: after).apply(before).table
        #expect(t.header == ["Client", "When", "Qty"])
        #expect(t.rows == [["John Smith", "Mar 2026", "3"], ["Ann Lee", "May 2026", "2"], ["Jane Doe", "Jul 2026", "5"]])
    }
    @Test func rowRemovalAndSort() throws {
        let b = try Table(parsing: "Item,Status,Cost\na,paid,5\nb,open,9\nc,paid,7\nd,open,1\ne,paid,2\nf,open,4\n")
        let after = try Table(parsing: "Item,Status,Cost\nb,open,9\nd,open,1\ne,paid,2\nf,open,4\n")
        let t = try TableSkill.learn(before: b, after: after).apply(b).table
        #expect(t.rows.map { $0[1] } == ["open", "open", "open"])
        let sorted = try Table(parsing: "Item,Status,Cost\nb,open,9\nc,paid,7\na,paid,5\nf,open,4\ne,paid,2\nd,open,1\n")
        #expect(try TableSkill.learn(before: b, after: sorted).sort == .init(column: "Cost", descending: true))
    }
    @Test func changedLayoutIsRefused() throws {
        let after = try Table(parsing: "Name,Qty,Price,When,Total\nSmith John,3,14.50,2026-03-04,43.50\nLee Ann,2,10.00,2026-05-06,\nDoe Jane,5,2.20,2026-07-08,\n")
        let s = try TableSkill.learn(before: before, after: after)
        #expect(throws: InstinctError.self) { try s.apply(Table(parsing: "Name,Amount\nx,1\n")) }
    }
    @Test func savedInPlaceAndUndone() throws {
        let s = try Sandbox(); try s.add("sales.csv", before.text); let url = s.inbox.appendingPathComponent("sales.csv")
        var after = before; after.header.append("Total"); for i in after.rows.indices { after.rows[i].append(i == 0 ? "43.50" : "") }
        try s.add("sales.csv", after.text)
        let skill = try s.studio.approve(s.studio.teachTable(path: url, before: before))
        try s.add("sales.csv", before.text)
        let r = try s.studio.runner.run(s.studio.planner.plan(table: skill, path: url.path).0)
        #expect(s.text("sales.csv").contains("11.00"))
        _ = try s.studio.runner.undo(r.id); #expect(s.text("sales.csv") == before.text)
        let stale = try s.studio.planner.plan(table: skill, path: url.path).0
        try s.add("sales.csv", before.text + "New Row,1,1.00,2026-01-01\n")
        #expect(try s.studio.runner.run(stale).outcome == .failed); #expect(s.text("sales.csv").contains("New Row"))
    }
}

@Suite struct DesktopTests {
    static let form = [ElementPrint(role: "AXTextField", label: "First name", path: ["Contacts"], ordinal: 0), ElementPrint(role: "AXTextField", label: "Email", path: ["Contacts"], ordinal: 1),
                       ElementPrint(role: "AXPopUpButton", label: "Group", path: ["Contacts"]), ElementPrint(role: "AXButton", label: "Add", path: ["Contacts"], ordinal: 0), ElementPrint(role: "AXButton", label: "Cancel", path: ["Contacts"], ordinal: 1)]
    static let app = "com.example.contacts"
    static func demo(_ n: String, _ e: String) -> [UIEvent] {
        [.enter(form[0], n), .enter(form[1], e), .press(form[3])].map { UIEvent(app: app, action: $0) } }

    @Test func twoDemonstrationsSeparateInputsFromConstants() throws {
        let s = try SequenceSkill.learn([Self.demo("Ada", "ada@example.com"), Self.demo("Bob", "bob@example.com")])
        #expect(s.inputs == ["first name"], "the email always follows from the name, so it is worked out")
        #expect(s.text(for: s.steps[1], ["first name": "Eve"]).0 == "eve@example.com")
    }
    @Test func repeatsInOneRecordingBecomeDemonstrations() throws {
        let events = Self.demo("Ada", "x@a.com") + Self.demo("Bob", "q@b.org") + Self.demo("Cy", "z@c.net")
        #expect(SequenceSkill.repeats(in: events)?.count == 3)
    }
    @Test func runsAndSurvivesARenamedLayout() throws {
        let sb = try Sandbox(), d = try sb.studio.teachSequence([Self.demo("Ada", "x@a.com") + Self.demo("Bob", "q@b.org")]), skill = try sb.studio.approve(d)
        let app = SimulatedApp([ElementPrint(role: "AXButton", label: "Help", path: ["Contacts"])] + Self.form.reversed().map { var p = $0; p.path = ["People", "Contacts"]; return p })
        let r = try sb.studio.runner.run(sb.studio.planner.plan(sequence: skill, values: ["first name": "Eve", "email": "eve@z.io"]), ui: app)
        #expect(r.outcome == .completed); #expect(app.submitted == [["First name": "Eve", "Email": "eve@z.io"]])
    }
    @Test func refusesTwins() throws {
        let sb = try Sandbox(), skill = try sb.studio.approve(sb.studio.teachSequence([[UIEvent(app: Self.app, action: .press(ElementPrint(role: "AXButton", label: "Next", path: ["A"], ordinal: 4)))]]))
        let app = SimulatedApp([ElementPrint(role: "AXButton", label: "Next", path: ["B"], ordinal: 1), ElementPrint(role: "AXButton", label: "Next", path: ["C"], ordinal: 2)])
        #expect(try sb.studio.runner.run(sb.studio.planner.plan(sequence: skill, values: [:]), ui: app).outcome == .failed); #expect(app.log.isEmpty)
    }
    @Test func hardLimits() {
        func v(_ l: String, secure: Bool = false, enter: Bool = false) -> Policy.Verdict { let e = ElementPrint(role: "AXButton", label: l); return Policy.judge(enter ? .enter(e, "x") : .press(e), app: "a", secure: secure) }
        for l in ["Buy now", "Send", "Delete all", "Pay $5", "Allow", "Submit"] { if case .confirm = v(l) {} else { Issue.record("\(l) should need a yes") } }
        if case .forbidden = v("Password", enter: true) {} else { Issue.record("password field") }
        if case .forbidden = v("Anything", secure: true, enter: true) {} else { Issue.record("secure field") }
        if case .forbidden = Policy.judge(.key("a"), app: "com.1password.1password") {} else { Issue.record("password manager") }
        #expect(v("Add row") == .allowed); #expect(v("Bold") == .allowed)
    }
    @Test func aButtonThatTurnedDangerousIsNotPressed() throws {
        let sb = try Sandbox(), el = ElementPrint(role: "AXButton", label: "Next", identifier: "primary", path: ["A"])
        let skill = try sb.studio.approve(sb.studio.teachSequence([[UIEvent(app: Self.app, action: .press(el))]]))
        let app = SimulatedApp([ElementPrint(role: "AXButton", label: "Next: buy", identifier: "primary", path: ["A"])])
        #expect(try sb.studio.runner.run(sb.studio.planner.plan(sequence: skill, values: [:]), ui: app).outcome == .failed); #expect(app.log.isEmpty)
    }
    @Test func windowsSnapAndUndo() throws {
        func w(_ a: String, _ x: Double, _ y: Double, _ ww: Double, _ h: Double) -> WindowState { WindowState(app: a, appName: a, title: "t", frame: UnitRect(x: x, y: y, w: ww, h: h)) }
        let before = [w("Notes", 0.1, 0.1, 0.4, 0.5), w("Safari", 0.3, 0.2, 0.6, 0.6), w("Mail", 0, 0, 0.3, 0.3)]
        let after = [w("Notes", 0.003, 0, 0.334, 0.99), w("Safari", 0.335, 0.004, 0.662, 0.995), before[2]]
        let sb = try Sandbox(), skill = try sb.studio.approve(sb.studio.teachWindows(before: before, after: after)), sys = SimulatedWindows(before)
        let r = try sb.studio.runner.run(sb.studio.planner.plan(windows: skill, on: sys), windows: sys)
        #expect(r.done == 2); #expect(sys.state[0].frame.distance(UnitRect(x: 0, y: 0, w: 1.0 / 3, h: 1)) < 1e-9)
        #expect(try sb.studio.runner.undo(r.id, windows: sys).isEmpty); #expect(sys.state == before)
    }
}

@Suite struct AdaptiveTests {
    @Test func networkLearnsXor() {
        var n = TinyNet(inputs: 2, hidden: 12, outputs: 2); let x: [[Float]] = [[0, 0], [0, 1], [1, 0], [1, 1]], y = [0, 1, 1, 0]
        n.train(x, y, epochs: 800, rate: 0.03)
        for (a, b) in zip(x, y) { #expect(n.predict(a)[b] > 0.9) }
    }
    @Test func priorLearnsDayFirst() {
        var m = CostModel(); let ex = Example(Record(["col.D": "05/05/2026"]), "2026-05-05"), probe = Record(["col.D": "03/04/2026"])
        let truth = Learner(alwaysCost: 0).learn([ex, Example(probe, "2026-04-03")])
        for _ in 0..<4 { m = PersonalPrior.update(m, first: ex, truth: truth, probes: [ex.input, probe]) }
        #expect(Learner(model: m, alwaysCost: 0).learn([ex]).predict(Record(["col.D": "01/02/2026"])).output == "2026-02-01")
    }
    @Test func routingAndRejection() {
        let a = UUID(), b = UUID(); var r = Router()
        r.remember("file my invoices", a); r.remember("arrange windows for writing", b); r.train()
        if case .run(let id, _) = r.route("file the invoices please") { #expect(id == a) } else { Issue.record("should route") }
        #expect(r.route("what is the capital of peru") == .none)
        r.remember("writing windows", b, positive: false); r.train()
        if case .run(let id, _) = r.route("writing windows"), id == b { Issue.record("rejected phrase ran anyway") }
    }
    @Test func driftIsNoticed() {
        var h = Health(); for _ in 0..<30 { h.log(.init(kind: .success)) }
        #expect(h.status == .healthy)
        for _ in 0..<12 { h.log(.init(kind: .failed, pattern: "no date")) }
        #expect(h.status == .outdated || h.status == .slipping); #expect(h.recurring.first?.pattern == "no date")
    }
    @Test func chainsAreNoticed() {
        let a = UUID(), b = UUID(); var h = Habits(); let t = Date(timeIntervalSince1970: 1_790_000_000)
        for d in 0..<4 { h.log(a, t + Double(d) * 86400); h.log(b, t + Double(d) * 86400 + 60) }
        #expect(h.chains() == [[a, b]]); #expect(h.likely(at: t + 3 * 86400 + 86400).count == 2)
    }
    @Test func modelNeverSeesExamples() throws {
        let s = try Sandbox(), d = try s.teachInvoices(); var p = ProviderSettings(); p.kind = .anthropic
        let body = String(decoding: try Provider(p, key: "k").request(for: d.skill).httpBody!, as: UTF8.self)
        for x in ["Acme", "scan_0231", "120.00"] { #expect(!body.contains(x)) }
        p.endpoint = "http://example.com"; #expect(throws: InstinctError.self) { try Provider(p, key: "k").request(for: d.skill) }
    }
}
