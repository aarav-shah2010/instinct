import Foundation

/// Stand-ins for a desktop, used by the tests, the benchmark and the built-in demonstrations.
public final class SimulatedWindows: WindowSystem {
    public var state: [WindowState]
    /// Apps that refuse to be narrower than this.
    public var minimumWidth: [String: Double] = [:]
    public init(_ s: [WindowState]) { state = s }
    public func windows() throws -> [WindowState] { state }
    public func place(app: String, index: Int, frame: UnitRect, display: Int) throws -> UnitRect {
        let mine = state.indices.filter { state[$0].app == app }
        guard mine.indices.contains(index) else { throw InstinctError.notFound("No such window.") }
        var f = frame; f.w = max(f.w, minimumWidth[app] ?? 0)
        state[mine[index]].frame = f; state[mine[index]].display = display; return f
    }
}

public final class SimulatedApp: UIDriver {
    public var nodes: [UINode], values: [Int: String] = [:], log: [UIAction] = [], submitted: [[String: String]] = []
    /// Pressing the element with this label records the form and clears it.
    public var submitLabel = "Add"
    public init(_ n: [ElementPrint], secure: Set<Int> = []) { nodes = n.enumerated().map { UINode(id: $0, print: $1, isSecure: secure.contains($0)) } }
    public func elements(app: String) throws -> [UINode] { nodes }
    public func value(of n: UINode, app: String) -> String? { values[n.id] }
    public func perform(_ a: UIAction, on n: UINode?, app: String) throws {
        log.append(a)
        if case .enter(_, let t) = a, let n { values[n.id] = t }
        if case .press = a, let n, n.print.label == submitLabel || n.print.identifier == "submit-row" {
            submitted.append(Dictionary(nodes.compactMap { v in values[v.id].map { (v.print.identifier.isEmpty ? v.print.label : v.print.identifier, $0) } }, uniquingKeysWith: { a, _ in a }))
            values = [:] }
    }
}
