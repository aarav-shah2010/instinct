import SwiftUI
import InstinctCore
import InstinctMac

struct Root: View { @Environment(AppModel.self) private var app
    private var light: Light { switch app.screen {
        case .home: Light(doubt: 0.52, pins: 1, energy: 0.35, seed: 2.31, height: 0.24, centre: 0.33)
        case .skill(let id): app.skills.first { $0.id == id }.map { s in Light(doubt: app.doubt(s), pins: min(8, s.exampleCount), energy: 0.15, seed: Double(abs(s.id.uuidString.hashValueStable % 997)) / 40, height: 0.27, centre: 0.42) } ?? Light()
        case .lesson(let l): l.light
        case .activity, .settings: Light(doubt: 0.15, pins: 0, energy: 0.05, seed: 7, height: 0.2, centre: 0.4) } }
    /// Naming files happens on the loom itself, which draws its own threads.
    private var loom: Bool { if case .lesson(let l) = app.screen { l.onLoom } else { false } }
    private var tall: Bool { if case .home = app.screen { true } else { false } }
    var body: some View {
        ZStack(alignment: .top) {
            Ground()
            HStack(spacing: 0) {
                Sidebar().frame(width: 252)
                ZStack(alignment: .top) {
                    if !loom { LightView(light: light).frame(height: tall ? 460 : 240).mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)) }
                    stage.frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            if let e = app.error { Notice(text: e) { app.error = nil }.padding(.top, 18).transition(.move(edge: .top).combined(with: .opacity)) }
        }.ignoresSafeArea().preferredColorScheme(.light).foregroundStyle(Ink.paper).tint(Ink.cyan)
        .dropDestination(for: URL.self) { u, _ in guard let f = u.first else { return false }; app.teachHere(f); return true }
    }
    @ViewBuilder private var stage: some View { switch app.screen {
        case .home: Home()
        case .skill(let id): if let s = app.skills.first(where: { $0.id == id }) { SkillPage(skill: s).id("\(id)-\(s.version)") } else { Home() }
        case .lesson(let l): if l.onLoom { LoomView(lesson: l, app: app).id(l.id).padding(.top, 8) } else { LessonView(lesson: l).id(l.id) }
        case .activity: Activity()
        case .settings: Settings() } }
}

struct Notice: View { var text: String, close: () -> Void
    var body: some View { HStack(spacing: 14) { Text(text).font(.system(size: 13, weight: .medium)); Button("Dismiss", action: close).buttonStyle(.plain).foregroundStyle(Ink.mist) }.padding(.horizontal, 18).padding(.vertical, 11).background(Capsule().fill(Color(red: 0.96, green: 0.88, blue: 0.88)).stroke(Ink.rose.opacity(0.5))).frame(maxWidth: 640) } }

struct Sidebar: View { @Environment(AppModel.self) private var app
    private var current: UUID? { switch app.screen { case .skill(let i): i; case .lesson(let l): l.saved?.id; default: nil } }
    var body: some View { @Bindable var app = app
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 46)
            Button { app.go(.home) } label: { Text("Instinct").font(.wide(17, .bold)) }.buttonStyle(.plain).padding(.horizontal, 22).padding(.bottom, 16)
            if !app.skills.isEmpty { TextField("", text: $app.search, prompt: Text("Search skills").foregroundStyle(Ink.mist)).textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 8).background(Capsule().fill(Ink.fill)).padding(.horizontal, 14).padding(.bottom, 10) }
            ScrollView { LazyVStack(spacing: 2) {
                ForEach(app.shown) { s in Button { app.go(.skill(s.id)) } label: { row(s) }.buttonStyle(.plain) }
                if app.skills.isEmpty { Text("Skills you teach will live here.").font(.system(size: 13)).foregroundStyle(Ink.mist).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 4) }
                else if app.shown.isEmpty { Text("No skill matches “\(app.search)”.").font(.system(size: 13)).foregroundStyle(Ink.mist).padding(12) }
            }.padding(.horizontal, 10) }.scrollIndicators(.never)
            HStack(spacing: 18) { link("Activity") { app.go(.activity) }; link("Settings") { app.go(.settings) }; Spacer(); link("Import") { app.importSkill() } }.padding(.horizontal, 22).padding(.vertical, 18)
        }.background(Ink.sheet.opacity(0.45)).overlay(alignment: .trailing) { Rectangle().fill(Ink.line).frame(width: 1) } }
    private func link(_ t: String, _ f: @escaping () -> Void) -> some View { Button(t, action: f).buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.mist) }
    private func row(_ s: Skill) -> some View { let h = app.studio.health(s.id).status
        return HStack(spacing: 11) { Mark(light: .forSkill(s.id, doubt: s.approved ? app.doubt(s) : 1, pins: s.exampleCount)).frame(width: 40, height: 24)
            VStack(alignment: .leading, spacing: 1) { Text(s.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if !s.approved { Text("Waiting for your approval").font(.system(size: 11)).foregroundStyle(Ink.amber) } else if h == .slipping || h == .outdated { Text(h == .outdated ? "Needs a new lesson" : "Missing more often lately").font(.system(size: 11)).foregroundStyle(Ink.rose) }
                else if app.likely.contains(s.id) { Text("You often do this about now").font(.system(size: 11)).foregroundStyle(Ink.cyan) } }
            Spacer(minLength: 0) }
        .padding(.horizontal, 12).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 10).fill(current == s.id ? Ink.sheet.opacity(0.8) : .clear)).contentShape(Rectangle()) }
}

