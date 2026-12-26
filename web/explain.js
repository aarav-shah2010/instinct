// What a rule does, in words; where each piece of a result came from; and the file the Mac app can open.
import { dates, plain, uses, run, words } from './engine.js'

export const fieldName = f => ({ name: 'file name', ext: 'extension', modified: 'date modified', 'text.title': 'first line' })[f] ?? (f.includes('.') ? f.slice(f.indexOf('.') + 1) : f)
const nth = i => i === -1 ? 'last' : i === -2 ? 'second to last' : i < 0 ? `${-i}th from last` : ['first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh', 'eighth'][Math.min(i, 7)]
const formatName = f => ({ 'yyyy-MM-dd': '2026-03-14', 'yyyy-MM': '2026-03', yyyy: 'year', MM: 'month number', dd: 'day', d: 'day', MMMM: 'month name', MMM: 'short month', "'Q'Q": 'quarter', "yyyy-'Q'Q": '2026-Q1' })[f] ?? f

export function atomText(a) {
  let s = fieldName(a.f); const [x, p, q] = a.x
  if (x === 'token') s = `${nth(q)} ${p === 'digits' ? 'number' : 'word'} of ${s}`
  else if (x === 'piece') s = `${nth(q)} part of ${s} split at “${p === ' ' ? 'space' : p.trim()}”`
  else if (x === 'after') s = `${s} after “${p}”`; else if (x === 'beforeLast') s = `${s} before the last “${p}”`
  else if (x === 'digits') s = `digits ${p + 1}–${p + q} of ${s}`
  else if (x === 'date') { s = a.f === 'modified' ? 'date modified' : (p === 0 && a.f !== 'name' && a.f !== 'text.title' ? s : (p === 0 ? '' : nth(p) + ' ') + 'date in ' + s) + (q === 'dayFirst' ? ', day first' : q === 'monthFirst' ? ', month first' : '') }
  const [t, v] = a.t
  switch (t) {
    case 'identity': return s; case 'date': return `${s} as ${formatName(v)}`
    case 'lower': return s + ', lowercase'; case 'upper': return s + ', uppercase'; case 'title': return s + ', capitalised'
    case 'hyphenate': case 'kebab': return s + ', hyphenated'; case 'underscore': case 'snake': return s + ', underscored'
    case 'squash': return s + ', no spaces'; case 'spaced': return s + ', with spaces'; case 'initial': return 'initial of ' + s; case 'initials': return 'initials of ' + s
    case 'amount': return s + ' as a plain number'; case 'wholeAmount': return s + ' without decimals'; case 'pad': return `${s}, ${v} digits`
  }
}
/** A program as text and slots. */
export function parts(p) {
  if (p.atoms) return p.atoms.length ? p.atoms.map(a => a.s !== undefined ? { text: a.s } : { slot: atomText(a) }) : [{ text: 'blank' }]
  const out = [{ slot: fieldName(p.left) }, { text: ` ${p.op} ` }, typeof p.right === 'string' ? { slot: fieldName(p.right) } : { text: plain(p.right) }]
  if (p.factor != null) out.push({ text: ' × ' + plain(p.factor) })
  if (p.style.decimals != null) out.push({ text: p.style.decimals === 0 ? ', rounded' : `, ${p.style.decimals} decimals`, note: true })
  return out
}
export const sentence = p => parts(p).map(x => x.slot ? `[${x.slot}]` : x.text).join('')
export function test(p) {
  const [k, f, v] = p, n = fieldName(f)
  switch (k) {
    case 'equals': return f === 'ext' ? `it is a .${v} file` : `${n} is “${v}”`
    case 'contains': return `${f === 'name' ? 'the name' : n} contains “${v}”`
    case 'has': return `it has a ${n}`; case 'missing': return `${n} is blank`; case 'shape': return `${n} looks like “${v}”`
    case 'atLeast': return `${n} is ${plain(v)} or more`; case 'below': return `${n} is under ${plain(v)}`
  }
}
export const condition = (c, thing) => c.length ? 'When ' + c.map(test).join(' and ') : `For every ${thing}`
export function when(rule, thing) {
  const c = rule.conditions[0]?.value ?? []
  if (rule.exception) return condition(c, thing).replace('When ', 'Except when ')
  const told = new Set(c.map(p => p[1])), need = [...new Set((rule.programs[0] ? uses(rule.programs[0].value) : []).filter(f => f.startsWith('text.') && f !== 'text.title' && !told.has(f)).map(fieldName))], s = condition(c, thing)
  return need.length ? s + (c.length && !s.includes('it is a') ? ' and it has ' : ' with ') + need.map(n => `“${n}”`).join(' and ') + ' inside' : s
}
export function suggestName(rules, column) {
  if (column) return `Fill in ${column}`
  const r = rules.rules.find(r => !r.exception); if (!r) return 'File things'
  let what = 'files'; for (const p of r.conditions[0]?.value ?? []) if (p[0] === 'equals' && p[1] === 'ext') { if (what === 'files') what = p[2].toUpperCase() + 's' } else if (p[0] === 'contains') what = p[2].endsWith('s') ? p[2] : p[2] + 's'
  const first = r.programs[0]?.value.atoms?.[0]; return first?.s?.includes('/') ? `File ${what} into ${first.s.split('/')[0]}` : (rules.rules.length > 1 ? 'Sort ' : 'Rename ') + what
}

