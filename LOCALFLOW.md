# LocalFlow for iPhone: how it is made

[README.md](README.md) says how to install and use it. LocalFlow is built from [Hex](https://github.com/anomalyco/hex) (MIT, © 2026 Christopher Langton),
commit `1989fe32b0`; Hex's `LICENSE` and `THIRD_PARTY_NOTICES.md` still apply. Only `ios/` is used.
The other folders are Hex's desktop and Android apps, unchanged.

## What differs from Hex

- **Identity:** name, logo, bundle IDs, App Group and URL scheme. All follow from `ios/LocalFlow.xcconfig`.
  Folder, target and Swift module names still say `HEX`, to keep future Hex updates mergeable.
- **Cleanup in the keyboard:** stock Hex resolves spoken corrections only in its app. Here the
  keyboard also asks Apple Intelligence (`ios/HEXShared/AppleIntelligenceCleaner.swift`), for at
  most 2 seconds.
- **Deletion only:** the model may only point at words to drop.
  `ios/HEXShared/Formatting/SpokenCorrections.swift` checks each drop and cuts the speaker's own
  text. An answer that adds, swaps or reorders a word is thrown away, and the text goes in as the
  fixed rules left it.
- **Names:** in English, `ios/HEXShared/Spelling/Names.swift` also fixes common tech names, split or
  heard as other words ("clawed code" becomes "Claude Code"), with Custom vocabulary on or off.
- **Casual** in English writes no capitals but acronyms' and little punctuation
  (`ios/HEXShared/Formatting/WritingStyle.swift`). Both files are copies from LocalFlow for Mac.
- **Removed:** "Send feedback" (it posted to a server), the App Store review prompt, and links to
  Hex's privacy and support pages.
- **Removed targets:** Hex's internal research app and its test targets.
- **Removed from GitHub's side:** Hex's workflows, code owners, issue forms and security policy.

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

`AutocorrectEngineTests.testYourOwnApostropheFixesLeanItsTowardIts` fails in unmodified Hex too. Two
`DictationControllerTests` (`testCustomVocabularyAppliesOnlyWhenCaptured` and
`testCleanupRunsBeforeFormattingOnlyWhenCapturedAndSkipsVerbatim`) fail on a simulator whose app has
downloaded its 30 MB cleanup model, which it does once setup is finished. Delete
`Library/Application Support/models/cleanup-v3` in the app's data folder, or use a fresh simulator.

To run recordings through the real speech model and cleanup, and check the text that comes out:

```sh
scripts/make-speech-clips.sh /tmp/clips
TEST_RUNNER_LOCALFLOW_CLIPS=/tmp/clips xcodebuild test -project LocalFlow.xcodeproj -scheme HEXMobile -destination "platform=iOS Simulator,name=iPhone 18 Pro" -only-testing:HEXMobileTests/SpeechClipTests
```

The simulator's keyboard has neither a microphone nor a speech model. Two files in the App Group
folder stand in for them: `capture-debug.js` for the recording and `capture-debug.txt` for the
words heard (`ios/docs/dictation.md`). The cleanup and the insertion after them are the real ones.

For the phone, put the Apple team ID in `ios/LocalFlow.local.xcconfig` (git ignores it):

```
DEVELOPMENT_TEAM = XXXXXXXXXX
```

With a free Apple account the app stops opening after 7 days and must be installed again.

### An .ipa for SideStore or iloader

```sh
scripts/make-ipa.sh --log      # ../dist/LocalFlow.ipa; leave out --log for a copy without the log
```

These tools sign the app again, and SideStore can refresh it every week. The script itself never
contacts Apple. What such a tool must keep:

- **Both extensions.** Without `HEXKeyboard` there is no keyboard. Choose to keep app extensions.
- **The App Group entitlement**, on the app and the keyboard. It is the only entitlement LocalFlow
  needs; the widget needs none.
- **A real install,** not one inside LiveContainer: iOS only offers the keyboards of installed apps.

It uses three App IDs: `local.localflow.ios`, `.keyboard` and `.widgets`. SideStore and iloader add
the team ID after `local.localflow.ios` and after the App Group's name, so their copy counts as a
different app from one installed with Xcode, with three App IDs of its own. The app and the keyboard
find the group they were really given in their provisioning profile (`SignedAppGroup.swift`).

## Publishing

The GitHub repository is the remote `github`, branch `main`. Its history starts from a
snapshot of the Hex commit above: this folder is a shallow clone of Hex, and GitHub refuses pushes
from one. So commit here as usual, then publish the result as one commit on top of `main`:

```sh
git fetch github
git push github "$(git commit-tree 'dev^{tree}' -p github/main -m "$(git log -1 --format=%B dev)")":refs/heads/main
```

`origin` is Hex itself. It is for fetching updates only; pushing to it is turned off in this clone.

`ios/scripts/release.sh` makes the `.ipa` for other people, from the last commit.

## Known problems

- **No keyboard after switching apps.** Going straight from one app with a third-party keyboard up
  to another, iOS 27.3 can show none in the second, though its field is active. A bare test
  keyboard does it too, so it is iOS's bug. Tap another field and come back, or pass through an app
  with no keyboard up. LocalFlow's own practice screen closes its keyboard on leaving to avoid it.
  Seen in the simulator; not checked on a phone.
- **After an update,** an app that was open keeps asking for the old keyboard and shows Apple's.
  Pick LocalFlow with the globe key again, or reopen that app.
- **First dictation after a while.** Loading Apple Intelligence can use up the cleanup's 2 seconds;
  the text then goes in as spoken, fillers removed. Seen once in the simulator on a busy Mac.

## Diagnostics

Debug builds, and an .ipa made with `--log`, write `keyboard-capture-probe.log` in the App Group:
microphone start times, speech engine, memory, and what the cleanup step did. It holds counts and
timings, never dictated words.