struct Home: View { @Environment(AppModel.self) private var app
    var body: some View { VStack(alignment: .leading, spacing: 0) {
        Spacer(minLength: 250)
        Text("Do it once.").font(.wide(58, .bold)).kerning(-1.2).shadow(color: Ink.deep, radius: 24)
        Text("Show Instinct how you handle one thing. It works out the rest, and asks when it isn’t sure.").font(.system(size: 17)).foregroundStyle(Ink.mist).frame(maxWidth: 520, alignment: .leading).padding(.top, 10)
        HStack(spacing: 10) { Button("Try it on practice files") { app.practise() }.buttonStyle(Primary()); Button("Try a practice table") { app.practiseTable() }.buttonStyle(Quiet()) }.padding(.top, 24)
        Spacer(minLength: 24)
        Text("Teach it something of yours").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.mist).padding(.bottom, 6)
        way("A folder", "Rename, sort and file what lands in it", [("Type names here", { app.pick(folders: true, prompt: "Teach this folder").map(app.teachHere) }), ("Show me in Finder", { app.pick(folders: true, prompt: "Watch this folder").map { app.watch(.folder($0)) } })])
        way("A table", "Fill in, clean up, or reshape a CSV", [("Edit it here", { app.pick(folders: false, prompt: "Teach this table").map(app.teachHere) }), ("Edit it in any app", { app.pick(folders: false, prompt: "Watch this table").map { app.watch(.table($0)) } })])
        way("Your windows", "Put them back where you like them", [("Start arranging", { app.watch(.windows) })])
        way("Steps in an app", "Clicks and typing you repeat", [("Start recording", { app.watch(.steps) })])
        Color.clear.frame(height: 26)
    }.padding(.horizontal, 44).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading) }
    private func way(_ t: String, _ d: String, _ b: [(String, () -> Void?)]) -> some View { VStack(spacing: 0) { Rectangle().fill(Ink.line).frame(height: 1); HStack { Text(t).font(.system(size: 14, weight: .semibold)).frame(width: 140, alignment: .leading); Text(d).font(.system(size: 13)).foregroundStyle(Ink.mist).lineLimit(1); Spacer(); ForEach(b.indices, id: \.self) { i in Button(b[i].0) { _ = b[i].1() }.buttonStyle(Quiet()) } }.padding(.vertical, 9) } }
}

