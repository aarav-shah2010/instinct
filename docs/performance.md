# Performance report

Learning, speed and comparison figures come from `instinct-bench`, run on an Apple M5 with 16 GB of memory. Interface figures come from `web/check.mjs`. Raw output is in [results](results/). To repeat it:

```bash
swift run -c release instinct-bench learn out.json --tasks
```

The other suites are `prior`, `router`, `memory`, `drift`, `gate`, `speed`, `llm` and `parity`.

## Read this first

- **The chores are synthetic**, written by the same author as the engine. A simulated person teaches them and never makes a mistake. Real people will do worse.
- **No study with real users has been done.** Nothing here shows that people find it easy, or keep using it.
- **"Held-out" is nearly, not perfectly, clean.** The engine was developed on other chores. But it changed twice after held-out results were known: once to gain exceptions ("everything except Globex"), and once to doubt itself when its answers keep turning out wrong. Both changes were tuned on development chores only, but we had seen the weakness they address.
- **So there is a sealed set.** Ten new chores were written and their [fingerprint](results/sealed-tasks.sha256) saved before the second change. They were scored after it, and the engine has not been changed since. They run only with `learn --sealed`; the `memory` and `gate` figures below include them too. Trust those numbers most.
- Earlier results are kept in [results/v1](results/v1/), including those [before exceptions](results/v1/before-exceptions/).

## Learning from demonstrations

Each chore is taught five times with different data, then scored on 40 items not seen in the lesson. *Held back* means it said it was unsure and did nothing. *Missed* means it wrongly left an item alone.

**19 held-out chores that can be learned (3,800 items)**

| | Right | Wrong | Held back | Missed |
|---|---:|---:|---:|---:|
| Replaying literally | 4.1% | 95.9% | 0% | 0% |
| Best guess, never asking | 77.9% | 18.8% | 0% | 3.3% |
| One demonstration | 63.3% | 5.8% | 27.5% | 3.3% |
| Plus at most 1 answer | 92.8% | 0.1% | 4.2% | 2.8% |
| Plus at most 3 answers | 96.5% | 0.1% | 1.0% | 2.4% |

The first two rows are baselines. The second is the same engine with its doubt switched off, so the gap below it is what asking is worth.

89 of 95 lessons reached a fully correct rule. The median needed 2 examples, and 39 needed only the first.

**6 sealed chores that can be learned (1,200 items)**

| | Right | Wrong | Held back | Missed |
|---|---:|---:|---:|---:|
| Replaying literally | 13.7% | 86.3% | 0% | 0% |
| Best guess, never asking | 74.4% | 25.6% | 0% | 0% |
| One demonstration | 58.5% | 4.6% | 36.9% | 0% |
| Plus at most 1 answer | 60.4% | 3.9% | 5.0% | 30.7% |
| Plus at most 3 answers | 64.8% | 1.8% | 8.8% | 24.5% |

These were chosen to be hard, and they are. 19 of 30 lessons reached a fully correct rule. Usernames, balances and voice memos were easy. "Statements, except drafts" got there in 8 examples. Ticket price bands and "continent from a code prefix" were **never** learned: they need a table of cases, and three answers are too few. Note that always guessing gets *more* right here than Instinct does (74% against 65%), at the price of fourteen times as many wrong actions.

**Chores that cannot be learned**

Some need knowledge that is not in the files (which vendors count as "travel"). Others need counting, which the rule language cannot express.

| After at most 3 answers | Right | Wrong | Held back | Missed |
|---|---:|---:|---:|---:|
| 2 held-out, first version | 41.3% | 24.5% | 0.8% | 33.5% |
| 2 held-out, with exceptions | 56.0% | 29.8% | 0.0% | 14.3% |
| 2 held-out, now | 42.0% | 24.5% | 19.3% | 14.3% |
| 4 sealed, now | 24.9% | 16.9% | 6.3% | 52.0% |

**This is still the main weakness.** It now holds back more when its answers keep turning out wrong, but on such chores one item in five or six is still done wrongly after three answers.

**Weakest learnable chores**

| Chore | What happens |
|---|---|
| Three price tiers | Never mastered. 49.5% right after three answers |
| Large orders flagged (development) | Mastered in 1 of 5 lessons. Finding an exact cut-off takes more questions than it asks |
| Photos by month name | After one demonstration, 69.5% wrong. Right after the answers |
| Mail by sender domain | After one demonstration, 38.5% wrong. Right after the answers |
| Documents and pictures apart | 85.5% right after three answers |

One demonstration is a starting point. Look at the preview.

## Against a language model

The same two examples and the same new item, given to Instinct and to `qwen3.5:4b` running locally. The run stops at a time limit, so this covers 50 items.

| | Right | Wrong | Held back | Missed | Time per item |
|---|---:|---:|---:|---:|---:|
| qwen3.5:4b | 80.0% | 20.0% | 0% | 0% | 949 ms, 175 tokens |
| Instinct | 90.0% | 0.0% | 4.0% | 6.0% | under 0.1 ms |

**This is a small local model, not a frontier one.** A larger model would probably score better, and would do much better on chores needing outside knowledge. We did not test one, because it would have meant spending money. Earlier runs of the same comparison gave 79–83% for the model and 91% for Instinct.

