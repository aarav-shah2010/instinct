<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>

# Instinct

> **Live Demo:** [aarav-instinct.vercel.app](https://aarav-instinct.vercel.app) — Live in-browser version-space thread loom + OpenAI/Claude BYOK


**Teach your Mac anything by doing it once.**

Rename one file the way you like it. Instinct works out the rule, shows you what it would do to every other file, and asks when it isn't sure. It learns on your Mac in about a tenth of a second, without a language model, an account or a network connection.

![Typing one file name. The other names fill in, one question is answered, and nine files are filed.](docs/images/lesson.gif)

**Every thread is a rule.** One example can have billions of explanations. Instinct hangs the likeliest 560 of them through your files as real threads. Where they agree, they run together. Where they disagree, they split into colours, and the split that would settle the most becomes the question it asks you. Answer it, and the wrong rules are cut and fall. When none disagree, one red cord is left. That is the rule.

## Try it

**In a browser, on anything.** The whole learner also runs in one small web page, with nothing to install and nothing sent anywhere:

```bash
python3 -m http.server 4173 --bind 127.0.0.1 --directory web
```

Then open <http://localhost:4173>. Bring your own files or a CSV under **Your own**; you get renamed copies back, and your originals are not touched.

![One example, the threads splitting into three colours, and the one question that separates them](docs/images/threads.png)

**On your Mac**, where it reads inside PDFs and scans and renames the real files. You need macOS 14 or later and the Swift 6.2 toolchain; Apple's free Command Line Tools are enough. There are no packages or models to fetch.

```bash
scripts/package.sh
```

```bash
open dist/Instinct.app
```

Choose **Try it on practice files**. It makes a folder of invented invoices, so you can teach, run and undo without touching anything of yours. For the terminal version, `swift run instinct demo` runs five short lessons in a temporary folder.

A skill taught in the browser opens in the Mac app (**Get for Mac**). It arrives without permissions: you choose where it may work.

## What you can teach it

| | You do | It learns |
|---|---|---|
| **Folders** | Rename or move a file or two, in Finder or by typing | Names built from what is written inside PDFs, text and images; which files to leave alone |
| **Tables** (CSV, TSV) | Fix a row, or fill one cell of a new column | Reformatting, arithmetic, extraction, row removal, sorting, conditions |
| **Windows** | Put them where you like them | The layout, per app |
| **Steps in an app** | Do the task twice | What stays the same, and what to ask you for each time |
| **Chains** | Name several skills at once | "Close the week" runs all of them |

Press Control–Option–Space anywhere to type or say what you want. Control–Option–Escape stops everything.

![Teaching a table: four cells typed in the first row, the rest filled in, and one question](docs/images/table.png)

<p align="center"><img src="docs/images/teach.png" width="430" alt="The floating teaching panel: watching the Inbox folder, one renamed file noticed, Finish and Discard"></p>

## Why another automation tool

Recorders replay your exact clicks, and break. Builders like Shortcuts ask you to think like a programmer first. The new wave of AI recorders turn a demonstration into instructions that a language model reads again on every run, which costs money and time, and can come out differently each time.

Instinct treats a demonstration as **evidence**. From one example it builds the whole set of small programs that would have produced it, often billions, and keeps them all. Then:

- **It asks the one question that separates them.** Not "are you sure?", but "is this one 2025-12 or 2025-03?"
- **A correction is permanent.** It is a constraint every future version must satisfy, checked before saving. A new version that forgets an old example is refused.
- **It knows what it doesn't know.** Results it is unsure of are held back, not guessed.
- **Running is ordinary code.** Same input, same output, no cost.

The nearest neighbours, and how they differ, are in [the landscape](docs/landscape.md).

## Does it work?

Two tests. Each chore is taught by a simulated person, five times over, and scored on 40 new items.

**19 everyday chores it was never tuned on** (invoices, photos, dates, phone numbers):

| | Right | Wrong | Held back | Missed |
|---|---:|---:|---:|---:|
| Replaying the recording literally | 4.1% | 95.9% | 0% | 0% |
| Best guess, never asking | 77.9% | 18.8% | 0% | 3.3% |
| **Instinct**, one demonstration | 63.3% | 5.8% | 27.5% | 3.3% |
| **Instinct**, plus at most three answers | **96.5%** | **0.1%** | 1.0% | 2.4% |

**6 harder ones, sealed until the engine was frozen, scored once** (price bands, exceptions, lookups by prefix):

| | Right | Wrong | Held back | Missed |
|---|---:|---:|---:|---:|
| Best guess, never asking | 74.4% | 25.6% | 0% | 0% |
| **Instinct**, plus at most three answers | **64.8%** | **1.8%** | 8.8% | 24.5% |

The second table is the fairer picture of a chore we did not think of. It mastered some and never learned others. What holds in both is the last thing you want to be wrong about: it rarely acts on a bad guess.

Speed: learns from 400 files in 0.15 s, previews in 0.03 s, files them in 0.08 s, undoes it in 0.06 s.

**Where it fails.** When the rule is not in the files, such as which vendors *you* call "travel", it cannot know. On chores it could not possibly learn, it was still wrong on 17–25% of items after three answers. Look at the preview; that is why it exists. The chores are synthetic, the simulated person never makes mistakes, and nobody outside this project has used it yet. [The full report](docs/performance.md) has every number and what was not tested.

## Safe by construction

- Nothing happens until you have seen it and approved it. A preview touches nothing.
- It never overwrites and never deletes. Learned skills cannot express either.
- What you saw is what runs. The app works every name out a second time and skips any that differs from the preview.
- Every run is written down before it happens, and can be undone.
- Each skill can touch only the folders or apps it was taught in.
- It never types into password fields. Buttons such as Send, Pay or Delete need your yes every time.
- It watches only between "start" and "finish", and only the folder, table or app steps you chose.

Details and limits: [safety](docs/safety.md).

## What "learning" means here

Four different things get called learning. Instinct does all four and [keeps them apart](docs/how-it-learns.md): it **stores** versioned skills, **retrieves** them by phrase, **adapts statistically** to your habits, and **trains one small neural network** on your phrases. Only the last is a neural network, and it never touches your files.

After about four lessons, its first guess for a simulated person was right 87–93% of the time, against 50–65% without adaptation.

## Current limits

- The browser version reads names, dates and plain text, not the inside of PDFs. It has been checked in Chrome, at desktop and phone sizes, but not on a real phone.
- Tables are CSV and TSV. Excel and Numbers files need exporting first.
- It does not create documents, write text or understand pictures beyond the words in them.
- App steps need an app that supports macOS Accessibility. Recording clicks and speaking have been built but not yet tested by hand; replaying steps and moving windows are tested on a real app.
- The app is signed only for the Mac that built it. Sharing it needs an Apple Developer ID.

## More

[Launch post](docs/launch.md), [How it learns](docs/how-it-learns.md), [Performance](docs/performance.md), [Safety](docs/safety.md), [Landscape and sources](docs/landscape.md), [Contributing](CONTRIBUTING.md)

MIT licence. The typeface is [Schibsted Grotesk](web/fonts/OFL.txt), under the SIL Open Font License.

---

Author: [Aarav Shah](https://github.com/aarav-shah2010) (`aarav-shah2010`)
