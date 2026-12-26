import SwiftUI
import InstinctCore

/// The learned rule, spelled out.
struct Rules: View { var skill: Skill, size: CGFloat = 18
    private var lines: [(String, [Explain.Piece])] {
        func spell(_ r: RuleSet, _ thing: String, _ verb: String) -> [(String, [Explain.Piece])] { r.rules.sorted { !$0.isException && $1.isException }.map { x in (Explain.when(x, thing: thing), x.programs.first.map { [.text(verb)] + Explain.pieces($0.value) } ?? [.text("Leave it alone")]) } }
        switch skill.body { case .files(let f): return spell(f.rules, "file", "")
        case .table(let t): return t.columns.flatMap { c -> [(String, [Explain.Piece])] in if case .derive(let r) = c.kind { return spell(r, "row", "\(c.name) is ") } else { return [] } }
        default: return [] } }
    var body: some View { VStack(alignment: .leading, spacing: 12) {
        ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { i, l in VStack(alignment: .leading, spacing: 5) {
            if i == 0 || lines[i - 1].0 != l.0 { Text(l.0).font(.system(size: 13)).foregroundStyle(Ink.mist) }; RuleText(pieces: l.1, size: size) } }
        if lines.count > 4 { Text("and \(lines.count - 4) more rules").font(.callout).foregroundStyle(Ink.mist) }
        if case .table = skill.body { ForEach(Explain.skill(skill).filter { $0.hasPrefix("Re") || $0.hasPrefix("Sort") || $0.contains("remove the row") }, id: \.self) { Text($0).font(.system(size: size - 3)).foregroundStyle(Ink.paper) } }
    } } }

struct LessonView: View {
    @Environment(AppModel.self) private var app
    @Bindable var lesson: Lesson
    var body: some View {
        VStack(spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: 20) {
                Color.clear.frame(height: 140)
                head
                if let q = lesson.question { Ask(lesson: lesson, q: q).transition(.opacity.combined(with: .offset(y: 8))) }
                bench
                Color.clear.frame(height: 24)
            }.padding(.horizontal, 36).frame(maxWidth: .infinity, alignment: .leading).animation(.smooth(duration: 0.35), value: lesson.question) }
            .scrollIndicators(.never)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07), .init(color: .black, location: 0.96), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            Bar(lesson: lesson)
        }
    }
    private var head: some View { VStack(alignment: .leading, spacing: 12) {
        if lesson.skill == nil {
            Text(tableLesson ? "Fix one cell the way you like" : lesson.practice ? "Name one the way you like" : "Do one of these").font(.wide(30)).foregroundStyle(Ink.paper)
            Text(tableLesson ? "Click a cell and type what it should say, or add a column. The rest fill themselves in." : "Type a new name for one file. The others will show you what Instinct thinks you mean.").font(.system(size: 15)).foregroundStyle(Ink.mist)
        } else {
            if lesson.isTeaching { TextField("Name", text: Binding(get: { lesson.name }, set: { lesson.name = $0; lesson.named = true })).textFieldStyle(.plain).font(.wide(30)).foregroundStyle(Ink.paper).accessibilityLabel("Skill name") }
            else { Text(lesson.saved!.name).font(.wide(30)).foregroundStyle(Ink.paper) }
            if let s = lesson.skill { Rules(skill: s) }
        }
        if !lesson.lost.isEmpty { Text("I cannot find one rule that fits everything you typed. Check \(lesson.lost[0]).").font(.system(size: 13)).foregroundStyle(Ink.rose) }
        ForEach(lesson.notes, id: \.self) { Text($0).font(.system(size: 13)).foregroundStyle(Ink.cyan) }
    }.shadow(color: Ink.deep.opacity(0.8), radius: 14) }
    private var tableLesson: Bool { if case .table = lesson.subject { true } else { false } }
    @ViewBuilder private var bench: some View {
        switch lesson.subject { case .files: FileBench(lesson: lesson); case .table: TableBench(lesson: lesson)
        case .other: if case .windows? = lesson.skill?.body { WindowBench(plan: lesson.plan) } else { StepBench(lesson: lesson) } } }
}

