import Foundation

extension URL {
    /// The true location, following every link. Foundation's `resolvingSymlinksInPath` drops `/private`,
    /// which makes the same folder look like two different ones. For paths that do not exist yet, the
    /// deepest existing ancestor is resolved.
    public var real: URL {
        if let p = realpath(path, nil) { defer { free(p) }; return URL(fileURLWithPath: String(cString: p)) }
        guard path != "/", !path.isEmpty else { return self }
        return deletingLastPathComponent().real.appendingPathComponent(lastPathComponent)
    }
}