/** For one item: each stretch of the result, the fact it came from, and where in that fact it was read. */
export function provenance(p, r) {
  if (p.math) { const s = run(p, r); return s === null ? [] : [{ text: s, from: uses(p).map(f => ({ field: f, a: 0, b: r.f[f].length })) }] }
  const out = []
  for (const a of p.atoms) {
    const v = r.value(a); if (v === null) return []
    if (a.s !== undefined) { out.push({ text: v }); continue }
    const s = r.f[a.f]; let lo = 0, hi = s.length; const [x, m, n] = a.x
    if (x === 'date') { const all = dates(s, n), d = all[m >= 0 ? m : all.length + m]; const c = Array.from(s); lo = c.slice(0, d.from).join('').length; hi = c.slice(0, d.to).join('').length }
    else if (x !== 'whole' && x !== 'digits') {
      if (x === 'token') { const re = m === 'digits' ? /[0-9]+/g : m === 'letters' ? /\p{L}+/gu : /[\p{L}\p{N}]+/gu, all = [...s.matchAll(re)], h = all[n >= 0 ? n : all.length + n]; if (h) { lo = h.index; hi = lo + h[0].length } }
      else if (x === 'piece') { const all = s.split(m), i = n >= 0 ? n : all.length + n; lo = all.slice(0, i).reduce((t, y) => t + y.length + m.length, 0); hi = lo + all[i].length }
      else if (x === 'after') lo = s.indexOf(m) + m.length; else hi = s.lastIndexOf(m)
      while (s[lo] === ' ' && lo < hi) lo++; while (s[hi - 1] === ' ' && hi > lo) hi--
    }
    out.push({ text: v, why: atomText(a), from: [{ field: a.f, a: lo, b: hi }] })
  }
  return out
}

// The same file format as `instinct export`. No examples leave with it.
const tagged = (k, ...v) => ({ [k]: Object.fromEntries(v.map((x, i) => ['_' + i, x])) })
const atomJSON = a => a.s !== undefined ? tagged('const', a.s) : tagged('field', { field: a.f, extract: tagged(...a.x), transform: tagged(...a.t) })
const programJSON = p => {
  if (p.atoms) return tagged('concat', p.atoms.map(atomJSON))
  const { prefix, suffix, decimals, grouped } = p.style, o = { left: p.left, op: p.op, right: typeof p.right === 'string' ? tagged('field', p.right) : tagged('number', p.right), style: { prefix, suffix, grouped } }
  if (decimals != null) o.style.decimals = decimals; if (p.factor != null) o.factor = p.factor; return tagged('arithmetic', o)
}
export const rulesJSON = R => ({ unexplained: [], rules: R.rules.map(r => ({ conditions: r.conditions.slice(0, 1).map(c => ({ value: { all: c.value.map(p => tagged(...p)) }, weight: 1 })), programs: r.programs.slice(0, 1).map(p => ({ value: programJSON(p.value), weight: 1 })), examples: [], log10Size: Math.max(0, r.log10), ...(r.exception ? { exception: true } : {}), ...(r.surprise ? { surprise: r.surprise } : {}) })) })
export function skillFile({ name, rules, note, table }) {
  const body = table ? tagged('table', { inputHeader: table.header, columns: [...table.header.filter(h => h !== table.column).map(h => ({ name: h, kind: tagged('keep', h), examples: [] })), { name: table.column, kind: tagged('derive', rulesJSON(rules)), examples: [], ...(table.header.includes(table.column) ? { fallback: table.column } : {}) }], dropExamples: [], narration: '' })
    : tagged('files', { root: '', sources: [''], readsContents: true, examples: [], narration: '', rules: rulesJSON(rules) })
  if (table) body.table._0.columns.sort((a, b) => { const at = n => { const i = table.header.indexOf(n); return i < 0 ? 1e9 : i }; return at(a.name) - at(b.name) })
  return JSON.stringify({ instinct: 1, includesExamples: false, skill: { id: crypto.randomUUID().toUpperCase(), name, phrases: [name], version: 1, created: new Date().toISOString().slice(0, 19) + 'Z', note, approved: false, permissions: { folders: [], apps: [] }, format: 1, body } }, null, 1)
}
export { words }
