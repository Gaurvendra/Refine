# Refine 2.0

An offline English editor for Apple silicon Macs running macOS 14 or later. **Personal, non-commercial use only** under the [GECToR checkpoint terms](https://huggingface.co/Zaid-Hossain/gector-roberta-onnx). See [third-party notices](NOTICE.md).

[Download Refine 2.0.1 for Mac](https://github.com/Gaurvendra/Refine/releases/download/v2.0.1/Refine-2.0.1-Offline.dmg) · [Release and SHA-256](https://github.com/Gaurvendra/Refine/releases/tag/v2.0.1)

Quit any running copy. Back up version 1 if you want to keep its other Qwen sizes. Drag Refine from the disk image to Applications and launch it. Both models are inside the app. The preview is ad-hoc signed and has no Apple notarization. If macOS blocks launch, verify the source and checksum before using Privacy & Security → Open Anyway.

## Daily use

Paste a draft and press ⌘Return. To edit selected text in other apps, enable Accessibility and press ⌥⌘R. Review the result and use Copy or Replace. Some editors only support paste. Re-enable Accessibility if macOS loses the permission after updating.

* **Grammar** starts with GECToR RoBERTa base 5k INT8. It predicts word edits in parallel, then runs a second pass only if needed. It can miss corrections. It skips lines containing digits, links, email addresses or common code markers. Split very long sentences. The input limit is 12,000 UTF-8 bytes.
* **Advanced rewrite** runs Qwen3 1.7B Q8_0 locally on the first rewrite. Pick Professional, Concise or Casual. Advanced settings include rewrite spelling and CPU fallback. This mode can change meaning, numbers and code. Always review it.
* **Murmur** is optional. Enable Murmur handoff in Advanced, start [Murmur](https://github.com/Gaurvendra/Murmur), choose Dictate with Murmur and use Fn. Refine processes the next draft entered in its editor. Refine needs no microphone access and makes no network requests during editing.

## Building and testing

Use an Apple silicon Mac with Xcode command line tools and Python 3. Run ./tests/check.sh then ./build.sh --package. The build downloads pinned dependencies, checks model hashes, compiles Swift and C++, tests the signed app and verifies the mounted disk image. The result is in outputs. Use Test-Refine.command after quitting the installed app for a local grammar benchmark and window check. The rewrite smoke test in packaging uses CPU inference.
