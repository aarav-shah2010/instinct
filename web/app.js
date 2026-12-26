import { Mind, howMany, keyOf, complete, revive, GATE } from './mind.js'
import { parts, sentence, when, condition, suggestName, provenance, skillFile, fieldName } from './explain.js'
import { DOCUMENTS, LATER, TABLE, fileItem, csv, toCSV, rowItem } from './world.js'
import { Rec } from './engine.js'
import { Loom } from './loom.js'
import { zip } from './zip.js'

const $ = s => document.querySelector(s), clamp = (x, a, b) => Math.min(b, Math.max(a, x))
function el(tag, props = {}, ...kids) { const n = document.createElement(tag); for (const [k, v] of Object.entries(props)) if (k.startsWith('on')) n.addEventListener(k.slice(2), v); else if (k === 'style') n.style.cssText = v; else if (v === true) n.setAttribute(k, ''); else if (v !== false && v != null) n.setAttribute(k, v); n.append(...kids.flat().filter(x => x != null && x !== false)); return n }
const plural = (n, w) => `${n} ${w}${n === 1 ? '' : 's'}`

const DYE = { madder: [.77, .125, .227], marigold: [.90, .60, .07], indigo: [.14, .28, .56], verdigris: [.10, .52, .44], umber: [.50, .30, .17], loose: [.88, .92, .86] }
const VAR = n => `var(--${n})`, OPTION = ['madder', 'marigold', 'indigo', 'verdigris'], RULES = ['madder', 'indigo', 'verdigris', 'umber'], PIECE = ['indigo', 'verdigris', 'umber', 'marigold']
const calm = matchMedia('(prefers-reduced-motion: reduce)'), store = { get(k) { try { return JSON.parse(localStorage.getItem('instinct.' + k)) } catch { return null } }, set(k, v) { try { localStorage.setItem('instinct.' + k, JSON.stringify(v)) } catch { say('This browser is not keeping skills between visits. Download them to keep them.') } } }

const loom = new Loom($('#loom'))
const S = { world: 'files', view: 'loom', mind: null, minds: {}, table: null, look: null, slots: [], at: null, edit: null, open: -1, phase: 'teach', arrived: 0, skill: null, follow: -1, intro: false, own: null, demo: false, skills: (store.get('skills') ?? []).map(s => ({ ...s, versions: s.versions.map(v => ({ ...v, lessons: v.lessons.map(revive) })) })) }
const G = { W: 0, H: 0 }, cam = { lift: 0, turn: 0, liftTo: 0, turnTo: 0, v: 0, w: 0 }
let rows = [], awake = false, last = 0, dirty = true, top0 = 0, seenScroll = -1

// ───── Inside the Mac app the page only draws and asks. Swift works everything out again and does the renaming.

const bridge = window.webkit?.messageHandlers?.instinct, HOST = !!bridge && location.search === '?host', tell = (type, body = {}) => bridge.postMessage({ type, ...body })
const taughtHere = () => S.mind.lessons.map(l => ({ i: S.mind.items.findIndex(x => x.rec.id === l.rec.id), out: l.out })), shownHere = (from = 0) => Object.fromEntries(S.look.rows.flatMap((r, i) => i >= from && ['ready', 'shown'].includes(r.state) && r.output ? [[S.mind.items[i].label, r.output]] : []))
const fromMac = ({ label, fields }) => { const keys = Object.keys(fields).filter(k => k.startsWith('text.')).sort((a, b) => (b === 'text.title') - (a === 'text.title')); return { label, rec: new Rec(fields), lines: keys.map(k => k === 'text.title' ? fields[k] : `${k.slice(5)}: ${fields[k]}`), at: Object.fromEntries(keys.map((k, i) => [k, i])) } }
function hosted(m) {
  S.busy = false
  if (m.event === 'open') { S.practice = m.practice; open('files', { mind: new Mind(m.items.map(fromMac), { prior: m.prior }) }); return }
  if (m.event === 'done') { if (!S.pending) S.first = S.mind.items.length; S.pending = false; S.phase = 'ran'; S.report = m }
  else if (m.event === 'more') { S.first = S.mind.items.length; m.items.map(fromMac).forEach((it, k) => { S.mind.items.push(it); rows.push({ y: G.end + 200 + k * 170, v: 0, node: null, placed: true, h: 60 }) }); S.arrived = m.items.length; S.pending = true; if (loom.ok) loom.ink(S.mind.items.map(i => i.lines)); setTimeout(() => scrollTo({ top: 1e6, behavior: calm.matches ? 'auto' : 'smooth' }), 30) }
  else if (m.event === 'undone') { say(m.why); if (S.arrived) S.pending = true; else S.phase = 'teach' }
  else if (m.event === 'failed') say(m.why)
  refresh() }
function hostFoot(n, note, go, also) {
  const some = n.go ? `Rename ${plural(n.go, 'file')}` : 'Nothing to rename', k = S.arrived ? S.look.rows.slice(S.first).filter(r => r.state === 'ready').length : 0
  if (S.busy) { note.textContent = 'Renaming.'; go('Stop', () => tell('stop')); return }
  if (S.pending) { note.textContent = `${S.arrived} new files nobody has shown it. ${S.arrived - k} left alone.`; go(`Rename ${plural(k, 'file')}`, () => { S.busy = true; tell('run', { shown: shownHere(S.first) }); refresh() }); return }
  if (S.phase === 'ran') { note.textContent = `Done. ${plural(S.report.done, 'file')} renamed on this Mac. ${S.report.problems.join(' ')}`; if (S.report.canUndo) also('Undo', () => tell('undo', { first: !S.arrived })); if (S.practice && !S.arrived) go('Let five more arrive', () => tell('more')); else go('Done', () => tell('close')); return }
  if (!S.look.rules.rules.length) { note.textContent = S.practice ? 'These are made-up files in a practice folder.' : 'Nothing changes until you approve it.'; also('Close', () => tell('close')); return }
  note.replaceChildren(`${n.stays ? `${n.stays} left alone. ` : ''}${n.wait ? `${n.wait} waiting for you. ` : ''}`, ...unasked(), 'Nothing has changed on disk yet.'); if (S.edit) return; if (S.at !== null) { go('Back to now', () => { S.at = null; refresh() }); return }
  const box = $('#called'); if (document.activeElement !== box && !S.called) box.value = suggestName(S.look.rules); box.hidden = false
  also('Save for later', () => tell('save', { lessons: taughtHere(), name: box.value })); go(some, approve, !n.go) }

// ───── Worlds

function open(world, { mind, table } = {}) {
  S.world = world; S.view = 'loom'; S.phase = 'teach'; S.arrived = 0; S.at = null; S.edit = null; S.open = -1; S.skill = null; S.demo = false; S.table = table ?? null; S.minds = {}; S.follow = -1
  if (world === 'files') S.mind = mind ?? new Mind(DOCUMENTS.map(fileItem))
  else if (world === 'table') { S.table = table ?? { ...csv(TABLE), practice: true, extra: ['Total'] }; S.column = S.table.extra?.[0] && S.table.practice ? 'Client' : S.table.header[0]; S.mind = mindFor(S.column) }
  else S.mind = mind ?? S.own
  scrollTo(0, 0); fresh(); refresh()
}
function mindFor(column) { return S.minds[column] ??= new Mind(S.table.rows.map(r => rowItem(S.table, r)), { column }) }
function fresh() { // new sheets on the loom
  rows = (S.mind?.items ?? []).map((_, i) => rows[i] ? { ...rows[i], node: null } : { y: 0, v: 0, node: null }); $('#rows').replaceChildren(); S.slots = []; if (S.mind && loom.ok) loom.ink(S.mind.items.map(i => i.lines)) }

// ───── Learning. Runs on every keystroke.

