import SwiftUI
import InstinctCore
import InstinctMac

/// A borderless window that floats over everything and takes typing without stealing the app you are in.
final class FloatingPanel: NSPanel {
    init<V: View>(_ v: V, size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        isFloatingPanel = true; level = .floating; collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; isOpaque = false; backgroundColor = .clear; hasShadow = true; isMovableByWindowBackground = true; hidesOnDeactivate = false
        // A hosting controller lets the panel grow and shrink with what is in it.
        let h = NSHostingController(rootView: v); h.sizingOptions = [.preferredContentSize]; contentViewController = h }
    override var canBecomeKey: Bool { true }
}

struct Glass: ViewModifier { var radius: CGFloat
    func body(content: Content) -> some View { content.background { ZStack { Material(); Ink.deep.opacity(0.93) }.clipShape(RoundedRectangle(cornerRadius: radius)) }.overlay(RoundedRectangle(cornerRadius: radius).stroke(Ink.paper.opacity(0.16))).clipShape(RoundedRectangle(cornerRadius: radius)) }
    struct Material: NSViewRepresentable { func makeNSView(context: Context) -> NSVisualEffectView { let v = NSVisualEffectView(); v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active; return v }; func updateNSView(_ v: NSVisualEffectView, context: Context) {} } }

/// Say or type what you want. The strands draw together as it becomes clear which skill you mean.
struct Palette: View {
    @Environment(AppModel.self) private var app; var close: () -> Void
    @State private var text = ""; @State private var decision = Router.Decision.none; @State private var plan: Plan?; @State private var chosen: Skill?; @State private var report: RunReport?; @State private var said: String?; @State private var listening = false; @State private var level: Float = 0; @State private var listener = Listener(); @State private var busy = false
    @FocusState private var focus: Bool
    private var options: [Skill] { let ids: [UUID] = switch decision { case .run(let i, _): [i]; case .ask(let a): a; case .none: text.isEmpty ? app.likely : [] }; return ids.compactMap { i in app.skills.first { $0.id == i } } }
    private var light: Light { var d = 1.0; if case .run(_, let p) = decision { d = 1 - p } else if case .ask = decision { d = 0.6 }; if chosen != nil { d = 0.05 }; if report != nil { d = 0 }
        return Light(doubt: text.isEmpty && chosen == nil ? 0.9 : d, pins: chosen != nil ? 2 : options.isEmpty ? 0 : 1, energy: busy ? 1 : listening ? 0.3 + Double(level) : 0.3, seed: 3.7, height: 0.26) }
    var body: some View { VStack(spacing: 0) {
        LightView(light: light).frame(height: 104).padding(.bottom, -8)
        HStack(spacing: 12) {
            TextField("", text: $text, prompt: Text(listening ? "Listening" : "What should I do?").foregroundStyle(Ink.mist)).textFieldStyle(.plain).font(.wide(22, .medium)).focused($focus).onSubmit(go).onExitCommand(perform: close).onChange(of: text) { think() }
            Button { listen() } label: { Image(systemName: listening ? "waveform" : "mic").font(.system(size: 16, weight: .medium)).foregroundStyle(listening ? Ink.rose : Ink.mist).frame(width: 30, height: 30) }.buttonStyle(.plain).accessibilityLabel(listening ? "Stop listening" : "Speak") }.padding(.horizontal, 24).padding(.bottom, 16)
        if chosen != nil || !options.isEmpty || said != nil || !text.isEmpty { Rectangle().fill(Ink.line).frame(height: 1); answer.padding(.horizontal, 24).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading) }
    }.frame(width: 620).modifier(Glass(radius: 14)).foregroundStyle(Ink.paper).preferredColorScheme(.light).onAppear { focus = true } }
    @ViewBuilder private var answer: some View {
        if let s = said { HStack { Text(s).font(.system(size: 14)); Spacer(); if let r = report, r.canUndo { Button("Undo") { if (try? app.studio.runner.undo(r.id, windows: MacWindows())) != nil { said = "Everything is back where it was."; report = nil; app.reload() } }.buttonStyle(Quiet()) } } }
        else if let c = chosen, let p = plan { HStack(alignment: .firstTextBaseline) { VStack(alignment: .leading, spacing: 3) { Text(c.name).font(.system(size: 15, weight: .semibold)); Text(summary(p)).font(.system(size: 13)).foregroundStyle(Ink.mist) }; Spacer(); Button("Preview") { app.open(c); close() }.buttonStyle(Quiet()); if !p.ready.filter({ $0.operation != nil }).isEmpty { Button("Run") { run(c, p) }.buttonStyle(Primary()) } } }
        else if options.isEmpty { Text("I have not been taught that. Open Instinct to show me.").font(.system(size: 14)).foregroundStyle(Ink.mist) }
        else { VStack(alignment: .leading, spacing: 4) { if options.count > 1 || text.isEmpty { Text(text.isEmpty ? "You often do this about now" : "Which one do you mean?").font(.system(size: 12)).foregroundStyle(Ink.mist) }
            ForEach(options) { s in Button { choose(s) } label: { HStack(spacing: 12) { Mark(light: .forSkill(s.id, doubt: app.doubt(s), pins: s.exampleCount)).frame(width: 40, height: 22); Text(s.name).font(.system(size: 15, weight: .medium)); Spacer() }.padding(.vertical, 5).contentShape(Rectangle()) }.buttonStyle(.plain) } } } }
    private func summary(_ p: Plan) -> String { let n = p.ready.filter { $0.operation != nil }.count, h = p.needsAttention.count, l = p.items.filter { $0.status == .leave }.count
        if n == 0 { return h > 0 ? "\(h) need a look first" : "Nothing to do right now" }; return "\(n) ready" + (h > 0 ? ", \(h) held back" : "") + (l > 0 ? ", \(l) left alone" : "") }
    private func think() { said = nil; report = nil; chosen = nil; plan = nil; let t = text; guard t.count > 1 else { decision = .none; return }
        let s = app.studio; DispatchQueue.global(qos: .userInitiated).async { let d = s.route(t); DispatchQueue.main.async { if text == t { withAnimation(.smooth) { decision = d } } } } }
    private func go() { if let c = chosen, let p = plan { if !p.ready.filter({ $0.operation != nil }).isEmpty { run(c, p) } } else if let s = options.first, options.count == 1 { choose(s) } }
    private func choose(_ s: Skill) {
        if !text.isEmpty, case .ask = decision { app.studio.feedback(text, s.id, meant: true) }
        if case .chain = s.body { busy = true; app.runChain(s) { said = $0; busy = false }; return }
        do { plan = try app.studio.plan(s, windows: MacWindows(only: s.permissions.apps)); chosen = s
            if case .sequence(let q) = s.body, !q.inputs.isEmpty { app.open(s); close() } } catch { said = error.localizedDescription } }
    private func run(_ s: Skill, _ p: Plan) { busy = true; let st = app.studio; st.runner.stopSwitch.reset()
        DispatchQueue.global(qos: .userInitiated).async { let r = Result { try st.runner.run(p, windows: MacWindows(only: p.skill.permissions.apps), ui: MacDriver()) }; if case .success(let x) = r { st.finished(p, x) }
            DispatchQueue.main.async { busy = false; switch r { case .success(let x): report = x; said = "\(x.done) done" + (x.failures.isEmpty ? "." : ". \(x.failures[0])"); case .failure(let e): said = e.localizedDescription }; app.reload() } } }
    private func listen() { if listening { listener.stop(); listening = false; return }; listening = true; listener.start(level: { level = $0 }, text: { t, final in text = t; if final { listening = false; go() } }, failed: { said = $0; listening = false }) }
}

