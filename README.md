# Refine

**Select text and press Option–Command–R to review an edit on your Mac.** Refine is a menu bar app for English grammar, spelling and rewriting. Choose Grammar, Professional, Concise or Casual. Compare the original and suggested text before replacing a selection or copying the result.

**Apple silicon · macOS 14 or newer · Offline after setup**

## Get Refine

**Upgrading from 1.0?** Quit Refine from the pencil menu. Download Update-Refine-1.1.zip from the 1.1 release, extract the entire folder and double-click Update Refine.command. It verifies and reuses the installed models, tests the new app and keeps the previous copy alongside it with a .backup-1.0 suffix. If macOS requires it, re-enable Accessibility for the updated app.


[Releases](https://github.com/Gaurvendra/Refine/releases) · [Mac build status](https://github.com/Gaurvendra/Refine/actions) · [Download source](https://github.com/Gaurvendra/Refine/archive/refs/heads/main.zip)

### Install from source and create a shareable DMG

1. Download the source ZIP, extract it to a writable folder and double-click **Install-Refine.command**. Keep the folder together. If macOS asks for Apple Command Line Tools, finish installing them and run the command again. A one-time internet connection and about 32 GB free are recommended.
2. Setup builds the Swift editor and llama.cpp worker, downloads the three model files and verifies each SHA-256 checksum. It creates **Refine-1.1-Offline.dmg** in Downloads, mounts it, tests a copy, then installs Refine in your home Applications folder and launches it. Existing apps and disk images are preserved.
3. On first launch, choose **Enable shortcut** and grant Refine Accessibility permission in System Settings to edit selections in other apps. Choose **Use editor only** to work without that permission. The pencil menu reopens Settings.

### Offline installer

Once a release is available, extract **Download-Refine.zip** from Releases and open **Download-Refine.command**. The helper verifies and joins the release parts into one DMG. GitHub source archives exclude model weights.

Share only the **finished DMG** over an external drive that supports files larger than 4 GB. Recipients open the image, drag Refine to Applications and launch it. They need no developer tools, model downloads or account. Local builds are ad hoc signed and not Apple-notarized. Security policy may prevent launch on another Mac. Test the image on a second Mac before distributing it.

## Models

| Qwen3 model | Q8_0 weights | Suggested use |
| --- | ---: | --- |
| 0.6B | 639 MB | Quick edits |
| 1.7B | 1.83 GB | Everyday writing, default |
| 4B | 4.28 GB | More complex revisions |

Refine 1.1 preloads the selected model, reuses its editing instructions and removes each draft and answer from the context before the next request. The model unloads after five idle minutes, when you change model or processor, or on quit. Advanced settings include CPU-only inference, spelling conventions, shortcut choices and optional immediate replacement for simple grammar edits. Review is the default. Models can change meaning, so check important text, code, names and numbers.

## Optional Murmur handoff

[Murmur](https://github.com/Gaurvendra/Murmur) works independently. Refine does not require microphone access.

1. Enable **Advanced → Enable Murmur handoff** and clear the Refine draft.
2. Choose **Dictate with Murmur**, keep the draft focused, hold Fn, speak and release.
3. Refine edits the next text entered in the draft after a short pause. Review and copy it. This is a one-time handoff, including manually pasted text.

You can also dictate into another app, select the inserted words and press Option–Command–R. If the app does not expose an editable selection, paste the text into Refine instead.

## Privacy and limits

The editor sends text to a local process over a pipe. It saves preferences and holds the current draft and last result in memory. Explicit copies go to the system clipboard. Choose Clear Text or quit to clear the session. Refine handles plain text, so formatting may change. Use short passages under 12,000 UTF-8 bytes and roughly 1,850 input tokens including the instructions.

## Build and test

- Run `./tests/check.sh` for prompt, installer and manifest checks. On macOS it also type-checks the Swift app.
- Run `./tests/release.sh` to test assembly and corrupt-part handling with synthetic data.
- Run `./build.sh --check` to build and run local model and window smoke tests.
- Run `./build.sh --package` or **Make-Offline-DMG.command** to create the DMG in outputs without installing.
- Quit Refine and run **Test-Refine.command** to repeat checks on an installed copy. Review the example model replies in Refine-test.log. One sentence is not an accuracy benchmark.

See [third-party notices](NOTICE.md) and [model checksums](models.sha256).