function lessonsNow() {
  let l = S.at === null ? S.mind.lessons : S.mind.lessons.slice(0, S.at)
  if (S.edit && S.edit.touched) { const it = S.mind.items[S.edit.i], out = S.mind.column ? S.edit.text : complete(S.edit.text, it.label); l = [...l.filter(x => x.rec !== it.rec), { rec: it.rec, label: it.label, out: out || null }] }
  return l
}
function refresh() {
  const m = S.mind; if (m) {
    const look = m.look(lessonsNow()), usable = !S.edit?.touched || look.rules.rules.length || !S.look; if (usable) { const before = S.look; S.look = look; weave(before) } }
  paint(); dirty = true; wake()
}
/** Gives every thread on the loom a rule. Rules just ruled out are cut where they were wrong. */
function weave(before) {
  if (!loom.ok) return
  const m = S.mind, n = G.phone ? 240 : 560; if (loom.max !== n) { loom.allocate(n); S.slots = [] } loom.count = n
  const next = m.threads(S.look, n, S.edit ? 420 : 900), want = new Map(next.map(t => [keyOf(t), t])), slots = Array(n).fill(null), old = S.slots, told = new Set(before?.lessons.map(l => l.rec.id + l.out)), fresh = S.look.lessons.filter(l => !told.has(l.rec.id + l.out)), spare = []
  for (let i = 0; i < n; i++) { const t = old[i], k = t && keyOf(t); if (t && want.has(k)) { slots[i] = want.get(k); want.delete(k) } else spare.push(i) }
  const left = [...want.values()]; for (const i of spare) { const t = old[i]; if (t && !S.edit && !S.intro) for (const l of fresh) { const r = m.items.findIndex(x => x.rec === l.rec); if (r >= 0 && m.says(t, r) !== l.out) { const at = loom.keys.indexOf('r' + r); if (at > 0) loom.cut(i, at); break } } slots[i] = left.shift() ?? null }
  S.slots = slots; S.whole = next.some(t => t.copy)
}

// ───── Where everything goes

function size() {
  G.W = document.documentElement.clientWidth; G.H = document.documentElement.clientHeight; G.phone = G.W <= 760; G.pad = G.phone ? 16 : G.W > 1760 ? (G.W - 1640) / 2 : G.W < 1080 ? 28 : 56
  G.M = G.phone ? 38 : Math.round(G.pad + (G.W - 2 * G.pad) * (G.W < 1080 ? .40 : .455)); G.L = G.phone ? 13 : G.M - 66; document.documentElement.style.setProperty('--lane', G.M + 'px'); document.documentElement.style.setProperty('--pad', G.pad + 'px')
}
function layout() {
  const m = S.mind, n = m?.items.length ?? 0; top0 = $('#main').offsetTop; if (!S.look || S.view !== 'loom') return
  const base = G.phone ? 70 : clamp((G.H - top0 - 86) / Math.max(n, 1), 57, 62); let y = 0
  for (let i = 0; i < n; i++) {
    const r = rows[i], w = S.look.rows[i], asks = asking() && S.look.ask.index === i; r.mid = G.phone ? 47 : 34; r.h = base; r.edge = base - (G.phone ? 3 : 2); r.lanes = null
    if (asks) {
      const gap = G.phone ? 13 : Math.min(58, (G.M - G.pad - 60) / 3)
      r.lanes = S.look.ask.options.map((o, k) => ({ out: o.output, dye: OPTION[k], x: G.M - k * gap, y: (G.phone ? 104 : 86) + k * (G.phone ? 66 : 54), left: G.M + (G.phone ? 34 : 28) }))
      r.h = r.lanes.at(-1).y + 38; r.edge = r.h - 8 }
    else if (w.state === 'blocked' && G.phone) { r.h = base + 34; r.edge = r.h - 3 }
    if (S.open === i && r.doc) { r.h = Math.max(r.h, base) + r.doc.offsetHeight + 26 }
    r.goal = y; if (r.placed !== true) { r.y = y; r.v = 0; r.placed = true } y += r.h
  }
  G.end = y; $('#rows').style.height = y + 'px'; $('#main').style.minHeight = Math.max(y + 24, G.H - top0 - $('#foot').offsetHeight) + 'px'
}
const leaveWord = () => S.mind?.column ? 'Leave it as it is' : 'Leave it alone'
/** What happens to the file in question if nobody answers. */
const unasked = () => asking() && S.look.rows[S.look.ask.index].state === 'ready' ? ['Leave ', el('button', { class: 'to', onclick: () => reveal(S.look.ask.index) }, 'the question'), ' and it goes with red. '] : []
const asking = () => S.phase === 'teach' && S.look?.ask && !S.edit && !S.intro

/** Tells the loom where each thread passes. Sheet coordinates come from the page, so words and thread always line up. */
function aim() {
  if (!loom.ok) return
  const sc = scrollY; loom.scroll = sc; loom.cam.lift = cam.lift; loom.cam.turn = cam.turn; loom.cam.dolly = cam.lift * (S.opening ? 0 : 1400); const wide = 1 + cam.lift * (S.opening ? 0 : 4.4), mid = scrollY + G.H * .42, far = y => mid + (y - mid) * wide
  if (S.view === 'skills') return aimSkills()
  const m = S.mind; if (!S.look || !m) { loom.sheets = []; loom.stops(['top', 'end']); for (let t = 0; t < loom.max; t++) { const u = G.phone ? ((t * .6180339887) % 1) * .1 - .05 : (t * .6180339887) % 1; loom.aim(t, 0, G.M + u * (G.W - G.M) * 1.04, -40, -40 - 300 * ((t * .7548) % 1), 0); loom.aim(t, 1, G.M + u * (G.W - G.M) * 1.04, G.H + 200, -40 - 300 * ((t * .7548) % 1), 0); loom.dye(t, DYE.loose, .9) } return }
  const eye = sc + loom.eyeY, D = loom.D, seen = [], x0 = G.phone ? 4 : G.pad - 26, x1 = G.phone ? G.W - 4 : G.W - G.pad + 34, L = S.look
  rows.forEach((r, i) => { r.top = top0 + r.y; /* a sheet above the eye would be projected from behind it */ if (r.top + r.h > sc - 24 && r.top < sc + G.H + 260 && seen.length < 33) seen.push(i) })
  loom.sheets = seen.map(i => { const r = rows[i], y = r.top + r.edge, deep = Math.max(270, r.lanes ? D * (r.edge - r.lanes[0].y) / Math.max(120, r.top + r.lanes[0].y - eye) + 90 : 0); return { x0, x1, y: far(y), depth: deep, alpha: 1, slot: i < 20 ? i : -1, gap: r.h * 1.5 } })
  const keys = ['top']; seen.forEach((i, k) => { keys.push('r' + i); if (k < seen.length - 1) keys.push('m' + i) }); keys.push('end'); loom.stops(keys)
  const at = (x, r, mid) => { const yc = r.top + mid, z = -D * ((r.top + r.edge - eye) / Math.max(70, yc - eye) - 1), [X] = loom.behind(x, yc, z); return [X, far(r.top + r.edge), z] }
  const bare = !L.rules.rules.length, ask = asking() ? L.ask.index : -1, firm = !bare && !S.look.ask, slack = firm ? 6 : 9, tight = firm ? (G.phone ? 4 : 6) : G.phone ? 2.4 : 3.4, wideTop = bare ? 1.03 : firm ? 0 : .98
  const up = seen[0] > 0 ? sc - 46 : -46 // scrolled down, the thread enters at the top of the window
  const place = seen.map(i => { const r = rows[i], w = L.rows[i], lanes = new Map(); if (i === ask) for (const l of r.lanes) lanes.set(l.out, { p: at(l.x, r, l.y), dye: l.dye }); const main = w.state === 'shown' ? w.output : w.output, home = main === null || main === undefined ? G.L : G.M; if (i !== ask) lanes.set(main ?? null, { p: at(home, r, r.mid), dye: null })
    w.others?.slice(0, 5).forEach((o, k) => { if (!lanes.has(o.output)) lanes.set(o.output, { p: at(o.output === null ? G.L : G.M - (G.phone ? 7 : 15) * (1 + k % 3), r, i === ask ? r.lanes[0].y : r.mid), stray: true }) }); return { i, lanes, else: at(G.M - (G.phone ? 10 : 30), r, i === ask ? r.lanes[0].y : r.mid), free: r } })
  for (let t = 0; t < loom.max; t++) {
    const u = (t * .6180339887) % 1, q = (t * .7548776662) % 1, th = S.slots[t], fx = G.M + (u * u * .25 + u * .75) * (G.W - G.M) * wideTop, fz = -30 - 330 * q; let stray = 0, dye = null, px = 0, py = 0, pz = 0
    loom.aim(t, 0, bare || !firm ? fx : G.M, up, bare || !firm ? fz : -70, firm ? tight : 1); if (G.phone) loom.aim(t, 0, bare ? G.M + (u - .4) * 40 : G.M, up, -60, bare ? 0 : 10)
    place.forEach((s, k) => {
      let p, rad = tight; if (bare) { p = [G.phone ? G.M + (u - .4) * 40 : fx, far(s.free.top + s.free.edge), G.phone ? -40 - 60 * q : fz]; rad = 1 } else { const o = th ? S.mind.says(th, s.i) : null, l = s.lanes.get(o); p = l ? l.p : s.else; if (l?.dye) dye = l.dye; if (!l || l.stray) stray++; if (S.follow === t) rad = 1 }
      const node = 1 + 2 * k; loom.aim(t, node, p[0], p[1], p[2], rad); if (k) { const f = .5; loom.aim(t, node - 1, px + (p[0] - px) * f, py + (p[1] - py) * f, pz + (p[2] - pz) * f, bare ? 2 : slack) } px = p[0]; py = p[1]; pz = p[2]
    })
    loom.aim(t, 2 * place.length, px, Math.max(py + 90, sc + G.H + 60), pz, bare ? 4 : firm ? tight : 12)
    const c = bare ? 'loose' : dye ?? (stray ? 'umber' : RULES[(th?.rule ?? 0) % 4]), faint = S.follow >= 0 && S.follow !== t; loom.dye(t, faint ? DYE.loose : DYE[c], !th && !bare ? 0 : faint ? .16 : 1); loom.coat[t * 8 + 7] = (.85 + .3 * ((t * .569840291) % 1)) * (S.follow === t ? 2.6 : bare ? .8 : 1) }
}

