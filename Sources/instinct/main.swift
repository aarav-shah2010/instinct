import Foundation
import InstinctCore
import InstinctMac

// The same engine as the app, for a terminal. Exit codes: 0 done, 1 problem, 2 wrong usage.

let color = isatty(1) == 1 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
func paint(_ s: String, _ c: String) -> String { color ? "\u{1B}[\(c)m\(s)\u{1B}[0m" : s }
func dim(_ s: String) -> String { paint(s, "2") }; func bold(_ s: String) -> String { paint(s, "1") }; func amber(_ s: String) -> String { paint(s, "33") }; func rose(_ s: String) -> String { paint(s, "31") }; func cyan(_ s: String) -> String { paint(s, "36") }
func fail(_ s: String, _ code: Int32 = 1) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(code) }
func pad(_ s: String, _ n: Int) -> String { s.count >= n ? String(s.prefix(n - 1)) + "…" : s + String(repeating: " ", count: n - s.count) }
func ask(_ s: String) -> String { print(s, terminator: " "); return readLine()?.trimmingCharacters(in: .whitespaces) ?? "" }
func yes(_ s: String) -> Bool { ["y", "yes"].contains(ask(s + " [y/N]").lowercased()) }

let usage = """
instinct — teach your computer by doing it once

  instinct demo                      watch it learn, in a practice folder (about ten seconds)
  instinct teach <folder|table.csv>  watch what you change there, then learn from it
      --by 'old name=new name'       say the example instead of doing it (repeatable)
      --why 'by month, then client'  explain in words
      --name 'File invoices'         name the skill
  instinct list                      your skills
  instinct show <skill>              its rule, permissions and versions
  instinct plan <skill> [table.csv]  what it would do, without doing it
  instinct run  <skill> [table.csv]  do it (asks first; --yes, --include-unsure, --skip file)
  instinct fix  <skill> 'file=right answer'   correct one result, for good ('file=' leaves it alone)
  instinct say  <words>              find a skill by what you call it
  instinct chain <name> <skill> <skill> …     one command for several skills
  instinct log                       everything that has run
  instinct undo [run]                take back the last run, or the one named
  instinct history <skill>           versions;  instinct rollback <skill> <version>
  instinct export <skill> [--examples] > file   and   instinct import <file>
  instinct remove <skill>            move it to the archive

Skills and history live in \(SkillStore.defaultHome.path). Set INSTINCT_HOME to use another place.
"""

var args = Array(CommandLine.arguments.dropFirst())
func flag(_ f: String) -> Bool { if let i = args.firstIndex(of: f) { args.remove(at: i); return true }; return false }
func option(_ f: String) -> [String] { var out: [String] = []; while let i = args.firstIndex(of: f) { guard i + 1 < args.count else { fail("\(f) needs a value.", 2) }; out.append(args[i + 1]); args.removeSubrange(i...(i + 1)) }; return out }

func find(_ s: Studio, _ q: String) throws -> Skill {
    let all = s.store.all(), l = q.lowercased()
    if let x = all.first(where: { $0.name.lowercased() == l || $0.phrases.contains { $0.lowercased() == l } }) { return x }
    let m = all.filter { $0.name.lowercased().contains(l) || $0.id.uuidString.lowercased().hasPrefix(l) }
    if m.count == 1 { return m[0] }
    throw InstinctError.notFound(m.isEmpty ? "No skill called “\(q)”. Try `instinct list`." : "“\(q)” could be \(m.map { "“\($0.name)”" }.joined(separator: " or ")).") }

func show(_ p: Plan, limit: Int = 40) {
    for i in p.items.filter({ $0.status != .leave }).prefix(limit) {
        let mark = switch i.status { case .ready: " "; case .unsure, .confirm: amber("?"); case .blocked: rose("×"); case .leave: " " }
        let why = switch i.status { case .unsure(let w), .confirm(let w): amber("  \(Int(i.confidence * 100))% \(w)"); case .blocked(let w): rose("  " + w); default: "" }
        print(" \(mark) \(dim(pad(i.before, 38))) \(i.after)\(why)") }
    let n = p.items.filter { $0.status != .leave }.count; if n > limit { print(dim("   and \(n - limit) more")) }
    let l = p.items.count - n; if l > 0 { print(dim("   \(l) left alone")) }
    for x in p.notes { print(dim("   " + x)) } }
func rules(_ s: Skill) { for l in Explain.skill(s) { print("  " + l) } }

func converse(_ st: Studio, _ d: inout Studio.Draft, interactive: Bool) throws {
    while interactive, let q = d.question {
        print("\n" + bold("What about \(q.record["name"].map { "\($0).\(q.record["ext"] ?? "")" } ?? "row \(q.index + 1)")?"))
        for (i, o) in q.options.enumerated() { print("  \(i + 1)  \(o.output ?? "leave it alone")") }
        let a = ask("Number, the right answer, or Return to stop asking:")
        if a.isEmpty { return }
        if let n = Int(a), q.options.indices.contains(n - 1) { try st.answer(&d, q.options[n - 1].output) } else { try st.answer(&d, a) }
        print(); rules(d.skill) } }

