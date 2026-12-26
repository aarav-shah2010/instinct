// Everything the page knows, with no page in it: lessons in, decisions and candidate rules out.
import { Learner, Prior, Rec, Rules, question, run, all } from './engine.js'
import { objection } from './world.js'

export const GATE = 0.6 // below this it asks instead of acting; same value as Policy.gate

/** Extensions are put back if left off, as in the Mac app. */
export function complete(text, label) {
  const d = label.lastIndexOf('.'), ext = d > 0 ? label.slice(d + 1) : ''; if (!ext || !text || text.endsWith('/')) return text
  for (let n = ext.length + 1; n >= 1; n--) { const p = ('.' + ext).slice(0, n); if (text.toLowerCase().endsWith(p.toLowerCase())) return text.slice(0, -n) + '.' + ext }
  return text + '.' + ext
}
export function howMany(log10) {
  if (log10 > 15) return `10${[...String(Math.floor(log10))].map(c => '⁰¹²³⁴⁵⁶⁷⁸⁹'[c]).join('')}`
  const n = 10 ** log10; for (const [d, w] of [[1e12, 'trillion'], [1e9, 'billion'], [1e6, 'million']]) if (n >= d * 0.9995) { const v = n / d; return `${v >= 10 ? Math.round(v) : Math.round(v * 10) / 10} ${w}` }
  return Math.max(1, n >= 1000 ? Number(n.toPrecision(2)) : Math.round(n)).toLocaleString('en-US')
}

export class Mind {
  /** `items` are `{ label, lines, at, rec }`; `column` is set when the items are table rows and one column is being taught. */
  constructor(items, { column = null, lessons = [], prior } = {}) { this.items = items; this.column = column; this.lessons = lessons; this.past = []; this.future = []; this.learner = new Learner({ always: column ? 0 : 2.2, prior: new Prior(prior) }); this.learner.cache = new Map() }
  get records() { return this.items.map(i => i.rec) }
  current(i) { return this.column ? this.items[i].rec.f['col.' + this.column] ?? '' : this.items[i].label }
  mark() { this.past.push(this.lessons); this.future = []; if (this.past.length > 200) this.past.shift() }
  /** `upto`: teach from an earlier moment, and what came after it is replaced. */
  teach(i, out, upto = this.lessons.length) { const rec = this.items[i].rec; this.mark(); this.lessons = [...this.lessons.slice(0, upto).filter(l => l.rec !== rec && l.rec.id !== rec.id), { rec, label: this.items[i].label, out }] }
  forget(rec) { this.mark(); this.lessons = this.lessons.filter(l => l.rec !== rec) }
  undo() { if (!this.past.length) return false; this.future.push(this.lessons); this.lessons = this.past.pop(); return true }
  redo() { if (!this.future.length) return false; this.past.push(this.lessons); this.lessons = this.future.pop(); return true }

  look(lessons = this.lessons) {
    if (this.learner.cache.size > 240) this.learner.cache.clear()
    const t0 = performance.now(), records = this.records, ex = lessons.map(l => ({ input: l.rec, output: l.out })), rules = ex.length ? this.learner.learn(ex, records) : new Rules([]), lost = new Set((rules.unexplained ?? []).map(i => ex[i].input.id))
    const told = new Map(lessons.map(l => [l.rec.id, l])), rows = records.map((r, i) => {
      const p = rules.predict(r), l = told.get(r.id), now = this.current(i); let state, why = null
      if (l) return { ...p, output: l.out, state: lost.has(r.id) ? 'lost' : 'shown', weight: 1, others: [], doubt: 0, rule: p.rule, why }
      if (!rules.rules.length) state = 'open'
      else if (p.output === null) state = p.rule === null || p.weight >= GATE ? 'stays' : 'held'
      else if (p.output === now) state = 'stays'
      else if (p.weight < GATE) state = 'held'
      else if (!this.column && (why = objection(p.output))) state = 'blocked'
      else state = 'ready'
      return { ...p, state, why }
    })
    if (!this.column && rules.rules.length) { // two files may never end up in one place
      const claims = new Map(), low = s => s.normalize('NFC').toLowerCase()
      rows.forEach((r, i) => { const goes = r.state === 'ready' || (r.state === 'shown' && r.output !== null), k = low(goes ? r.output : this.items[i].label); claims.set(k, [...(claims.get(k) ?? []), i]) })
      for (const c of claims.values()) if (c.length > 1) for (const i of c) if (rows[i].state === 'ready') { rows[i].state = 'blocked'; rows[i].why = `“${this.items[c.find(k => k !== i)].label}” would get the same name` }
    }
    const ask = ex.length ? question(rules, records, ex) : null, log10 = rules.rules.length ? Math.log10(rules.rules.reduce((s, r) => s + (r.exception && !r.programs.length ? 0 : 10 ** r.log10), 0) || 1) : null
    return { lessons, rules, rows, ask, log10, ms: performance.now() - t0 }
  }

