# How Instinct learns

Four mechanisms, kept separate on purpose. If you only read one table, read this one.

| | What it is | Where | Changes when | Is it a neural network? |
|---|---|---|---|---|
| **Storage** | Each skill is a readable JSON file with its rule, its examples and every earlier version | `skills/<id>/v0001.json` | You teach, correct, rename or roll back | No |
| **Retrieval** | An exact phrase you have used before opens its skill | `phrases.json` | You add a phrase or pick from a list | No |
| **Statistical adaptation** | Weights that say which readings *you* tend to mean; counts that notice habits and failing skills | `prior.json`, `habits.json`, `health-<id>.json` | You approve a lesson, run a skill, or correct it | No |
| **Neural training** | Three small networks that map a new phrase to a skill, or to "none of these" | Trained in memory from `phrases.json` | Phrases changed since last time | Yes, trained from scratch on your Mac |

## 1. From a demonstration to a set of programs

You rename `scan_0231.pdf` to `Invoices/2026-03 Northwind Paper.pdf`. Instinct first collects facts about the file: its name, extension, dates, and labelled lines inside it such as `From: Northwind Paper`.

Then it asks which small programs would turn those facts into that name. `Invoices/` could be typed or could come from somewhere. `2026-03` could be the date inside, the date modified, or just those characters. The answer is a **version space**: a graph whose every path is a program that fits. One example commonly leaves millions. This follows Lau and colleagues' version-space algebra and FlashFill.

A second example does not start over. The two graphs are intersected, so the set can only shrink. If they share nothing, the examples are split into separate rules when that explains them more briefly.

**Constants and variables** are never declared. Both stay possible until something rules one out, and a cost for each unexplained constant character favours variables.

## 2. Which reading is likeliest

Every program gets a prior from its simplicity. Programs that behave the same on your files count as one reading, judged by its simplest form. Otherwise a rule with a hundred spellings would look certain. What is left gives each result a probability.

The rule of succession then takes some of that away when a rule rests on few examples, because a pattern seen twice can still break the third time.

**When a rule applies** is learned the same way, from the facts that hold for your examples and not for the others. If nothing separates a broad group from the rest, Instinct looks for exceptions: *everything goes to Bills, except what comes from Globex*.

What you say while teaching ("by month, then client") nudges the prior. It is matched against your field names by plain rules, not a model, and it can never override an example.

## 3. Asking

Instinct looks for the item whose answer would settle the most, measured as entropy, and prefers one unlike those it has seen. It asks only if the answer would change something. Below 60% confidence an item is held back.

**When exceptions keep turning up.** A broad rule that has met exceptions will probably meet another. Instinct counts how many different kinds of exception fall inside a rule's territory, and lowers its confidence there to match. A rule that is mostly patches stops acting by itself.

## 4. Corrections

A correction is an example that cannot be argued with. The rule is relearned from all examples, and the new version is saved only if it still reproduces **every one of them**. If no rule can, Instinct says so, and offers to skip the item this once.

## 5. Getting used to you

After each lesson, Instinct compares what it first guessed with what turned out to be right, and moves a few prior weights: day-first dates, hyphens or spaces, folders by month. It is an online gradient step on a log-linear model. It changes first guesses only. It cannot change a skill you already have, because skills keep their own rules.

**Noticing trouble.** Each skill keeps a short record of results. A test for a change in the failure rate flags one that has started to miss, and groups failures by what the items have in common.

**Noticing habits.** A simple time-of-day and weekday model suggests what you usually do about now, after at least three uses. Skills often run together are offered as one command.

## 6. The neural part

"File the invoices", "do the bills" and "friday paperwork" need generalisation that counting cannot give. Three networks (512 hashed word and letter features, 32 hidden units, one output per skill plus "none") are trained from zero on every phrase you have used, plus unrelated phrases as examples of "none". That takes about 90 ms. Their answers are averaged. At 50% or more the skill opens; below that you are asked, and the answer becomes training data.

They are retrained from **all** phrases each time. The usual shortcut, training on just the new ones, forgets: in our test the first four skills fell from 25% to 0% recognised, against 90–100% when retrained.

## What we tried and left out

- **A learned confidence gate.** Logistic regression and a neural network were trained to tell right results from wrong ones. Neither beat the raw probability (AUROC 0.85 and 0.84, against 0.86). Not shipped.
- **Sentence embeddings for phrases.** No better than word overlap in our test, and hundreds of times slower. Not shipped.
- **A language model for the rules.** See [performance](performance.md). It can be connected for one thing only: suggesting a name for a new skill. It is sent the rule, never your files or examples.

## Finding things in other apps

Steps are tied to what a control *is*: its role, label, identifier and the labels around it. If the layout changes, the closest match is used only when it is clearly better than the runner-up. If the control is gone, or two look alike, the run stops.

## What the threads show

The interface draws this process and nothing else.

- **Each thread is one rule** that reproduces everything you have shown. 560 are drawn (240 on a phone), chosen so that the share of threads giving an answer matches that answer's probability. When fewer rules than that are left, likelier ones get more thread, and the page says so.
- **Where a thread passes through a sheet** is that rule's answer for that file. Rules that agree share a hole.
- **Red** is what it would do now. Other colours are other answers. Brown threads are rules that agree on this file's question but differ elsewhere.
- **A cut thread** is a rule your last answer ruled out. It falls from the file where it was wrong.
- **In the library**, a skill's threads hang apart according to its record: right results pull it together, corrections loosen it.

Rest the pointer on a thread to read its rule.
