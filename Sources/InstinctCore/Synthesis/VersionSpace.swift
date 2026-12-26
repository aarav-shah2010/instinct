import Foundation

/// Every program in the language that is consistent with the examples so far, held compactly as a graph.
///
/// Nodes are positions in the output (one per example); an edge carries the atoms that produce the text
/// between two positions. A path from start to end is a program. Learning from another example is graph
/// intersection, so the set can only shrink: a correction can never bring back something already ruled out.
public struct VersionSpace: Sendable {
    struct Edge: Sendable { var to: Int; var atoms: [Atom]; var brokenLetters: Double; var brokenDigits: Double }
    var edges: [[Edge]]          // indexed by node; nodes are topologically ordered
    var end: Int
    var ariths: [Arithmetic]
    var isEmptyGraph: Bool

    public static let maxOutput = 160

    public init(_ example: Record, _ output: String) {
        let out = Array(output), n = out.count
        ariths = Arithmetic.enumerate(example, output)
        guard n > 0, n <= Self.maxOutput else {
            // Clearing a cell is a legitimate thing to demonstrate.
            edges = n == 0 ? [[]] : []; end = 0; isEmptyGraph = n != 0; return
        }
        isEmptyGraph = false
        var spans: [Int: [Atom]] = [:]
        let e = Evaluator(example)
        var positions: [Character: [Int]] = [:]
        for (i, c) in out.enumerated() { positions[c, default: []].append(i) }
        AtomEnumerator.all(e) { atom, value in
            let v = Array(value)
            guard let first = v.first, v.count <= n, let starts = positions[first] else { return }
            // One lonely letter matches everywhere and means nothing.
            if v.count == 1, first.isLetter {
                switch atom.transform { case .initial: break; default: if example[atom.field]?.count != 1 { return } }
            }
            next: for s in starts where s + v.count <= n {
                for k in 1..<max(1, v.count) where k < v.count && out[s + k] != v[k] { continue next }
                spans[s * (n + 1) + s + v.count, default: []].append(.field(atom))
            }
        }
        func cut(_ i: Int, _ test: (Character) -> Bool) -> Double { i > 0 && i < n && test(out[i - 1]) && test(out[i]) ? 0.5 : 0 }
        var g = [[Edge]](repeating: [], count: n + 1)
        for i in 0..<n {
            for j in (i + 1)...n {
                let atoms = [Atom.const(String(out[i..<j]))] + (spans[i * (n + 1) + j] ?? [])
                g[i].append(Edge(to: j, atoms: atoms,
                                 brokenLetters: cut(i, \.isLetter) + cut(j, \.isLetter),
                                 brokenDigits: cut(i, \.isNumber) + cut(j, \.isNumber)))
            }
        }
        edges = g; end = n
    }

    private init(edges: [[Edge]], end: Int, ariths: [Arithmetic], isEmptyGraph: Bool) {
        self.edges = edges; self.end = end; self.ariths = ariths; self.isEmptyGraph = isEmptyGraph
    }

    public var isEmpty: Bool { isEmptyGraph && ariths.isEmpty }

    /// Programs consistent with both.
    public func intersecting(_ other: VersionSpace, example: Record, output: String) -> VersionSpace {
        let math = ariths.filter { $0.evaluate(example) == output }
        guard !isEmptyGraph, !other.isEmptyGraph else { return VersionSpace(edges: [], end: 0, ariths: math, isEmptyGraph: true) }
        if end == 0 || other.end == 0 {
            return VersionSpace(edges: [[]], end: 0, ariths: math, isEmptyGraph: !(end == 0 && other.end == 0))
        }
        // Index the other graph: node -> atom -> targets.
        var index = [[Atom: [Int]]](repeating: [:], count: other.edges.count)
        for (n, es) in other.edges.enumerated() { for (k, e) in es.enumerated() { for a in e.atoms { index[n][a, default: []].append(k) } } }

        let width = other.edges.count
        var out: [Int: [Int: Edge]] = [0: [:]]
        var frontier: Set<Int> = [0], queue = [0], seen: Set<Int> = [0]
        while let key = queue.popLast() {
            frontier.remove(key)
            let a = key / width, b = key % width
            var row: [Int: Edge] = [:]
            guard !index[b].isEmpty else { continue }
            for e in edges[a] {
                for atom in e.atoms {
                    guard let hits = index[b][atom] else { continue }
                    for k in hits {
                        let f = other.edges[b][k]
                        // Both must finish together or neither.
                        if (e.to == end) != (f.to == other.end) { continue }
                        let to = e.to * width + f.to
                        if row[to] == nil {
                            row[to] = Edge(to: to, atoms: [], brokenLetters: max(e.brokenLetters, f.brokenLetters),
                                           brokenDigits: max(e.brokenDigits, f.brokenDigits))
                        }
                        row[to]!.atoms.append(atom)
                        if seen.insert(to).inserted { queue.append(to); frontier.insert(to) }
                    }
                }
            }
            out[key] = row
        }
        // Keep only nodes that can still reach the end, renumbered in order (keys sort topologically).
        let goal = end * width + other.end
        guard seen.contains(goal) else { return VersionSpace(edges: [], end: 0, ariths: math, isEmptyGraph: true) }
        var alive: Set<Int> = [goal]
        for key in out.keys.sorted(by: >) where key != goal {
            if out[key]!.values.contains(where: { alive.contains($0.to) }) { alive.insert(key) }
        }
        guard alive.contains(0) else { return VersionSpace(edges: [], end: 0, ariths: math, isEmptyGraph: true) }
        let order = alive.sorted(), number = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let g: [[Edge]] = order.map { key in
            (out[key] ?? [:]).values.filter { alive.contains($0.to) }.map { var e = $0; e.to = number[$0.to]!; return e }
                .sorted { $0.to < $1.to }
        }
        return VersionSpace(edges: g, end: number[goal]!, ariths: math, isEmptyGraph: false)
    }