func execute(_ st: Studio, _ p: Plan, yes sure: Bool, unsure: Bool) throws {
    let extra = unsure ? Set(p.needsAttention.map(\.id)) : [], n = p.items.filter { $0.operation != nil && ($0.status == .ready || extra.contains($0.id)) }.count
    guard n > 0 else { print("Nothing to do."); return }
    if !sure { guard isatty(0) == 1 else { fail("Add --yes to run without being asked.") }; guard yes("Do it?") else { print("Nothing was changed."); return } }
    signal(SIGINT, SIG_IGN); let src = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global()); src.setEventHandler { st.runner.stopSwitch.stop() }; src.resume()
    let r = try st.runner.run(p, accepting: extra, windows: MacWindows(only: p.skill.permissions.apps), ui: MacDriver()); st.finished(p, r)
    print("\(r.outcome == .stopped ? "Stopped after" : "Done:") \(r.done) in \(String(format: "%.0f ms", r.seconds * 1000)). \(dim("instinct undo \(r.id)"))")
    for f in r.failures { print(rose("  " + f)) }; if !r.failures.isEmpty { exit(1) } }

func target(_ st: Studio, _ s: Skill) throws -> Plan {
    if case .table = s.body, args.count > 2 { let u = URL(fileURLWithPath: args[2]); var k = s
        if !k.permissions.allows(path: u.real.path) { guard yes("Let “\(s.name)” work in \(u.real.deletingLastPathComponent().path)?") else { fail("Not allowed.") }; k = try st.grantTable(s.id, folder: u.deletingLastPathComponent()) }
        try st.store.save(["path": u.real.path], "last-\(s.id.uuidString)"); return try st.plan(k, windows: MacWindows(only: k.permissions.apps)) }
    return try st.plan(s, windows: MacWindows(only: s.permissions.apps)) }