// ───── Words on the page

function splitDiff(all, k) { // marks the stretch in which the answers differ
  const s = all[k], rest = all.filter((x, i) => i !== k && x !== null); if (s === null || !rest.length) return [s ?? leaveWord()]
  let a = 0, b = 0; while (a < s.length && rest.every(r => r[a] === s[a])) a++; while (b < s.length - a && rest.every(r => r[r.length - 1 - b] === s[s.length - 1 - b] && r.length - b > a)) b++
  while (a > 0 && /[\p{L}\p{N}]/u.test(s[a - 1]) && /[\p{L}\p{N}]/u.test(s[a] ?? '')) a--; while (b > 0 && /[\p{L}\p{N}]/u.test(s[s.length - b]) && /[\p{L}\p{N}]/u.test(s[s.length - b - 1] ?? '')) b--
  const mid = s.slice(a, s.length - b); return mid ? [s.slice(0, a), el('mark', {}, mid), s.slice(s.length - b)] : [s]
}
const named = s => { const d = S.mind.column ? -1 : s.lastIndexOf('/'); return d < 0 ? [s] : [el('i', {}, s.slice(0, d + 1)), s.slice(d + 1)] }
const oldText = i => { const it = S.mind.items[i]; if (!S.mind.column) return [it.label, Object.entries(it.rec.f).filter(([k]) => k.startsWith('text.') && k !== 'text.title').slice(0, 2).map(([k, v]) => /\p{L}|\d{3}/u.test(v) ? v : `${k.slice(5)} ${v}`).join(', ') || it.rec.f['text.title'] || ''];
  const f = it.rec.f, c = S.mind.column, has = f['col.' + c] !== undefined, h = S.table.header; return [has ? f['col.' + c] || 'blank' : f['col.' + h[0]], h.filter(x => x !== (has ? c : h[0])).slice(has ? 0 : -2).slice(0, 2).map(x => has ? f['col.' + x] : `${x} ${f['col.' + x]}`).join(', ')] }

