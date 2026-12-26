# Instinct: show it once

Rename one file the way you like it. A curtain of threads drops through the rest of the folder, and the other names fill in. Each thread is a rule that would explain what you just did. Where the rules disagree, the threads split into colours, and Instinct asks about that one file. You answer. The wrong rules are cut and fall away. One red cord is left, and that is how you do it.

![One example, the threads splitting into three colours, and the one question that separates them](images/threads.png)

## Why it matters

Most tidying never gets automated, because explaining it takes longer than doing it. Tools that record your clicks repeat them blindly. Tools built on language models can guess well, but they seldom show you what else they considered.

Instinct keeps every explanation it hasn't ruled out, often billions of them after a single example, and shows you where they part. You don't have to trust it. You can see what it is unsure of.

## What it can do

- Name and file documents from what is written inside them, and leave alone the ones that don't belong.
- Fill in, clean up and reshape CSV tables.
- Put windows back, and repeat steps in other apps, on a Mac.
- Take a correction, keep it for good, and go back to any earlier version.

It runs in a web page with nothing to install, and as a Mac app that works on the real files. The two learners are separate programs that agreed on all 30,600 predictions we compared. No account, no language model, no cost per run. Your files stay on your device.

## The evidence

- On 19 everyday chores it was not tuned on, one example and at most three answers got **96.5% right and 0.1% wrong**. It held back or missed the rest. Replaying the recording got 4.1% right.
- On 6 harder chores, sealed until the engine was finished and scored once, it got **64.8% right and 1.8% wrong**.
- Given the same examples, a small language model running on the same Mac got 80% right and 20% wrong. Instinct got 90% right, none wrong, and needed no language model.
- It keeps up with typing: 15 to 18 ms to relearn 300 files after each key.

## What it can't do

It cannot learn what isn't there. If your rule depends on knowing which clients you like, it will never find it, and it is still wrong on about one item in five of such chores after three answers. Rules with many cases, such as price bands, often defeat it.

Our chores are synthetic and our teacher is simulated. We compared it with one small model, not a large one, and with no other product. It has not been used by anyone outside the project, run in Safari or tried on a real phone. The Mac app is not signed for sharing yet.

Everything we measured, including what went badly, is in the [performance report](performance.md).

## Try it

```bash
python3 -m http.server 4173 --bind 127.0.0.1 --directory web
```

Open <http://localhost:4173> and answer one question.