/// The one question worth asking.
struct Ask: View { var lesson: Lesson, q: Question
    private var what: String {
        if let c = lesson.questionColumn, let t = lesson.table, t.rows.indices.contains(q.index) { return "In row \(q.index + 1) (\(t.rows[q.index].prefix(2).joined(separator: ", "))), what should \(c) say?" }
        if let i = lesson.records.firstIndex(of: q.record) { return "What about \(lesson.files[i].path)?" }; return "What about this one?" }
    var body: some View { VStack(alignment: .leading, spacing: 12) {
        Text(what).font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.paper)
        Flow(spacing: 8, line: 8) {
            ForEach(Array(q.options.enumerated()), id: \.offset) { _, o in Button { lesson.answer(o.output) } label: { Text(o.output.map { $0.isEmpty ? "Leave it blank" : $0 } ?? (lesson.questionColumn == nil ? "Leave it alone" : lesson.table?.header.contains(lesson.questionColumn!) == true ? "Leave it as it is" : "Leave it blank")).lineLimit(1).truncationMode(.middle) }.buttonStyle(Quiet()) }
            if !q.options.contains(where: { $0.output == nil }), lesson.questionColumn == nil { Button("Leave it alone") { lesson.answer(nil) }.buttonStyle(Quiet(tint: Ink.mist)) } }
        Text("Or type the right answer in its row.").font(.system(size: 12)).foregroundStyle(Ink.mist)
    }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 10).fill(Ink.sheet)).overlay(alignment: .leading) { UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10).fill(Ink.marigold).frame(width: 5) } } }

struct Bar: View { @Environment(AppModel.self) private var app; @Bindable var lesson: Lesson
    private var tableLesson: Bool { if case .table = lesson.subject { true } else { false } }
    var body: some View { HStack(spacing: 10) {
        status; Spacer()
        switch lesson.phase {
        case .open:
            if lesson.isTeaching { Button("Discard") { app.go(.home) }.buttonStyle(Quiet(tint: Ink.mist)); if lesson.skill != nil { Button("Save without running") { if let s = lesson.save() { app.go(.skill(s.id)) } }.buttonStyle(Quiet()) } }
            else { Button("Look again") { lesson.reload() }.buttonStyle(Quiet()) }
            if lesson.skill != nil { Button(verb) { lesson.run() }.buttonStyle(Primary()).disabled(lesson.readyCount == 0).keyboardShortcut(.return, modifiers: .command) }
        case .running: Button("Stop") { app.studio.runner.stopSwitch.stop() }.buttonStyle(Quiet(tint: Ink.rose)).keyboardShortcut(".", modifiers: .command)
        case .done(let r):
            if r.canUndo { Button("Undo") { lesson.undo() }.buttonStyle(Quiet()) }
            if lesson.practice, lesson.practiceBatch == 0, case .files = lesson.subject { Button("Send in five new files") { lesson.deliverMore() }.buttonStyle(Primary()) }
            else { Button("Done") { if let s = lesson.saved { app.go(.skill(s.id)) } }.buttonStyle(Primary()) } }
    }.padding(.horizontal, 36).padding(.vertical, 16).background(LinearGradient(colors: [Ink.deep.opacity(0), Ink.deep.opacity(0.85)], startPoint: .top, endPoint: .bottom)) }
    private var verb: String { let n = lesson.readyCount, go = lesson.isTeaching ? "Approve and " : ""
        let v: String = switch lesson.subject { case .files: "move \(n) file\(n == 1 ? "" : "s")"; case .table: "fill in \(lesson.cellCount) cell\(lesson.cellCount == 1 ? "" : "s")"; case .other: if case .windows? = lesson.skill?.body { "arrange windows" } else { "do these steps" } }
        return go.isEmpty ? v.prefix(1).uppercased() + v.dropFirst() : go + v }
    @ViewBuilder private var status: some View { switch lesson.phase {
        case .open: VStack(alignment: .leading, spacing: 2) {
            if let m = lesson.message { Text(m).foregroundStyle(Ink.rose).lineLimit(2) }
            else if lesson.heldCount > 0 { Text(lesson.heldCount == 1 ? "One needs a look before it can run" : "\(lesson.heldCount) need a look before they can run").foregroundStyle(Ink.amber) }
            else if lesson.skill != nil { Text("Nothing has changed on disk yet").foregroundStyle(Ink.mist) }
            else if lesson.practice { Text(tableLesson ? "This is a made-up table in a practice folder" : "These are made-up files in a practice folder").foregroundStyle(Ink.mist) } }.font(.system(size: 13))
        case .running(let a, let b): HStack { ProgressView(value: Double(a), total: Double(b)).frame(width: 180).tint(Ink.paper); Text("\(a) of \(b)").font(.system(size: 13).monospacedDigit()).foregroundStyle(Ink.mist) }
        case .done(let r): VStack(alignment: .leading, spacing: 2) {
            Text(r.outcome == .stopped ? "Stopped after \(r.done)" : tableDone(r) ?? { if case .files = lesson.subject { "\(r.done) file\(r.done == 1 ? "" : "s") moved" } else { "Done" } }()).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.paper)
            if !r.failures.isEmpty { Text(r.failures.prefix(2).joined(separator: " ")).font(.system(size: 12)).foregroundStyle(Ink.rose) } } } }
    private func tableDone(_ r: RunReport) -> String? { if case .table = lesson.subject, r.failures.isEmpty { "Table saved" } else { nil } } }
