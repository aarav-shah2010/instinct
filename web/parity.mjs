// Does the browser engine give the same answers as the Swift one?
//   swift run -c release instinct-bench parity parity.json && node web/parity.mjs parity.json
import { readFileSync } from 'node:fs'
import { Rec, Learner, question } from './engine.js'

const { lessons } = JSON.parse(readFileSync(process.argv[2])), verbose = process.argv.includes('-v')
let items = 0, same = 0, sure = 0, asks = 0, asked = 0, sizes = 0, stages = 0, worst = 0, gate = 0; const off = new Map(), times = []
for (const l of lessons) {
  const folder = l.folder.map(f => new Rec(f)), unseen = l.unseen.map(f => new Rec(f)), ex = l.examples.map(([f, o]) => ({ input: new Rec(f), output: o })), learner = new Learner({ always: l.table ? 0 : 2.2 })
  for (const st of l.steps) {
    const t = performance.now(), known = ex.slice(0, st.n), rules = learner.learn(known, folder); times.push(performance.now() - t)
    st.predictions.forEach(([o, c], i) => {
      const p = rules.predict(unseen[i]), d = Math.abs(p.weight - c); items++
      if (p.output === o) same++; else { off.set(l.task, (off.get(l.task) ?? 0) + 1); if (verbose) console.log(l.task, st.n, JSON.stringify(o), c.toFixed(3), '|', JSON.stringify(p.output), p.weight.toFixed(3)) }
      if (d < 0.02) sure++; worst = Math.max(worst, p.output === o ? d : 0); if ((p.weight >= 0.6) === (c >= 0.6)) gate++
    })
    stages++; const q = question(rules, folder, known)?.index ?? -1; if (q >= 0 || st.asks >= 0) { asked++; if (q === st.asks) asks++ }
    if (Math.abs(Math.max(0, ...rules.rules.map(r => r.log10)) - st.log10) < 0.005) sizes++
  }
}
times.sort((a, b) => a - b); const pc = (a, b) => (a / b * 100).toFixed(2) + '%'
console.log(`${lessons.length} lessons, ${stages} stages, ${items} predictions`)
console.log(`same answer            ${pc(same, items)}`)
console.log(`same act/hold decision ${pc(gate, items)}`)
console.log(`confidence within 0.02 ${pc(sure, items)}`)
console.log(`asks the same question ${pc(asks, asked)}`)
console.log(`same count of programs ${pc(sizes, stages)}`)
console.log(`learning time: median ${times[times.length >> 1].toFixed(1)} ms, 95th percentile ${times[Math.floor(times.length * .95)].toFixed(1)} ms`)
if (off.size) console.log('differs on', Object.fromEntries(off))
