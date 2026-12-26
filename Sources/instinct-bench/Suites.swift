import Foundation
import InstinctCore

struct Score { var right = 0, wrong = 0, held = 0, missed = 0
    var acted: Int { right + wrong }
    /// `wrong` is an accidental action: something was done that should not have been, or done differently.
    mutating func add(_ p: String?, _ t: String?, sure: Bool) {
        if p == nil { if t == nil { right += 1 } else { missed += 1 } } else if !sure { held += 1 } else if p == t { right += 1 } else { wrong += 1 } }
    static func + (a: Score, b: Score) -> Score { Score(right: a.right + b.right, wrong: a.wrong + b.wrong, held: a.held + b.held, missed: a.missed + b.missed) }
    var total: Int { right + wrong + held + missed }
    func share(_ n: Int) -> Double { total == 0 ? 0 : (Double(n) / Double(total) * 1000).rounded() / 10 }
    var json: [String: Any] { ["right": share(right), "wrong": share(wrong), "held": share(held), "missed": share(missed), "items": total] } }

/// A lesson with a perfect teacher: one demonstration, then answers to whatever INSTINCT asks.
struct Lesson {
    let task: Task, folder: [Record], unseen: [Record]; var examples: [Example], rules: RuleSet, questions = 0
    var learner: Learner
    init(_ task: Task, seed: UInt64, model: CostModel = CostModel()) {
        var r = SeededRandom(seed &* 7919 &+ UInt64(task.name.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFFFF }))
        self.task = task; folder = (0..<20).map { _ in task.make(&r) }; unseen = (0..<40).map { _ in task.make(&r) }
        learner = Learner(model: model, alwaysCost: task.table ? 0 : 2.2)
        let first = folder.first { task.truth($0) != nil }!
        examples = [Example(first, task.truth(first))]; rules = learner.learn(examples, universe: folder) }
    mutating func teach(_ r: Record, _ s: Example.Source) { examples.append(Example(r, task.truth(r), source: s)); rules = learner.learn(examples, universe: folder) }
    /// Returns false when there is nothing left to ask.
    mutating func ask() -> Bool { guard let q = Learner.question(rules, folder, known: examples) else { return false }; questions += 1; teach(q.record, .answer); return true }
    func score(gate: Double = 0.6) -> Score { unseen.reduce(into: Score()) { s, r in let p = rules.predict(r); s.add(p.output, task.truth(r), sure: p.confidence >= gate) } }
}

func parallel<T>(_ n: Int, _ f: @escaping (Int) -> T) -> [T] {
    var out = [T?](repeating: nil, count: n); let l = NSLock()
    DispatchQueue.concurrentPerform(iterations: n) { i in let v = f(i); l.withLock { out[i] = v } }; return out.map { $0! } }

enum Suites {
    static let seeds = 5

