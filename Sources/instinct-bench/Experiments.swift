import Foundation
import InstinctCore
import NaturalLanguage

/// The design INSTINCT started with, kept so the comparison can be repeated: nearest stored phrase by weighted overlap,
/// optionally blended with the sentence embedding built into macOS.
struct Retrieval {
    let embedding: Bool; var texts: [(String, Int)] = []; let model = NLEmbedding.sentenceEmbedding(for: .english)
    init(embedding: Bool) { self.embedding = embedding }
    mutating func add(_ s: String, _ i: Int) { texts.append((s.lowercased(), i)) }
    func scores(_ q: String) -> [(Int, Double)] {
        let f = texts.map { Router.features($0.0) }, qf = Router.features(q); var df: [String: Double] = [:]; for x in f { for k in x.keys { df[k, default: 0] += 1 } }
        let n = Double(texts.count); func w(_ k: String) -> Double { df[k].map { log((n + 1) / ($0 + 0.5)) + 0.3 } ?? 1.5 }
        func norm(_ a: [String: Double]) -> Double { a.reduce(0) { $0 + pow($1.value * w($1.key), 2) }.squareRoot() }
        var best: [Int: Double] = [:]; let qn = norm(qf)
        for (x, (t, i)) in zip(f, texts) { var s = qf.reduce(0) { $0 + $1.value * (x[$1.key] ?? 0) * pow(w($1.key), 2) } / max(1e-9, qn * norm(x))
            if embedding, let model { s = max(s, 0.55 * s + 0.45 * max(0, 1 - pow(model.distance(between: q, and: t), 2) / 2)) }; best[i] = max(best[i] ?? 0, s) }
        return best.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 } }
}

private func r1(_ d: Double) -> Double { (d * 1000).rounded() / 1000 }
private func pct(_ a: Int, _ b: Int) -> Double { b == 0 ? 0 : (Double(a) / Double(b) * 1000).rounded() / 10 }
private func ms(_ f: () -> Void) -> Double { let t = DispatchTime.now().uptimeNanoseconds; f(); return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6 }
private func median(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.sorted()[a.count / 2] }

// MARK: Does it learn *your* habits?
extension Suites {
    /// Twelve different chores done by one person with consistent tastes. Field names and content differ every time.
    static func prior() -> [String: Any] {
        struct Taste { var dayFirst: Bool, pad: Bool, usesModified: Bool, lower: Bool }
        func chore(_ t: Taste, _ r: inout SeededRandom) -> Task {
            let label = ["Client", "Site", "Partner", "Supplier", "Account"].randomElement(using: &r)!, when = ["Issued", "Due", "Signed", "Sent"].randomElement(using: &r)!, folder = ["Inbox", "Work", "Archive", "Records", "Desk"].randomElement(using: &r)!
            let kind = Int.random(in: 0..<4, using: &r)
            return Task(name: "\(kind)\(label)\(when)\(folder)", split: .development, make: { r in
                let d = World.day(&r), slash = t.dayFirst ? "\(World.pad(d.day!))/\(World.pad(d.month))/\(d.year)" : "\(World.pad(d.month))/\(World.pad(d.day!))/\(d.year)"
                // Half of all documents were saved on the date they carry, which is what makes one example ambiguous.
                let saved = Bool.random(using: &r) ? World.iso(d) : World.iso(World.day(&r))
                return Record(["name": "doc \(Int.random(in: 1...40, using: &r))", "ext": "pdf", "modified": saved, "text.\(label)": World.companies.randomElement(using: &r)!, "text.\(when)": kind == 0 ? slash : World.iso(d)])
            }, truth: { x in
                let c = t.lower ? x.f("text.\(label)").lowercased() : x.f("text.\(label)"), n = x.f("name").components(separatedBy: " ")[1]
                switch kind {
                case 0: let p = x.f("text.\(when)").components(separatedBy: "/"); return "\(folder)/\(p[2])-\(t.dayFirst ? p[1] : p[0])/\(c).pdf"
                case 1: return "\(folder)/\(t.usesModified ? x.f("modified") : x.f("text.\(when)")) \(c).pdf"
                case 2: return "\(folder)/\(c)/\(t.pad ? World.pad(Int(n)!) : n).pdf"
                default: return "\(folder)/\((t.usesModified ? x.f("modified") : x.f("text.\(when)")).prefix(7))/\(c) \(t.pad ? World.pad(Int(n)!) : n).pdf" } }) }
        let people = 48, count = 12
        let runs = parallel(people * 2) { i -> [(Double, Int)] in
            var r = SeededRandom(UInt64(i / 2) + 100); let adapt = i % 2 == 0
            let t = Taste(dayFirst: .random(using: &r), pad: .random(using: &r), usesModified: .random(using: &r), lower: .random(using: &r))
            var model = CostModel()
            return (0..<count).map { n in
                let c = chore(t, &r); var l = Lesson(c, seed: UInt64(i / 2 * 100 + n + 1), model: model)
                let s = l.score(gate: 0), first = Double(s.right) / Double(s.total)
                while l.questions < 6, l.ask() {}
                if adapt { model = PersonalPrior.update(model, first: l.examples[0], truth: l.rules, probes: l.folder) }
                return (first, l.questions) } }
        func curve(_ adapt: Int, _ f: ((Double, Int)) -> Double) -> [Double] { (0..<count).map { n in r1((0..<people).reduce(0) { $0 + f(runs[$1 * 2 + adapt][n]) } / Double(people)) } }
        let a = curve(0) { $0.0 }, b = curve(1) { $0.0 }, qa = curve(0) { Double($0.1) }, qb = curve(1) { Double($0.1) }
        print("first guess right, adapting:", a, "\nfirst guess right, frozen:  ", b, "\nquestions, adapting:", qa, "\nquestions, frozen:  ", qb)
        return ["people": people, "firstGuess": ["adapting": a, "frozen": b], "questions": ["adapting": qa, "frozen": qb]]
    }