No comparison was run against Skill Recorder, Skydive, OpenAdapt or other products. See [the landscape](landscape.md) for differences in design.

## Getting better with use

**Adapting to a person.** 48 simulated people, each with consistent habits, taught 12 chores in turn. The share of items its first guess got right:

| Lesson | 1 | 2 | 3 | 4 | 5 | 6 | 8 | 12 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Adapting | 69% | 80% | 77% | 89% | 91% | 87% | 92% | 92% |
| Not adapting | 69% | 63% | 65% | 64% | 64% | 50% | 59% | 63% |

It did **not** reduce the number of questions, which stayed at about one per lesson.

**Keeping what it knows.** After 46 skills were taught in a row, every earlier skill behaved exactly as before.

**What a correction disturbs.** All 74 corrections took effect. Of 1,183 results that were right before one, this share was still right after it: 86.0% on development chores, 95.3% on held-out ones and 29.2% on sealed ones, 79.0% overall. **None of the rest became a wrong action.** Instinct went back to holding, asking or leaving the item alone. The losses are nearly all in chores with bands or many exceptions, where a correction shows that the earlier rule was luck.

**Phrases.** 60 test phrases it had not seen, across the skills:

| | Best match right | Ran directly | Ran the wrong skill | Ran on an unrelated phrase |
|---|---:|---:|---:|---:|
| Word overlap | 76.7% | 60.0% | 16.7% | 15.0% |
| Word overlap and Apple sentence embedding | 75.0% | 65.0% | 16.7% | 20.0% |
| Logistic regression | 80.0% | 56.7% | 1.7% | 0.0% |
| **Shipped: three networks averaged** | 83.3% | 56.7% | 3.3% | 0.0% |

The design was chosen on these same 60 phrases, which we wrote ourselves, so expect less in practice. A skill still shows its preview before it changes anything. After three corrections per skill, unseen phrases ran directly 83.3% of the time, up from 58.3%.

Skill identifiers are random, which changes the training order, so these figures move by a few points between runs.

## Knowing when it is wrong

Across 9,219 predictions, stated confidence was off by 4 percentage points on average. It is slightly too sure near its threshold (it says 64% and is right 58% of the time) and at the top (it says 98% and is right 96%), and too modest around 85%, where it is right 93% of the time.

**When an app changes.** In a *simulated* app, finding controls by what they are was right every time after moving, adding, rewording or renaming things, and stopped every time a control was removed. Replaying by position was wrong on 46% of steps after things moved, and on all of them after something was added above. A real app was tested only in the small live check below.

**Noticing a skill has gone stale** took a median of 5 items. In 60 healthy items, 1.5% of skills raised a false alarm.

## Speed and cost

| | |
|---|---:|
| Learn from 400 files | 147 ms |
| Preview | 31 ms |
| Move 399 files, journaled | 77 ms |
| Undo | 58 ms |
| Learn a column in a 10,000-row table | 47 ms |
| Apply it | 91 ms |
| Model calls | 0 |
| Cost per run | $0 |

The machine was also running other apps. Repeated runs ranged from 135 to 234 ms for learning, depending on load.

Reading text out of the files is not included; scanned pages needing text recognition take far longer.

Doing the 400 files by hand would take roughly two hours. That is an **estimate** from the Keystroke-Level Model, not a measurement.

## The browser version

The learner was written twice, in Swift and in JavaScript, so the two can be checked against each other. Over 280 lessons and 30,600 predictions they gave the same answer, the same decision to act or hold, and the same question **every time** ([raw output](results/parity.txt)). The browser learns in 1.3 ms (median) and 10 ms (95th percentile).

A skill taught in the browser was then handed to the Mac tool and run on real files: 17 of 17 ended up exactly where the browser had said.

The interface is checked by driving a real Chrome: 61 checks covering the opening, answering, undo, scrubbing, keyboard only, reduced motion, no graphics card, 300 files, hostile file names, contrast and five screen sizes.

| | |
|---|---:|
| Desktop, 1440 × 900 at 2× | 60 frames a second, at most 1 late frame in 151 |
| Phone size, 390 × 844 at 3× | 60 frames a second, at most 1 late frame in 151 |
| Relearning 300 files after each keystroke | 15–18 ms median, 22–30 ms at the 95th percentile |
| Threads whose share matches the stated probability | within 3 percentage points |

Phone figures come from Chrome on this Mac **pretending** to be a phone. A real phone will be slower.

## What was tested on a real system

| Tested | How |
|---|---|
| The packaged app: teach, approve, run, unseen files, undo, save | 20 checks: its real buttons pressed from inside, files counted on disk |
| The bridge between the drawn page and the engine that moves files | 15 attacks: forged names, names that leave the folder, nonsense messages, reaching the internet, reading other files. None got through |
| Finding, pressing and typing in a real app; refusing password fields; surviving a rearranged layout | On a small test app in this repository, with the first version |
| Moving a real window and putting it back | Same |
| The command line tool, end to end | 12 checks in `scripts/cli-test.sh` |
| The engine | 50 unit tests |

**Not tested:** the new app driven from outside through Accessibility (the first version passed; for this one the Mac's screen was locked, which hides every app's controls), recording a person's clicks, voice commands, cloud model providers, driving well-known third-party apps, Safari, real phones, other Macs, and macOS versions other than 26.