function paint() {
  const L = S.look, m = S.mind, body = document.body; for (const b of document.querySelectorAll('#bar nav button')) { const on = S.view === 'skills' ? b.dataset.view : b.dataset.world === S.world; on ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current') }
  $('#rows').hidden = S.view !== 'loom' || !m; $('#skills').hidden = S.view !== 'skills'; $('#drop').hidden = !(S.view === 'loom' && S.world === 'own' && !m); body.classList.toggle('following', S.follow >= 0)
  headline(); columns(); foot(); if (S.view === 'skills') return paintSkills(); if (!m) return paintDrop(); if (!L) return
  layout()
  m.items.forEach((it, i) => paintRow(i, it, L.rows[i]))
}
function paintRow(i, it, w) {
  const r = rows[i]; if (!r.node) { r.node = el('li', { class: 'row' }); $('#rows').append(r.node); r.node.style.transform = `translate3d(0, ${r.y.toFixed(2)}px, 0)`; r.placedDom = r.y; r.sig = '' }
  const asks = asking() && S.look.ask.index === i, editing = S.edit?.i === i, ran = S.phase === 'ran' && ['ready', 'shown'].includes(w.state) && w.output !== null && !(S.pending && i >= S.first), told = S.follow >= 0 && S.slots[S.follow] ? S.mind.says(S.slots[S.follow], i) : undefined, other = told !== undefined && told !== w.output
  const sig = JSON.stringify([w.output, w.state, w.why, asks && r.lanes, editing, S.phase, S.open === i, G.W, other && told, S.at, S.demo, S.mind.column, S.arrived, S.pending, S.edit?.live, !!S.edit]); if (sig === r.sig) return; r.sig = sig
  const [name, inside] = oldText(i), bits = [], node = r.node, held = document.activeElement && node.contains(document.activeElement) ? document.activeElement.className : null; r.doc = null
  bits.push(el('button', { class: 'old', 'aria-expanded': String(S.open === i), title: 'Look inside', onclick: () => look(i) }, el('span', { class: 'fname' }, name), el('span', { class: 'inside' }, inside)))
  if (asks) {
    const q = S.look.ask, outs = q.options.map(o => o.output); bits.push(el('p', { class: 'q' }, q.options.length > 1 ? (G.phone ? 'Which is right?' : 'Which is right for this one?') : 'Is this right?', el('span', {}, el('button', { onclick: () => edit(i) }, q.options.length > 1 ? (G.phone ? 'Type another' : 'Neither, I’ll type it') : 'No, I’ll type it'), !outs.includes(null) && [' ', el('button', { onclick: () => answer(i, null) }, leaveWord())])))
    r.lanes.forEach((l, k) => { bits.push(el('span', { class: 'lead', style: `left:${l.x + 14}px;top:${l.y}px;width:${l.left - l.x - 14}px;--c:${VAR(l.dye)}` }), el('span', { class: 'eye', style: `left:${l.x}px;top:${l.y}px;--c:${VAR(l.dye)}` })); const b = el('button', { class: 'opt', style: `left:${l.left}px;top:${l.y}px;--c:${VAR(l.dye)}` }, ...splitDiff(outs, k), el('kbd', { 'aria-hidden': 'true' }, String(k + 1))); pull(b, i, k); bits.push(b) }) }
  else {
    const none = w.output === null || w.output === undefined; if (w.state !== 'open') bits.push(el('span', { class: 'eye', style: `left:${none ? G.L : G.M}px;top:${r.mid}px` }))
    const box = el('div', { class: 'new' }); bits.push(box)
    if (editing) {
      const inp = el('input', { type: 'text', value: S.edit.text, spellcheck: 'false', autocomplete: 'off', autocapitalize: 'off', enterkeyhint: 'done', 'aria-label': S.mind.column ? `${S.mind.column} for ${it.label}` : `New name for ${it.label}`, readonly: S.edit.live })
      inp.addEventListener('input', () => { S.edit.text = inp.value; S.edit.touched = true; refresh() }); inp.addEventListener('keydown', e => { if (e.key === 'Enter' && !e.isComposing) { e.preventDefault(); commit() } else if (e.key === 'Escape') { e.stopPropagation(); cancel() } })
      box.append(el('div', { class: 'type' }, inp, !S.edit.live && el('button', { class: 'go', onclick: commit, style: 'padding:9px 14px' }, 'Teach'), !S.edit.live && el('button', { class: 'note', onclick: cancel }, 'Cancel'))); if (!S.edit.live) queueMicrotask(() => { inp.focus({ preventScroll: true }); if (!S.edit?.touched) inp.select() }) }
    else {
      const text = other ? told ?? 'left alone' : none ? (w.state === 'open' ? (i === 0 ? (S.mind.column ? 'Fill in this one' : 'Rename this one') : '') : w.state === 'held' ? 'Not sure yet' : S.mind.column ? 'left as it is' : 'left alone') : w.output
      const can = S.phase === 'teach'; if (text) box.append(el(can ? 'button' : 'span', { class: w.state === 'open' ? 'opt first' : text.length > 34 ? 'name long' : 'name', style: w.state === 'open' ? '--c:var(--madder);position:static;transform:none' : null, title: can ? 'Change this' : null, onclick: can ? () => edit(i) : null }, ...(none || other && told === null || w.state === 'open' ? [text] : named(text))))
      else box.append(el('button', { class: 'name', 'aria-label': `Teach with ${name}`, style: 'width:100%;height:46px', onclick: () => edit(i) }))
      if (other) box.append(el('span', { class: 'note' }, 'says this thread'))
      else if (w.state === 'shown') box.append(el('span', { class: 'note' }, S.phase === 'ran' ? '' : S.demo && S.mind.lessons[0]?.rec === it.rec ? (G.phone ? 'our example' : 'an example, typed for you') : 'you showed this', S.phase === 'teach' && S.at === null && !(S.demo && S.mind.lessons.length === 1) ? [' ', el('button', { 'aria-label': `Take back the lesson for ${name}`, onclick: () => { S.mind.forget(S.mind.lessons.find(l => l.rec.id === it.rec.id).rec); S.demo = false; refresh() } }, 'Take back')] : null))
      else if (w.state === 'held' && !none) box.append(el('span', { class: 'note' }, 'not sure, so it will wait'))
      else if (w.state === 'blocked' && !S.edit) box.append(el('span', { class: 'note' }, `Held back: ${w.why}`))
      else if (w.state === 'lost') box.append(el('span', { class: 'note' }, 'No single rule covers this with the others')) } }
  if (S.open === i) { r.doc = inspect(i, it, w); bits.push(r.doc) }
  node.className = `row ${w.state}${w.output == null || w.state === 'stays' ? ' quiet' : ''}${asks ? ' ask' : ''}${!S.edit && ['blocked', 'lost'].includes(w.state) ? ' warn' : ''}${ran ? ' ran' : ''}${S.arrived && i >= S.first ? ' arrived' : ''}${other ? ' follow' : ''}`
  node.replaceChildren(...bits); if (held && !editing) node.querySelector('.' + held.split(' ')[0])?.focus({ preventScroll: true })
  if (r.doc) { requestAnimationFrame(() => { link(r.doc); layout(); dirty = true; wake() }) }
}
/** The document, with every stretch of the new name tied to the words it was read from. */
function inspect(i, it, w) {
  const rule = w.rule !== null && w.rule !== undefined ? S.look.rules.rules[w.rule] : null, prog = rule?.programs[0]?.value, ps = prog && w.output !== null ? provenance(prog, it.rec) : [], sure = ps.map(p => p.text).join('') === w.output, marks = {}; let c = 0
  if (sure) for (const p of ps) if (p.from) { p.dye = PIECE[c++ % 4]; for (const f of p.from) (marks[f.field] ??= []).push({ ...f, dye: p.dye, id: c }) ; p.id = c }
  const page = el('div', { class: 'page' }), nameMarks = marks.name || marks.ext || marks.modified; (it.lines.length ? it.lines : ['Nothing readable inside', 'Only its name and date are known here.']).slice(0, 12).forEach((line, n) => {
    const hits = Object.entries(marks).filter(([f]) => it.at[f] === n).flatMap(([f, hs]) => hs.map(h => { const v = it.rec.f[f]; let s = f === 'text.title' ? 0 : line.indexOf(v, f.startsWith('text.') || f.startsWith('col.') ? line.indexOf(':') : 0); if (s < 0) s = line.length - v.length; return { ...h, a: s + h.a, b: s + h.b } })).sort((a, b) => a.a - b.a), out = []; let k = 0
    for (const h of hits) if (h.a >= k) { out.push(line.slice(k, h.a), el('mark', { 'data-id': h.id, style: `--c:${VAR(h.dye)}` }, line.slice(h.a, h.b))); k = h.b } out.push(line.slice(k)); page.append(el('p', {}, ...out)) })
  const made = el('div', { class: 'made' }); if (sure && ps.length) made.append(el('p', { class: 'big' }, ...ps.map(p => p.dye ? el('span', { class: 'piece' }, el('mark', { 'data-id': p.id, style: `--c:${VAR(p.dye)}` }, p.text), el('small', {}, p.why)) : el('span', { class: 'piece plain' }, p.text))))
  else made.append(el('p', { class: 'big' }, w.output === null || w.output === undefined ? (S.look.rules.rules.length ? leaveReason(it) : 'Nothing learned yet') : w.output), el('p', {}, w.state === 'shown' && ps.length ? 'You typed this one yourself.' : ''))
  return el('div', { class: 'doc' }, page, made, document.createElementNS('http://www.w3.org/2000/svg', 'svg'))
}
const leaveReason = it => { const r = S.look.rules.rules.find(r => !r.exception); if (!r) return 'Left alone'; const c = condition(r.conditions[0]?.value ?? [], 'file').replace(/^When /, ''), need = [...new Set(r.programs.slice(0, 1).flatMap(p => p.value.atoms ?? []).filter(a => a.f && it.rec.f[a.f] === undefined).map(a => fieldName(a.f)))]; return need.length ? `Left alone: there is no “${need[0]}” in it` : `Left alone: the rule is for when ${c}` }
function link(doc) {
  const svg = doc.querySelector('svg'), b = doc.getBoundingClientRect(); svg.replaceChildren(); if (G.phone) return
  for (const a of doc.querySelectorAll('.page mark')) { const z = doc.querySelector(`.made mark[data-id="${a.dataset.id}"]`); if (!z) continue; const p = a.getBoundingClientRect(), q = z.getBoundingClientRect(), x0 = p.right - b.left + 4, y0 = p.top + p.height / 2 - b.top, x1 = q.left + q.width / 2 - b.left, y1 = q.top - b.top - 3, path = document.createElementNS(svg.namespaceURI, 'path'), d = (x1 - x0) * .55; path.setAttribute('d', `M${x0} ${y0}C${x0 + d} ${y0} ${x1} ${y0 + (y1 - y0) * .1} ${x1} ${y1}`); path.setAttribute('fill', 'none'); path.setAttribute('stroke', a.style.getPropertyValue('--c')); path.setAttribute('stroke-width', '2.5'); path.setAttribute('stroke-linecap', 'round'); svg.append(path); if (!calm.matches) { const n = path.getTotalLength(); path.animate([{ strokeDasharray: n, strokeDashoffset: n }, { strokeDasharray: n, strokeDashoffset: 0 }], { duration: 420, easing: 'cubic-bezier(.2,.8,.2,1)' }) } }
}
function headline() {
  const h = $('#head'), c = $('#count'), L = S.look, m = S.mind; let words, sub, cls = ''
  if (S.view === 'skills') { words = [S.skills.length ? 'Things it knows how to do' : 'No skills yet']; sub = [S.skills.length ? 'Each cord is a skill. Each knot is a version of it; touch an older knot to go back.' : 'Teach something and approve it. It will hang here.'] }
  else if (!m) { words = ['Bring your own files']; sub = ['They are read inside this page and never leave your device.'] }
  else if (!L?.rules.rules.length) { words = [m.column ? 'Fill in one cell. Instinct works out the rest.' : 'Rename one file. Instinct works out the rest.']; sub = S.edit?.touched ? ['Nothing here explains that yet.'] : ['Any rule is still possible, so every thread hangs loose.'] }
  else {
    const R = L.rules.rules; if (S.demo && m.lessons.length < 2 && S.at === null) words = ['Rename one file. Instinct works out the rest.']
    else { cls = 'rule'; const r = R.filter(r => !r.exception || r.programs.length), lines = r.slice(0, 2).map((x, n) => ruleWords(x, n)); words = lines.flatMap((l, n) => n ? [el('br'), ...l] : l); if (r.length > 2) words.push(` And ${r.length - 2} more.`); for (const x of R.filter(r => r.exception && !r.programs.length).slice(0, 1)) words.push(' ' + condition(x.conditions[0].value, 'file').replace('When ', 'Except when ') + '.') }
    const n = S.slots.filter(Boolean).length, big = howMany(L.log10); sub = [el('b', {}, big), ` rule${big === '1' ? '' : 's'} ${big === '1' ? 'explains' : 'explain'} ${L.lessons.length === 1 ? 'that one name'.replace('name', m.column ? 'cell' : 'name') : L.lessons.length === 2 ? 'both lessons' : `all ${L.lessons.length} lessons`}. `, loom.ok ? (S.whole ? 'All of them hang here, with more thread for the likelier ones. ' : G.phone ? `${n} of them hang here. ` : `${n} of them hang here, each a thread. `) : '', L.ask ? 'Where they disagree, they split.' : 'They agree about everything here, so they pull into one.'] }
  h.className = cls; const key = words.map(w => w.textContent ?? w).join(''); if (h.dataset.key !== key) { h.dataset.key = key; h.replaceChildren(...words) } c.replaceChildren(...sub)
}
function ruleWords(r, n) {
  const thing = S.mind.column ? 'row' : 'file', c = r.exception ? condition(r.conditions[0]?.value ?? [], thing).replace('When ', 'Except when ') : when(r, thing), p = r.programs[0]?.value, out = [c + (S.mind.column ? `, ${S.mind.column} is ` : ', name it ')]; if (!p) return [c + ', leave it.']; let k = 0
  const ps = parts(p); if (!S.mind.column && ps.at(-1)?.slot === 'extension' && ps.at(-2)?.text?.endsWith('.')) { ps.pop(); ps.push({ text: ps.pop().text.slice(0, -1) }) } // every new name keeps its extension; saying so is noise
  for (const x of ps) if (x.slot || x.text) out.push(x.slot ? el('span', { class: 'slot', style: `--c:${VAR(PIECE[k++ % 4])}` }, x.slot) : x.text); return out }
function columns() {
  const box = $('#columns'); box.hidden = !(S.view === 'loom' && S.world === 'table' && S.table); if (box.hidden) return
  box.replaceChildren(...[...S.table.header, ...(S.table.extra ?? [])].filter(h => !(S.table.practice && ['Hours', 'Rate'].includes(h))).map(h => el('button', { 'aria-pressed': String(h === S.column), class: S.minds[h]?.lessons.length ? 'done' : null, onclick: () => { S.column = h; S.edit = null; S.open = -1; S.at = null; S.mind = mindFor(h); fresh(); refresh() } }, h)),
    !S.table.practice ? el('button', { onclick: () => { const n = 'New column' + (S.table.extra?.length ? ' ' + (S.table.extra.length + 1) : ''); (S.table.extra ??= []).push(n); S.column = n; S.mind = mindFor(n); fresh(); refresh() } }, 'Add a column') : '') }

function tally() { const t = { ready: 0, shown: 0, stays: 0, held: 0, blocked: 0, lost: 0, open: 0 }; for (const [i, r] of (S.look?.rows ?? []).entries()) { if (r.state === 'shown' && (r.output === null || r.output === S.mind.current(i))) t.stays++; else t[r.state]++ } t.go = t.ready + t.shown; t.wait = t.held + t.blocked + t.lost; return t }
function foot() {
  const acts = $('#acts'), note = $('#note'), time = $('#time'), m = S.mind, L = S.look; acts.replaceChildren(); time.hidden = true; $('#foot').hidden = false
  const go = (t, f, off) => acts.append(el('button', { class: 'go', onclick: f, disabled: !!off }, t)), also = (t, f) => acts.append(el('button', { class: 'also', onclick: f }, t))
  if (S.view === 'skills') { note.textContent = 'Skills are kept in this browser, on this device.'; go('Teach something', () => open('files')); return }
  if (!m) { note.textContent = 'Names, dates and text files are read here. To read inside PDFs and scans, use the Mac app.'; return }
  const n = tally(); $('#called').hidden = true; if (HOST && (S.phase !== 'teach' || !m.lessons.length)) { hostFoot(n, note, go, also); return }
  const made = S.world === 'files' ? 'These files are invented for practice.' : S.table?.practice ? 'This table is invented for practice.' : 'Your originals are not touched.', verb = m.column ? 'fill in' : 'rename', Verb = m.column ? 'Fill in' : 'Rename', thing = m.column ? 'cell' : 'file'
  if (S.phase === 'ran') {
    if (S.arrived) { const late = L.rows.slice(S.first), named = late.filter(r => r.state === 'ready').length, stay = late.filter(r => r.state === 'stays').length; note.textContent = `Nobody showed it these ${late.length}. It named ${named}${stay ? ` and left ${stay} alone, because the rule does not fit` : ''}.`; also('Undo', undoRun); also('Get this skill', () => download(S.skill)); go('Teach something', () => { open('files'); S.demo = false }) }
    else { note.textContent = `Done. ${plural(n.go, thing)} ${m.column ? 'filled in' : 'renamed'}. Saved to Skills as “${S.skill.name}”.`; also('Undo', undoRun); if (S.world === 'files') go('Let five more arrive', arrive); else if (m.column) go('Download the table', saveTable); else { also('Get this skill', () => download(S.skill)); go(`Download ${plural(n.go, 'renamed copy').replace('copys', 'copies')}`, saveCopies) } }
    return }
  if (m.lessons.length) {
    time.hidden = false; const k = S.at ?? m.lessons.length, s = $('#scrub'); s.max = m.lessons.length; s.value = k; $('#timeword').textContent = k === m.lessons.length ? `After ${plural(k, 'lesson')}` : k ? `After ${k} of ${m.lessons.length}` : 'Before any lesson'; s.setAttribute('aria-valuetext', $('#timeword').textContent)
    $('#cord').replaceChildren(el('em', { style: `width:${100 * k / m.lessons.length}%` }), ...Array.from({ length: m.lessons.length + 1 }, (_, i) => el('span', { class: i <= k && i ? 'in' : null, style: `left:${100 * i / m.lessons.length}%` }))) }
  if (HOST) { hostFoot(n, note, go, also); return }
  if (!L?.rules.rules.length) { note.textContent = made; return }
  note.replaceChildren(`${n.stays ? `${n.stays} left alone. ` : ''}${n.wait ? `${n.wait} waiting for you. ` : ''}`, ...unasked(), made)
  if (S.edit) return; if (S.at !== null) { go('Back to now', () => { S.at = null; refresh() }); return }
  go(n.go ? `${Verb} ${plural(n.go, thing)}` : `Nothing to ${verb}`, approve, !n.go)
}

// ───── What you can do

function edit(i, text) { if (S.phase !== 'teach') return; const w = S.look?.rows[i]; S.follow = -1; S.open = -1; S.edit = { i, touched: false, text: text ?? (w?.output ?? S.mind.current(i)) }; refresh() }
function commit() { const e = S.edit; if (!e) return; const t = e.text.trim(); S.edit = null; if (!t) { answer(e.i, null); return } S.mind.teach(e.i, S.mind.column ? t : complete(t, S.mind.items[e.i].label), S.at ?? undefined); taught(); focusRow(e.i); bring() }
function cancel() { const i = S.edit?.i; S.edit = null; refresh(); focusRow(i) }
const focusRow = i => rows[i]?.node?.querySelector('.name, .opt')?.focus({ preventScroll: true })
function answer(i, out) { const y = rows[i]; S.mind.teach(i, out, S.at ?? undefined); taught(); if (y?.node?.contains(document.activeElement) || document.activeElement === document.body) { const a = S.look.ask; if (a) rows[a.index].node.querySelector('.opt')?.focus({ preventScroll: true }); else $('.go')?.focus({ preventScroll: true }) } const a = S.look.ask; if (a) reveal(a.index) }
function taught() { S.at = null; refresh(); if (S.skill) S.skill = null }
function look(i) { S.open = S.open === i ? -1 : i; S.edit = null; rows.forEach(r => { r.sig = '' }); refresh() }
/** Lets the threads settle, then brings the question into view, unless the person has moved on. */
let bringing; function bring() { clearTimeout(bringing); const a = S.look?.ask, y = scrollY; if (a) bringing = setTimeout(() => { if (S.look.ask?.index === a.index && !S.edit && Math.abs(scrollY - y) < 4) reveal(a.index) }, calm.matches ? 0 : 1100) }
function reveal(i) { const r = rows[i], y = top0 + r.goal, foot = $('#foot').offsetHeight; if (y < scrollY + 20 || y + r.h > scrollY + G.H - foot) scrollTo({ top: Math.max(0, y - G.H * .3), behavior: calm.matches ? 'auto' : 'smooth' }) }
/** Press an answer, or take hold of its threads and pull them across. */
function pull(b, i, k) {
  let from = null, moved = false; const out = () => S.look.ask.options[k].output
  b.addEventListener('pointerdown', e => { from = [e.clientX, e.clientY]; moved = false; b.setPointerCapture(e.pointerId); b.style.transition = 'none' })
  b.addEventListener('pointermove', e => { if (!from) return; const dx = e.clientX - from[0], dy = e.clientY - from[1]; if (Math.hypot(dx, dy) < 6 && !moved) return; moved = true; b.style.transform = `translate(${dx}px, calc(-50% + ${dy}px))`; const node = loom.ok ? loom.keys.indexOf('r' + i) : -1; if (node > 0) { for (let t = 0; t < loom.count; t++) if (S.slots[t] && S.mind.says(S.slots[t], i) === out()) { const o = (t * 72 + node) * 4; loom.goal[o] = rows[i].lanes[k].x + dx; loom.goal[o + 1] = rows[i].top + rows[i].edge + dy * .8 } wake() } })
  b.addEventListener('pointerup', e => { if (!from) return; const far = Math.hypot(e.clientX - from[0], e.clientY - from[1]); from = null; b.style.cssText = b.style.cssText.replace(/transform:[^;]*;?|transition:[^;]*;?/g, ''); dirty = true; wake(); if (moved && far < 46) { b.dataset.stop = 1; setTimeout(() => delete b.dataset.stop, 0) } else if (moved) { b.dataset.stop = 1; answer(i, out()) } })
  b.addEventListener('pointercancel', () => { from = null; b.style.transform = ''; dirty = true; wake() })
  b.addEventListener('click', () => { if (!b.dataset.stop) answer(i, out()) })
}
function approve() {
  const m = S.mind, n = tally(); if (!n.go || S.busy) return; S.open = -1; S.follow = -1
  if (HOST) { S.busy = true; tell('approve', { lessons: taughtHere(), shown: shownHere(), name: $('#called').value }); refresh(); return }
  const table = m.column ? { header: S.table.header, column: m.column } : null, version = { lessons: m.lessons, note: plural(m.lessons.length, 'lesson'), file: skillFile({ name: suggestName(S.look.rules, m.column), rules: S.look.rules, note: `Taught in the browser with ${plural(m.lessons.length, 'example')}`, table }), words: S.look.rules.rules.slice(0, 2).map(r => { const w = ruleWords(r, 0).map(x => x.textContent ? `[${x.textContent}]` : x).join(''); return w }).join('. ') }
  let s = S.skills.find(x => x.id === S.from); if (s) { s.versions.push(version); s.head = s.versions.length - 1 } else { let name = suggestName(S.look.rules, m.column), k = 2; const base = name; while (S.skills.some(x => x.name === name)) name = `${base} ${k++}`; s = { id: crypto.randomUUID?.() ?? String(Math.random()), name, world: S.world, column: m.column, header: table?.header ?? null, versions: [version], head: 0 }; S.skills.push(s) }
  S.from = null; S.skill = s; keep(); S.phase = 'ran'; S.first = m.items.length; refresh(); if (!calm.matches && loom.ok) for (const r of rows) loom.strum(r.top + r.mid - scrollY, G.M - 60, G.M + 40, 120) }
const keep = () => store.set('skills', S.skills.map(s => ({ ...s, versions: s.versions.map(v => ({ ...v, lessons: v.lessons.map(l => ({ label: l.label, out: l.out, rec: { f: l.rec.f } })) })) })))
function undoRun() { if (S.arrived) S.mind.items.splice(S.first); S.arrived = 0; S.phase = 'teach'; const s = S.skill; if (s) { s.versions.length > 1 ? (s.versions.pop(), s.head = s.versions.length - 1) : S.skills.splice(S.skills.indexOf(s), 1); keep() } S.skill = null; rows = rows.slice(0, S.mind.items.length); rows.forEach(r => { r.sig = '' }); [...$('#rows').children].slice(rows.length).forEach(x => x.remove()); refresh(); say('Everything is back as it was.') }
function arrive() { S.first = S.mind.items.length; LATER.forEach((d, k) => { S.mind.items.push(fileItem(d)); const y = (rows.at(-1).goal ?? 0) + rows.at(-1).h; rows.push({ y: y + 260 + k * 170, v: 0, node: null, placed: true, h: 60 }) }); S.arrived = LATER.length; if (loom.ok) loom.ink(S.mind.items.map(i => i.lines)); refresh(); scrollTo({ top: document.body.scrollHeight, behavior: calm.matches ? 'auto' : 'smooth' }) }
function give(name, data, type) { const a = el('a', { href: URL.createObjectURL(new Blob([data], { type })), download: name }); document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 4000) }
const download = s => { const v = s.versions[s.head], j = JSON.parse(v.file); j.skill.name = s.name; j.skill.phrases = [s.name]; give(`${s.name}.instinct`, JSON.stringify(j, null, 1), 'application/json'); say('Open it with the Mac app, or: instinct import. It carries the rule and none of your files.') }
function saveTable() { const t = S.table, cols = Object.entries(S.minds).filter(([, m]) => m.lessons.length).map(([c, m]) => [c, m.look()]), header = [...t.header]; for (const [c] of cols) if (!header.includes(c)) header.push(c); const rows = t.rows.map((r, i) => header.map((h, k) => { const L = cols.find(x => x[0] === h)?.[1].rows[i]; return L && ['ready', 'shown'].includes(L.state) && L.output !== null ? L.output : r[k] ?? '' })); give((t.name ?? 'practice.csv').replace(/(\.\w+)?$/, ' filled$1'), toCSV({ header, rows, sep: t.sep }), 'text/csv') }
async function saveCopies() { const out = []; for (const [i, r] of S.look.rows.entries()) if (['ready', 'shown'].includes(r.state) && r.output) out.push({ name: r.output.replace(/\/+$/, '/' + S.mind.items[i].label).replace(/^\/+/, ''), data: new Uint8Array(await S.mind.items[i].file.arrayBuffer()) }); give('Renamed by Instinct.zip', zip(out), 'application/zip') }
let toastT; function say(t) { const x = $('#toast'); x.textContent = t; x.hidden = false; clearTimeout(toastT); toastT = setTimeout(() => { x.hidden = true }, 5200) }

