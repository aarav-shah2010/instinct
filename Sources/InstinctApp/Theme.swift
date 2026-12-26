import SwiftUI
import InstinctCore

enum Ink {
    static let deep = Color(red: 0.835, green: 0.886, blue: 0.863), sheet = Color(red: 0.984, green: 0.988, blue: 0.973)
    static let paper = Color(red: 0.063, green: 0.137, blue: 0.122), mist = Color(red: 0.251, green: 0.333, blue: 0.306), line = paper.opacity(0.16), fill = paper.opacity(0.07)
    static let cyan = Color(red: 0.141, green: 0.278, blue: 0.561), rose = Color(red: 0.62, green: 0.08, blue: 0.17), madder = Color(red: 0.769, green: 0.125, blue: 0.227), amber = Color(red: 0.46, green: 0.27, blue: 0.10), marigold = Color(red: 0.90, green: 0.60, blue: 0.07), mint = Color(red: 0.11, green: 0.50, blue: 0.43), umber = Color(red: 0.50, green: 0.30, blue: 0.17)
}
extension Font {
    static func wide(_ s: CGFloat, _ w: Font.Weight = .semibold) -> Font { grotesk ? .custom("Schibsted Grotesk", fixedSize: s).weight(w) : .system(size: s, weight: w) }
    /// The same typeface as the loom, registered for this app only.
    @MainActor private static let loaded = CTFontManagerRegisterFontsForURL(LoomHost.web.appendingPathComponent("fonts/SchibstedGrotesk.woff2") as CFURL, .process, nil)
    static var grotesk: Bool { MainActor.assumeIsolated { loaded } }
}

/// The pale ground everything sits on.
struct Ground: View { var body: some View { Ink.deep.ignoresSafeArea() } }

struct Primary: ButtonStyle { @Environment(\.isEnabled) var on
    func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 17).padding(.vertical, 9).foregroundStyle(.white).background(RoundedRectangle(cornerRadius: 8).fill(on ? Ink.madder : Color(red: 0.52, green: 0.60, blue: 0.565)).brightness(c.isPressed ? -0.08 : 0)).offset(y: c.isPressed ? 1 : 0).contentShape(Rectangle()) } }
struct Quiet: ButtonStyle { var tint = Ink.paper
    func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).padding(.vertical, 8).foregroundStyle(tint).background(RoundedRectangle(cornerRadius: 8).fill(Ink.sheet.opacity(c.isPressed ? 1 : 0.72)).stroke(Ink.paper.opacity(0.24))).offset(y: c.isPressed ? 1 : 0).contentShape(Rectangle()) } }

/// Text that is underlined in marigold while there is real doubt about it.
struct Certain: View { var text: String, confidence: Double, size: CGFloat = 13
    var body: some View { let sure = confidence > 0.9
        Text(text).underline(!sure, pattern: .dash, color: Ink.marigold).foregroundStyle(Ink.paper.opacity(sure ? 1 : 0.82)).font(.system(size: size, weight: .medium)).lineLimit(1).truncationMode(.middle) } }

/// A rule in words, with the parts that change drawn as dyed slots.
struct RuleText: View { var pieces: [Explain.Piece], size: CGFloat = 19
    var body: some View { Flow(spacing: 0, line: 7) { ForEach(Array(pieces.enumerated()), id: \.offset) { _, p in
        switch p {
        case .text(let s): Text(s.replacingOccurrences(of: " ", with: "\u{00A0}")).font(.system(size: size, weight: .regular)).foregroundStyle(Ink.mist)
        case .slot(let s): Text(s).font(.system(size: size - 1, weight: .semibold)).foregroundStyle(Ink.paper).padding(.horizontal, 9).padding(.vertical, 3).background(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(Ink.cyan.opacity(0.14))).overlay(alignment: .bottom) { Rectangle().fill(Ink.cyan).frame(height: 2.5) }.padding(.horizontal, 2)
        } } }.accessibilityElement(children: .combine) } }

struct Flow: Layout { var spacing: CGFloat, line: CGFloat
    private func rows(_ w: CGFloat, _ s: Subviews) -> [(CGPoint, CGSize)] { var out: [(CGPoint, CGSize)] = [], x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0
        for v in s { let z = v.sizeThatFits(.unspecified); if x > 0, x + z.width > w { x = 0; y += h + line; h = 0 }; out.append((CGPoint(x: x, y: y), z)); x += z.width + spacing; h = max(h, z.height) }; return out }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { let r = rows(p.width ?? .infinity, subviews); return CGSize(width: r.map { $0.0.x + $0.1.width }.max() ?? 0, height: r.map { $0.0.y + $0.1.height }.max() ?? 0) }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (v, r) in zip(subviews, rows(b.width, subviews)) { v.place(at: CGPoint(x: b.minX + r.0.x, y: b.minY + r.0.y), proposal: ProposedViewSize(r.1)) } } }
