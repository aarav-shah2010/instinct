// Things to practise on. Every document and client here is invented. Same set as Sources/InstinctCore/Skills/Practice.swift.
import { Rec, words } from './engine.js'

const invoice = (name, who, date, total) => ({ name, lines: ['Invoice', 'From: ' + who, 'Date: ' + date, 'Total: ' + total, 'Thank you for your business.'] })
export const DOCUMENTS = [
  invoice('scan_0231.pdf', 'Northwind Paper', '2026-03-14', '$1,240.00'), invoice('Document (3).pdf', 'Halden Studio', '2026-04-02', '$310.50'),
  invoice('IMG-20260418.pdf', 'Fjord Hosting', '2026-04-18', '$49.00'), { name: 'boarding-pass.pdf', lines: ['Boarding pass', 'Passenger: R. Okafor', 'Seat: 14C'] },
  invoice('final_v2 (1).pdf', 'Marigold Catering', '2025-12-30', '$2,015.75'), invoice('scan_0232.pdf', 'Halden Studio', '2026-05-06', '$290.00'),
  invoice('att00017.pdf', 'Osprey Couriers', '2026-05-21', '$88.20'), { name: 'Lease signed.pdf', lines: ['Lease agreement', 'Tenant: R. Okafor', 'Start: 2026-02-01'] },
  invoice('download.pdf', 'Fjord Hosting', '2026-06-18', '$49.00'), invoice('scan_0240.pdf', 'Pilar & Sons', '2026-06-25', '$5,400.00'),
  { name: 'recipe lentil soup.pdf', lines: ['Lentil soup', 'Serves: 4', 'Red lentils, cumin, lemon.'] }, invoice('New Doc 7.pdf', 'Northwind Paper', '2026-07-01', '$830.00'),
]
export const LATER = [
  invoice('scan_0251.pdf', 'Quill Legal', '2026-08-09', '$1,900.00'), invoice('untitled.pdf', 'Osprey Couriers', '2026-08-11', '$42.10'),
  { name: 'Lease addendum.pdf', lines: ['Lease agreement', 'Tenant: R. Okafor', 'Start: 2026-08-01'] }, invoice('Scan 9 Sept.pdf', 'Halden Studio', '2026-09-09', '$305.00'),
  invoice('att00031.pdf', 'Bright Harbour Dental', '2026-10-02', '$120.00'),
]
export const TABLE = `Client,Contact,Signed,Hours,Rate
northwind paper,"Lindqvist, Maja",14/03/2026,12,95
HALDEN STUDIO,"Okafor, Remi",02/04/2026,7.5,110
Fjord hosting,"Haugen, Sven",18/04/2026,3,95
marigold catering,"Price, Dana",30/12/2025,21,80
osprey couriers,"Amari, Lior",21/05/2026,4,95
PILAR & SONS,"Reyes, Pilar",25/06/2026,40,120
quill legal,"Whitcombe, Ash",09/08/2026,16,150
bright harbour dental,"Osei, Nana",02/10/2026,9,110
`
const strip = (s, set) => { let a = 0, b = s.length; while (a < b && set.includes(s[a])) a++; while (b > a && set.includes(s[b - 1])) b--; return s.slice(a, b) }
/** Labelled values, and the first line. Port of FileScanner.parse; `at` says which line each came from. */
export function facts(lines) {
  const out = {}, at = {}, safe = s => s.replaceAll('/', '-').replaceAll(':', '-').trim()
  lines.map((x, i) => [x, i]).filter(x => x[0].length).slice(0, 80).forEach(([raw, i]) => {
    const l = strip(raw, ' \t*#_>'); if (!l) return
    if (out['text.title'] === undefined && l.length <= 80) { out['text.title'] = safe(l); at['text.title'] = i }
    const c = l.indexOf(':'); if (c < 0) return
    const k = strip(l.slice(0, c), ' *_'), v = safe(l.slice(c + 1))
    if (k.length >= 2 && k.length <= 24 && words(k).length <= 3 && /\p{L}/u.test(k[0]) && v.length >= 1 && v.length <= 80 && Object.keys(out).length < 24 && out['text.' + k] === undefined) { out['text.' + k] = v; at['text.' + k] = i }
  })
  return [out, at]
}
export function fileItem({ name, lines = [], modified = '2026-11-02' }) {
  const d = name.lastIndexOf('.'), ext = d > 0 ? name.slice(d + 1) : '', [f, at] = facts(lines)
  return { label: name, lines, at, rec: new Rec({ name: d > 0 ? name.slice(0, d) : name, ext, modified, ...f }) }
}
export function csv(text) {
  const sep = (text.split('\n')[0].match(/\t/g) ?? []).length > (text.split('\n')[0].match(/,/g) ?? []).length ? '\t' : ',', rows = [[]]; let cur = '', q = false
  const s = text.replace(/^\uFEFF/, '').replaceAll('\r\n', '\n')
  for (let i = 0; i < s.length; i++) { const c = s[i]
    if (q) { if (c === '"' && s[i + 1] === '"') { cur += '"'; i++ } else if (c === '"') q = false; else cur += c }
    else if (c === '"' && !cur) q = true; else if (c === sep) { rows.at(-1).push(cur); cur = '' } else if (c === '\n') { rows.at(-1).push(cur); cur = ''; rows.push([]) } else cur += c }
  rows.at(-1).push(cur); if (rows.at(-1).length === 1 && !rows.at(-1)[0]) rows.pop()
  const [header, ...body] = rows; return { header, rows: body.map(r => header.map((_, i) => r[i] ?? '')), sep }
}
export const toCSV = t => [t.header, ...t.rows].map(r => r.map(c => c.includes(t.sep) || /["\n]/.test(c) ? `"${c.replaceAll('"', '""')}"` : c).join(t.sep)).join('\n') + '\n'
export const rowItem = (t, r) => ({ label: r[0], lines: t.header.map((h, i) => `${h}: ${r[i]}`), at: Object.fromEntries(t.header.map((h, i) => ['col.' + h, i])), rec: new Rec(Object.fromEntries(t.header.map((h, i) => ['col.' + h, r[i]]))) })
/** Why a destination may not be used. Port of FileSkill.objection. */
export function objection(path) {
  if (!path || path[0] === '/') return 'outside the folder'
  for (const p of path.split('/')) { if (!p) return 'part of the path is blank'; if (p === '.' || p === '..') return 'outside the folder'; if (p[0] === '.') return 'it would be hidden'; if (/[:\0]/.test(p)) return 'a character macOS does not allow'; if (new TextEncoder().encode(p).length > 255) return 'the name is too long'; if (p !== p.trim()) return 'the name starts or ends with a space' }
  return null
}