struct SkillPage: View { @Environment(AppModel.self) private var app
    let skill: Skill; @State private var versions: [Skill] = []; @State private var phrase = ""; @State private var looking: Skill?; @State private var sayLine: String?; @State private var busy = false; @State private var confirmDelete = false
    private var health: Health { app.studio.health(skill.id) }
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 26) {
        Color.clear.frame(height: 158)
        VStack(alignment: .leading, spacing: 14) {
            Text(skill.name).font(.wide(36, .bold)).kerning(-0.6)
            Rules(skill: looking ?? skill, size: 19)
            others
        }.shadow(color: Ink.deep.opacity(0.8), radius: 14)
        HStack(spacing: 10) {
            if case .chain = skill.body { Button(busy ? "Running" : "Run them all") { busy = true; app.runChain(skill) { sayLine = $0; busy = false } }.buttonStyle(Primary()).disabled(busy) }
            else if skill.approved { Button("Preview") { app.open(skill) }.buttonStyle(Primary()) }
            else { Button("Choose where it may work") { approve() }.buttonStyle(Primary()) }
            Menu("More") { Button("Export the rule only") { app.exportSkill(skill, examples: false) }; Button("Export with my examples") { app.exportSkill(skill, examples: true) }; if case .table = skill.body { Button("Use on another table") { app.pick(folders: false, prompt: "Use this table").map { u in app.attempt { try app.openTable(skill, u) } } } }; Divider(); Button("Delete", role: .destructive) { confirmDelete = true } }.menuStyle(.borderlessButton).tint(Ink.paper).fixedSize().padding(.horizontal, 10)
        }
        if let l = sayLine { Text(l).font(.system(size: 13)).foregroundStyle(Ink.cyan) }
        HStack(alignment: .top, spacing: 48) { VStack(alignment: .leading, spacing: 26) { phrases; permissions; recent }.frame(maxWidth: 380, alignment: .leading); history.frame(maxWidth: 360, alignment: .leading) }
        Color.clear.frame(height: 40)
    }.padding(.horizontal, 40).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never)
        .onAppear { versions = app.studio.store.versions(skill.id).reversed() }
        .confirmationDialog("Delete “\(skill.name)”?", isPresented: $confirmDelete) { Button("Delete", role: .destructive) { app.attempt { try app.studio.remove(skill.id) }; app.reload(); app.go(.home) } } message: { Text("It moves to the archive folder in Instinct’s storage, with its whole history.") } }

    @ViewBuilder private var others: some View { switch skill.body {
        case .windows(let w): Text(w.slots.map { "\($0.appName) \($0.frame.spoken)" }.joined(separator: ", ")).font(.system(size: 17))
        case .sequence: VStack(alignment: .leading, spacing: 5) { ForEach(Array(Explain.skill(skill).enumerated()), id: \.offset) { i, s in Text("\(i + 1).  \(s)").font(.system(size: 15)) } }
        case .chain(let c): Text(c.compactMap { i in app.skills.first { $0.id == i }?.name }.joined(separator: ", then ")).font(.system(size: 17))
        default: EmptyView() } }
    private func title(_ t: String) -> some View { Text(t).font(.system(size: 14, weight: .semibold)).padding(.bottom, 2) }
    private var phrases: some View { VStack(alignment: .leading, spacing: 8) { title("What you can say")
        Flow(spacing: 7, line: 7) { ForEach(skill.phrases, id: \.self) { p in HStack(spacing: 7) { Text("“\(p)”"); if skill.phrases.count > 1 { Button { save(skill.phrases.filter { $0 != p }) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }.buttonStyle(.plain).foregroundStyle(Ink.mist).accessibilityLabel("Remove \(p)") } }.font(.system(size: 13)).padding(.horizontal, 11).padding(.vertical, 6).background(Capsule().fill(Ink.fill)) } }
        TextField("", text: $phrase, prompt: Text("Add another way to say it").foregroundStyle(Ink.mist)).textFieldStyle(.plain).font(.system(size: 13)).onSubmit { let p = phrase.trimmingCharacters(in: .whitespaces); if !p.isEmpty { save(skill.phrases + [p]) } } } }
    private func save(_ p: [String]) { app.attempt { _ = try app.studio.rename(skill.id, name: skill.name, phrases: p) }; app.reload() }
    @ViewBuilder private var permissions: some View { if !skill.permissions.folders.isEmpty || !skill.permissions.apps.isEmpty { VStack(alignment: .leading, spacing: 6) { title("What it may touch"); ForEach(skill.permissions.folders + skill.permissions.apps, id: \.self) { Text(($0 as NSString).abbreviatingWithTildeInPath).font(.system(size: 13)).foregroundStyle(Ink.mist).lineLimit(1).truncationMode(.middle) } } } }
    @ViewBuilder private var recent: some View { let h = health; if !h.events.isEmpty { VStack(alignment: .leading, spacing: 6) { title("How it has been doing"); let ok = h.events.filter { $0.kind == .success }.count
        Text("\(ok) right, \(h.events.filter { $0.kind == .corrected }.count) corrected, \(h.events.filter { $0.kind == .unsure }.count) held back").font(.system(size: 13)).foregroundStyle(Ink.mist)
        if h.status == .outdated || h.status == .slipping { Text("Something has changed since you taught this. Open a preview and correct one result, or teach it again.").font(.system(size: 13)).foregroundStyle(Ink.rose) }
        ForEach(h.recurring.prefix(2), id: \.pattern) { Text("\($0.count) times: \($0.pattern)").font(.system(size: 12)).foregroundStyle(Ink.mist) } } } }
    private var history: some View { VStack(alignment: .leading, spacing: 0) { title("Versions").padding(.bottom, 6)
        ForEach(versions, id: \.version) { v in let now = v.version == skill.version
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) { Circle().fill(now ? Ink.paper : Ink.mist.opacity(0.5)).frame(width: 7, height: 7).padding(.top, 5); if v.version != versions.last?.version { Rectangle().fill(Ink.line).frame(width: 1) } }
                VStack(alignment: .leading, spacing: 2) { Text(v.note).font(.system(size: 13, weight: now ? .semibold : .regular)).lineLimit(2); Text("Version \(v.version), \(v.created.formatted(.relative(presentation: .named)))").font(.system(size: 11)).foregroundStyle(Ink.mist)
                    if !now { HStack(spacing: 14) { Button(looking?.version == v.version ? "Hide" : "See its rule") { withAnimation(.smooth) { looking = looking?.version == v.version ? nil : v } }; Button("Go back to this") { app.attempt { _ = try app.studio.store.rollback(skill.id, to: v.version) }; app.reload() } }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.cyan).padding(.top, 2) } }.padding(.bottom, 14) } }.fixedSize(horizontal: false, vertical: true) } }
    private func approve() { switch skill.body {
        case .files, .table: if let u = app.pick(folders: true, prompt: "Let it work here") { app.attempt { _ = try app.studio.grant(skill.id, root: u) }; app.reload() }
        default: app.error = "Skills for windows and apps have to be taught on this Mac." } }
}

