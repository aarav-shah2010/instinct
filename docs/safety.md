# Safety

## What it can touch

A skill carries its own permissions: the folder or the apps it was taught in. They are checked when a plan is made and again before every action. Links that lead outside the folder are refused. Imported skills arrive with no permissions and unapproved, whatever the file says.

| | Always refused | Needs your yes each time |
|---|---|---|
| Files | Overwriting, deleting, hidden files, leaving the folder | Results below 60% confidence |
| Tables | Writing if the file changed after the preview | Uncertain row removals |
| Apps | Password fields; password managers, Keychain Access, System Settings | Buttons that send, buy, pay, post, delete, sign or accept |

If a harmless button has become "Send" since the lesson, the run stops rather than pressing it.

## What it sees

Nothing in the background. Watching starts when you press a button and ends at **Finish** or **Discard**.

- *Folder lessons* compare the folder before and after.
- *Table lessons* read that one file.
- *Window lessons* read window titles and positions. Afterwards a window skill looks only at its own apps.
- *App lessons* record which control was clicked, shortcuts, and the final text of a field once you leave it. Single keystrokes are never recorded, and password fields are skipped.
- *Voice* works only while the microphone button is on, and only if macOS can recognise speech on the device. Otherwise it refuses.

There is no telemetry. Instinct uses the network only if you connect a model provider in Settings, over HTTPS or to your own Mac.

**In the app, the lesson is drawn by a web page built into it.** That page can only send messages. It cannot open a file, reach the network or move anything. The Swift engine learns again from the same lessons and compares its names with the ones you saw; a file whose two names differ is left alone.

**The browser version** reads the files you give it inside the page. A content policy blocks every other address, and it has no server to send to. It hands back copies; it cannot change your originals.

## If something goes wrong

- **Undo** restores files, tables and windows. It will not touch a file you changed since. Steps in other apps cannot be undone, and the preview says what they will do.
- **Stop** (Control–Option–Escape) is checked before every action.
- **A crash** halfway leaves a journal: each action is written to disk before it happens, so it can be reviewed and undone.

## Known limits

- Whoever can read your user account can read your skills, including examples, unless FileVault or file permissions stop them.
- Dangerous buttons are recognised by their words, in English and a few other languages. An unlabelled or unusual button can slip through. Look at the steps before approving.
- A document's own text can influence a file name. It cannot add folders, because separators inside values are replaced.
