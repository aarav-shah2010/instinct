# Contributing

```bash
scripts/test.sh
```

```bash
scripts/cli-test.sh
```

```bash
node web/check.mjs
```

```bash
web/roundtrip.sh
```

None of these need permissions. The last two need Node, and `check.mjs` also needs Chrome, which it opens hidden with an empty profile. If you change how it learns, change both `Sources/InstinctCore` and `web/engine.js`, then compare them: `instinct-bench parity p.json`, then `node web/parity.mjs p.json`. `InstinctApp --attack <folder>` tests the bridge between the page and the engine. `scripts/live-test.sh` drives a small test app through real Accessibility and needs that permission for your terminal.

## Where things are

| | |
|---|---|
| `Sources/InstinctCore/Synthesis` | Facts, programs, version spaces, the prior |
| `Sources/InstinctCore/Learning` | Rules, conditions, exceptions, questions |
| `Sources/InstinctCore/Skills` | The kinds of skill, storage, and `Studio`, which everything goes through |
| `Sources/InstinctCore/Execution` | Plans, policy, the journaled runner, undo |
| `Sources/InstinctCore/Adaptive` | Personal prior, phrase network, health, habits |
| `Sources/InstinctMac` | Accessibility, shortcuts, speech, keychain |
| `Sources/InstinctApp`, `Sources/instinct` | The app and the command line tool |
| `web` | The browser version and the loom the Mac app shows: `engine.js` learns, `mind.js` holds a lesson, `loom.js` draws, `app.js` is the interface |
| `Sources/instinct-bench` | Every number in the performance report |

## Rules of the house

- **No dependencies.** Anyone should be able to audit this repository and nothing else.
- **A plan never changes anything, and a run never surprises the plan.** New actions need a preview, a journal entry and an undo, or an honest "cannot be undone".
- **Measure learning changes.** Run `instinct-bench learn` before and after. Tune on the development chores. If you looked at held-out results first, say so in the report.
- **Leave out what doesn't help.** Two learned components were built, measured and removed. That was a good day.

Pictures in the docs are taken by the app itself: `swift run InstinctApp --shots <folder>`, with `--film` for the animation.
