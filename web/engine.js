// Instinct's learner, in the browser. A line-by-line port of Sources/InstinctCore/{Synthesis,Learning}.
// `web/parity.mjs` checks it against the Swift engine on every benchmark chore. Change one, change both.

// ---------------------------------------------------------------- text

const L = /\p{L}/u, N = /\p{N}/u, kinds = new Map()
function kind(c) { let k = kinds.get(c); if (k === undefined) { k = L.test(c) ? 1 : N.test(c) ? 2 : 0; kinds.set(c, k) } return k }
const isLetter = c => kind(c) === 1, isNumber = c => kind(c) === 2
const isDigit = c => c >= '0' && c <= '9' && c.length === 1
const DELIMITERS = [' - ', ', ', ' ', '_', '-', ',', '.', '/', '@', ':', '|', '#', ';', '(']

function runs(s, cls) {
  const out = []; let cur = ''
  for (const c of s) {
    if (cls === 'digits' ? isDigit(c) : cls === 'letters' ? isLetter(c) : kind(c)) cur += c
    else if (cur) { out.push(cur); cur = '' }
  }
  if (cur) out.push(cur)
  return out
}
const pieces = (s, d) => s.split(d).map(x => x.trim())
const pick = (a, i) => a[i >= 0 ? i : a.length + i]
export const words = s => runs(s, 'alnum')
function title(s) {
  let out = '', start = true
  for (const c of s) {
    if (kind(c)) { out += start ? c.toUpperCase() : c.toLowerCase(); start = false }
    else { out += c; start = c !== "'" && c !== '’' }
  }
  return out
}
const len = s => { let n = 0; for (const _ of s) n++; return n }

// ---------------------------------------------------------------- numbers

export function amount(raw) {
  let s = raw.trim(); if (!s || len(s) > 24) return null
  let sign = 1
  if (s[0] === '(' && s.at(-1) === ')') { sign = -1; s = s.slice(1, -1) }
  if (s[0] === '-') { sign = -sign; s = s.slice(1) }
  for (const c of ['$', '€', '£', '¥', 'USD', 'EUR', 'GBP']) if (s.startsWith(c)) { s = s.slice(c.length); break }
  if (s.endsWith('%')) s = s.slice(0, -1)
  s = s.trim()
  if (s.includes(',')) {
    const head = s.split('.')[0].split(',')
    if (!(head.length > 1 && head[0].length >= 1 && head[0].length <= 3 && head.slice(1).every(h => h.length === 3))) return null
    s = s.replaceAll(',', '')
  }
  if (!/^[0-9.]+$/.test(s) || !/^(\d+\.?\d*|\.\d+)$/.test(s)) return null
  return sign * Number(s)
}
function render(st, v) {
  if (!isFinite(v) || Math.abs(v) >= 1e15) return ''
  let body
  if (st.decimals != null) { const p = 10 ** st.decimals; body = (Math.round(Math.abs(v) * p + 1e-7) / p).toFixed(st.decimals) }
  else body = Math.abs(v).toFixed(8).replace(/0+$/, '').replace(/\.$/, '')
  if (st.grouped) { const p = body.split('.'); p[0] = p[0].replace(/\B(?=(\d{3})+$)/g, ','); body = p.join('.') }
  return (v < 0 && Number(body.replaceAll(',', '')) !== 0 ? '-' : '') + st.prefix + body + st.suffix
}
export const plain = n => render({ prefix: '', suffix: '', decimals: null, grouped: false }, n)
function styles(s) {
  if (amount(s) === null || s[0] === '(') return []
  let t = s[0] === '-' ? s.slice(1) : s
  const st = { prefix: '', suffix: '', decimals: null, grouped: false }
  while (t && !isNumber(t[0]) && t[0] !== '.') { st.prefix += t[0]; t = t.slice(1) }
  if (t.endsWith('%')) { st.suffix = '%'; t = t.slice(0, -1) }
  st.grouped = t.includes(',')
  const dec = t.includes('.') ? t.split('.').at(-1).length : 0, fixed = { ...st, decimals: dec }
  return t.endsWith('0') && dec > 0 ? [fixed] : [fixed, st]
}
function mathRaw(a, r) {
  const x = r.num(a.left); if (x === null) return null
  const y = typeof a.right === 'string' ? r.num(a.right) : a.right; if (y === null) return null
  let v
  if (a.op === '+') v = x + y; else if (a.op === '−') v = x - y; else if (a.op === '×') v = x * y
  else { if (y === 0) return null; v = x / y }
  return v * (a.factor ?? 1)
}
const mathOut = (a, r) => { const v = mathRaw(a, r); return v === null ? null : render(a.style, v) }
function mathAll(r, output) {
  const sts = styles(output), target = amount(output); if (!sts.length || target === null) return []
  const nums = r.keys.map(k => [k, r.num(k)]).filter(x => x[1] !== null), out = []
  const keep = a => { if (mathOut(a, r) === output) out.push(a) }
  const constants = e => { const seen = []; for (let d = 0; d <= 4; d++) { const p = 10 ** d, c = Math.sign(e) * Math.round(Math.abs(e) * p) / p; if (c !== 0 && Math.abs(c) < 1e6 && !seen.includes(c)) seen.push(c) } return seen }
  for (const style of sts) nums.forEach((a, i) => {
    nums.forEach((b, j) => { if (i !== j) for (const op of ['+', '−', '×', '÷']) {
      if ((op === '+' || op === '×') && j < i) continue
      const base = { math: true, left: a[0], op, right: b[0], factor: null, style }; keep(base)
      if (op === '×') { const v = mathRaw(base, r); if (v !== null && v !== 0) for (const c of constants(target / v)) if (c !== 1) keep({ ...base, factor: c }) }
    } })
    if (a[1] !== 0) for (const c of constants(target / a[1])) if (c !== 1) keep({ math: true, left: a[0], op: '×', right: c, factor: null, style })
    const diff = target - a[1]
    for (const c of constants(Math.abs(diff)).slice(0, 3)) keep({ math: true, left: a[0], op: diff > 0 ? '+' : '−', right: c, factor: null, style })
  })
  return out
}

