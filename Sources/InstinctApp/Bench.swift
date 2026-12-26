import SwiftUI
import InstinctCore

/// Files: what it is called now, and what it would become.
struct FileBench: View {
    @Bindable var lesson: Lesson
    @FocusState private var focus: Bool
    private var limit: Int { 300 }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lesson.files.prefix(limit).enumerated()), id: \.element.inode) { i, f in row(i, f) }
            if lesson.files.count > limit { Text("and \(lesson.files.count - limit) more, all worked out the same way").font(.callout).foregroundStyle(Ink.mist).padding(.top, 12).padding(.leading, 14) }
        }
        .onAppear { if lesson.isTeaching, lesson.edits.isEmpty, lesson.base == nil, let i = lesson.records.firstIndex(where: { $0["text.title"] == "Invoice" }) ?? lesson.files.indices.first { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { begin(i, "") } } }
    }
    private func item(_ i: Int) -> Plan.Item? { lesson.plan.flatMap { $0.items.indices.contains(i) ? $0.items[i] : nil } }
    private func begin(_ i: Int, _ t: String) { guard lesson.phase == .open else { return }; lesson.typed = t; lesson.editing = i; focus = true }
    private func commit() {
        guard let i = lesson.editing else { return }; lesson.editing = nil; let t = lesson.typed.trimmingCharacters(in: .whitespaces)
        if lesson.isTeaching { if t.isEmpty { if lesson.edits[i] != nil { lesson.unpin(i) } } else { lesson.type(i, t) } }
        else if let it = item(i), !t.isEmpty, lesson.complete(t, i) != it.after { lesson.correct(it, to: lesson.complete(t, i)) } }

    @ViewBuilder private func row(_ i: Int, _ f: FileEntry) -> some View {
        let it = item(i), pinned = lesson.edits[i] != nil, open = lesson.editing == i, asked = lesson.question.map { $0.record == lesson.records[i] } ?? false
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 0) {
                Circle().fill(pinned ? Ink.paper : asked ? Ink.amber : .clear).frame(width: 6, height: 6).shadow(color: pinned ? .white : .clear, radius: 5).frame(width: 20)
                Text(f.path).font(.system(size: 13)).foregroundStyle(moved(it) ? Ink.mist.opacity(0.75) : Ink.mist).lineLimit(1).truncationMode(.middle).frame(width: 220, alignment: .leading)
                if open {
                    TextField("", text: $lesson.typed, prompt: Text("Type its new name. Use / to put it in a folder.").foregroundStyle(Ink.mist.opacity(0.7))).textFieldStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.paper)
                        .focused($focus).onSubmit(commit).onExitCommand { lesson.editing = nil; if lesson.isTeaching, lesson.typed.isEmpty { lesson.unpin(i) } }
                        .onChange(of: lesson.typed) { _, t in let t = t.trimmingCharacters(in: .whitespaces); if lesson.isTeaching { t.isEmpty ? lesson.unpin(i) : lesson.type(i, t) } }
                        .onChange(of: focus) { _, on in if !on, lesson.editing == i { commit() } }
                        .accessibilityLabel("New name for \(f.path)")
                } else { result(i, it, pinned).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { begin(i, it.map { $0.status == .leave ? f.path : $0.after } ?? "") } }
            }
            if open { facts(i).padding(.leading, 240) }
        }
        .padding(.vertical, 8).padding(.trailing, 14)
        .background(RoundedRectangle(cornerRadius: 9).fill(open ? Ink.sheet : asked ? Ink.amber.opacity(0.08) : .clear))
        .contextMenu {
            if let it, it.operation != nil { Button(lesson.skipped.contains(i) ? "Include it again" : "Skip this time") { if lesson.skipped.remove(i) == nil { lesson.skipped.insert(i) } } }
            Button("Always leave ones like this alone") { lesson.isTeaching ? lesson.type(i, nil) : it.map { lesson.correct($0, to: nil) } }
            if pinned { Button("Forget what I typed") { lesson.unpin(i) } }
            if case .files(let u) = lesson.subject { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u.appendingPathComponent(f.path)]) } } }
    }
    private func moved(_ it: Plan.Item?) -> Bool { if case .done = lesson.phase, it?.status == .ready { true } else { false } }
    private func facts(_ i: Int) -> some View {
        let r = lesson.records[i], k = r.sortedKeys.filter { $0.hasPrefix("text.") }
        return Text(k.isEmpty ? "Changed \(r["modified"] ?? "")" : "Inside: " + ([r["text.title"]].compactMap { $0 } + k.filter { !["text.title", "text.date", "text.amount"].contains($0) }.prefix(4).map { "\($0.dropFirst(5)) \(r[$0]!)" }).joined(separator: ", "))
            .font(.system(size: 12)).foregroundStyle(Ink.mist).lineLimit(1) }

    @ViewBuilder private func result(_ i: Int, _ it: Plan.Item?, _ pinned: Bool) -> some View {
        if lesson.skipped.contains(i) { Text("Skipped this time").font(.system(size: 13)).foregroundStyle(Ink.mist) }
        else if let it { switch it.status {
            case .leave: Text(pinned ? "Leave alone" : "Stays as it is").font(.system(size: 13)).foregroundStyle(Ink.mist.opacity(pinned ? 0.95 : 0.55))
            case .ready: Certain(text: it.after, confidence: pinned ? 1 : it.confidence)
            case .unsure(let why), .confirm(let why): HStack(spacing: 10) { Certain(text: it.after, confidence: it.confidence); Spacer(minLength: 4); hold(it, why) }
            case .blocked where lesson.isTeaching && lesson.editing != nil: Certain(text: it.after, confidence: it.confidence).opacity(0.7)   // half-typed names always collide
            case .blocked(let why): VStack(alignment: .leading, spacing: 2) { Text(it.after).font(.system(size: 13)).foregroundStyle(Ink.mist).lineLimit(1).truncationMode(.middle); Text(why).font(.system(size: 11)).foregroundStyle(Ink.rose) }
        } } else { Text(" ").font(.system(size: 13)) }
    }
    private func hold(_ it: Plan.Item, _ why: String) -> some View {
        Toggle(isOn: Binding(get: { lesson.accepted.contains(it.id) }, set: { lesson.accept(it.id, $0) })) { Text(lesson.accepted.contains(it.id) ? "Included" : "Held back").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.amber) }.toggleStyle(.checkbox).help(why + " Tick to include it anyway.") }
}

