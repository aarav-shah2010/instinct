import Foundation

/// Learns *how this person tends to mean things* from skills they approve.
///
/// This is statistical adaptation, not neural training: one online gradient step on the weights of the
/// log-linear prior, raising the likelihood of the readings that turned out right. It changes only what is
/// guessed first next time. Existing skills keep the posterior they were approved with, so nothing already
/// learned can shift underneath anyone.
public enum PersonalPrior {
    /// - Parameters:
    ///   - first: the first example the skill was taught with, when most readings were still open.
    ///   - truth: the rules the user ended up approving.
    ///   - probes: other inputs, used to tell which early readings agree with the final one.
    public static func update(_ model: CostModel, first: Example, truth: RuleSet, probes: [Record], rate: Double = 0.5, decay: Double = 0.01) -> CostModel {
        var m = model; m.hints = [:]
        guard let out = first.output else { return m }
        let ranked = VersionSpace(first.input, out).best(64, m)
        guard ranked.count > 1 else { return m }
        let post = Weighted.posterior(ranked)
        let want = probes.map { r -> String? in truth.predict(r).output }
        guard zip(probes, want).contains(where: { $0.1 != nil && $0.0 != first.input }) else { return m }
        let evaluators = probes.map(Evaluator.init)
        var right = post.filter { p in zip(evaluators, want).allSatisfy { $1 == nil || p.value.evaluate($0) == $1 } }
        // The true reading may have been too unlikely to make the shortlist. That is exactly when there is most to learn.
        if right.isEmpty, let r = truth.rules.first(where: { $0.programs.first?.value.evaluate(first.input) == out }), let p = r.programs.first { right = [Weighted(p.value, 1)] }
        guard !right.isEmpty else { return m }
        func mean(_ ps: [Weighted<Program>]) -> [String: Double] {
            let z = ps.reduce(0) { $0 + $1.weight }; var e: [String: Double] = [:]
            for p in ps { for (f, v) in CostModel.features(p.value) where !f.hasPrefix("is.") { e[f, default: 0] += v * p.weight / z } }
            return e
        }
        let all = mean(post), good = mean(right)
        for f in m.personal.keys { m.personal[f]! *= 1 - decay }
        for f in Set(all.keys).union(good.keys) {
            let g = (all[f] ?? 0) - (good[f] ?? 0)
            guard abs(g) > 1e-3 else { continue }
            m.personal[f] = min(3, max(-3, (m.personal[f] ?? 0) + rate * g))
        }
        m.personal = m.personal.filter { abs($0.value) > 0.01 }
        return m
    }
}