/// Floats in the corner while you demonstrate.
struct TeachHUD: View { @Environment(AppModel.self) private var app
    var body: some View { if let w = app.watching { @Bindable var w = w
        VStack(alignment: .leading, spacing: 0) {
            LightView(light: Light(doubt: 0.95 - min(0.6, Double(w.seen.count) * 0.22), pins: min(8, w.seen.count), energy: 0.5, seed: 1.9, height: 0.28)).frame(height: 96).padding(.bottom, -14)
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) { Text("Watching \(w.title)").font(.wide(16)).lineLimit(1); Text(w.hint).font(.system(size: 13)).foregroundStyle(Ink.mist).fixedSize(horizontal: false, vertical: true) }
                ForEach(w.seen.suffix(5)) { s in VStack(alignment: .leading, spacing: 1) { if !s.before.isEmpty { Text(s.before).font(.system(size: 12)).foregroundStyle(Ink.mist).lineLimit(1).truncationMode(.middle) }; Text(s.after).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle) }.transition(.opacity.combined(with: .move(edge: .bottom))) }
                if w.seen.count > 5 { Text("and \(w.seen.count - 5) more").font(.system(size: 12)).foregroundStyle(Ink.mist) }
                TextField("", text: $w.narration, prompt: Text("Say why, if it helps: “by month, then client”").foregroundStyle(Ink.mist)).textFieldStyle(.plain).font(.system(size: 13)).padding(10).background(RoundedRectangle(cornerRadius: 10).fill(Ink.fill)).accessibilityLabel("Explain what you are doing")
                HStack { Button("Discard") { app.discardWatching() }.buttonStyle(Quiet(tint: Ink.mist)); Spacer(); Button("Finish") { app.finishWatching() }.buttonStyle(Primary()).disabled(w.seen.isEmpty) }
            }.padding(.horizontal, 20).padding(.bottom, 18)
        }.frame(width: 360).modifier(Glass(radius: 14)).foregroundStyle(Ink.paper).preferredColorScheme(.light) } }
}
