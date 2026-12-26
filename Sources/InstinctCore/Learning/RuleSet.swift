import Foundation

/// "When this holds, do that" — with every surviving reading of both halves and how likely each one is.
/// The alternatives are kept so that a skill knows what it does not know.
public struct Rule: Codable, Hashable, Sendable {
    public var conditions: [Weighted<Condition>]
    public var programs: [Weighted<Program>]
    /// Indices into the skill's example list.
    public var examples: [Int]
    /// log10 of how many programs still fit.
    public var log10Size: Double
    /// Set on a special case that wins over a broader rule covering the same item. One with no programs means "leave it alone".
    public var exception: Bool?
    public var isException: Bool { exception == true }
    /// Chance that the next item this rule claims is a kind nobody has shown yet, from how often that has already happened.
    public var surprise: Double?
}

public struct Prediction: Hashable, Sendable {
    /// nil means "leave it alone".
    public var output: String?
    /// Posterior probability of `output`.
    public var confidence: Double
    /// Everything else it might have been, likeliest first. A nil key is "leave it alone".
    public var alternatives: [(output: String?, weight: Double)]
    public var rule: Int?
    /// Probability that the truth is something no candidate has proposed.
    public var doubt = 0.0

    public static func == (a: Prediction, b: Prediction) -> Bool { a.output == b.output && a.confidence == b.confidence && a.rule == b.rule }
    public func hash(into h: inout Hasher) { h.combine(output); h.combine(confidence) }

    public var entropy: Double {
        let all = [confidence, doubt] + alternatives.map(\.weight)
        return -all.reduce(0) { $0 + ($1 > 1e-9 ? $1 * log2($1) : 0) }
    }
}

public struct RuleSet: Codable, Hashable, Sendable {
    public var rules: [Rule]
    /// Examples no rule could explain. Non-empty means the skill must not be approved as is.
    public var unexplained: [Int]

    public func predict(_ r: Record) -> Prediction {
        let applies = rules.map { $0.conditions.reduce(0) { $0 + ($1.value.holds(r) ? $1.weight : 0) } }
        let general = predict(r, among: rules.indices.filter { !rules[$0].isException }, applies)
        // A special case is asked first. As far as it might not apply, the broader rule still speaks.
        guard let x = rules.indices.filter({ rules[$0].isException }).max(by: { applies[$0] < applies[$1] }), applies[x] > 0.01 else { return general }
        let w = min(1, applies[x]), special = outcome(x, 1, r)
        var mass: [String?: Double] = [:]
        for (p, k) in [(special, w), (general, 1 - w)] { for o in [(output: p.output, weight: p.confidence)] + p.alternatives { mass[o.output, default: 0] += o.weight * k } }
        var ranked = mass.map { (output: $0.key, weight: $0.value) }.filter { $0.weight > 1e-6 }
        ranked.sort { $0.weight != $1.weight ? $0.weight > $1.weight : ($0.output ?? "") < ($1.output ?? "") }
        let top = ranked.removeFirst()
        return Prediction(output: top.output, confidence: top.weight, alternatives: ranked, rule: top.output == special.output ? x : general.rule ?? x, doubt: special.doubt * w + general.doubt * (1 - w))
    }

    private func predict(_ r: Record, among some: [Int], _ applies: [Double]) -> Prediction {
        let total = some.reduce(0) { $0 + applies[$1] }
        guard let i = some.max(by: { applies[$0] < applies[$1] }), applies[i] > 0.01 else {
            return Prediction(output: nil, confidence: 1, alternatives: [], rule: nil)
        }
        // Two rules claiming the same item is a reason for doubt, not a coin toss.
        return outcome(i, applies[i] * applies[i] / total, r)
    }

    /// What rule `i` says, given how surely it applies.
    private func outcome(_ i: Int, _ scale: Double, _ r: Record) -> Prediction {
        let e = Evaluator(r)
        var mass: [String: Double] = [:], none = 1 - scale
        if rules[i].programs.isEmpty { none = 1 }
        for p in rules[i].programs {
            if let o = p.value.evaluate(e), !o.isEmpty || rules[i].programs.count == 1 { mass[o, default: 0] += p.weight * scale } else { none += p.weight * scale }
        }
        var ranked: [(output: String?, weight: Double)] = mass.map { ($0.key, $0.value) }
        if none > 1e-6 { ranked.append((nil, none)) }
        ranked.sort { $0.weight != $1.weight ? $0.weight > $1.weight : ($0.output ?? "") < ($1.output ?? "") }
        // The rule of succession: a pattern seen k times can still be broken by the next case. It matters when the
        // rule says nothing about *why* — a bare constant — or when the examples had to be split to make sense of them.
        let k = Double(rules[i].examples.count)
        var keep = 1.0
        if k > 0, rules.count > 1 { keep = (k + 1.5) / (k + 2.5) }
        else if k > 0, rules[i].programs.first?.value.fields.isEmpty == true { keep = (k + 1) / (k + 3) }
        keep = min(keep, 1 - (rules[i].surprise ?? 0))
        for n in ranked.indices { ranked[n].weight *= keep }
        let top = ranked.removeFirst()
        return Prediction(output: top.output, confidence: top.weight, alternatives: ranked, rule: i, doubt: 1 - keep)
    }
}