    // MARK: Which router? Is a neural network worth it?
    static let phrases: [(String, [String], [String])] = [
        ("File invoices by vendor", ["file my invoices", "sort the bills"], ["put the invoices where they belong", "organise invoices", "can you file these bills", "invoice filing please", "sort out vendor invoices"]),
        ("Tidy screenshots", ["clean up my screenshots", "screenshots into folders"], ["my desktop is full of screenshots", "organise screen captures", "sort the screenshots", "put screenshots away", "screenshot cleanup"]),
        ("Writing layout", ["arrange windows for writing", "writing mode"], ["set up my writing windows", "i want to write", "time to write", "put my windows in writing position", "writing setup"]),
        ("Weekly sales cleanup", ["clean the sales sheet", "fix the weekly sales table"], ["tidy up sales numbers", "sales spreadsheet needs cleaning", "do the weekly sales thing", "prepare sales data", "clean sales report"]),
        ("Rename photos by date", ["put dates on my photos", "rename the pictures"], ["date stamp my photos", "photo renaming", "add the date to these pictures", "rename camera images", "fix photo names"]),
        ("Fill in order totals", ["calculate the totals", "add a total column"], ["work out order totals", "compute totals for the orders", "fill the total column", "multiply quantity and price", "total up the orders"]),
        ("Meeting layout", ["get ready for a call", "meeting windows"], ["i have a meeting now", "set up for my video call", "call mode", "arrange things for the meeting", "prepare my screen for a call"]),
        ("Archive old projects", ["archive finished projects", "move old projects away"], ["put completed projects in the archive", "clear out old project files", "store finished work", "project archiving", "old projects to archive"]),
        ("Format phone numbers", ["fix the phone numbers", "make phone numbers consistent"], ["clean up the phone column", "phone formatting", "standardise telephone numbers", "reformat phones", "phone numbers look messy"]),
        ("Résumés by last name", ["sort candidates", "file the resumes"], ["organise applicant cvs", "put the resumes in order", "candidate files by surname", "rename the cvs", "sort job applications"]),
        ("Expense report", ["prepare my expenses", "do the expense report"], ["get expenses ready", "monthly expenses", "sort my receipts for expenses", "expense sheet", "put together expenses"]),
        ("Lecture notes by course", ["file my lecture notes", "sort notes by class"], ["organise course material", "put class notes in folders", "lectures into course folders", "school notes filing", "sort university notes"]),
    ]
    static let unrelated = ["what is the weather tomorrow", "play some jazz", "how tall is mount everest", "remind me to call mum", "translate hello into french", "what time is it in tokyo", "tell me a joke", "who won the match", "turn down the volume", "book a table for two", "define entropy", "how do i boil an egg", "open the pod bay doors", "what is seven times eight", "set a timer for ten minutes", "is it going to rain", "find flights to lisbon", "who painted guernica", "turn on dark mode", "write a poem about the sea"]