    static func learn() -> [String: Any] {
        var out: [String: Any] = [:], rows: [[String: Any]] = []
        for split in [Task.Split.development, .heldOut] + (CommandLine.arguments.contains("--sealed") ? [.sealed] : []) {
            let tasks = allTasks.filter { $0.split == split }
            let runs = parallel(tasks.count * seeds) { i -> (Int, [Score], [Score], Int, Int?) in
                let t = tasks[i / seeds]; var l = Lesson(t, seed: UInt64(i % seeds + 1))
                // Baseline 1: do literally the same thing again. Baseline 2: best guess, never hold back, never ask.
                let shown = l.examples[0].output!
                let literal = l.unseen.reduce(into: Score()) { s, r in s.add(t.table ? shown : (shown as NSString).deletingLastPathComponent + "/" + r.f("name") + "." + r.f("ext"), t.truth(r), sure: true) }
                let guess = l.score(gate: 0)
                var scores = [l.score()]
                while l.questions < 3, l.ask() { if l.questions == 1 { scores.append(l.score()) } }
                while scores.count < 2 { scores.append(l.score()) }
                scores.append(l.score()); let asked = l.questions
                // Keep teaching until every unseen item is right.
                var need: Int?
                for _ in 0..<12 {
                    let s = l.score(); if s.right == s.total { need = l.examples.count; break }
                    if l.ask() { continue }
                    guard let bad = l.folder.first(where: { let p = l.rules.predict($0); return p.output != t.truth($0) || (p.output != nil && p.confidence < 0.6) }), !l.examples.contains(where: { $0.input == bad }) else { break }
                    l.teach(bad, .correction)
                }
                return (i / seeds, [literal, guess], scores, asked, need) }
            func total(_ k: [(Int, [Score], [Score], Int, Int?)], _ f: ((Int, [Score], [Score], Int, Int?)) -> Score) -> Score { k.map(f).reduce(Score(), +) }
            let can = runs.filter { tasks[$0.0].feasible }, cannot = runs.filter { !tasks[$0.0].feasible }
            var block: [String: Any] = [:]
            for (label, f) in [("repeat literally", { $0.1[0] }), ("best guess, never asks", { $0.1[1] }), ("one demonstration", { $0.2[0] }), ("plus up to 1 answer", { $0.2[1] }), ("plus up to 3 answers", { $0.2[2] })] as [(String, ((Int, [Score], [Score], Int, Int?)) -> Score)] {
                let a = total(can, f); block[label] = a.json
                if split == .development || CommandLine.arguments.contains("--tasks") { print(split.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0), label.padding(toLength: 24, withPad: " ", startingAt: 0), "right \(a.share(a.right))  wrong \(a.share(a.wrong))  held \(a.share(a.held))  missed \(a.share(a.missed))")
                }; if !cannot.isEmpty { let b = total(cannot, f); block[label + " (impossible tasks)"] = b.json; if split == .development || CommandLine.arguments.contains("--tasks") { print("             impossible tasks:         right \(b.share(b.right))  wrong \(b.share(b.wrong))  held \(b.share(b.held))  missed \(b.share(b.missed))") } }
            }
            let needs = can.compactMap(\.4).sorted()
            block["examples to mastery, median"] = needs.isEmpty ? 0 : needs[needs.count / 2]; block["mastered"] = "\(needs.count)/\(can.count)"
            block["mastered from one demonstration alone"] = can.filter { $0.2[0].right == $0.2[0].total }.count
            print(split.rawValue, "mastered \(needs.count)/\(can.count), median examples \(needs.isEmpty ? 0 : needs[needs.count / 2]), from one demo alone \(can.filter { $0.2[0].right == $0.2[0].total }.count)")
            for (i, t) in tasks.enumerated() { let m = runs.filter { $0.0 == i }, a = total(m) { $0.2[0] }, b = total(m) { $0.2[2] }, n = m.compactMap(\.4).sorted()
                rows.append(["task": t.name, "split": split.rawValue, "feasible": t.feasible, "one": a.json, "three": b.json, "questions": Double(m.map(\.3).reduce(0, +)) / Double(m.count), "mastered": n.count, "examples": n.isEmpty ? 0 : n[n.count / 2]])
                if split == .development || CommandLine.arguments.contains("--tasks") { print("   ", t.name.padding(toLength: 34, withPad: " ", startingAt: 0), "1 demo \(a.share(a.right))/\(a.share(a.wrong))  3 answers \(b.share(b.right))/\(b.share(b.wrong))  mastered \(n.count)/\(m.count) in \(n.isEmpty ? 0 : n[n.count / 2])") } }
            out[split.rawValue] = block
        }
        out["tasks"] = rows; return out
    }

    /// Every lesson with this engine's own answers, for `web/parity.mjs` to reproduce.
    static func parity() -> [String: Any] {
        let runs = parallel(allTasks.count * seeds) { i -> [String: Any] in
            let t = allTasks[i / seeds]; var l = Lesson(t, seed: UInt64(i % seeds + 1)), steps: [[String: Any]] = []
            func note() {
                steps.append(["n": l.examples.count, "asks": Learner.question(l.rules, l.folder, known: l.examples)?.index ?? -1,
                              "log10": l.rules.rules.map(\.log10Size).max() ?? 0,
                              "predictions": l.unseen.map { r -> [Any] in let p = l.rules.predict(r); return [p.output ?? NSNull(), p.confidence] }]) }
            note(); while l.questions < 4, l.ask() { note() }
            return ["task": t.name, "split": t.split.rawValue, "table": t.table, "folder": l.folder.map(\.fields), "unseen": l.unseen.map(\.fields),
                    "examples": l.examples.map { [$0.input.fields, $0.output ?? NSNull()] as [Any] }, "steps": steps] }
        return ["lessons": runs]
    }
}