struct Activity: View { @Environment(AppModel.self) private var app; @State private var open: String?; @State private var said: [String: String] = [:]
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 0) {
        Color.clear.frame(height: 150); Text("Activity").font(.wide(36, .bold)).padding(.bottom, 22)
        if app.runs.isEmpty { Text("Everything Instinct does is written here, with a way back. Nothing has run yet.").font(.system(size: 15)).foregroundStyle(Ink.mist) }
        ForEach(app.chains, id: \.self) { c in Offer(ids: c) }
        ForEach(app.runs) { r in VStack(alignment: .leading, spacing: 8) { Rectangle().fill(Ink.line).frame(height: 1)
            HStack { Button { withAnimation(.smooth(duration: 0.25)) { open = open == r.id ? nil : r.id } } label: { VStack(alignment: .leading, spacing: 2) { Text(r.name).font(.system(size: 14, weight: .semibold)); Text(line(r)).font(.system(size: 12)).foregroundStyle(r.outcome == .completed && r.failures.isEmpty ? Ink.mist : Ink.amber) }.contentShape(Rectangle()) }.buttonStyle(.plain); Spacer()
                if r.undone { Text("Undone").font(.system(size: 12)).foregroundStyle(Ink.mist) } else if r.canUndo { Button("Undo") { app.attempt { let p = try app.studio.runner.undo(r.id, windows: MacWindows()); said[r.id] = p.isEmpty ? "Everything is back where it was." : p.joined(separator: " ") }; app.reload() }.buttonStyle(Quiet()) } }
            if let s = said[r.id] { Text(s).font(.system(size: 12)).foregroundStyle(Ink.cyan) }
            if open == r.id { VStack(alignment: .leading, spacing: 4) { ForEach((r.changes + r.failures).prefix(60), id: \.self) { Text($0).font(.system(size: 12)).foregroundStyle(Ink.mist).textSelection(.enabled) }; if r.changes.count > 60 { Text("and \(r.changes.count - 60) more").font(.system(size: 12)).foregroundStyle(Ink.mist) } }.padding(.bottom, 8) }
        }.padding(.bottom, 10) }
        Color.clear.frame(height: 40) }.padding(.horizontal, 40).frame(maxWidth: 820, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never).onAppear { app.reload() } }
    private func line(_ r: RunReport) -> String { let w = r.date.formatted(.relative(presentation: .named)); let o = switch r.outcome { case .completed: "\(r.done) done"; case .stopped: "stopped after \(r.done)"; case .failed: "stopped at a problem after \(r.done)"; case .interrupted: "cut short after \(r.done)" }; return "\(o)\(r.failures.isEmpty ? "" : ", \(r.failures.count) not possible"), \(w)" }
    struct Offer: View { @Environment(AppModel.self) private var app; let ids: [UUID]; @State private var name = ""
        var body: some View { VStack(alignment: .leading, spacing: 10) { Text("You often do these together: \(ids.compactMap { i in app.skills.first { $0.id == i }?.name }.joined(separator: ", then "))").font(.system(size: 14, weight: .medium))
            HStack { TextField("", text: $name, prompt: Text("Name one command for both, like “close the week”").foregroundStyle(Ink.mist)).textFieldStyle(.plain); Button("Make it one command") { app.attempt { let s = try app.studio.chain(ids, name: name, phrases: [name]); app.reload(); app.go(.skill(s.id)) } }.buttonStyle(Quiet()).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) } }.padding(16).background(RoundedRectangle(cornerRadius: 14).fill(Ink.cyan.opacity(0.09))).padding(.bottom, 18) } }
}