guard let command = args.first else { print(usage); exit(0) }
do {
    if ["help", "--help", "-h"].contains(command) { print(usage); exit(0) }
    if command == "check-access" { try LiveCheck.run(app: args.count > 1 ? args[1] : ""); exit(0) }
    if command == "check-app" { try LiveCheck.instinct(app: args.count > 1 ? args[1] : "dist/Instinct.app"); exit(0) }
    if command == "demo" { try Demo.run(keep: flag("--keep"), fast: flag("--fast")); exit(0) }
    let st = try Studio()
    func need(_ n: Int) { if args.count <= n { fail("Something is missing.\n\n" + usage, 2) } }
    switch command {
    case "teach":
        let by = option("--by"), why = option("--why").joined(separator: ", "), name = option("--name").first; need(1)
        let u = URL(fileURLWithPath: args[1]); var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) else { throw InstinctError.notFound("There is nothing at \(u.path).") }
        let here = isatty(0) == 1; var d: Studio.Draft, source: Table?
        if dir.boolValue {
            let scan = FileScanner(u), before = try scan.scan()
            if by.isEmpty { _ = ask("Rename or move one file in \(u.lastPathComponent) the way you like it, then press Return."); d = try st.teachFiles(root: u, before: before, narration: why) }
            else { let r = scan.records(before, contents: true); var e: [Int: String?] = [:]
                for b in by { let p = b.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init); guard p.count == 2, let i = before.firstIndex(where: { $0.path == p[0] }) else { throw InstinctError.notFound("No file called “\(p[0])” in \(u.lastPathComponent).") }; e[i] = .some(p[1].isEmpty ? nil : p[1]) }
                d = try st.draftFiles(root: u, files: before, records: r, edits: e, narration: why) }
        } else {
            guard let t = try? String(contentsOf: u, encoding: .utf8) else { throw InstinctError.unreadable("\(u.lastPathComponent) is not a text table.") }
            let b = try Table(parsing: t); source = b; _ = ask("Change \(u.lastPathComponent) in any app, save it, then press Return."); d = try st.teachTable(path: u, before: b, narration: why) }
        print("\n" + bold("Here is what I think you do:")); rules(d.skill); for n in d.notes { print(dim("  " + n)) }
        try converse(st, &d, interactive: here)
        let s = try st.approve(d, name: name ?? (here ? { let a = ask("\nName it [\(d.skill.name)]:"); return a.isEmpty ? nil : a }() : nil))
        if source != nil { try st.store.save(["path": u.real.path], "last-\(s.id.uuidString)") }
        print("Saved “\(s.name)”.\n"); let p = source != nil ? try st.planner.plan(table: s, path: u.path, source: source).0 : try st.plan(s); show(p)
        if here { try execute(st, p, yes: false, unsure: false) } else { print(dim("Nothing has changed yet. Run it with: instinct run \"\(s.name)\"")) }
    case "list": let all = st.store.all(); if all.isEmpty { print("No skills yet. Start with: instinct teach <folder>") }
        for s in all { let h = st.health(s.id).status; print("\(bold(pad(s.name, 34))) \(dim(pad(s.body.kind, 8))) \(dim("v\(s.version)"))\(s.approved ? "" : amber("  waiting for approval"))\(h == .outdated || h == .slipping ? rose("  \(h.rawValue)") : "")") }
    case "show": need(1); let s = try find(st, args[1]); print(bold(s.name)); rules(s); print(dim("  May touch: \((s.permissions.folders + s.permissions.apps).joined(separator: ", "))")); print(dim("  \(s.exampleCount) examples, version \(s.version), \(Int(s.certainty * 100))% certain of this reading"))
    case "plan", "preview": need(1); let s = try find(st, args[1])
        if case .chain(let c) = s.body { for i in c { let k = try st.store.head(i); print(bold(k.name)); show(try st.plan(k, windows: MacWindows(only: k.permissions.apps))) } } else { show(try target(st, s)) }
    case "run": let skip = option("--skip"), sure = flag("--yes"), un = flag("--include-unsure"); need(1); let s = try find(st, args[1])
        if case .chain(let c) = s.body { for i in c { let k = try st.store.head(i); print(bold(k.name)); let p = try st.plan(k, windows: MacWindows(only: k.permissions.apps)); show(p); try execute(st, p, yes: sure, unsure: un) }; st.logUse(s.id) } else { var p = try target(st, s); p = p.skipping(Set(p.items.filter { skip.contains($0.before) }.map(\.id))); show(p); try execute(st, p, yes: sure, unsure: un) }
    case "fix": need(2); let s = try find(st, args[1]), p = args[2].split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard case .files(let f) = s.body, p.count == 2 else { fail("Use: instinct fix <file skill> 'file=right answer'", 2) }; let (files, recs) = try f.pending()
        guard let i = files.firstIndex(where: { $0.path == p[0] }) else { throw InstinctError.notFound("No file called “\(p[0])” is waiting.") }
        let c = try st.correct(s.id, record: recs[i], output: p[1].isEmpty ? nil : p[1], universe: recs); print("Learned. Version \(c.skill.version):"); rules(c.skill); for a in c.alsoChanges { print(dim("  also changes \(a.before ?? "left alone") to \(a.after ?? "left alone")")) }
    case "say": need(1); switch st.route(args.dropFirst().joined(separator: " ")) { case .run(let i, let p): print("\(try st.store.head(i).name)  \(dim("\(Int(p * 100))%"))"); case .ask(let o): print("Did you mean:"); for i in o { print("  " + (try st.store.head(i).name)) }; case .none: print("I have not been taught that."); exit(1) }
    case "chain": need(3); let s = try st.chain(try args.dropFirst(2).map { try find(st, $0).id }, name: args[1], phrases: [args[1]]); print("Saved “\(s.name)”.")
    case "log": for r in st.runner.history().prefix(30) { print("\(dim(r.id))  \(pad(r.name, 32)) \(r.done) done\(r.failures.isEmpty ? "" : rose(", \(r.failures.count) failed"))\(r.outcome == .completed ? "" : amber("  \(r.outcome.rawValue)"))\(r.undone ? dim("  undone") : "")") }
    case "undo": guard let id = args.count > 1 ? args[1] : st.runner.history().first(where: { !$0.undone && $0.canUndo })?.id else { fail("There is nothing to undo.") }; let p = try st.runner.undo(id, windows: MacWindows()); print(p.isEmpty ? "Everything is back where it was." : p.joined(separator: "\n"))
    case "history": need(1); let s = try find(st, args[1]); for v in st.store.versions(s.id).reversed() { print("\(v.version == s.version ? "*" : " ") \(v.version)  \(dim(v.created.formatted(date: .abbreviated, time: .shortened)))  \(v.note)") }
    case "rollback": need(2); guard let v = Int(args[2]) else { fail("Which version? See: instinct history", 2) }; let s = try st.store.rollback(try find(st, args[1]).id, to: v); print("“\(s.name)” works as it did in version \(v). Saved as version \(s.version).")
    case "export": let ex = flag("--examples"); need(1); FileHandle.standardOutput.write(try st.store.export(try find(st, args[1]).id, includingExamples: ex))
    case "import": need(1); let s = try st.store.importSkill(Data(contentsOf: URL(fileURLWithPath: args[1]))); print("Imported “\(s.name)”. It has no permissions yet:"); rules(s); print("Give it a folder in the app, or: instinct allow \"\(s.name)\" <folder>")
    case "allow": need(2); let s = try st.grant(try find(st, args[1]).id, root: URL(fileURLWithPath: args[2])); print("“\(s.name)” may now work in \(s.permissions.folders.joined(separator: ", ")).")
    case "remove": need(1); let s = try find(st, args[1]); guard flag("--yes") || yes("Archive “\(s.name)”?") else { exit(0) }; try st.remove(s.id); print("Archived.")
    default: fail("I do not know “\(command)”.\n\n" + usage, 2) }
} catch { fail(rose(error.localizedDescription)) }