// ---------------------------------------------------------------- dates

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
const ORDERS = ['plain', 'monthFirst', 'dayFirst']
export const FORMATS = ['yyyy-MM-dd', 'yyyy-MM', 'yyyy', 'MM', 'dd', 'MMMM', 'MMM', 'yyyyMMdd', 'yyyyMM', 'MMMM yyyy', 'MMM yyyy', 'yyyy MMMM', 'MM/dd/yyyy', 'dd/MM/yyyy', 'MM-dd-yyyy', 'dd-MM-yyyy', 'dd.MM.yyyy', 'yyyy.MM.dd', 'yyyy_MM_dd', 'yyyy_MM', "'Q'Q", "yyyy-'Q'Q", 'yy', 'M', 'd', 'MMMM d, yyyy', 'd MMMM yyyy', 'd MMM yyyy', 'MM-MMMM']
const COMMON = new Set(['yyyy-MM-dd', 'yyyy-MM', 'yyyy', 'MM', 'dd', 'MMMM', 'MMM'])
function day(y, m, d) {
  if (y < 1900 || y > 2199 || m < 1 || m > 12) return null
  if (d != null) { const leap = (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0; if (d < 1 || d > [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]) return null }
  return { y, m, d }
}
export function renderDay(t, f) {
  const p = n => String(n).padStart(2, '0'), y = String(t.y).padStart(4, '0'), m = p(t.m), name = MONTHS[t.m - 1], short = name.slice(0, 3), q = 'Q' + (Math.floor((t.m - 1) / 3) + 1)
  switch (f) {
    case 'yyyy-MM': return `${y}-${m}`; case 'yyyy': return y; case 'MM': return m; case 'MMMM': return name; case 'MMM': return short
    case 'yyyyMM': return y + m; case 'MMMM yyyy': return `${name} ${y}`; case 'MMM yyyy': return `${short} ${y}`; case 'yyyy MMMM': return `${y} ${name}`
    case 'yyyy_MM': return `${y}_${m}`; case "'Q'Q": return q; case "yyyy-'Q'Q": return `${y}-${q}`; case 'yy': return y.slice(-2); case 'M': return String(t.m); case 'MM-MMMM': return `${m}-${name}`
  }
  if (t.d == null) return null
  const d = p(t.d)
  switch (f) {
    case 'yyyy-MM-dd': return `${y}-${m}-${d}`; case 'dd': return d; case 'd': return String(t.d); case 'yyyyMMdd': return y + m + d
    case 'MM/dd/yyyy': return `${m}/${d}/${y}`; case 'dd/MM/yyyy': return `${d}/${m}/${y}`; case 'MM-dd-yyyy': return `${m}-${d}-${y}`; case 'dd-MM-yyyy': return `${d}-${m}-${y}`
    case 'dd.MM.yyyy': return `${d}.${m}.${y}`; case 'yyyy.MM.dd': return `${y}.${m}.${d}`; case 'yyyy_MM_dd': return `${y}_${m}_${d}`
    case 'MMMM d, yyyy': return `${name} ${t.d}, ${y}`; case 'd MMMM yyyy': return `${t.d} ${name} ${y}`; case 'd MMM yyyy': return `${t.d} ${short} ${y}`
  }
  return null
}
function monthIndex(s) { const l = s.toLowerCase(); if (l.length < 3) return null; const i = MONTHS.findIndex((n, i) => { const f = n.toLowerCase(); return l === f || l === f.slice(0, 3) || (l === 'sept' && i === 8) }); return i < 0 ? null : i + 1 }
function tokens(s) {
  const c = Array.from(s), out = []; let i = 0
  while (i < c.length) {
    const dg = isDigit(c[i]); if (!dg && !isLetter(c[i])) { i++; continue }
    let j = i + 1; while (j < c.length && (dg ? isDigit(c[j]) : isLetter(c[j]))) j++
    out.push({ s: c.slice(i, j).join(''), dg, a: i, b: j }); i = j
  }
  return [out, c]
}
/** Every date in the text, read in the given order. Each also says which characters it came from. */
export function dates(s, order) {
  const [t, c] = tokens(s), out = []; let i = 0
  const gap = a => c.slice(t[a].b, t[a + 1].a).join('')
  const seps = a => a + 2 < t.length && gap(a) === gap(a + 1) && ['-', '/', '.', '_', ' '].includes(gap(a))
  const put = (d, n) => { if (d) { out.push({ ...d, from: t[i].a, to: t[i + n - 1].b }); i += n } return !!d }
  while (i < t.length) {
    const a = t[i]
    if (order === 'plain') {
      if (a.dg && a.s.length === 8) { const y = +a.s.slice(0, 4); if (y >= 1990 && y <= 2099 && put(day(y, +a.s.slice(4, 6), +a.s.slice(6)), 1)) continue }
      if (a.dg && a.s.length === 4 && +a.s >= 1990 && +a.s <= 2099) {
        if (seps(i) && t[i + 1].dg && t[i + 2].dg && t[i + 1].s.length <= 2 && t[i + 2].s.length <= 2 && put(day(+a.s, +t[i + 1].s, +t[i + 2].s), 3)) continue
        if (i + 1 < t.length && t[i + 1].dg && t[i + 1].s.length === 2 && ['-', '_'].includes(gap(i)) && put(day(+a.s, +t[i + 1].s, null), 2)) continue
      }
      if (a.dg && a.s.length <= 2 && i + 2 < t.length) { const m = monthIndex(t[i + 1].s); if (m && t[i + 2].dg && t[i + 2].s.length === 4 && put(day(+t[i + 2].s, m, +a.s), 3)) continue }
      if (!a.dg) { const m = monthIndex(a.s); if (m) {
        if (i + 2 < t.length && t[i + 1].dg && t[i + 1].s.length <= 2 && t[i + 2].dg && t[i + 2].s.length === 4 && put(day(+t[i + 2].s, m, +t[i + 1].s), 3)) continue
        if (i + 1 < t.length && t[i + 1].dg && t[i + 1].s.length === 4 && put(day(+t[i + 1].s, m, null), 2)) continue
      } }
    } else if (a.dg && a.s.length <= 2 && seps(i) && t[i + 1].dg && t[i + 1].s.length <= 2 && t[i + 2].dg && t[i + 2].s.length === 4) {
      const x = +a.s, y = +t[i + 1].s, yr = +t[i + 2].s, d = order === 'monthFirst' ? day(yr, x, y) : day(yr, y, x)
      if (!put(d, 3)) i += 3
      continue
    }
    i++
  }
  return out
}

// ---------------------------------------------------------------- records and atoms

export class Rec {
  constructor(fields) { this.f = {}; for (const k in fields) this.f[k] = fields[k].normalize('NFC'); this.keys = Object.keys(this.f).sort(); this.memo = new Map(); this.nums = new Map(); this.id = JSON.stringify(this.keys.map(k => [k, this.f[k]])) }
  get(k) { return this.f[k] }
  num(k) { let v = this.nums.get(k); if (v === undefined) { v = this.f[k] === undefined ? null : amount(this.f[k]); this.nums.set(k, v) } return v }
  value(a) { // null when the atom cannot be computed here
    if (a.s !== undefined) return a.s
    let v = this.memo.get(a); if (v === undefined) { v = this.f[a.f] === undefined ? null : shape(a.t, take(a.x, this.f[a.f])); this.memo.set(a, v) } return v
  }
  variations() {
    const each = g => new Rec(Object.fromEntries(this.keys.map(k => [k, g(this.f[k])]))), dg = (s, to) => s.replace(/[0-9]+/g, m => m.length <= 3 ? to : m), wordy = (s, g) => !s || isNumber(Array.from(s)[0]) ? s : g(s)
    return [each(s => dg(s, '7')), each(s => dg(s, '512')), each(s => s.toLowerCase()), each(s => wordy(s, x => x + ' Extra')), each(s => wordy(s, x => 'Extra ' + x))]
  }
}
const interned = new Map()
function intern(k, make) { let a = interned.get(k); if (!a) { a = make(); a.features = features(a); interned.set(k, a) } return a }
const lit = s => intern('c' + s, () => ({ s }))
const field = (f, x, t) => intern('f' + f + '\u0001' + x.join('\u0002') + '\u0001' + t.join('\u0002'), () => ({ f, x, t }))
export { lit, field }

function take(x, s) {
  switch (x[0]) {
    case 'whole': return s || null
    case 'token': return pick(runs(s, x[1]), x[2]) ?? null
    case 'piece': { if (!s.includes(x[1])) return null; return pick(pieces(s, x[1]), x[2]) || null }
    case 'after': { const i = s.indexOf(x[1]); return i < 0 ? null : s.slice(i + x[1].length).trim() || null }
    case 'beforeLast': { const i = s.lastIndexOf(x[1]); return i < 0 ? null : s.slice(0, i).trim() || null }
    case 'date': return pick(dates(s, x[2]), x[1]) ?? null
    case 'digits': { const d = s.replace(/[^0-9]/g, ''); return x[1] + x[2] <= d.length ? d.slice(x[1], x[1] + x[2]) : null }
  }
}
function shape(t, v) {
  if (v === null) return null
  if (t[0] === 'date') return typeof v === 'object' ? renderDay(v, t[1]) : null
  if (typeof v === 'object') return null
  switch (t[0]) {
    case 'identity': return v
    case 'lower': return v.toLowerCase(); case 'upper': return v.toUpperCase(); case 'title': return title(v)
    case 'hyphenate': return words(v).join('-'); case 'underscore': return words(v).join('_')
    case 'kebab': return words(v).join('-').toLowerCase(); case 'snake': return words(v).join('_').toLowerCase(); case 'squash': return words(v).join('')
    case 'spaced': { const w = words(v).join(' '); return w === v ? null : w }
    case 'initial': { const c = Array.from(v)[0]; return c && isLetter(c) ? c.toUpperCase() : null }
    case 'initials': { const w = runs(v, 'letters'); return w.length > 1 ? w.map(x => Array.from(x)[0].toUpperCase()).join('') : null }
    case 'amount': return amount(v) === null ? null : Array.from(v).filter(c => isNumber(c) || c === '.' || c === '-').join('')
    case 'wholeAmount': { const a = amount(v); return a === null ? null : String(Math.trunc(Math.abs(a) < 1e15 ? a : 0)) }
    case 'pad': return /^[0-9]+$/.test(v) && v.length <= t[1] ? v.padStart(t[1], '0') : null
  }
}
const TEXTUAL = [['identity'], ['lower'], ['upper'], ['title'], ['hyphenate'], ['underscore'], ['kebab'], ['snake'], ['squash'], ['spaced'], ['initial'], ['initials'], ['amount'], ['wholeAmount'], ['pad', 2], ['pad', 3], ['pad', 4]]
const DATED = FORMATS.map(f => ['date', f])

function extracts(s) {
  if (!s || len(s) > 400) return []
  const out = [['whole']]
  for (const c of ['digits', 'letters', 'alnum']) {
    const r = runs(s, c), n = r.length; if (!n || (n === 1 && r[0] === s)) continue
    for (let i = 0; i < Math.min(n, 8); i++) out.push(['token', c, i])
    for (let i = 1; i <= Math.min(n, 4); i++) out.push(['token', c, -i])
  }
  for (const d of DELIMITERS) if (s.includes(d)) {
    const n = s.split(d).length
    for (let i = 0; i < Math.min(n, 6); i++) out.push(['piece', d, i])
    for (let i = 1; i <= Math.min(n, 3); i++) out.push(['piece', d, -i])
    if (n > 2) out.push(['after', d], ['beforeLast', d])
  }
  for (const o of ORDERS) { const n = dates(s, o).length; for (let i = 0; i < Math.min(n, 3); i++) out.push(['date', i, o]); if (n > 1) out.push(['date', -1, o]) }
  const dg = s.replace(/[^0-9]/g, '').length
  if (dg >= 7 && dg <= 16) for (const l of [3, 4, 2]) for (let i = 0; i + l <= dg; i++) out.push(['digits', i, l])
  return out
}
function* atoms(r) {
  if (!r.atoms) {
    r.atoms = []
    for (const k of r.keys) for (const x of extracts(r.f[k]))
      for (const t of x[0] === 'date' ? DATED : x[0] === 'digits' ? [['identity']] : TEXTUAL) { const a = field(k, x, t), v = r.value(a); if (v) r.atoms.push([a, v]) }
  }
  yield* r.atoms
}

// ---------------------------------------------------------------- the prior

const DEFAULTS = {
  'const': 1.0, 'const.word': 1.7, 'const.letter': 0.10, 'const.digit': 1.2, 'const.mark': 0.12,
  'field': 0.9, 'broken.letters': 2.4, 'broken.digits': 0.7,
  'x.token': 0.7, 'x.piece': 0.8, 'x.section': 0.3, 'x.rest': 1.4, 'x.date': 0.1, 'x.digits': 1.9, 'x.index': 0.35, 'x.fromEnd': 0.35, 'x.alnum': 0.2,
  'order.plain': 0, 'order.monthFirst': 0.4, 'order.dayFirst': 0.4,
  't.lower': 0.6, 't.upper': 0.6, 't.title': 0.6, 't.hyphenate': 0.7, 't.underscore': 0.7, 't.kebab': 0.7, 't.snake': 0.7, 't.squash': 0.9, 't.spaced': 0.8, 't.initial': 1.9, 't.initials': 1.5,
  't.amount': 0.6, 't.wholeAmount': 1.0, 't.pad': 0.8, 't.date': 0.3, 't.date.rare': 0.9,
  'from.name': 0.1, 'from.ext': 0, 'from.modified': 0.7, 'from.created': 1.3, 'from.text': 0.3, 'from.folder': 1.0, 'from.size': 2.0, 'from.title': 0.9, 'from.col': 0,
  'math': 1.6, 'math.number': 2.0, 'math.factor': 2.2, 'math.numberDigit': 0.9, 'math.natural': 0.4, 'math.divide': 0.3, 'math.subtract': 0.2,
}
const origin = f => f.startsWith('col.') ? 'from.col' : f === 'text.title' ? 'from.title' : f.startsWith('text.') ? 'from.text' : 'from.' + f
function features(a) {
  if (a.s !== undefined) { let d = 0, l = 0, m = 0; for (const c of a.s) { const k = kind(c); if (k === 1) l++; else if (k === 2) d++; else m++ } return [['const', 1], ['const.word', runs(a.s, 'letters').length], ['const.letter', l], ['const.digit', d], ['const.mark', m]] }
  const out = [['field', 1], [origin(a.f), 1], ['is.' + a.f, 1]], [x, p, q] = a.x
  const index = i => { out.push(['x.index', i >= 0 ? i : -i - 1]); if (i < 0) out.push(['x.fromEnd', 1]) }
  if (x === 'token') { out.push(['x.token', 1]); index(q); if (p === 'alnum') out.push(['x.alnum', 1]) }
  else if (x === 'piece') { out.push([p.length > 1 ? 'x.section' : 'x.piece', 1]); index(q) }
  else if (x === 'after' || x === 'beforeLast') out.push(['x.rest', 1])
  else if (x === 'date') { out.push(['x.date', 1], ['order.' + q, 1]); index(p) }
  else if (x === 'digits') out.push(['x.digits', 1])
  const [t, f] = a.t
  if (t === 'date') out.push([COMMON.has(f) ? 't.date' : 't.date.rare', 1], ['fmt.' + f, 1]); else if (t !== 'identity') out.push(['t.' + t, 1])
  return out
}
export class Prior {
  constructor(hints = {}) { this.hints = hints; this.memo = new Map() }
  weight(f) { return (DEFAULTS[f] ?? 0) + (this.hints[f] ?? 0) }
  sum(fs) { let c = 0; for (const [f, n] of fs) c += this.weight(f) * n; return Math.max(0.02, c) }
  atom(a) { let c = this.memo.get(a); if (c === undefined) { c = this.sum(a.features); this.memo.set(a, c) } return c }
  program(p) {
    if (p.atoms) return p.atoms.reduce((c, a) => c + this.atom(a), 0)
    const out = [['math', 1]], digits = n => plain(n).replace(/[^0-9]/g, '').replace(/^0+/, '').length
    if (typeof p.right === 'number') out.push(['math.number', 1], ['math.numberDigit', digits(p.right)])
    if (p.factor != null) out.push(['math.factor', 1], ['math.numberDigit', digits(p.factor)])
    if (p.style.decimals == null) out.push(['math.natural', 1])
    if (p.op === '÷') out.push(['math.divide', 1]); if (p.op === '−') out.push(['math.subtract', 1])
    return this.sum(out)
  }
  guard(p) { return p[0] === 'equals' ? this.hints['guard:' + p[2].toLowerCase()] ?? 0 : p[0] === 'contains' ? this.hints['guard:' + p[2]] ?? 0 : 0 }
}
/** What someone says while teaching nudges the prior. It can never override an example. */
export function narrate(text, fields) {
  const w = words(text.toLowerCase()), set = new Set(w), phrase = ' ' + w.join(' ') + ' ', h = {}; if (!w.length) return h
  const nudge = (f, by) => { h[f] = (h[f] ?? 0) + by }, says = (...x) => x.some(y => phrase.includes(` ${y} `))
  if (says('month', 'monthly', 'months')) for (const f of ['yyyy-MM', 'MMMM', 'MM', 'MMM', 'MMMM yyyy', 'MM-MMMM']) nudge('fmt.' + f, -1.5)
  if (says('year', 'yearly', 'years')) nudge('fmt.yyyy', -1.5)
  if (says('quarter', 'quarterly')) { nudge("fmt.'Q'Q", -2); nudge("fmt.yyyy-'Q'Q", -2) }
  if (says('modified', 'last changed', 'last edited')) nudge('from.modified', -2.5)
  if (says('created')) nudge('from.created', -2.5)
  if (says('file name', 'filename', 'in the name', 'from the name')) nudge('from.name', -1.5)
  if (says('inside', 'contents', 'content', 'in the document', 'in the file')) nudge('from.text', -1.5)
  if (says('day first', 'european', 'british')) nudge('order.dayFirst', -3)
  if (says('month first', 'american')) nudge('order.monthFirst', -3)
  if (says('lowercase', 'lower case')) { nudge('t.lower', -1); nudge('t.kebab', -1); nudge('t.snake', -1) }
  if (says('uppercase', 'upper case', 'all caps', 'capitals')) nudge('t.upper', -1)
  if (says('times', 'multiply', 'multiplied', 'product', 'total', 'tax', 'vat', 'percent')) { nudge('math', -1.5); nudge('math.number', -0.5) }
  if (says('round', 'rounded', 'cents')) nudge('math.natural', 2)
  if (says('everything', 'all files', 'every file', 'all of them', 'anything')) nudge('guard.always', -2.5)
  for (const f of fields) { const i = f.indexOf('.'), l = words((i < 0 ? f : f.slice(i + 1)).toLowerCase()); if (l.length && i >= 0 && l.every(x => set.has(x))) nudge('is.' + f, -2) }
  for (const x of set) if (len(x) >= 3) { nudge('guard:' + x, -1.8); nudge('guard:' + (x.endsWith('s') ? x.slice(0, -1) : x + 's'), -1.8) }
  return h
}

/** Costs become probabilities. */
function posterior(items) {
  if (!items.length) return []
  const best = Math.min(...items.map(i => i[1])), w = items.map(i => Math.exp(best - i[1])), z = w.reduce((a, b) => a + b, 0)
  return items.map((i, k) => ({ value: i[0], weight: w[k] / z })).sort((a, b) => b.weight - a.weight)
}
export function run(p, r) {
  if (p.math) return mathOut(p, r)
  let s = ''; for (const a of p.atoms) { const v = r.value(a); if (v === null) return null; s += v } return s
}
export const uses = p => p.math ? [p.left, ...(typeof p.right === 'string' ? [p.right] : [])] : [...new Set(p.atoms.filter(a => a.f).map(a => a.f))]

// ---------------------------------------------------------------- every program that fits

export class Space {
  constructor(o) { Object.assign(this, o) }
  static of(r, output) {
    const out = Array.from(output), n = out.length, maths = mathAll(r, output)
    if (n === 0) return new Space({ edges: [[]], end: 0, maths, dead: false })
    if (n > 160) return new Space({ edges: [], end: 0, maths, dead: true })
    const spans = new Map(), at = new Map(); out.forEach((c, i) => at.has(c) ? at.get(c).push(i) : at.set(c, [i]))
    for (const [a, value] of atoms(r)) {
      const v = Array.from(value); if (v.length > n) continue
      const starts = at.get(v[0]); if (!starts) continue
      if (v.length === 1 && isLetter(v[0]) && a.t[0] !== 'initial' && len(r.f[a.f]) !== 1) continue
      next: for (const s of starts) { if (s + v.length > n) continue; for (let k = 1; k < v.length; k++) if (out[s + k] !== v[k]) continue next; const key = s * (n + 1) + s + v.length; spans.has(key) ? spans.get(key).push(a) : spans.set(key, [a]) }
    }
    const cut = (i, t) => i > 0 && i < n && t(out[i - 1]) && t(out[i]) ? 0.5 : 0, edges = Array.from({ length: n + 1 }, () => [])
    for (let i = 0; i < n; i++) for (let j = i + 1; j <= n; j++) edges[i].push({ to: j, atoms: [lit(out.slice(i, j).join('')), ...(spans.get(i * (n + 1) + j) ?? [])], bl: cut(i, isLetter) + cut(j, isLetter), bd: cut(i, isNumber) + cut(j, isNumber) })
    return new Space({ edges, end: n, maths, dead: false })
  }
  get empty() { return this.dead && !this.maths.length }
  and(o, r, output) {
    const maths = this.maths.filter(a => mathOut(a, r) === output), none = () => new Space({ edges: [], end: 0, maths, dead: true })
    if (this.dead || o.dead) return none()
    if (this.end === 0 || o.end === 0) return new Space({ edges: [[]], end: 0, maths, dead: !(this.end === 0 && o.end === 0) })
    o.index ??= o.edges.map(es => { const m = new Map(); for (const e of es) for (const a of e.atoms) m.has(a) ? m.get(a).push(e) : m.set(a, [e]); return m })
    const w = o.edges.length, out = new Map(), queue = [0], seen = new Set([0])
    while (queue.length) {
      const key = queue.pop(), a = Math.floor(key / w), b = key % w, row = new Map(), idx = o.index[b]; if (!idx.size) continue
      for (const e of this.edges[a]) for (const atom of e.atoms) { const hits = idx.get(atom); if (hits) for (const f of hits) {
        if ((e.to === this.end) !== (f.to === o.end)) continue
        const to = e.to * w + f.to; let x = row.get(to); if (!x) { x = { to, atoms: [], bl: Math.max(e.bl, f.bl), bd: Math.max(e.bd, f.bd) }; row.set(to, x) }
        x.atoms.push(atom); if (!seen.has(to)) { seen.add(to); queue.push(to) }
      } }
      out.set(key, row)
    }
    const goal = this.end * w + o.end; if (!seen.has(goal)) return none()
    const alive = new Set([goal]); for (const key of [...out.keys()].sort((x, y) => y - x)) if (key !== goal) for (const to of out.get(key).keys()) if (alive.has(to)) { alive.add(key); break }
    if (!alive.has(0)) return none()
    const order = [...alive].sort((x, y) => x - y), num = new Map(order.map((k, i) => [k, i]))
    return new Space({ edges: order.map(k => [...(out.get(k)?.values() ?? [])].filter(e => alive.has(e.to)).map(e => ({ ...e, to: num.get(e.to) })).sort((x, y) => x.to - y.to)), end: num.get(goal), maths, dead: false })
  }
  /** The `limit` cheapest programs. With probes, only ones that behave differently on at least one of them. */
  best(limit, prior, probes = [], perEdge = 12) {
    const k = probes.length ? limit * 3 : limit, found = this.maths.map(a => [a, prior.program(a)])
    if (!this.dead) {
      if (this.end === 0) found.push([{ atoms: [] }, 0.5]); else {
        const sig = new Map(), sign = a => { let s = sig.get(a); if (s === undefined) { s = probes.map(p => p.value(a) ?? '\u0000').join('\u0001'); sig.set(a, s) } return s }
        const bl = prior.weight('broken.letters'), bd = prior.weight('broken.digits'), n = this.edges.length, free = Array.from({ length: n }, () => []), fld = Array.from({ length: n }, () => [])
        free[this.end] = [[0, null]]; fld[this.end] = [[0, null]]
        for (let i = n - 1; i >= 0; i--) if (i !== this.end) {
          const consts = [], fields = []
          for (const e of this.edges[i]) {
            let same; const extra = e.bl * bl + e.bd * bd; let opts = []
            for (const a of e.atoms) {
              if (a.s !== undefined) for (const p of fld[e.to]) consts.push([prior.atom(a) + extra + p[0], a, p[1]])
              else {
                let idle = 0
                if (a.t[0] !== 'identity' && a.t[0] !== 'pad') { same ??= new Set(e.atoms.filter(b => b.f && b.t[0] === 'identity').map(b => b.f + '\u0001' + b.x.join('\u0002'))); if (same.has(a.f + '\u0001' + a.x.join('\u0002'))) idle = 1.4 }
                opts.push([prior.atom(a) + idle, a])
              }
            }
            if (probes.length && opts.length > 1) { const by = new Map(); for (const o of opts) { const s = sign(o[1]), h = by.get(s); if (!h || o[0] < h[0]) by.set(s, o) } opts = [...by.values()] }
            if (opts.length > perEdge) { opts.sort((x, y) => x[0] - y[0]); opts.length = perEdge }
            for (const [c, a] of opts) for (const p of free[e.to]) fields.push([c + extra + p[0], a, p[1]])
          }
          fields.sort((x, y) => x[0] - y[0]); consts.sort((x, y) => x[0] - y[0]); const top = fields.slice(0, k)
          fld[i] = top.map(x => [x[0], { a: x[1], n: x[2] }]); free[i] = top.concat(consts.slice(0, k)).sort((x, y) => x[0] - y[0]).slice(0, k).map(x => [x[0], { a: x[1], n: x[2] }])
        }
        for (const [c, path] of free[0]) { const as = []; for (let p = path; p; p = p.n) as.push(p.a); found.push([{ atoms: as }, c]) }
      }
    }
    found.sort((x, y) => x[1] - y[1]); if (!probes.length) return found.slice(0, limit)
    const slot = new Set(), out = []; for (const x of found) { const does = probes.map(p => run(x[0], p) ?? '\u0000').join('\u0001'); if (!slot.has(does)) { slot.add(does); out.push(x) } }
    return out.slice(0, limit)
  }
  /** How many distinct programs are left, as a power of ten. */
  get log10() {
    if (this.dead) return this.maths.length ? Math.log10(this.maths.length) : -Infinity
    if (this.end === 0) return 0
    const n = this.edges.length, free = Array(n).fill(0), fld = Array(n).fill(0); free[this.end] = fld[this.end] = 1
    for (let i = n - 1; i >= 0; i--) if (i !== this.end) for (const e of this.edges[i]) { const c = e.atoms.some(a => a.s !== undefined) ? 1 : 0, f = (e.atoms.length - c) * free[e.to]; fld[i] += f; free[i] += f + c * fld[e.to] }
    return Math.log10(Math.max(1, free[0] + this.maths.length))
  }
}

// ---------------------------------------------------------------- when a rule applies

export const wordShape = s => { let out = '', last = ''; for (const c of s) { const n = kind(c), k = n === 1 ? 'a' : n === 2 ? '9' : c; if (k !== last || (k !== 'a' && k !== '9')) out += k; last = k } return out }
export function holds(p, r) {
  const v = r.get(p[1])
  switch (p[0]) {
    case 'equals': return v !== undefined && v.toLowerCase() === p[2].toLowerCase()
    case 'contains': return v !== undefined && words(v.toLowerCase()).includes(p[2])
    case 'has': return !!v; case 'missing': return !v
    case 'shape': return v !== undefined && wordShape(v) === p[2]
    case 'atLeast': { const n = r.num(p[1]); return n !== null && n >= p[2] }
    case 'below': { const n = r.num(p[1]); return n !== null && n < p[2] }
  }
}
export const all = (c, r) => c.every(p => holds(p, r))
const sigDigits = d => Math.max(1, plain(d).replace(/[^0-9]/g, '').replace(/0+$/, '').length)
function guardCost(p) {
  const [k, f, v] = p, short = k === 'contains' && len(v) < 3
  switch (k) {
    case 'equals': return f === 'ext' ? 0.4 : f.startsWith('col.') ? 1.2 : 3.5
    case 'contains': return f === 'name' ? (short ? 2.7 : 1.9) : short ? 3.2 : 2.6
    case 'has': return 1.8; case 'missing': return 2.2; case 'shape': return 2.8
    default: return 1.6 + 0.6 * (sigDigits(v) - 1)
  }
}
function roundest(lo, hi) { let step = 10 ** Math.ceil(Math.log10(Math.max(Math.abs(hi), Math.abs(lo), 1))); while (step > 1e-4) { for (const s of [step, step / 2]) { const c = Math.floor(hi / s) * s; if (c > lo) return c } step /= 10 } return hi }
function steps(lo, hi) {
  const out = [roundest(lo, hi)]; let step = 10 ** Math.ceil(Math.log10(Math.max(Math.abs(hi), Math.abs(lo), 1)))
  while (step > 1e-3 && out.length < 14) {
    for (const s of [step, step / 2]) { const first = Math.floor(lo / s) * s + s, n = Math.trunc(Math.min(20, Math.max(0, (hi - first) / s + 1))); if (n > 12) return out; for (let i = 0; i < n; i++) { const c = first + i * s; if (c <= hi && !out.includes(c)) out.push(c) } }
    step /= 10
  }
  return out
}
function guards(mine, reject, universe, always, prior) {
  const first = mine[0], preds = []; if (!first) return []
  const timeless = f => f !== 'modified' && f !== 'created' && f !== 'size'
  for (const f of first.keys) {
    const v = first.f[f]; if (!v) { preds.push(['missing', f]); continue }
    if (len(v) <= 40 && timeless(f)) preds.push(['equals', f, v])
    if (f === 'name' || f.startsWith('col.')) preds.push(['shape', f, wordShape(v)])
    if (f.startsWith('text.') || f.startsWith('col.')) preds.push(['has', f])
    if (timeless(f)) for (const w of new Set(words(v.toLowerCase()))) if (!/^[0-9]+$/.test(w)) preds.push(['contains', f, w])
  }
  for (const f of first.keys) {
    const a = mine.map(r => r.num(f)).filter(x => x !== null), b = reject.map(r => r.num(f)).filter(x => x !== null); if (a.length !== mine.length || !b.length) continue
    const lo = Math.min(...a), hi = Math.max(...a), tb = Math.max(...b), ts = Math.min(...b)
    if (tb < lo) for (const c of steps(tb, lo)) preds.push(['atLeast', f, c]); if (ts > hi) for (const c of steps(hi, ts)) preds.push(['below', f, c])
  }
  for (const f of [...new Set(reject.flatMap(r => r.keys))].filter(f => first.f[f] === undefined).sort()) preds.push(['missing', f])
  const ok = preds.filter(p => mine.every(r => holds(p, r))), family = {}
  const cutoff = p => p[0] === 'atLeast' || p[0] === 'below'; for (const p of ok) if (cutoff(p)) family[p[1]] = (family[p[1]] ?? 0) + 1
  const price = p => {
    let c = Math.max(0.1, guardCost(p) + prior.guard(p)); if (cutoff(p)) c += Math.log(family[p[1]]); if (always < 1 && !reject.length) c += 2
    if (universe.length > mine.length) { let h = 0; for (const r of universe) if (holds(p, r)) h++; if (h <= mine.length) c += 2.5; else if (universe.length >= 4 && h <= mine.length * 2) c += 0.8 }
    return c
  }
  const priced = ok.map(p => [p, price(p)]).sort((x, y) => x[1] - y[1]).slice(0, 48), clean = c => !reject.some(r => all(c, r)); let found = []
  if (!reject.length) found.push([[], Math.max(0, always + (prior.hints['guard.always'] ?? 0))])
  for (const [p, c] of priced) if (clean([p])) found.push([[p], c])
  for (let i = 0; i < priced.length; i++) for (let j = i + 1; j < priced.length; j++) if (priced[i][0][1] !== priced[j][0][1]) { const c = [priced[i][0], priced[j][0]]; if (clean(c)) found.push([c, priced[i][1] + priced[j][1] + 0.5]) }
  if (!found.length) {
    const chosen = []; let left = reject, cost = 0
    while (left.length && chosen.length < 5) {
      let next = null, most = -1; for (const x of priced) { const n = left.filter(r => !holds(x[0], r)).length; if (n > most) { most = n; next = x } }
      if (!next || most <= 0) return []; chosen.push(next[0]); cost += next[1]; left = left.filter(r => holds(next[0], r))
    }
    if (!left.length) found.push([chosen, cost])
  }
  return posterior(found.sort((x, y) => x[1] - y[1]).slice(0, 24))
}

// ---------------------------------------------------------------- rules, predictions, questions

const byWeight = (a, b) => b.weight - a.weight || ((a.output ?? '') < (b.output ?? '') ? -1 : 1)
export class Rules {
  constructor(rules) { this.rules = rules; this.unexplained = [] }
  applies(r) { return this.rules.map(x => { let w = 0; for (const c of x.conditions) if (all(c.value, r)) w += c.weight; return w }) }
  predict(r) {
    const ap = this.applies(r), idx = this.rules.map((_, i) => i), top = is => is.reduce((b, i) => b < 0 || ap[i] > ap[b] ? i : b, -1)
    const g = idx.filter(i => !this.rules[i].exception), i = top(g), general = i < 0 || ap[i] <= 0.01 ? { output: null, weight: 1, others: [], rule: null, doubt: 0 } : this.outcome(i, ap[i] * ap[i] / g.reduce((s, k) => s + ap[k], 0), r)
    const x = top(idx.filter(i => this.rules[i].exception)); if (x < 0 || ap[x] <= 0.01) return general
    const w = Math.min(1, ap[x]), special = this.outcome(x, 1, r), mass = new Map()
    for (const [p, k] of [[special, w], [general, 1 - w]]) for (const o of [p, ...p.others]) mass.set(o.output, (mass.get(o.output) ?? 0) + o.weight * k)
    const ranked = [...mass].map(([output, weight]) => ({ output, weight })).filter(o => o.weight > 1e-6).sort(byWeight), t = ranked.shift()
    return { ...t, others: ranked, rule: t.output === special.output ? x : general.rule ?? x, doubt: special.doubt * w + general.doubt * (1 - w) }
  }
  outcome(i, scale, r) {
    const rule = this.rules[i], mass = new Map(); let none = rule.programs.length ? 1 - scale : 1
    for (const p of rule.programs) { const o = run(p.value, r); if (o !== null && (o || rule.programs.length === 1)) mass.set(o, (mass.get(o) ?? 0) + p.weight * scale); else none += p.weight * scale }
    const ranked = [...mass].map(([output, weight]) => ({ output, weight })); if (none > 1e-6) ranked.push({ output: null, weight: none }); ranked.sort(byWeight)
    const k = rule.examples.length; let keep = 1
    if (k > 0 && this.rules.length > 1) keep = (k + 1.5) / (k + 2.5); else if (k > 0 && rule.programs.length && !uses(rule.programs[0].value).length) keep = (k + 1) / (k + 3)
    keep = Math.min(keep, 1 - (rule.surprise ?? 0)); for (const o of ranked) o.weight *= keep
    const t = ranked.shift(); return { ...t, others: ranked, rule: i, doubt: 1 - keep }
  }
}
export const entropy = p => -[p.weight, p.doubt, ...p.others.map(o => o.weight)].reduce((s, w) => s + (w > 1e-9 ? w * Math.log2(w) : 0), 0)

export class Learner {
  constructor({ prior = new Prior(), always = 2.2, beam = 64 } = {}) { this.prior = prior; this.always = always; this.beam = beam }
  /** `examples` are `{ input: Rec, output: string|null }`. The result reproduces all of them or says which it cannot. */
  learn(examples, universe = []) {
    const used = [], records = universe.length ? universe : examples.map(e => e.input), wrong = i => rules.predict(examples[i].input).output !== examples[i].output; let rules = new Rules([]), bad = []
    this.spaces = this.cache ?? new Map()
    examples.forEach((ex, i) => { if (used.length) { const p = rules.predict(ex.input); if (p.output === ex.output && p.weight > 0.995) return } used.push(i); [rules, bad] = this.fit(examples, used, records) })
    for (let k = 0; k < 4; k++) { const b = examples.findIndex((_, i) => !used.includes(i) && wrong(i)); if (b < 0) break; used.push(b); used.sort((x, y) => x - y); [rules, bad] = this.fit(examples, used, records) }
    rules.unexplained = [...examples.keys()].filter(i => bad.includes(i) || wrong(i))
    return rules
  }
  fit(examples, used, universe) {
    const groups = [], bad = [], prior = this.prior, one = s => s.best(1, prior)[0]?.[1]
    for (const i of used) {
      const { input, output } = examples[i]; if (output === null) continue
      const key = input.id + '\u0000' + output; let space = this.spaces.get(key); if (!space) { space = Space.of(input, output); this.spaces.set(key, space) }
      const own = one(space); if (own === undefined) { bad.push(i); continue }
      let join = null
      for (const g of groups) { const s = g.space.and(space, input, output); if (s.empty) continue; const c = one(s); if (c === undefined) continue; const saving = g.cost + own + 3 - c; if (saving > 0 && saving > (join?.saving ?? 0)) join = { g, s, c, saving } }
      if (join) { join.g.members.push(i); join.g.space = join.s; join.g.cost = join.c } else groups.push({ members: [i], space, cost: own })
    }
    const negatives = used.filter(i => examples[i].output === null).map(i => examples[i].input), step = Math.max(1, Math.floor(universe.length / 24)), sample = universe.filter((_, i) => i % step === 0)
    const probes = [...sample, ...used.slice(0, 3).flatMap(i => [examples[i].input, ...(examples[i].input.vary ??= examples[i].input.variations())])], members = groups.map(g => g.members.map(i => examples[i].input))
    const learn = (mine, reject) => guards(mine, reject, universe, this.always, prior), others = f => members.flatMap((m, h) => f(h) ? m : [])
    const alone = members.map((m, g) => learn(m, [...others(h => h !== g), ...negatives])), final = [...alone], special = new Set(); let left = []
    groups.forEach((_, g) => {
      if (alone[g].length) return
      const excused = members.map((_, h) => h).filter(h => h !== g && alone[h].length); let no = []
      if (negatives.length) { const shown = members.flat(), a = learn(negatives, shown); no = a.length ? [a] : negatives.map(n => learn([n], shown)); if (no.some(x => !x.length)) no = [] }
      const mine = learn(members[g], [...others(h => h !== g && !excused.includes(h)), ...(no.length ? [] : negatives)]); if (!mine.length) return
      const claims = r => mine.some(c => all(c.value, r)); final[g] = mine; for (const h of excused) if (members[h].some(claims)) special.add(h); if (negatives.some(claims)) left = no
    })
    const rules = []
    groups.forEach((g, k) => { if (!final[k].length) { bad.push(...g.members); return } rules.push({ conditions: final[k], programs: posterior(g.space.best(this.beam, prior, probes)), examples: [...g.members], log10: g.space.log10, exception: special.has(k), space: g.space }) })
    const refused = used.filter(i => examples[i].output === null)
    for (const c of left) rules.push({ conditions: c, programs: [], examples: refused.filter(i => c.some(x => all(x.value, examples[i].input))), log10: 0, exception: true })
    for (const r of rules) {
      const own = new Set(r.examples), inside = used.filter(j => !own.has(j) && r.conditions.some(c => c.weight > 0.05 && all(c.value, examples[j].input)))
      const n = new Set(inside.map(j => rules.findIndex(x => x.examples.includes(j)))).size; if (n > 0) r.surprise = (n + 1) / (own.size + inside.length + 1)
    }
    return [new Rules(rules), bad]
  }
}
function novelty(r, every) {
  let n = 0, c = 0
  for (const f of r.keys) { const x = r.num(f); if (x === null) continue; let lo = Infinity, hi = -Infinity; for (const o of every.slice(0, 200)) { const v = o.num(f); if (v !== null) { lo = Math.min(lo, v); hi = Math.max(hi, v) } } if (!(hi > lo)) continue; n += Math.abs((x - lo) / (hi - lo) - 0.5) * 2; c++ }
  return c ? n / c : 0
}
/** The most informative thing to ask, or null when nothing is worth interrupting for. */
export function question(rules, records, known = []) {
  const seen = new Set(known.map(e => e.input.id)); let best = null, top = 0
  records.forEach((r, index) => {
    if (seen.has(r.id)) return
    const p = rules.predict(r), h = entropy(p); if (p.rule === null || !(h > 0.45)) return
    const rank = h + 0.25 * novelty(r, records); if (!(rank > top)) return
    const options = [p, ...p.others].filter(o => o.weight > 0.03).slice(0, 3).map(({ output, weight }) => ({ output, weight })); if (!(options.length > 1 || p.doubt > 0.2)) return
    top = rank; best = { index, options, bits: h }
  })
  return best
}