struct Settings: View { @Environment(AppModel.self) private var app; @State private var key = ""; @State private var saidReset = false; @State private var trusted = Access.accessibility
    var body: some View { @Bindable var app = app
        ScrollView { VStack(alignment: .leading, spacing: 30) { Color.clear.frame(height: 120); Text("Settings").font(.wide(36, .bold))
            block("Shortcuts") { line("Control–Option–Space", "Ask for a skill from anywhere"); line("Control–Option–Escape", "Stop everything at once") }
            block("Access to other apps") { Text(trusted ? "On. Used for window skills and steps in apps." : "Off. Folders and tables work without it. Windows and app steps need it.").foregroundStyle(Ink.mist)
                if !trusted { Button("Open Accessibility settings") { Access.openSettings("Accessibility") }.buttonStyle(Quiet()) } }
            block("Language model") { Text("Optional. Instinct learns and runs without one. If you choose a model, it only suggests names for new skills, and is sent the rule, never your files or examples.").foregroundStyle(Ink.mist).fixedSize(horizontal: false, vertical: true)
                Picker("", selection: $app.provider.kind) { Text("None").tag(ProviderSettings.Kind.none); Text("Ollama, on this Mac").tag(ProviderSettings.Kind.ollama); Text("Anthropic").tag(ProviderSettings.Kind.anthropic); Text("Other, OpenAI-compatible").tag(ProviderSettings.Kind.openAICompatible) }.labelsHidden().fixedSize().onChange(of: app.provider.kind) { app.provider.model = app.provider.defaultModel; app.provider.endpoint = app.provider.defaultEndpoint; app.saveProvider() }
                if app.provider.kind != .none { field("Model", $app.provider.model); field("Address", $app.provider.endpoint)
                    if app.provider.kind != .ollama { SecureField("", text: $key, prompt: Text("API key, kept in your keychain").foregroundStyle(Ink.mist)).textFieldStyle(.plain).padding(9).background(RoundedRectangle(cornerRadius: 9).fill(Ink.fill)).frame(width: 360).onSubmit { Keychain.set(key, app.provider.kind.rawValue); key = "" } } } }
            block("What it has learned about you") { Text("Besides your skills, Instinct keeps small preferences, such as which date styles you favour. They make first guesses better.").foregroundStyle(Ink.mist).fixedSize(horizontal: false, vertical: true)
                HStack { Button(saidReset ? "Forgotten" : "Forget these preferences") { app.attempt { try app.studio.resetPrior() }; saidReset = true }.buttonStyle(Quiet()).disabled(saidReset); Button("Show storage in Finder") { NSWorkspace.shared.open(app.studio.store.home) }.buttonStyle(Quiet()) } }
            Color.clear.frame(height: 40) }.font(.system(size: 13)).padding(.horizontal, 40).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never).onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in trusted = Access.accessibility } }
    private func block<V: View>(_ t: String, @ViewBuilder _ c: () -> V) -> some View { VStack(alignment: .leading, spacing: 10) { Text(t).font(.system(size: 16, weight: .semibold)); c() } }
    private func line(_ k: String, _ d: String) -> some View { HStack { Text(k).frame(width: 190, alignment: .leading); Text(d).foregroundStyle(Ink.mist) } }
    private func field(_ t: String, _ b: Binding<String>) -> some View { TextField("", text: b, prompt: Text(t).foregroundStyle(Ink.mist)).textFieldStyle(.plain).padding(9).background(RoundedRectangle(cornerRadius: 9).fill(Ink.fill)).frame(width: 360).onSubmit { app.saveProvider() }.accessibilityLabel(t) }
}
