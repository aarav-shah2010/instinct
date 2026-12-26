# The landscape

What else exists, looked at in December 2026, and why Instinct is built the way it is. Star counts and features change; follow the links.

## Learning from a demonstration

| | What it does | How Instinct differs |
|---|---|---|
| [Microsoft Skill Recorder](https://github.com/microsoft/skill-recorder) (MIT) | Records your screen and rebuilds the intent as a skill file for an agent | The agent reads the file again on each run. Instinct runs code |
| [Copilot in Excel, "Record a skill"](https://www.hubsite365.com/en-ww/crm-pages/how-to-recording-a-skill-in-excel-with-copilot.htm) | The same idea inside Excel ([overview](https://idm.net.au/blog/0015917-copilot-now-records-saves-and-replays-your-workflows)) | Works on local CSV files, without an account |
| [OpenAI Record & Replay](https://developers.openai.com/codex/record-and-replay) | A demonstration in Codex becomes a skill file | As above |
| [OpenAI Skydive](https://venturebeat.com/orchestration/openai-unveils-skydive-a-persistent-audio-visual-agent-that-controls-your-entire-computer-by-voice-in-near-realtime) | Watches the screen live and controls the Mac by voice ([report](https://www.fastcompany.com/91658001/openai-skydive-ai-model-release), [hands-on](https://www.mindstudio.ai/blog/skydive-hands-on-first-impressions)) | Far more general. Instinct does much less, locally, the same way each time |
| [OpenAdapt](https://github.com/OpenAdaptAI/OpenAdapt) (MIT) | Compiles demonstrations into deterministic replay | **The closest in spirit.** It focuses on replaying interface workflows; Instinct on generalising rules from one or two examples and asking what is unclear |
| [workflow-use](https://github.com/browser-use/workflow-use) (AGPL) | Records browser workflows and replays them with variables | Browser only. Instinct does not automate web pages |
| [Ghost OS](https://github.com/ghostwright/ghost-os) (MIT) | Records Mac interactions; a model writes a reusable recipe | No model needed to generalise |

These use a language model's broad knowledge, which Instinct lacks. If the job needs judgement or writing, they are the better choice.

## Building automations yourself

Keyboard Maestro, Apple Shortcuts, Automator, Raycast and n8n are powerful once you know what to build ([Keyboard Maestro and Shortcuts](https://www.macsparky.com/blog/2022/01/the-difference-between-keyboard-maestro-and-shortcuts-for-mac/), [Keyboard Maestro and Raycast](https://toolradar.com/compare/keyboard-maestro-vs-raycast), [Keyboard Maestro and Automator](https://textexpander.com/blog/keyboard-maestro-vs-automator)). They have triggers and integrations that Instinct does not. The person has to turn the task into steps, variables and conditions first.

## Why people give up on automation

We found no study that directly measures why ordinary people abandon it. What we did find points the same way:

- **Rules are easy to misread.** People often predict wrongly what a simple trigger-action rule will do ([Brackenbury and colleagues, 2019](https://www.academia.edu/53339751/How_Users_Interpret_Bugs_in_Trigger_Action_Programming)). *So Instinct shows results on your own files, not only the rule.*
- **Upkeep eats the benefit.** Recorded scripts break when interfaces change ([CIO on the "RPA death spiral"](https://www.cio.com/article/3431683/how-to-avoid-the-rpa-death-spiral.html)). *So it identifies controls by meaning, notices when a skill slips, and takes corrections in place.*
- **Ambiguity stays hidden.** With learning from examples, people need help seeing which reading the system chose ([Mayer and colleagues, 2015](https://typeset.io/pdf/user-interaction-models-for-disambiguation-in-programming-by-26t94o6c0r.pdf)). *So it asks about the item where readings differ.*

## Research it builds on

- **Version spaces for programming by demonstration**, Lau, Wolfman, Domingos and Weld, 2003: keep every program that fits.
- **FlashFill**, Gulwani, 2011: represent huge sets of text programs compactly.
- [Interactive program synthesis](https://arxiv.org/html/1703.03539), Le and colleagues, 2017: ask questions that tell programs apart.
- **The Keystroke-Level Model**, Card, Moran and Newell, 1980: the time-saved estimate.

Recent work goes the other way, giving demonstrations to large models: [ShowUI-Aloha](https://arxiv.org/abs/2601.07181), [LearnAct](https://arxiv.org/abs/2504.13805), [IFRAgent](https://arxiv.org/abs/2508.08645), [K²-Agent](https://arxiv.org/abs/2603.00676), [Work2Skill](https://arxiv.org/abs/2610.12984), [CUA-Skill](https://arxiv.org/abs/2601.21123) and [Log2Plan](https://arxiv.org/abs/2509.22137).

## The look

A version space is usually drawn as a diagram for specialists. Here it is a material: thread, because a rule is something that has to pass through every example, and because you can see at once whether many strands are going the same way. Files are sheets seen from above; an example is a hole that every thread must go through. The colours are old textile dyes: madder, weld, indigo, verdigris and umber.