/// A question whose answer rules out the most candidate programs.
public struct Question: Hashable, Sendable {
    public var record: Record
    /// Index of the record in the collection that was searched.
    public var index: Int
    public struct Option: Hashable, Sendable { public var output: String?; public var weight: Double }
    public var options: [Option]
    /// Expected bits of information in the answer.
    public var information: Double
}

public struct Learner: Sendable {
    public var model: CostModel
    /// Prior cost of "applies to everything". Low for table rows, high for files.
    public var alwaysCost: Double
    public var beam = 64
    /// How much worse one shared program may be than two separate ones before the examples are split.
    public var splitCost = 3.0

    public init(model: CostModel = CostModel(), alwaysCost: Double = 2.2) { self.model = model; self.alwaysCost = alwaysCost }

    struct Group { var members: [Int]; var space: VersionSpace; var cost: Double }

    /// Learns a rule set that reproduces every example. Work is proportional to the number of *surprising*
    /// examples: once the current rules already predict one with certainty, it adds no information.
    public func learn(_ examples: [Example], universe: [Record] = []) -> RuleSet {
        var used: [Int] = [], result = RuleSet(rules: [], unexplained: []), unexplained: [Int] = []
        let records = universe.isEmpty ? examples.map(\.input) : universe
        var spaces: [Int: VersionSpace] = [:]
        for (i, ex) in examples.enumerated() {
            if !used.isEmpty {
                let p = result.predict(ex.input)
                if p.output == ex.output, p.confidence > 0.995 { continue }
            }
            used.append(i)
            (result, unexplained) = fit(examples, used, records, &spaces)
        }
        // A later refit can disturb an example that was skipped. Fold any such example back in.
        for _ in 0..<4 {
            let broken = examples.indices.filter { !used.contains($0) && result.predict(examples[$0].input).output != examples[$0].output }
            guard let first = broken.first else { break }
            used.append(first); used.sort()
            (result, unexplained) = fit(examples, used, records, &spaces)
        }
        result.unexplained = Array(Set(unexplained + examples.indices.filter { result.predict(examples[$0].input).output != examples[$0].output })).sorted()
        return result
    }