    static func vector(_ s: String, _ n: Int = 512) -> [Float] {
        var v = [Float](repeating: 0, count: n)
        for (k, x) in Router.features(s.lowercased()) { var h: UInt64 = 1469598103934665603; for b in k.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }; v[Int(h % UInt64(n))] += Float(x) }
        let m = v.reduce(0) { $0 + $1 * $1 }.squareRoot(); return m > 0 ? v.map { $0 / m } : v }

    static func router() -> [String: Any] {
        let ids = phrases.map { _ in UUID() }, tests = phrases.enumerated().flatMap { i, p in p.2.map { ($0, i) } }
        var out: [String: Any] = [:]
        func report(_ n: String, _ top: Int, _ ran: Int, _ wrong: Int, _ falseRun: Int, _ t: Double) {
            out[n] = ["top1": pct(top, tests.count), "ranDirectly": pct(ran, tests.count), "ranWrong": pct(wrong, tests.count), "ranOnUnrelated": pct(falseRun, unrelated.count), "msPerPhrase": r1(t)]
            print(n.padding(toLength: 28, withPad: " ", startingAt: 0), "top-1 \(pct(top, tests.count))%  ran directly \(pct(ran, tests.count))%  wrong \(pct(wrong, tests.count))%  ran on unrelated \(pct(falseRun, unrelated.count))%  \(r1(t)) ms") }
        for (name, emb) in [("retrieval, words only", false), ("retrieval + embedding", true)] {
            var r = Retrieval(embedding: emb); for (i, p) in phrases.enumerated() { for s in [p.0] + p.1 { r.add(s, i) } }
            var top = 0, ran = 0, wrong = 0, f = 0; _ = r.scores("warm up")
            let t = ms { for (s, i) in tests { let q = r.scores(s); if q[0].0 == i { top += 1 }; if q[0].1 >= 0.42, q[0].1 - q[1].1 >= 0.05 { if q[0].0 == i { ran += 1 } else { wrong += 1 } } } }
            for s in unrelated { let q = r.scores(s); if q[0].1 >= 0.42, q[0].1 - q[1].1 >= 0.05 { f += 1 } }
            report(name, top, ran, wrong, f, t / Double(tests.count)) }
        do {
            var r = Router(); for (i, p) in phrases.enumerated() { for s in [p.0] + p.1 { r.remember(s, ids[i]) } }
            let trainMs = ms { r.train() }
            var top = 0, ran = 0, wrong = 0, f = 0
            let t = ms { for (s, i) in tests { if r.scores(s).first?.0 == ids[i] { top += 1 }; if case .run(let x, _) = r.route(s) { if x == ids[i] { ran += 1 } else { wrong += 1 } } } }
            for s in unrelated { if case .run = r.route(s) { f += 1 } }
            report("shipped: 3 nets + none", top, ran, wrong, f, t / Double(tests.count) / 2); out["trainMs"] = r1(trainMs); print("training from scratch: \(r1(trainMs)) ms")
            // A new user has two skills, not twelve.
            var few = 0, fr = 0, fn = 0
            for k in 0..<6 { var r = Router(); for i in [k * 2, k * 2 + 1] { for s in [phrases[i].0] + phrases[i].1 { r.remember(s, ids[i]) } }; r.train()
                for i in [k * 2, k * 2 + 1] { for s in phrases[i].2 { fn += 1; if case .run(let x, _) = r.route(s), x == ids[i] { fr += 1 } } }; for s in unrelated { if case .run = r.route(s) { few += 1 } } }
            out["twoSkills"] = ["ranDirectly": pct(fr, fn), "ranOnUnrelated": pct(few, unrelated.count * 6)]; print("with only two skills: ran directly \(pct(fr, fn))%, ran on unrelated \(pct(few, unrelated.count * 6))%")
        }
        let x = phrases.flatMap { ([$0.0] + $0.1).map { vector($0) } }, y = phrases.indices.flatMap { [$0, $0, $0] }
        for (name, hidden) in [("logistic regression", 0), ("neural network, 32 hidden", 32)] {
            var tops: [Int] = [], rans = 0, wrongs = 0, fs = 0, time = 0.0
            for seed in 1...3 { var n = TinyNet(inputs: 512, hidden: hidden, outputs: phrases.count, seed: UInt64(seed)); n.train(x, y, epochs: 150, rate: 0.02, seed: UInt64(seed))
                var top = 0
                time += ms { for (s, i) in tests { let p = n.predict(vector(s)), m = p.indices.max { p[$0] < p[$1] }!; if m == i { top += 1 }; if p[m] >= 0.5 { if m == i { rans += 1 } else { wrongs += 1 } } } }
                for s in unrelated { if n.predict(vector(s)).max()! >= 0.5 { fs += 1 } }; tops.append(top) }
            report(name, tops.reduce(0, +) / 3, rans / 3, wrongs / 3, fs / 3, time / 3 / Double(tests.count)) }
        // After use: every phrase that needed a question becomes a remembered phrase.
        var r = Router(); for (i, p) in phrases.enumerated() { for s in [p.0] + p.1 { r.remember(s, ids[i]) } }
        var after: [Double] = []
        for week in 0..<4 { r.train(); var ok = 0, n = 0; for (i, p) in phrases.enumerated() { for s in p.2[(week + 1)...] { n += 1; if case .run(let x, _) = r.route(s), x == ids[i] { ok += 1 } } }
            after.append(pct(ok, n)); for (i, p) in phrases.enumerated() { r.remember(p.2[week], ids[i]) } }
        print("unseen phrases run directly after 0, 1, 2, 3 corrections per skill:", after); out["withFeedback"] = after
        return out
    }

    // MARK: Does learning something new damage something old?
    static func memory() -> [String: Any] {
        let tasks = allTasks.filter(\.feasible)
        var model = CostModel(), lessons: [Lesson] = [], before: [[String?]] = [], same = 0, total = 0
        for (i, t) in tasks.enumerated() { var l = Lesson(t, seed: 11 + UInt64(i % 3), model: model); while l.questions < 4, l.ask() {}
            model = PersonalPrior.update(model, first: l.examples[0], truth: l.rules, probes: l.folder); lessons.append(l); before.append(l.unseen.map { l.rules.predict($0).output }) }
        for (l, b) in zip(lessons, before) { for (r, o) in zip(l.unseen, b) { total += 1; if l.rules.predict(r).output == o { same += 1 } } }
        // Corrections: what was right before must stay right.
        var kept = 0, was = 0, fixed = 0, corrections = 0, by: [String: (Int, Int, Int)] = [:]
        for (i, t) in tasks.enumerated() { for seed in 1...4 { var l = Lesson(t, seed: UInt64(seed * 31 + i)); let old = l.unseen.map { l.rules.predict($0).output == t.truth($0) }
            guard let bad = l.folder.first(where: { l.rules.predict($0).output != t.truth($0) }) else { continue }
            l.teach(bad, .correction); corrections += 1; if l.rules.predict(bad).output == t.truth(bad) { fixed += 1 }
            // Of what stopped being right, how much would have been done wrongly, rather than held back or left alone?
            for (r, o) in zip(l.unseen, old) where o { was += 1; let p = l.rules.predict(r), ok = p.output == t.truth(r); if ok { kept += 1 }
                let harm = !ok && p.output != nil && p.confidence >= 0.6; for k in [t.split.rawValue, "  " + t.name] { let x = by[k] ?? (0, 0, 0); by[k] = (x.0 + (ok ? 1 : 0), x.1 + 1, x.2 + (harm ? 1 : 0)) } } } }
        // The same phrases learned one skill after another: retrieval against a network fine-tuned in sequence.
        let ids = phrases.map { _ in UUID() }; var r = Router(), net = TinyNet(inputs: 512, hidden: 32, outputs: phrases.count), a: [Double] = [], b: [Double] = []
        for (i, p) in phrases.enumerated() { for s in [p.0] + p.1 { r.remember(s, ids[i]) }; r.train()
            net.train(([p.0] + p.1).map { vector($0) }, [i, i, i], epochs: 60, rate: 0.02)
            if i >= 3 { let old = phrases[0..<4].enumerated().flatMap { j, q in q.2.map { ($0, j) } }
                a.append(pct(old.filter { r.scores($0.0).first?.0 == ids[$0.1] }.count, old.count))
                b.append(pct(old.filter { let q = net.predict(vector($0.0)); return q.indices.max { q[$0] < q[$1] } == $0.1 }.count, old.count)) } }
        print("skills unchanged after learning \(tasks.count) in a row: \(pct(same, total))%"); print("corrections applied \(pct(fixed, corrections))% of \(corrections); right before and still right \(pct(kept, was))% of \(was)")
        for k in ["development", "heldOut", "sealed"] { let x = by[k] ?? (0, 0, 0); print("  \(k): still right \(pct(x.0, x.1))% of \(x.1), now done wrongly \(pct(x.2, x.1))%") }
        if CommandLine.arguments.contains("--each") { for (k, x) in by.sorted(by: { $0.key < $1.key }) where k.hasPrefix("  ") && x.0 < x.1 { print("\(k): \(x.0) of \(x.1), wrong \(x.2)") } }
        print("first four skills, retrained from all phrases:", a, "\nfirst four skills, sequential network:", b)
        return ["skills": tasks.count, "unchanged": pct(same, total), "corrections": corrections, "correctionApplied": pct(fixed, corrections), "stillRight": pct(kept, was), "nowWrong": pct(by.filter { !$0.key.hasPrefix("  ") }.values.reduce(0) { $0 + $1.2 }, was), "stillRightBySet": by.filter { !$0.key.hasPrefix("  ") }.mapValues { pct($0.0, $0.1) }, "retrainedFromAll": a, "sequentialNetwork": b]
    }

    // MARK: Apps change. Does it notice?
    static func drift() -> [String: Any] {
        var out: [String: Any] = [:]
        let labels = ["Name", "Email address", "Company", "Phone", "Notes", "Save", "Cancel", "Next", "Search", "Filter by date", "Export", "Settings", "New contact", "Refresh"]
        let base = labels.enumerated().map { ElementPrint(role: $0 < 5 ? "AXTextField" : "AXButton", label: $1, path: ["Main", $0 < 7 ? "Form" : "Toolbar"], ordinal: $0 < 5 ? $0 : $0 - 5) }
        let changes: [(String, (inout [(Int, ElementPrint)], Int, inout SeededRandom) -> Bool)] = [   // returns whether the element still exists
            ("nothing changed", { _, _, _ in true }),
            ("moved around", { n, _, r in n.shuffle(using: &r); for i in n.indices { n[i].1.ordinal = i }; return true }),
            ("something added above", { n, _, r in for i in n.indices { n[i].1.ordinal += 1 }; n.insert((-1, ElementPrint(role: "AXButton", label: "What’s new", path: ["Main", "Form"])), at: 0); n.insert((-1, ElementPrint(role: "AXTextField", label: "Nickname", path: ["Main", "Form"])), at: 0); return true }),
            ("label reworded", { n, t, _ in let i = n.firstIndex { $0.0 == t }!; n[i].1.label += t < 5 ? " (required)" : " now"; return true }),
            ("container renamed", { n, _, _ in for i in n.indices { n[i].1.path = ["Main window", "Panel"] }; return true }),
            ("element removed", { n, t, _ in n.removeAll { $0.0 == t }; return false }),
            ("look-alike added", { n, t, _ in var e = n.first { $0.0 == t }!.1; e.ordinal += 7; e.path = ["Main", "Sidebar"]; n.append((-1, e)); return true })]
        var rows: [[String: Any]] = []
        for (name, change) in changes {
            var ok = 0, wrong = 0, refused = 0, mok = 0, mwrong = 0, mref = 0, n = 0
            for seed in 0..<20 { for t in labels.indices { var r = SeededRandom(UInt64(seed * 50 + t)), els = base.enumerated().map { ($0, $1) }; let exists = change(&els, t, &r); n += 1
                let nodes = els.enumerated().map { UINode(id: $0, print: $1.1) }
                if let m = ElementResolver().resolve(base[t], in: nodes), m.score >= 0.62, m.margin >= 0.04 || m.exact { if exists, els[m.node.id].0 == t { ok += 1 } else { wrong += 1 } } else { refused += 1 }
                // A recorded macro: same kind of element, same position.
                if let k = els.firstIndex(where: { $0.1.role == base[t].role && $0.1.ordinal == base[t].ordinal }) { if exists, els[k].0 == t { mok += 1 } else { mwrong += 1 } } else { mref += 1 } } }
            rows.append(["change": name, "instinct": ["right": pct(ok, n), "wrong": pct(wrong, n), "refused": pct(refused, n)], "position": ["right": pct(mok, n), "wrong": pct(mwrong, n), "refused": pct(mref, n)]])
            print(name.padding(toLength: 24, withPad: " ", startingAt: 0), "instinct right \(pct(ok, n)) wrong \(pct(wrong, n)) refused \(pct(refused, n))   by position right \(pct(mok, n)) wrong \(pct(mwrong, n))") }
        out["elements"] = rows
        // A skill whose inputs change format one day.
        var delays: [Double] = [], falseAlarms = 0; let trials = 400
        for s in 0..<trials { var r = SeededRandom(UInt64(s)), h = Health()
            for _ in 0..<60 { h.log(.init(kind: Double.random(in: 0..<1, using: &r) < 0.03 ? .failed : .success)) ; if h.status == .slipping || h.status == .outdated { falseAlarms += 1; h = Health(); break } }
            var n = 0; while n < 60, h.status != .slipping, h.status != .outdated { h.log(.init(kind: Double.random(in: 0..<1, using: &r) < 0.7 ? .failed : .success)); n += 1 }; delays.append(Double(n)) }
        print("items until noticed, median \(median(delays)); false alarms in 60 healthy items \(pct(falseAlarms, trials))%")
        out["noticedAfter"] = median(delays); out["falseAlarms"] = pct(falseAlarms, trials); return out
    }

    // MARK: Is its confidence honest, and would a trained model be better at knowing when to ask?
    static func gate() -> [String: Any] {
        struct P { var c: Double, x: [Float], ok: Bool, task: Int }
        let tasks = allTasks.filter { $0.split == .development }
        let all = parallel(tasks.count * 6) { i -> [P] in let t = tasks[i / 6]; var l = Lesson(t, seed: UInt64(i % 6 + 40)), out: [P] = []
            for q in 0...1 { if q == 1, !l.ask() { break }
                for r in l.unseen { let p = l.rules.predict(r); guard p.output != nil, let k = p.rule else { continue }
                    out.append(P(c: p.confidence, x: [Float(p.confidence), Float(p.entropy), Float(p.alternatives.count) / 10, Float(l.rules.rules[k].examples.count) / 4, Float(l.rules.rules[k].log10Size) / 12, Float(l.rules.rules.count) / 4, t.table ? 1 : 0, 1], ok: p.output == t.truth(r), task: i / 6)) } }
            return out }.flatMap { $0 }
        var bins: [[String: Any]] = [], ece = 0.0
        for b in 0..<10 { let m = all.filter { min(9, Int($0.c * 10)) == b }; guard !m.isEmpty else { continue }
            let c = m.reduce(0) { $0 + $1.c } / Double(m.count), a = Double(m.filter(\.ok).count) / Double(m.count); ece += abs(c - a) * Double(m.count) / Double(all.count); bins.append(["said": r1(c), "was": r1(a), "n": m.count]) }
        func auc(_ s: [(Double, Bool)]) -> Double { let sorted = s.sorted { $0.0 < $1.0 }; var rank = 0.0, i = 0; let pos = s.filter(\.1).count, neg = s.count - pos; guard pos > 0, neg > 0 else { return 1 }
            while i < sorted.count { var j = i; while j < sorted.count, sorted[j].0 == sorted[i].0 { j += 1 }; let mid = Double(i + j + 1) / 2; for k in i..<j where sorted[k].1 { rank += mid }; i = j }
            return (rank - Double(pos * (pos + 1)) / 2) / Double(pos * neg) }
        // Leave tasks out, not items: a gate is only useful on chores it has never seen.
        var raw: [(Double, Bool)] = [], lin = raw, net = raw
        for fold in 0..<4 { let tr = all.filter { $0.task % 4 != fold }.enumerated().filter { $0.offset % 3 == 0 }.map(\.element), te = all.filter { $0.task % 4 == fold }
            var a = TinyNet(inputs: 8, hidden: 0, outputs: 2), b = TinyNet(inputs: 8, hidden: 16, outputs: 2); let y = tr.map { $0.ok ? 1 : 0 }
            a.train(tr.map(\.x), y, epochs: 40); b.train(tr.map(\.x), y, epochs: 40)
            for p in te { raw.append((p.c, p.ok)); lin.append((Double(a.predict(p.x)[1]), p.ok)); net.append((Double(b.predict(p.x)[1]), p.ok)) } }
        let res = ["raw posterior": r1(auc(raw)), "logistic regression": r1(auc(lin)), "neural network": r1(auc(net))]
        print("calibration error \(r1(ece)) on \(all.count) items"); bins.forEach { print("  said \($0["said"]!) was \($0["was"]!) n \($0["n"]!)") }; print("telling right from wrong on unseen chores (AUROC):", res)
        return ["ece": r1(ece), "bins": bins, "auroc": res, "items": all.count]
    }

    // MARK: Speed, on real files
    static func speed() throws -> [String: Any] {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("instinct-bench-\(UUID().uuidString)"), inbox = base.appendingPathComponent("Inbox"); defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true); var r = SeededRandom(3); let n = 400
        for i in 0..<n { try "INVOICE\nVendor: \(World.companies.randomElement(using: &r)!)\nDate: \(World.iso(World.day(&r)))\nInvoice No: \(10000 + i)\nTotal: $\(World.money(&r))\n".write(to: inbox.appendingPathComponent("scan_\(10000 + i).txt"), atomically: false, encoding: .utf8) }
        let studio = try Studio(home: base.appendingPathComponent("home")), before = try FileScanner(inbox).scan()
        let first = FileScanner(inbox).record(before[0], contents: true), to = "Invoices/\(first.f("text.Vendor"))/\(first.f("text.Date").prefix(7)) \(first.f("text.Invoice No")).txt"
        try FileManager.default.createDirectory(at: inbox.appendingPathComponent(to).deletingLastPathComponent(), withIntermediateDirectories: true); try FileManager.default.moveItem(at: inbox.appendingPathComponent(before[0].path), to: inbox.appendingPathComponent(to))
        var d: Studio.Draft!, plan: Plan!, rep: RunReport!; let learn = ms { d = try! studio.teachFiles(root: inbox, before: before) }
        while d.question != nil, d.questionsAsked < 3 { let q = d.question!.record; try studio.answer(&d, "Invoices/\(q.f("text.Vendor"))/\(q.f("text.Date").prefix(7)) \(q.f("text.Invoice No")).txt") }
        let skill = try studio.approve(d), preview = ms { plan = try! studio.planner.plan(files: skill) }, run = ms { rep = try! studio.runner.run(plan) }, undo = ms { _ = try! studio.runner.undo(rep.id) }
        let keys = plan.ready.map { Double($0.after.count) }.reduce(0, +)
        // Keystroke-Level Model (Card, Moran & Newell): think 1.35 s, point 1.1 s, click 0.2 s, key 0.28 s.
        let byHand = Double(plan.ready.count) * (2 * 1.35 + 3 * 1.1 + 4 * 0.2) + keys * 0.28
        let head = ["Name", "Qty", "Price"], rows = (0..<10000).map { _ in let p = World.person(&r); return ["\(p.0) \(p.1)", "\(Int.random(in: 1...40, using: &r))", World.money(&r)] }, t = Table(header: head, rows: rows)
        var after = t; after.header.append("Total"); for i in after.rows.indices { after.rows[i].append(i < 2 ? String(format: "%.2f", Double(after.rows[i][1])! * Double(after.rows[i][2])! + 1e-9) : "") }
        var ts: TableSkill!; let tl = ms { ts = try! TableSkill.learn(before: t, after: after) }, ta = ms { _ = try! ts.apply(t) }
        let o: [String: Any] = ["files": n, "learnMs": r1(learn), "previewMs": r1(preview), "runMs": r1(run), "undoMs": r1(undo), "moved": rep.done, "questions": d.questionsAsked, "failures": rep.failures.count, "byHandMinutesEstimated": r1(byHand / 60), "tableRows": 10000, "tableLearnMs": r1(tl), "tableApplyMs": r1(ta), "modelCalls": 0, "costPerRun": 0]
        print(o.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "\n")); return o
    }

    // MARK: The same lessons given to a small language model already on this Mac
    static func llm() throws -> [String: Any] {
        let model = ProcessInfo.processInfo.environment["INSTINCT_BENCH_MODEL"] ?? "qwen3.5:4b", limit = Double(ProcessInfo.processInfo.environment["INSTINCT_BENCH_SECONDS"] ?? "50")!
        func ask(_ prompt: String) -> (String?, Int)? {
            var q = URLRequest(url: URL(string: "http://localhost:11434/api/chat")!, timeoutInterval: 40); q.httpMethod = "POST"
            let schema: [String: Any] = ["type": "object", "properties": ["output": ["type": ["string", "null"]]], "required": ["output"]]
            q.httpBody = try! JSONSerialization.data(withJSONObject: ["model": model, "stream": false, "think": false, "format": schema, "options": ["temperature": 0, "num_predict": 120, "num_ctx": 2048], "messages": [["role": "user", "content": prompt]]] as [String: Any])
            var out: (String?, Int)?; let s = DispatchSemaphore(value: 0)
            URLSession.shared.dataTask(with: q) { d, _, _ in if let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let c = (j["message"] as? [String: Any])?["content"] as? String, let o = try? JSONSerialization.jsonObject(with: Data(c.utf8)) as? [String: Any] {
                out = (o["output"] as? String, (j["prompt_eval_count"] as? Int ?? 0) + (j["eval_count"] as? Int ?? 0)) }; s.signal() }.resume(); s.wait(); return out }
        func show(_ r: Record) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: r.fields, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self) }
        guard ask("Say hi as JSON with key output.") != nil else { print("no local model answered; skipped"); return ["skipped": true] }
        var a = Score(), b = Score(), tokens = 0, times: [Double] = [], n = 0; let start = Date()
        // Held-out chores in a shuffled order, so that stopping on time is not stopping on easy ones.
        var rng = SeededRandom(5); let order = (0..<3).flatMap { k in allTasks.filter { $0.split == .heldOut && $0.feasible }.shuffled(using: &rng).map { ($0, k) } }
        for (t, k) in order where Date().timeIntervalSince(start) < limit {
            var l = Lesson(t, seed: UInt64(k + 1)); while l.questions < 1, l.ask() {}   // both see the same two examples
            let shown = l.examples.map { "Input: \(show($0.input))\nOutput: \($0.output.map { "\"\($0)\"" } ?? "null")" }.joined(separator: "\n\n")
            let r = l.unseen[k]; var got: (String?, Int)?
            times.append(ms { got = ask("Someone showed how they want items handled. Apply exactly the same handling to the new item. If it is a different kind of item that should be left alone, output null.\n\n\(shown)\n\nInput: \(show(r))\nReturn JSON with key \"output\".") })
            guard let got else { continue }
            tokens += got.1; n += 1; a.add(got.0, t.truth(r), sure: true); let p = l.rules.predict(r); b.add(p.output, t.truth(r), sure: p.confidence >= 0.6) }
        print("\(model) on \(n) items: right \(a.share(a.right)) wrong \(a.share(a.wrong)) missed \(a.share(a.missed)), median \(Int(median(times))) ms, \(tokens / max(1, n)) tokens per item"); print("instinct, same items: right \(b.share(b.right)) wrong \(b.share(b.wrong)) held \(b.share(b.held)) missed \(b.share(b.missed))")
        return ["model": model, "llm": a.json, "instinct": b.json, "medianMs": r1(median(times)), "tokensPerItem": tokens / max(1, n)]
    }
}
