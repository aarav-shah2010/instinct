import Foundation

/// A rectangle as fractions of the usable screen, origin top-left.
public struct UnitRect: Codable, Hashable, Sendable {
    public var x, y, w, h: Double
    public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }

    /// People aim for halves and thirds and miss by a few pixels. Learn what they aimed for.
    public func snapped(tolerance: Double = 0.02) -> UnitRect {
        let stops = [0, 1.0 / 4, 1.0 / 3, 1.0 / 2, 2.0 / 3, 3.0 / 4, 1.0]
        func s(_ v: Double) -> Double { stops.min { abs($0 - v) < abs($1 - v) }.flatMap { abs($0 - v) <= tolerance ? $0 : nil } ?? v }
        let l = s(x), t = s(y), r = s(x + w), b = s(y + h)
        return UnitRect(x: l, y: t, w: r - l, h: b - t)
    }
    public func distance(_ o: UnitRect) -> Double { max(abs(x - o.x), abs(y - o.y), abs(x + w - o.x - o.w), abs(y + h - o.y - o.h)) }

    public var spoken: String {
        func f(_ v: Double) -> String {
            for (n, s) in [(1.0, "full"), (0.5, "half"), (1.0 / 3, "third"), (2.0 / 3, "two thirds"), (0.25, "quarter"), (0.75, "three quarters")] where abs(v - n) < 0.005 { return s }
            return "\(Int((v * 100).rounded()))%"
        }
        let side = x < 0.01 && w < 0.99 ? "left " : x + w > 0.99 && w < 0.99 ? "right " : w > 0.99 ? "" : "middle "
        let vert = h > 0.99 ? "" : y < 0.01 ? "top " : y + h > 0.99 ? "bottom " : ""
        return w > 0.99 && h > 0.99 ? "full screen" : (vert + side + f(w)) + (h > 0.99 ? "" : " × \(f(h)) height")
    }
}

public struct WindowState: Codable, Hashable, Sendable {
    public var app: String        // bundle identifier
    public var appName: String
    public var title: String
    public var frame: UnitRect
    public var display: Int
    public init(app: String, appName: String, title: String, frame: UnitRect, display: Int = 0) {
        self.app = app; self.appName = appName; self.title = title; self.frame = frame; self.display = display }
}

public protocol WindowSystem: AnyObject {
    func windows() throws -> [WindowState]
    /// Moves the nth window of the app (front to back). Returns the frame it ended up with.
    func place(app: String, index: Int, frame: UnitRect, display: Int) throws -> UnitRect
}

public struct WindowSkill: Codable, Hashable, Sendable {
    public struct Slot: Codable, Hashable, Sendable {
        public var app: String, appName: String, index: Int, frame: UnitRect, display: Int
    }
    public var slots: [Slot]

    public static func learn(before: [WindowState], after: [WindowState]) throws -> WindowSkill {
        func indexed(_ w: [WindowState]) -> [String: [WindowState]] { Dictionary(grouping: w, by: \.app) }
        let b = indexed(before)
        var slots: [Slot] = []
        for (app, now) in indexed(after).sorted(by: { $0.key < $1.key }) {
            var pool = b[app] ?? []
            for (i, w) in now.enumerated() {
                let was = pool.firstIndex { $0.title == w.title }.map { pool.remove(at: $0) }
                if let was, was.display == w.display, was.frame.distance(w.frame) < 0.005 { continue }
                slots.append(Slot(app: app, appName: w.appName, index: i, frame: w.frame.snapped(), display: w.display))
            }
        }
        guard !slots.isEmpty else { throw InstinctError.nothingLearned("No windows moved while you were teaching.") }
        return WindowSkill(slots: slots)
    }
}