/// Tables: the sheet itself, with learned cells lit.
struct TableBench: View {
    @Bindable var lesson: Lesson
    struct Spot: Hashable { var row: Int, column: String }
    @State private var editing: Spot?; @State private var text = ""
    @FocusState private var focus: Bool
    private let limit = 200
    var body: some View {
        if let t = lesson.table { ScrollView(.horizontal, showsIndicators: false) { VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(columns(t), id: \.self) { c in Text(c).font(.system(size: 12, weight: .semibold)).foregroundStyle(derived.contains(c) ? Ink.paper : Ink.mist).lineLimit(1).frame(width: width(c, t), alignment: .leading).padding(.horizontal, 10) }
                if lesson.isTeaching, lesson.base == nil, lesson.phase == .open { NewColumn { n in if !n.isEmpty, !columns(t).contains(n) { lesson.newColumns.append(n); begin(.init(row: 0, column: n), "") } } } }
            .padding(.vertical, 8)
            Rectangle().fill(Ink.line).frame(height: 1)
            ForEach(Array(t.rows.indices.prefix(limit)), id: \.self) { r in HStack(spacing: 0) { ForEach(columns(t), id: \.self) { c in cell(r, c, t) } }.opacity(dropped.contains(r) ? 0.35 : 1).overlay { if dropped.contains(r) { Rectangle().fill(Ink.rose).frame(height: 1) } } }
            if t.rows.count > limit { Text("and \(t.rows.count - limit) more rows").font(.callout).foregroundStyle(Ink.mist).padding(12) }
        } } }
    }
    private var dropped: Set<Int> { Set(lesson.result?.dropped.map(\.row) ?? []) }
    private var derived: Set<String> { if case .table(let k)? = lesson.skill?.body { Set(k.columns.compactMap { if case .derive = $0.kind { $0.name } else { nil } }) } else { [] } }
    private func columns(_ t: Sheet) -> [String] { t.header + (lesson.result?.table.header.filter { !t.header.contains($0) } ?? []) + lesson.newColumns.filter { n in !(lesson.result?.table.header.contains(n) ?? false) && !t.header.contains(n) } }
    private func width(_ c: String, _ t: Sheet) -> CGFloat { let i = t.header.firstIndex(of: c), m = max(c.count, i.map { i in t.rows.prefix(40).map { $0[i].count }.max() ?? 0 } ?? 14); return min(230, max(64, CGFloat(m) * 7.6 + 8)) }
    private func begin(_ s: Spot, _ t: String) { guard lesson.phase == .open else { return }; text = t; editing = s; focus = true }
    private func lookup(_ r: Int, _ c: String) -> TableSkill.Cell? { guard let x = lesson.result, let i = x.origin.firstIndex(of: r), let j = x.table.header.firstIndex(of: c) else { return nil }; return x.cells[i][j] }
    private func commit() {
        guard let e = editing else { return }; editing = nil; let v = text.trimmingCharacters(in: .whitespaces)
        if lesson.isTeaching && lesson.base == nil { let old = lesson.table.flatMap { t in t.header.firstIndex(of: e.column).map { t.rows[e.row][$0] } }
            if v.isEmpty || (v == old && lesson.cells[e.column] == nil) { lesson.cells[e.column]?[e.row] = nil; if lesson.cells[e.column]?.isEmpty == true { lesson.cells[e.column] = nil } } else { lesson.cells[e.column, default: [:]][e.row] = v }; lesson.refresh() }
        else if let t = lesson.table, v != lookup(e.row, e.column)?.text { lesson.correct(.init(id: -1, before: "", after: v, operation: nil, status: .ready, confidence: 1, record: t.record(e.row), column: e.column), to: v) } }

    @ViewBuilder private func cell(_ r: Int, _ c: String, _ t: Sheet) -> some View {
        let raw = t.header.firstIndex(of: c).map { t.rows[r][$0] } ?? "", x = lookup(r, c), pinned = lesson.cells[c]?[r] != nil, asked = lesson.question.map { $0.index == r && lesson.questionColumn == c } ?? false
        Group {
            if editing == .init(row: r, column: c) {
                TextField("", text: $text).textFieldStyle(.plain).font(.system(size: 13, weight: .medium)).focused($focus).onSubmit(commit).onExitCommand { editing = nil }.onChange(of: focus) { _, on in if !on { commit() } }
                    .onChange(of: text) { _, v in let v = v.trimmingCharacters(in: .whitespaces); if lesson.isTeaching, lesson.base == nil, !v.isEmpty, v != raw { lesson.cells[c, default: [:]][r] = v; lesson.refresh() } }
            } else if derived.contains(c) { Certain(text: (x?.text).flatMap { $0.isEmpty ? nil : $0 } ?? (x?.alternatives.first ?? raw), confidence: pinned ? 1 : x?.confidence ?? 1) }
            else { Text(raw.isEmpty ? " " : raw).font(.system(size: 13)).foregroundStyle(Ink.mist).lineLimit(1) }
        }
        .frame(width: width(c, t), alignment: .leading).padding(.horizontal, 10).padding(.vertical, 7)
        .background(editing == .init(row: r, column: c) ? Ink.sheet : asked ? Ink.amber.opacity(0.16) : pinned ? Ink.paper.opacity(0.07) : .clear).contentShape(Rectangle())
        .onTapGesture { begin(.init(row: r, column: c), x?.text ?? raw) } }

    struct NewColumn: View { var add: (String) -> Void; @State private var name = ""
        var body: some View { TextField("", text: $name, prompt: Text("Add a column").foregroundStyle(Ink.cyan)).textFieldStyle(.plain).font(.system(size: 12, weight: .semibold)).frame(width: 120).padding(.horizontal, 10).onSubmit { add(name.trimmingCharacters(in: .whitespaces)); name = "" } } }
}