  /** Up to `n` different complete rules (when it applies, and what to do), each consistent with every lesson. */
  threads(look, n, pool = 900) {
    const R = look.rules.rules, main = R.map((r, i) => i).filter(i => !R[i].exception && R[i].programs.length); if (!main.length) return []
    const no = R.filter(r => r.exception), out = [], reach = main.map(i => 1 + look.rows.filter(r => r.rule === i).length), sum = reach.reduce((a, b) => a + b, 0)
    main.forEach((ri, k) => {
      const rule = R[ri], want = k === main.length - 1 ? n - out.length : Math.round(n * reach[k] / sum), progs = rule.space.best(pool, this.learner.prior).map(([p]) => ({ p, o: [] })), conds = rule.conditions.length ? rule.conditions : [{ value: [], weight: 1 }]
      const make = (c, g) => ({ rule: ri, cond: c.value, prog: g, key: null, no })
      const pairs = []; for (let s = 0; s < progs.length + conds.length && pairs.length < want * 6; s++) for (let c = 0; c <= Math.min(s, conds.length - 1); c++) if (progs[s - c]) pairs.push(make(conds[c], progs[s - c]))
      const q = look.ask, mine = []; if (q && look.rows[q.index].rule === ri) {
        // Each answer gets thread in proportion to how likely the learner thinks it is.
        const sets = q.options.map(o => ({ o, t: pairs.filter(t => this.says(t, q.index) === o.output) })), total = sets.reduce((s, x) => s + (x.t.length ? x.o.weight : 0), 0)
        for (const x of sets) mine.push(...strands(x.t, Math.max(6, Math.round(want * x.o.weight / (total || 1)))))
      }
      const have = new Set(mine); for (const t of pairs) { if (mine.length >= want) break; if (!have.has(t)) mine.push(t) }
      out.push(...strands(mine.slice(0, want), want))
    })
    return out
  }
  /** What one thread would do with one item. */
  says(t, i) {
    if (t.prog.o[i] === undefined) t.prog.o[i] = run(t.prog.p, this.items[i].rec)
    const r = this.items[i].rec; if (!all(t.cond, r)) return null
    for (const x of t.no) if (x.conditions[0] && all(x.conditions[0].value, r)) return x.programs[0] ? run(x.programs[0].value, r) : null
    return t.prog.o[i] || null
  }
}
/** When there are fewer rules than threads, rules get several strands each, simplest first. */
function strands(ts, n) { const out = ts.slice(0, n), k = ts.length; if (k) for (let c = 1; out.length < n; c++) for (let i = 0; i < Math.max(1, k >> Math.min(c - 1, 6)) && out.length < n; i++) out.push({ ...ts[i], key: null, copy: (ts[i].copy ?? 0) + c * 1000 }); return out }
export const keyOf = t => t.key ??= JSON.stringify([t.cond, t.prog.p]) + (t.copy ?? '')
export const revive = l => ({ ...l, rec: l.rec instanceof Rec ? l.rec : new Rec(l.rec.f) })
