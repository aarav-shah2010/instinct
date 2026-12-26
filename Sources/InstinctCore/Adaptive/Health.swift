import Foundation

/// How a skill has been doing lately, from its own runs only.
public struct Health: Codable, Hashable, Sendable {
    public struct Event: Codable, Hashable, Sendable {
        public enum Kind: String, Codable, Sendable { case success, corrected, failed, unsure }
        public var date: Date, kind: Kind
        /// What the item looked like and what went wrong, coarse enough to group.
        public var pattern: String
        public init(date: Date = Date(), kind: Kind, pattern: String = "") { self.date = date; self.kind = kind; self.pattern = pattern }
    }
    public var events: [Event] = []
    public init() {}
    public enum Status: String, Codable, Sendable { case new, healthy, slipping, outdated }

    public mutating func log(_ e: Event) { events.append(e); if events.count > 400 { events.removeFirst(events.count - 400) } }

    /// Probability that recent items go wrong more often than earlier ones did.
    public var driftProbability: Double {
        guard events.count >= 12 else { return 0 }
        let k = min(20, events.count / 2), recent = events.suffix(k), old = events.dropLast(k)
        func beta(_ e: ArraySlice<Event>) -> (Double, Double) {
            let bad = Double(e.filter { $0.kind != .success }.count) + 0.5, n = Double(e.count) + 1, m = bad / n
            return (m, m * (1 - m) / (n + 1)) }
        let (a, va) = beta(recent), (b, vb) = beta(old)
        let z = (a - b) / (va + vb).squareRoot()
        return 0.5 * erfc(-z / 2.0.squareRoot())
    }

    public var status: Status {
        guard events.count >= 5 else { return .new }
        let recent = events.suffix(min(20, max(5, events.count / 2)))
        let bad = Double(recent.filter { $0.kind != .success }.count) / Double(recent.count)
        if bad >= 0.5, driftProbability > 0.95 || events.count < 12 { return .outdated }
        return driftProbability > 0.95 && bad > 0.15 ? .slipping : .healthy
    }

    /// The same problem, three times or more.
    public var recurring: [(pattern: String, count: Int)] {
        Dictionary(grouping: events.suffix(100).filter { $0.kind != .success && !$0.pattern.isEmpty }, by: \.pattern)
            .map { ($0.key, $0.value.count) }.filter { $0.1 >= 3 }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }

    public static func pattern(_ r: Record?, _ reason: String) -> String {
        guard let r else { return reason }
        if let e = r["ext"], !e.isEmpty { return ".\(e.lowercased()) files named like “\(Predicate.shape(r["name"] ?? ""))”: \(reason)" }
        return reason
    }
}

/// When skills get used, from explicit runs only. Suggests; never starts anything.
public struct Habits: Codable, Sendable {
    public struct Use: Codable, Hashable, Sendable { public var skill: UUID, date: Date }
    public private(set) var uses: [Use] = []
    public init() {}
    public mutating func log(_ s: UUID, _ d: Date = Date()) { uses.append(Use(skill: s, date: d)); if uses.count > 2000 { uses.removeFirst(uses.count - 2000) } }

    static func slot(_ d: Date) -> (hour: Int, weekday: Int) {
        let c = Calendar.current.dateComponents([.hour, .weekday], from: d); return ((c.hour ?? 0) / 3, c.weekday ?? 1) }

    /// Naive Bayes over time of day, weekday and what was just run, with older uses fading.
    public func likely(at now: Date = Date(), halfLife: Double = 30) -> [(UUID, Double)] {
        guard !uses.isEmpty else { return [] }
        let here = Self.slot(now), last = uses.last.flatMap { now.timeIntervalSince($0.date) < 1800 ? $0.skill : nil }
        var total: [UUID: Double] = [:], hour: [UUID: Double] = [:], day: [UUID: Double] = [:], after: [UUID: Double] = [:], sum = 0.0, afterSum = 0.0
        for (i, u) in uses.enumerated() {
            let w = pow(0.5, now.timeIntervalSince(u.date) / 86400 / halfLife), s = Self.slot(u.date)
            total[u.skill, default: 0] += w; sum += w
            if s.hour == here.hour { hour[u.skill, default: 0] += w }
            if s.weekday == here.weekday { day[u.skill, default: 0] += w }
            if let last, i > 0, uses[i - 1].skill == last, u.date.timeIntervalSince(uses[i - 1].date) < 1800 { after[u.skill, default: 0] += w; afterSum += w }
        }
        let k = Double(total.count)
        let raw = total.map { id, n -> (UUID, Double) in
            var p = Foundation.log((n + 0.5) / (sum + 0.5 * k)) + Foundation.log(((hour[id] ?? 0) + 0.4) / (n + 3.2)) + Foundation.log(((day[id] ?? 0) + 0.4) / (n + 2.8))
            if last != nil { p += Foundation.log(((after[id] ?? 0) + 0.5) / (afterSum + 0.5 * k)) }
            return (id, p)
        }
        let m = raw.map(\.1).max()!, z = raw.reduce(0) { $0 + exp($1.1 - m) }
        return raw.map { ($0.0, exp($0.1 - m) / z) }.sorted { $0.1 > $1.1 }
    }

    /// Skills regularly run back to back, which could be one command.
    public func chains(minimum: Int = 3, within: TimeInterval = 600) -> [[UUID]] {
        var pairs: [[UUID]: Int] = [:], from: [UUID: Int] = [:]
        for (a, b) in zip(uses, uses.dropFirst()) {
            from[a.skill, default: 0] += 1
            if a.skill != b.skill, b.date.timeIntervalSince(a.date) <= within { pairs[[a.skill, b.skill], default: 0] += 1 }
        }
        let strong = pairs.filter { $0.value >= minimum && Double($0.value) >= 0.6 * Double(from[$0.key[0]] ?? 1) }.keys
        var out: [[UUID]] = []
        for p in strong where !strong.contains(where: { $0[1] == p[0] }) {
            var c = p; while let n = strong.first(where: { $0[0] == c.last! && !c.contains($0[1]) }) { c.append(n[1]) }
            out.append(c)
        }
        return out.sorted { $0.count > $1.count }
    }
}
