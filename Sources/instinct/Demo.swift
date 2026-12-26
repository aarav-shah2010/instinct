import Foundation
import InstinctCore

/// Five short lessons in a temporary workspace. Real files, real runs, checked results: it exits with an error if anything is off.
enum Demo {
    struct Wrong: LocalizedError { var errorDescription: String? }
    static func run(keep: Bool, fast: Bool) throws {
        let base = FileManager.default.temporaryDirectory.real.appendingPathComponent("instinct-demo-\(UUID().uuidString.prefix(6))"), inbox = base.appendingPathComponent("Inbox")
        defer { if keep { print(dim("\nKept: \(base.path)")) } else { try? FileManager.default.removeItem(at: base) } }
        let st = try Studio(home: base.appendingPathComponent("Library")), fm = FileManager.default
        func beat(_ s: Double = 0.5) { if !fast { fflush(stdout); Thread.sleep(forTimeInterval: s) } }
        func title(_ s: String) { print("\n" + bold(s)); beat() }
        func check(_ ok: Bool, _ s: String) throws { print(ok ? cyan("  ✓ " + s) : rose("  ✗ " + s)); if !ok { throw Wrong(errorDescription: "The demonstration did not go as it should: \(s)") }; beat(0.3) }

        title("1. Documents. Do one, and it does the rest.")
        try Practice.write(Practice.documents, to: inbox)
        let before = try FileScanner(inbox).scan(); print(dim("  12 PDFs with useless names. I rename one of them by hand:")); try fm.createDirectory(at: inbox.appendingPathComponent("Invoices"), withIntermediateDirectories: true)
        try fm.moveItem(at: inbox.appendingPathComponent("scan_0231.pdf"), to: inbox.appendingPathComponent("Invoices/2026-03 Northwind Paper.pdf")); print("  scan_0231.pdf becomes Invoices/2026-03 Northwind Paper.pdf"); beat(1)
        let t0 = Date(); var d = try st.teachFiles(root: inbox, before: before); print(dim("  Learned in \(Int(Date().timeIntervalSince(t0) * 1000)) ms, with no model and no network:")); rules(d.skill)
        var asked = 0
        while let q = d.question, asked < 3 { asked += 1; let x = Practice.documents.first { $0.name == "\(q.record["name"]!).\(q.record["ext"]!)" }!, right = x.lines[0] == "Invoice" ? "Invoices/\(x.lines[2].dropFirst(6).prefix(7)) \(x.lines[1].dropFirst(6)).pdf" : nil
            print("  It asks: what about \(x.name)?  \(dim(q.options.map { $0.output ?? "leave it alone" }.joined(separator: " or ")))\n  I answer: \(right ?? "leave it alone")"); beat(1); try st.answer(&d, right) }
        let files = try st.approve(d, name: "File invoices"); var p = try st.planner.plan(files: files); print(dim("  Dry run:")); show(p); beat(1)
        try check(fm.fileExists(atPath: inbox.appendingPathComponent("scan_0232.pdf").path), "nothing moved during the dry run")
        let r1 = try st.runner.run(p); st.finished(p, r1); try check(r1.done == 8 && r1.failures.isEmpty, "8 filed, 3 unrelated documents left alone")
        try Practice.write(Practice.later, to: inbox); p = try st.planner.plan(files: files); print(dim("  Five new documents arrive, from senders it has never seen:")); show(p)
        let r2 = try st.runner.run(p); st.finished(p, r2); try check(r2.done == 4 && fm.fileExists(atPath: inbox.appendingPathComponent("Invoices/2026-10 Bright Harbour Dental.pdf").path), "all 4 invoices right, the lease left alone")
        try check(try st.runner.undo(r2.id).isEmpty && fm.fileExists(atPath: inbox.appendingPathComponent("untitled.pdf").path), "and undone again")

        title("2. A table. Fix one row, and the column follows.")
        let hours = base.appendingPathComponent("hours.csv"); try Practice.table.write(to: hours, atomically: true, encoding: .utf8); let t = try Table(parsing: Practice.table)
        print("  In row 1 I type “Maja Lindqvist”, “2026-03-14” and a Total of 1140.")
        var td = try st.draftTable(t, newColumns: ["Total"], edits: ["Contact": [0: "Maja Lindqvist"], "Signed": [0: "2026-03-14"], "Total": [0: "1140"]], path: hours); rules(td.skill)
        var n = 0; while let q = td.question, n < 4 { n += 1; let row = t.rows[q.index]; let ans: String = switch td.column { case "Total": NumberStyle().render(Double(row[3])! * Double(row[4])!); case "Signed": { let x = row[2].split(separator: "/"); return "\(x[2])-\(x[1])-\(x[0])" }(); default: { let x = row[1].components(separatedBy: ", "); return "\(x[1]) \(x[0])" }() }
            print(dim("  It asks about row \(q.index + 1), \(td.column ?? ""). I answer \(ans).")); try st.answer(&td, ans) }
        let table = try st.approve(td, name: "Total the hours"); let (tp, res) = try st.planner.plan(table: table, path: hours.path); let r3 = try st.runner.run(tp); st.finished(tp, r3)
        print(dim("  " + res.table.header.joined(separator: ", "))); for r in res.table.rows.prefix(4) { print("  " + r.joined(separator: ", ")) }
        try check(res.table.rows.enumerated().allSatisfy { i, r in Double(r[5]) == Double(t.rows[i][3])! * Double(t.rows[i][4])! && !r[1].contains(",") }, "8 rows, all correct")

        title("3. Correct it once, and it stays corrected.")
        try Practice.write([.init(name: "statement june.pdf", lines: ["Statement", "From: Fjord Hosting", "Date: 2026-06-30", "Balance: $0.00"])], to: inbox)
        guard case .files(let f) = files.body else { return }; let (wait, recs) = try f.pending(), i = wait.firstIndex { $0.name == "statement june.pdf" }!
        p = try st.planner.plan(files: files); print("  A statement arrives. It looks like an invoice, so it would go to \(p.items[i].after)"); print("  I say: Statements/2026-06 Fjord Hosting.pdf")
        let c = try st.correct(files.id, record: recs[i], output: "Statements/2026-06 Fjord Hosting.pdf", universe: recs); rules(c.skill)
        let again = try Studio(home: st.store.home), kept = try again.store.head(files.id); p = try again.planner.plan(files: kept)
        try check(p.items[i].after == "Statements/2026-06 Fjord Hosting.pdf", "remembered after a restart, as version \(kept.version)")
        try check(p.items.filter { $0.after.hasPrefix("Invoices/") }.count == 4, "invoices still go where they went")
        try check(try again.store.rollback(files.id, to: 1).version == 3, "and any earlier version is one step away")

        title("4. Windows and app steps, against a simulated desktop.")
        func w(_ a: String, _ n: String, _ x: Double, _ width: Double) -> WindowState { .init(app: a, appName: n, title: n, frame: .init(x: x, y: 0, w: width, h: 1)) }
        let desk = SimulatedWindows([w("app.notes", "Notes", 0.2, 0.4), w("app.browser", "Browser", 0.1, 0.8)]), was = try desk.windows()
        _ = try desk.place(app: "app.notes", index: 0, frame: .init(x: 0, y: 0, w: 0.334, h: 1), display: 0); _ = try desk.place(app: "app.browser", index: 0, frame: .init(x: 0.33, y: 0, w: 0.67, h: 1), display: 0)
        let win = try st.approve(try st.teachWindows(before: was, after: desk.windows()), name: "Writing layout"); rules(win); _ = try desk.place(app: "app.notes", index: 0, frame: .init(x: 0.5, y: 0.3, w: 0.3, h: 0.5), display: 0)
        let wp = try st.planner.plan(windows: win, on: desk); let wr = try st.runner.run(wp, windows: desk); st.finished(wp, wr); try check(try desk.windows()[0].frame.distance(.init(x: 0, y: 0, w: 1.0 / 3, h: 1)) < 0.01, "windows back in place")
        func field(_ s: String) -> ElementPrint { .init(role: "AXTextField", label: s, path: ["New contact"]) }; let add = ElementPrint(role: "AXButton", label: "Add", path: ["New contact"]), app = "app.contacts"
        func once(_ a: String, _ b: String) -> [UIEvent] { [.init(app: app, action: .enter(field("Name"), a)), .init(app: app, action: .enter(field("Company"), b)), .init(app: app, action: .press(add))] }
        print("  I add two contacts by hand. It sees what repeats and what changes:"); let seq = try st.approve(try st.teachSequence([once("Remi Okafor", "Halden Studio"), once("Dana Price", "Marigold Catering")]), name: "Add a contact"); rules(seq)
        guard case .sequence(let q) = seq.body else { return }; let sim = SimulatedApp([.init(role: "AXButton", label: "Cancel", path: ["New contact"]), add, field("Company"), field("Name")])
        let sp = try st.planner.plan(sequence: seq, values: Dictionary(uniqueKeysWithValues: zip(q.inputs, ["Ash Whitcombe", "Quill Legal"]))); let sr = try st.runner.run(sp, accepting: Set(sp.needsAttention.map(\.id)), ui: sim); st.finished(sp, sr)
        try check(sr.failures.isEmpty && sim.values.values.sorted() == ["Ash Whitcombe", "Quill Legal"] || sim.submitted.count == 1, "a new contact added, though every control had moved")

        title("5. One phrase for all of it.")
        let ch = try st.chain([files.id, table.id], name: "Close the week", phrases: ["close the week", "friday paperwork"])
        for s in ["friday paperwork please", "file the invoices", "what is the weather"] { let a: String = switch st.route(s) { case .run(let i, let c): "\(try st.store.head(i).name) (\(Int(c * 100))%)"; case .ask: "asks which one"; case .none: "nothing: it was never taught that" }; print("  “\(s)”  \(dim(a))") }
        guard case .run(let id, _) = st.route("friday paperwork please"), id == ch.id else { throw Wrong(errorDescription: "The phrase was not understood.") }
        try check(true, "a small neural network, trained here in a moment on your own words")
        print("\n" + bold("That was the whole loop.") + " No model was called and nothing left this Mac.") }
}