// ───── Your own files

function paintDrop() { $('#drop').replaceChildren(el('h2', {}, 'Drop files, or one spreadsheet saved as CSV'), el('p', {}, 'Rename one. You get back a folder of renamed copies, or the finished table.'), el('button', { class: 'go', onclick: () => $('#pick').click() }, 'Choose files')) }
async function take(files) {
  files = [...files].filter(f => f.name && !f.name.startsWith('.')); if (!files.length) return
  if (files.length === 1 && /\.(csv|tsv)$/i.test(files[0].name)) { const t = csv(await files[0].text()); if (t.header.length < 2 || !t.rows.length) { say('That table needs a heading row, at least two columns and one row under it.'); return } if (t.rows.length > 400) { t.rows.length = 400; say('Showing the first 400 rows.') } t.name = files[0].name; t.header = t.header.map((h, i) => h || `Column ${i + 1}`); open('table', { table: t }); return }
  if (files.length > 300) say(`Taking the first 300 of ${files.length} files.`)
  const items = []; for (const f of files.slice(0, 300)) { let lines = []; if (f.size < 2e6 && (/^text\//.test(f.type) || /\.(txt|md|markdown|csv|tsv|json|log|eml|rtf|tex|yml|yaml)$/i.test(f.name))) { try { lines = (await f.text()).slice(0, 20000).split(/\r?\n/).filter(x => x.trim()).slice(0, 80) } catch { } } const d = new Date(f.lastModified), iso = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; items.push({ ...fileItem({ name: f.name, lines, modified: iso }), file: f }) }
  S.own = new Mind(items); open('own') }

// ───── Skills: the same threads, seen from further away

function skills() { S.view = 'skills'; S.edit = null; S.follow = -1; S.open = -1; cam.liftTo = 0; scrollTo(0, 0); paint(); dirty = true; wake() }
function spots() { const x0 = G.M + 100, per = G.phone ? 1 : Math.max(1, Math.floor((G.W - x0 + 135 + 10) / 310)); return S.skills.map((s, i) => { if (G.phone) return { x: G.M, y: 20 + i * 262 }; const row = Math.floor(i / per), tall = Math.max(...S.skills.slice(0, per).map(v => v.versions.length)); return { x: x0 + (i % per) * 310 + (row % 2 ? 155 : 0), y: Math.max(20, tall * 40 - 60) + row * 420, row, per } }) }
function paintSkills() {
  const box = $('#skills'), at = spots(); box.replaceChildren(...S.skills.flatMap((s, i) => {
    const p = at[i], v = s.versions[s.head], card = el('article', { class: 'skein', style: G.phone ? `top:${p.y}px` : `left:${p.x - 135}px;top:${p.y}px` }, el('h2', {}, s.name), el('p', {}, v.words + '.'), el('div', { class: 'do' }, el('button', { onclick: () => use(s) }, 'Open'), el('button', { onclick: () => download(s) }, 'Get for Mac'), el('button', { onclick: e => rename(s, e.target) }, 'Rename'), el('button', { onclick: e => { if (e.target.dataset.sure) { S.skills = S.skills.filter(x => x !== s); keep(); paint(); dirty = true; wake() } else { e.target.dataset.sure = 1; e.target.textContent = 'Delete for good?' } } }, 'Delete')))
    return [card, ...s.versions.map((x, k) => el('button', { class: 'knot', 'aria-label': `Version ${k + 1}, ${x.note}`, 'aria-current': k === s.head ? 'true' : null, title: `Version ${k + 1}: ${x.words}`, style: G.phone ? `left:${p.x}px;top:${p.y + 66 + k * 36}px` : `left:${p.x}px;top:${p.y - 34 - (s.versions.length - 1 - k) * 38}px`, onclick: () => { s.head = k; keep(); paint(); say(`“${s.name}” is back to version ${k + 1}. Newer versions are kept.`) } }, !G.phone && el('span', {}, `Version ${k + 1}, ${x.note}`)))] }))
  if (!S.skills.length) box.append(el('p', { class: 'none' }, 'When you approve a rule it is saved with every lesson that shaped it, so you can always see why it does what it does.'))
  const h = at.length ? at.at(-1).y + 290 : 200; box.style.height = h + 'px'; $('#main').style.minHeight = Math.max(h, G.H - $('#main').offsetTop - 90) + 'px' }
function rename(s, b) { const card = b.closest('.skein'), h = card.querySelector('h2'), i = el('input', { value: s.name, 'aria-label': 'Skill name', style: 'width:100%;height:38px;font-weight:660;border:2px solid;border-radius:7px;padding:0 9px' }); h.replaceChildren(i); i.focus(); i.select(); const done = () => { const v = i.value.trim(); if (v) s.name = v; keep(); paint() }; i.addEventListener('blur', done); i.addEventListener('keydown', e => { e.stopPropagation(); if (e.key === 'Enter') i.blur() }) }
function use(s) {
  const lessons = s.versions[s.head].lessons; if (s.world === 'table' && s.header) { const t = csv(TABLE), mine = s.header.join() === t.header.join(); if (!mine) { say('Drop a table with the same headings to use this skill.'); open('own'); S.mind = null; refresh(); return } open('table'); S.column = s.column; S.mind = mindFor(s.column); S.mind.lessons = lessons; fresh() } else if (s.world === 'own' && S.own) { S.own.lessons = lessons; open('own', { mind: S.own }) } else open('files', { mind: new Mind(DOCUMENTS.map(fileItem), { lessons }) }); S.from = s.id; refresh() }
function aimSkills() {
  const at = spots(), n = at.length, main = $('#main').offsetTop; loom.sheets = []; loom.stops(['top', 'a', 'b', 'c', 'end'])
  for (let t = 0; t < loom.max; t++) { const u = (t * .6180339887) % 1, k = n ? t % n : 0, p = at[k], share = n ? Math.floor(t / n) : t, on = n && share < 90, x = p?.x ?? G.M + u * (G.W - G.M), y = (p?.y ?? 0) + main, end = G.phone ? main + (at.at(-1)?.y ?? 0) + 200 : y + 14, from = p?.row > 1 ? at[k - 2 * p.per].y + main + 150 : -40
    for (const [i, f] of [[0, 0], [1, .4], [2, .72], [3, .9], [4, 1]]) loom.aim(t, i, on ? x : G.M + u * (G.W - G.M), on ? from + (end - from) * f : -40 + (G.H + 200) * f, on ? 0 : -300 * u, on ? (i === 4 ? 2.5 : 6) : 1); loom.dye(t, on ? DYE[RULES[k % 4]] : DYE.loose, on ? 1 : n ? 0 : .5) } }

// ───── Commands and keys

function commands() {
  const m = S.mind, c = HOST ? [] : [['Work on practice files', () => open('files'), ''], ['Work on a practice table', () => open('table'), ''], ['Bring my own files', () => { S.own = null; S.mind = null; open('own') }, ''], ['See my skills', skills, '']]
  if (S.view === 'loom' && m) { const n = tally(); if (S.phase === 'teach' && n.go) c.unshift([`${m.column ? 'Fill in' : 'Rename'} ${plural(n.go, m.column ? 'cell' : 'file')}`, approve, '⌘ Enter']); c.push(['Undo the last lesson', undo, '⌘ Z'], ['Look at the documents from above', () => lift(cam.liftTo ? 0 : .5), 'D'], ['Forget everything and start over', () => { m.mark(); m.lessons = []; S.demo = false; S.at = null; refresh() }, '']); if (S.phase === 'ran') c.unshift(['Undo', undo, '']) ; if (!HOST && S.phase === 'ran' && S.world === 'files' && !S.arrived) c.unshift(['Let five more files arrive', arrive, '']) }
  if (!HOST && S.world === 'files' && S.view === 'loom') c.push(['Play the opening again', intro, '']); if (!HOST) for (const s of S.skills) c.push([`Open “${s.name}”`, () => use(s), '']); return c }
let pickAt = 0; function fill() { const q = $('#cmd').value.toLowerCase().split(/\s+/).filter(Boolean), hits = commands().filter(c => q.every(w => c[0].toLowerCase().includes(w))); pickAt = clamp(pickAt, 0, Math.max(0, hits.length - 1)); $('#cmds').replaceChildren(...(hits.length ? hits.map((c, i) => el('li', { role: 'option', 'aria-selected': String(i === pickAt), onclick: () => { $('#command').close(); c[1]() } }, c[0], el('kbd', {}, c[2]))) : [el('li', {}, 'Nothing matches. Try “rename”, “table” or “undo”.')])); return hits }
function palette() { $('#cmd').value = ''; pickAt = 0; fill(); $('#command').showModal() }
function undo() { if (S.phase === 'ran') { HOST ? tell('undo', { first: !S.arrived }) : undoRun(); return } S.at = null; if (S.mind?.undo()) { S.demo = false; refresh() } else say('Nothing to undo.') }
function lift(to) { cam.liftTo = to; cam.turnTo = 0; wake(); if (to) say('Drag to look around. Press D or Escape to come back.') }

addEventListener('keydown', e => {
  if ($('#command').open) { if (e.target === $('#cmd')) { if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); pickAt += e.key === 'ArrowDown' ? 1 : -1; fill() } else if (e.key === 'Enter') { const h = fill(); if (h[pickAt]) { $('#command').close(); h[pickAt][1]() } } } return }
  if (S.intro) { finish(); if (e.key !== 'Tab') return }
  const typing = e.target.matches('input:not([type=range])'), mod = e.metaKey || e.ctrlKey
  if (mod && e.key.toLowerCase() === 'k' || !typing && e.key === '/') { e.preventDefault(); palette(); return }
  if (mod && e.key === 'Enter') { e.preventDefault(); if (S.edit) commit(); else if (S.phase === 'teach') approve(); return }
  if (typing) return
  if (mod && e.key.toLowerCase() === 'z') { e.preventDefault(); e.shiftKey ? S.mind?.redo() && refresh() : undo(); return }
  if (mod || e.altKey) return
  if (e.key === 'Escape') { if (cam.liftTo) lift(0); else if (S.open >= 0) look(S.open); else if (S.follow >= 0) { S.follow = -1; $('#tip').hidden = true; refresh() } }
  else if (e.key.toLowerCase() === 'd') lift(cam.liftTo ? 0 : .5)
  else if (/^[1-3]$/.test(e.key) && asking() && S.look.ask.options[e.key - 1]) answer(S.look.ask.index, S.look.ask.options[e.key - 1].output)
  else if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { if (e.target.type === 'range') return; const all = rows.map(r => r.node?.querySelector('.opt, .name, .old')).filter(Boolean), li = e.target.closest?.('.row'), at = li ? rows.findIndex(r => r.node === li) : -1, n = clamp(at + (e.key === 'ArrowDown' ? 1 : -1), 0, all.length - 1); if (all[n]) { e.preventDefault(); all[n].focus({ preventScroll: true }); reveal(n) } }
})
$('#cmd').addEventListener('input', () => { pickAt = 0; fill() }); $('#command').addEventListener('click', e => { if (e.target === $('#command')) $('#command').close() })
$('#home').addEventListener('click', () => { open('files'); intro() })
$('#bar nav').addEventListener('click', e => { const b = e.target.closest('button'); if (!b) return; finish(); if (b.dataset.view) skills(); else if (b.dataset.world === 'own') { S.mind = S.own; open('own') } else open(b.dataset.world) })
$('#scrub').addEventListener('input', e => { const v = Number(e.target.value); S.edit = null; S.at = v === S.mind.lessons.length ? null : v; refresh() })
$('#pick').addEventListener('change', e => { take(e.target.files); e.target.value = '' })
if (!HOST) addEventListener('dragover', e => { e.preventDefault(); if (S.view !== 'loom' || S.world !== 'own' || S.mind) { S.mind = S.own = null; open('own') } document.body.classList.add('over') }); addEventListener('dragleave', e => { if (!e.relatedTarget) document.body.classList.remove('over') }); addEventListener('drop', e => { e.preventDefault(); document.body.classList.remove('over'); take(e.dataTransfer.files) })

// Brushing past the threads moves them. Resting on one follows it.
let mouse = null, tilt = null, rest = 0
addEventListener('pointermove', e => {
  if (tilt) { cam.turnTo = cam.turn = clamp(tilt.turn + (e.clientX - tilt.x) * .0022, -.7, .7); cam.liftTo = cam.lift = clamp(tilt.lift + (e.clientY - tilt.y) * .0028, 0, 1.15); cam.v = cam.w = 0; dirty = true; wake(); return }
  const p = mouse; mouse = { x: e.clientX, y: e.clientY, t: e.timeStamp }; if (!loom.ok || S.view !== 'loom' || !S.mind || S.intro || e.pointerType === 'touch' || cam.lift > .05) return
  if (p && Math.abs(e.clientX - p.x) > 1) { loom.strum(e.clientY, p.x, e.clientX, clamp((e.clientX - p.x) / Math.max(4, e.timeStamp - p.t) * 170, -330, 330)); wake() }
  clearTimeout(rest); if (e.target.closest('button, input, #tip, #foot, dialog')) { drop(); return } rest = setTimeout(() => follow(e.clientX, e.clientY), 90) })
function follow(x, y) { if (!S.look?.rules.rules.length || S.edit) return; const t = loom.nearest(x, y, 10), th = S.slots[t]; if (t < 0 || !th) { drop(); return } if (S.follow !== t) { S.follow = t; dirty = true; paint(); wake() } const tip = $('#tip'); tip.replaceChildren(condition(th.cond, S.mind.column ? 'row' : 'file') + (S.mind.column ? `, ${S.mind.column} is ` : ', name it '), el('b', {}, parts(th.prog.p).map(p => p.slot ? `[${p.slot}]` : p.text).join(''))); tip.hidden = false; tip.style.left = clamp(x + 20, 8, G.W - tip.offsetWidth - 8) + 'px'; tip.style.top = clamp(y + 18, 8, G.H - tip.offsetHeight - 90) + 'px' }
function drop() { if (S.follow < 0) return; S.follow = -1; $('#tip').hidden = true; paint(); dirty = true; wake() }
addEventListener('pointerdown', e => { if (S.intro) { finish(); return } if (e.target.closest('button, input, dialog, .page, .made, #foot, .skein, #drop, h1, p') && cam.lift < .1) return; if (e.pointerType === 'touch' && cam.lift < .1) { follow(e.clientX, e.clientY); return } if (S.view !== 'loom' || !S.mind) return; e.preventDefault(); tilt = { x: e.clientX, y: e.clientY, lift: cam.lift, turn: cam.turn, was: cam.liftTo }; document.body.style.cursor = 'grabbing'; drop() })
addEventListener('pointerup', () => { if (!tilt) return; document.body.style.cursor = ''; if (cam.lift < .3) cam.liftTo = 0; if (!cam.liftTo) cam.turnTo = 0; tilt = null; wake() })
addEventListener('wheel', e => { if (!e.ctrlKey) return; e.preventDefault(); const to = cam.liftTo + e.deltaY * -.006; if (to < -.25 && S.view === 'loom' && !HOST) skills(); else { cam.liftTo = clamp(to, 0, 1.1); wake() } }, { passive: false })
addEventListener('scroll', () => { dirty = true; wake() }, { passive: true })
addEventListener('resize', () => { const was = G.phone; size(); rows.forEach(r => { r.sig = '' }); if (was !== G.phone) S.slots = []; if (S.look) weave(S.look); paint(); dirty = true; wake() })

// ───── One frame

function spring(x, v, to, k, c, dt) { v += (k * (to - x) - c * v) * dt; return [x + v * dt, v] }
function wake() { if (!awake) { awake = true; last = performance.now(); requestAnimationFrame(frame) } }
const times = []; let still = 0
function frame(now) {
  const dt = clamp((now - last) / 1000, .001, .05); last = now; let moving = false; loom.calm = calm.matches
  for (const r of rows) { if (r.goal === undefined || !r.node) continue; if (calm.matches) r.y = r.goal; else if (Math.abs(r.goal - r.y) > .1 || Math.abs(r.v) > 2) { for (let k = 0; k < 2; k++) [r.y, r.v] = spring(r.y, r.v, r.goal, 260, 28, dt / 2); moving = true } else r.y = r.goal; if (r.placedDom !== r.y) { r.node.style.transform = `translate3d(0, ${r.y.toFixed(2)}px, 0)`; r.placedDom = r.y } }
  if (!tilt) { if (calm.matches) { cam.lift = cam.liftTo; cam.turn = cam.turnTo } else if (Math.abs(cam.liftTo - cam.lift) + Math.abs(cam.v) + Math.abs(cam.turnTo - cam.turn) + Math.abs(cam.w) > .002) { const k = S.intro ? 7 : 60, c = S.intro ? 5.4 : 14; [cam.lift, cam.v] = spring(cam.lift, cam.v, cam.liftTo, k, c, dt); [cam.turn, cam.w] = spring(cam.turn, cam.w, cam.turnTo, k, c, dt); moving = true } else { cam.lift = cam.liftTo; cam.turn = cam.turnTo; if (!S.intro) S.opening = false } }
  const show = clamp(1.25 - cam.lift * 9, 0, 1); if (G.show !== show) { G.show = show; document.documentElement.style.setProperty('--show', show); document.body.classList.toggle('lifted', show < .5 && cam.liftTo > 0) }
  loom.resize(); if (moving || dirty) { aim(); dirty = false; still = 0 } const e = loom.ok ? loom.step(dt) : 0; if (loom.ok) loom.draw(); times.push(performance.now() - now); if (times.length > 600) times.shift()
  still = e < .35 && !moving && !tilt ? still + 1 : 0; if (still > 12) { awake = false; return } requestAnimationFrame(frame)
}

// ───── The opening: one file is renamed, once, for real

let steps = []
function intro() {
  finish(); open('files'); S.demo = true; const name = 'Invoices/2026-03 Northwind Paper.pdf'; if (calm.matches || !loom.ok || document.hidden) { S.mind.teach(0, name); S.demo = true; refresh(); return }
  S.intro = S.opening = true; cam.lift = 1.02; cam.turn = G.phone ? -.12 : -.34; cam.v = cam.w = 0; cam.liftTo = cam.turnTo = 0; S.edit = { i: 0, text: '', touched: false, live: true }; refresh(); loom.settleSoon = true; aim(); loom.settle()
  const after = (ms, f) => steps.push(setTimeout(f, ms)), show = n => { S.edit.text = name.slice(0, n); S.edit.touched = true; const i = rows[0].node.querySelector('input'); if (i) i.value = S.edit.text; refresh() }
  for (let n = 1; n <= name.length; n++) after(1150 + n * 34, () => show(n)); after(1150 + name.length * 34 + 260, finish) }
function finish() { if (!S.intro) return; steps.forEach(clearTimeout); steps = []; S.intro = false; S.edit = null; if (cam.lift > .1) { cam.lift = .1; cam.turn *= .3; cam.v = cam.w = 0 } S.mind.lessons = []; S.mind.teach(0, 'Invoices/2026-03 Northwind Paper.pdf'); S.mind.past = []; refresh() }

// For the tests and the Mac app.
$('#called').addEventListener('input', () => { S.called = true })
export const instinct = { hosted, S, G, loom, cam, times, open, refresh, finish, answer, edit, commit, approve, take, skills, lift, get rows() { return rows } }
window.instinct = instinct
document.fonts.ready.then(() => { size(); if (HOST) { document.body.classList.add('host'); tell('ready'); return } new URLSearchParams(location.search).has('still') ? (open('files'), S.mind.teach(0, 'Invoices/2026-03 Northwind Paper.pdf'), S.demo = true, refresh()) : intro() })