    private func fit(_ examples: [Example], _ used: [Int], _ universe: [Record],
                     _ spaces: inout [Int: VersionSpace]) -> (RuleSet, [Int]) {
        var groups: [Group] = [], unexplained: [Int] = []
        for i in used {
            guard let out = examples[i].output else { continue }
            let space = spaces[i] ?? VersionSpace(examples[i].input, out)
            spaces[i] = space
            guard let own = space.best(1, model).first?.1 else { unexplained.append(i); continue }
            var bestJoin: (Int, VersionSpace, Double, Double)?
            for (g, group) in groups.enumerated() {
                let joint = group.space.intersecting(space, example: examples[i].input, output: out)
                guard !joint.isEmpty, let c = joint.best(1, model).first?.1 else { continue }
                let saving = group.cost + own + splitCost - c
                if saving > 0, saving > (bestJoin?.3 ?? 0) { bestJoin = (g, joint, c, saving) }
            }
            if let (g, s, c, _) = bestJoin { groups[g].members.append(i); groups[g].space = s; groups[g].cost = c }
            else { groups.append(Group(members: [i], space: space, cost: own)) }
        }
        let negatives = used.filter { examples[$0].output == nil }.map { examples[$0].input }
        // Judge readings by how they behave on what is really there, plus a few imagined variations.
        let step = max(1, universe.count / 24)
        let sample = stride(from: 0, to: universe.count, by: step).map { universe[$0] }
        let probes = (sample + used.prefix(3).flatMap { [examples[$0].input] + examples[$0].input.variations() }).map(Evaluator.init)
        let members = groups.map { $0.members.map { examples[$0].input } }
        func guards(_ mine: [Record], rejecting: [Record]) -> [Weighted<Condition>] { Condition.learn(mine, rejecting: rejecting, universe: universe, alwaysCost: alwaysCost, hints: model) }
        let alone = members.indices.map { g in guards(members[g], rejecting: members.indices.filter { $0 != g }.flatMap { members[$0] } + negatives) }
        var final = alone, special = Set<Int>(), left: [[Weighted<Condition>]] = []
        for g in groups.indices where alone[g].isEmpty {
            // Nothing sets this group apart from all the others. If the others can each be told apart, this is the
            // broad rule and they are its exceptions: "everything goes to Bills, except what comes from Globex".
            let excused = members.indices.filter { $0 != g && !alone[$0].isEmpty }
            var no: [[Weighted<Condition>]] = []
            if !negatives.isEmpty { let shown = members.flatMap { $0 }, all = guards(negatives, rejecting: shown)
                no = all.isEmpty ? negatives.map { guards([$0], rejecting: shown) } : [all]; if no.contains(where: \.isEmpty) { no = [] } }
            let mine = guards(members[g], rejecting: members.indices.filter { $0 != g && !excused.contains($0) }.flatMap { members[$0] } + (no.isEmpty ? negatives : []))
            guard !mine.isEmpty else { continue }
            func claims(_ r: Record) -> Bool { mine.contains { $0.value.holds(r) } }
            final[g] = mine; for h in excused where members[h].contains(where: claims) { special.insert(h) }
            if negatives.contains(where: claims) { left = no }
        }
        var rules: [Rule] = []
        for (g, group) in groups.enumerated() {
            guard !final[g].isEmpty else { unexplained += group.members; continue }
            rules.append(Rule(conditions: final[g], programs: Weighted.posterior(group.space.best(beam, model, probes: probes)),
                              examples: group.members, log10Size: group.space.log10Size, exception: special.contains(g) ? true : nil))
        }
        let refused = used.filter { examples[$0].output == nil }
        for c in left { rules.append(Rule(conditions: c, programs: [], examples: refused.filter { i in c.contains { $0.value.holds(examples[i].input) } }, log10Size: 0, exception: true)) }
        // A broad rule that keeps meeting exceptions will meet another one. Count the kinds of surprise in its territory.
        for i in rules.indices {
            let own = Set(rules[i].examples)
            let inside = used.filter { j in !own.contains(j) && rules[i].conditions.contains { $0.weight > 0.05 && $0.value.holds(examples[j].input) } }
            let kinds = Set(inside.map { j in rules.firstIndex { $0.examples.contains(j) } ?? -1 }).count
            if kinds > 0 { rules[i].surprise = (Double(kinds) + 1) / Double(own.count + inside.count + 1) }
        }
        return (RuleSet(rules: rules, unexplained: unexplained), unexplained)
    }

    /// 0...1: how far a record's numbers sit towards the ends of the collection.
    static func novelty(_ r: Record, _ all: [Record]) -> Double {
        var n = 0.0, c = 0.0
        for (f, v) in r.fields {
            guard let x = Amount.parse(v)?.value else { continue }
            let xs = all.prefix(200).compactMap { $0[f].flatMap(Amount.parse)?.value }
            guard let lo = xs.min(), let hi = xs.max(), hi > lo else { continue }
            n += abs((x - lo) / (hi - lo) - 0.5) * 2; c += 1
        }
        return c > 0 ? n / c : 0
    }

    /// The most informative thing to ask about, or nil when nothing is worth interrupting for.
    public static func question(_ rules: RuleSet, _ records: [Record], known: [Example] = [], threshold: Double = 0.45) -> Question? {
        var best: Question?, bestRank = 0.0
        let seen = Set(known.map(\.input))
        for (i, r) in records.enumerated() where !seen.contains(r) {
            let p = rules.predict(r)
            guard p.rule != nil, p.entropy > threshold else { continue }
            // Between equally open questions, prefer the case least like anything already seen.
            let rank = p.entropy + 0.25 * novelty(r, records)
            guard rank > bestRank else { continue }
            let options = ([Question.Option(output: p.output, weight: p.confidence)]
                + p.alternatives.map { .init(output: $0.output, weight: $0.weight) }).filter { $0.weight > 0.03 }.prefix(3)
            guard options.count > 1 || p.doubt > 0.2 else { continue }
            bestRank = rank
            best = Question(record: r, index: i, options: Array(options), information: p.entropy)
        }
        return best
    }
}