    private final class Path { let atom: Atom, next: Path?; init(_ a: Atom, _ n: Path?) { atom = a; next = n } }

    /// The `k` cheapest programs, cheapest first.
    ///
    /// Many atoms are different spellings of the same thing. Given `probes`, atoms that agree on every probe are
    /// merged, so the shortlist holds different *behaviours* and doubt stays honest.
    public func best(_ limit: Int, _ model: CostModel, probes: [Evaluator] = [], atomsPerEdge: Int = 12) -> [(Program, Double)] {
        let k = probes.isEmpty ? limit : limit * 3
        var found: [(Program, Double)] = ariths.map { (.arithmetic($0), model.cost(.arithmetic($0))) }
        if !isEmptyGraph {
            if end == 0 { found.append((.concat([]), 0.5)) } else {
                var priced: [Atom: Double] = [:]
                func price(_ a: Atom) -> Double { if let c = priced[a] { return c }; let c = model.cost(a); priced[a] = c; return c }
                var signatures: [FieldAtom: Int] = [:]
                func signature(_ a: Atom) -> Int {
                    guard case .field(let f) = a else { return 0 }
                    if let s = signatures[f] { return s }
                    var h = Hasher(); for p in probes { h.combine(p.value(f)) }
                    let s = h.finalize(); signatures[f] = s; return s
                }
                func merged(_ o: [(Double, Atom)]) -> [(Double, Atom)] {
                    guard !probes.isEmpty, o.count > 1 else { return o }
                    // Score a behaviour by its simplest spelling. Adding spellings up would favour whatever can be
                    // written in the most ways, which is the opposite of preferring simple explanations.
                    var by: [Int: (Double, Atom)] = [:]
                    for (c, a) in o { let s = signature(a); if c < (by[s]?.0 ?? .infinity) { by[s] = (c, a) } }
                    return Array(by.values)
                }
                let bl = model.weight("broken.letters"), bd = model.weight("broken.digits")
                typealias Partial = (cost: Double, path: Path?)
                // free: any atom may come next; field: the previous atom was literal, so literal may not follow.
                var free = [[Partial]](repeating: [], count: edges.count), field = free
                free[end] = [(0, nil)]; field[end] = [(0, nil)]
                for n in stride(from: edges.count - 1, through: 0, by: -1) where n != end {
                    var consts: [(Double, Atom, Path?)] = [], fields = consts
                    for e in edges[n] {
                        var plain: Set<FieldAtom>?
                        func atomSet(_ e: Edge) -> Set<FieldAtom> {
                            if let plain { return plain }
                            let s = Set(e.atoms.compactMap { a -> FieldAtom? in if case .field(let f) = a, f.transform == .identity { f } else { nil } })
                            plain = s; return s
                        }
                        let extra = e.brokenLetters * bl + e.brokenDigits * bd
                        var options: [(Double, Atom)] = []
                        for a in e.atoms {
                            if case .const = a { for p in field[e.to] { consts.append((price(a) + extra + p.cost, a, p.path)) } }
                            else if case .field(let f) = a {
                                // Reshaping that changed nothing in any example is possible, but needs paying for.
                                // Padding is exempt: "20" says nothing about how "7" should be written.
                                var idle = 0.0
                                if f.transform != .identity, atomSet(e).contains(FieldAtom(f.field, f.extract)) { if case .pad = f.transform {} else { idle = 1.4 } }
                                options.append((price(a) + idle, a))
                            }
                        }
                        options = merged(options)
                        if options.count > atomsPerEdge { options.sort { $0.0 < $1.0 }; options.removeLast(options.count - atomsPerEdge) }
                        for (c, a) in options { for p in free[e.to] { fields.append((c + extra + p.cost, a, p.path)) } }
                    }
                    fields.sort { $0.0 < $1.0 }
                    let top = fields.prefix(k)
                    field[n] = top.map { ($0.0, Path($0.1, $0.2)) }
                    consts.sort { $0.0 < $1.0 }
                    free[n] = (Array(top) + consts.prefix(k)).sorted { $0.0 < $1.0 }.prefix(k).map { ($0.0, Path($0.1, $0.2)) }
                }
                for p in free[0] {
                    var atoms: [Atom] = [], cur = p.path
                    while let c = cur { atoms.append(c.atom); cur = c.next }
                    found.append((.concat(atoms), p.cost))
                }
            }
        }
        found.sort { $0.1 < $1.1 }
        guard !probes.isEmpty else { return Array(found.prefix(limit)) }
        var slot: Set<[String?]> = [], out: [(Program, Double)] = []
        for (p, c) in found {
            let does = probes.map(p.evaluate)
            if slot.insert(does).inserted { out.append((p, c)) }
        }
        return Array(out.prefix(limit))
    }

    /// log10 of the number of distinct derivations left. This is what the app draws as light.
    public var log10Size: Double {
        guard !isEmptyGraph else { return ariths.isEmpty ? -.infinity : log10(Double(ariths.count)) }
        guard end > 0 else { return 0 }
        var free = [Double](repeating: 0, count: edges.count), field = free
        free[end] = 1; field[end] = 1
        for n in stride(from: edges.count - 1, through: 0, by: -1) where n != end {
            for e in edges[n] {
                let hasConst = e.atoms.contains { if case .const = $0 { true } else { false } }
                let f = Double(e.atoms.count - (hasConst ? 1 : 0)) * free[e.to]
                field[n] += f; free[n] += f + (hasConst ? field[e.to] : 0)
            }
        }
        return log10(max(1, free[0] + Double(ariths.count)))
    }
}