/// Windows: a drawing of the screen, where things are and where they would go.
struct WindowBench: View { var plan: Plan?
    var body: some View { GeometryReader { g in ZStack(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 14).fill(Ink.paper.opacity(0.04)).stroke(Ink.line)
        ForEach(plan?.items ?? []) { i in if case .place(let s)? = i.operation { let w = g.size.width, h = g.size.height
            VStack { Text(s.appName).font(.system(size: 14, weight: .semibold)); Text(i.status == .leave ? "already there" : i.after).font(.system(size: 11)).foregroundStyle(Ink.mist) }
                .frame(width: s.frame.w * w - 8, height: s.frame.h * h - 8).background(RoundedRectangle(cornerRadius: 9).fill(Ink.paper.opacity(0.08)).stroke(Ink.paper.opacity(0.75), lineWidth: 1).shadow(color: Ink.cyan.opacity(0.5), radius: 9)).offset(x: s.frame.x * w + 4, y: s.frame.y * h + 4) } }
    } }.aspectRatio(1.6, contentMode: .fit).frame(maxWidth: 620) } }

/// Steps in an app, in order.
struct StepBench: View { @Bindable var lesson: Lesson
    private var inputs: [String] { if case .sequence(let q)? = lesson.skill?.body { q.inputs } else { [] } }
    var body: some View { VStack(alignment: .leading, spacing: 10) {
        ForEach(inputs, id: \.self) { n in HStack { Text(n).foregroundStyle(Ink.mist).frame(width: 130, alignment: .leading); TextField("", text: Binding(get: { lesson.values[n] ?? "" }, set: { lesson.values[n] = $0 }), prompt: Text("What to type this time").foregroundStyle(Ink.mist.opacity(0.6))).textFieldStyle(.plain).padding(9).background(RoundedRectangle(cornerRadius: 9).fill(Ink.fill)) }.frame(maxWidth: 520) }
        ForEach(lesson.plan?.items ?? []) { i in HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(i.id + 1)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(Ink.mist).frame(width: 22, alignment: .trailing)
            Certain(text: i.after, confidence: i.confidence)
            switch i.status { case .confirm(let w), .unsure(let w): Toggle(isOn: Binding(get: { lesson.accepted.contains(i.id) }, set: { lesson.accept(i.id, $0) })) { Text(w).font(.system(size: 11)).foregroundStyle(Ink.amber) }.toggleStyle(.checkbox)
            case .blocked(let w): Text(w).font(.system(size: 11)).foregroundStyle(Ink.rose); default: EmptyView() } }.padding(.vertical, 3) }
    } } }
