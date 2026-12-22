# LocalFlow for iPhone

A private iPhone keyboard that dictates into any app. Speech recognition and cleanup run on the
phone. It is built from [Hex](https://github.com/anomalyco/hex) (MIT, © 2026 Christopher Langton),
commit `1989fe32b0`; Hex's `LICENSE` and `THIRD_PARTY_NOTICES.md` still apply. Only `ios/` is used.
The other folders are Hex's desktop and Android apps, unchanged.

## What differs from Hex

- **Identity:** name, bundle IDs, App Group and URL scheme. All follow from `ios/LocalFlow.xcconfig`.
  Folder, target and Swift module names still say `HEX`, to keep future Hex updates mergeable.
- **Cleanup in the keyboard:** stock Hex resolves spoken corrections only in its app. Here the
  keyboard also asks Apple Intelligence (`ios/HEXShared/AppleIntelligenceCleaner.swift`), for at
  most 2 seconds.
- **Deletion only:** the model may only point at words to drop.
  `ios/HEXShared/Formatting/SpokenCorrections.swift` checks each drop and cuts the speaker's own
  text. An answer that adds, swaps or reorders a word is thrown away, and the text goes in as the
  fixed rules left it.
- **Removed:** "Send feedback" (it posted to a server), the App Store review prompt, and links to
  Hex's privacy and support pages.
- **Removed targets:** Hex's internal research app and its test targets.

## Network use

Only the app uses the network, and only to download models. The keyboard makes no requests.
Dictated audio and text are never sent.

| Model | Size | From | When |
| --- | --- | --- | --- |
| Parakeet v2 (speech) | 464 MB | Hugging Face | On Wi-Fi, or when asked for in Settings |
| Cleanup model (app only) | 30 MB | Hex's GitHub releases | With the cleanup setting |
| Typing model (autocorrect) | 70 MB | Hex's GitHub releases | On Wi-Fi; "Smart context autocorrect" is on by default |
| 14-language speech model | 418 MB | Hex's GitHub releases | Only if turned on in Labs |
| Apple speech and Apple Intelligence | set by iOS | Apple, through iOS | Managed by iOS |

## Build

Needs Xcode 27 and XcodeGen.

```sh
cd ios
xcodegen generate
xcodebuild test -project LocalFlow.xcodeproj -scheme HEXMobile -destination "platform=iOS Simulator,name=iPhone 18 Pro"
```

For the phone, put the Apple team ID in `ios/LocalFlow.local.xcconfig` (git ignores it):

```
DEVELOPMENT_TEAM = XXXXXXXXXX
```

With a free Apple account the app stops opening after 7 days and must be installed again.

## Publishing

The private GitHub repository is the remote `github`, branch `main`. Its history starts from a
snapshot of the Hex commit above: this folder is a shallow clone of Hex, and GitHub refuses pushes
from one. So commit here as usual, then publish the result as one commit on top of `main`:

```sh
git fetch github
git push github "$(git commit-tree 'dev^{tree}' -p github/main -m "$(git log -1 --format=%B dev)")":refs/heads/main
```

`origin` is Hex itself. It is for fetching updates only; pushing to it is turned off in this clone.
GitHub Actions is off in the private repository, because the workflows are Hex's release jobs.

## Diagnostics

Debug builds write `keyboard-capture-probe.log` in the App Group: microphone start times, speech
engine, memory, and what the cleanup step did. It holds counts and timings, never dictated words.
