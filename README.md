# LocalFlow for iPhone

A private iPhone keyboard that dictates into any app. Tap its sound wave key, speak, and cleaned-up text goes in at the cursor. Speech recognition and cleanup run on the phone, so nothing you say leaves it.

There is also [LocalFlow for Mac](https://github.com/SamuelMcClanahan/LocalFlow).

LocalFlow for iPhone is a modified copy of [Hex](https://github.com/anomalyco/hex), an open-source dictation app, and most of the work in it is theirs. It isn't made or supported by Hex's authors. [What differs](LOCALFLOW.md#what-differs-from-hex).

## Before you start

You need an iPhone with iOS 18 or later, a cable, a computer, and an Apple account. The free kind works, but LocalFlow isn't in the App Store, and Apple limits apps installed this way:

- **It stops opening after 7 days.** Install it again the same way, over the top, and your settings stay. A paid developer account makes that a year.
- **You can have 3 such apps at a time,** and register 10 app identifiers in 7 days. LocalFlow uses 3 of those 10.

Your iPhone's Apple Intelligence, if it has it, also takes out spoken corrections ("Tuesday, no, Wednesday"). Other iPhones remove filler words only.

## Install

1. On your computer, install [iloader](https://github.com/nab138/iloader#readme), a free, open-source tool. On Windows it also needs iTunes.
2. Download [LocalFlow.ipa](https://github.com/SamuelMcClanahan/LocalFlow-iOS/releases/latest/download/LocalFlow.ipa).
3. Connect your iPhone with the cable, unlock it, and tap **Trust** if it asks.
4. Open iloader, sign in with your Apple account, and choose your iPhone. The account is used to sign the app for your phone. Some people make a separate Apple account for this.
5. Click **Import IPA** and choose `LocalFlow.ipa`. If it asks about app extensions, keep them all: the keyboard is one.
6. On the iPhone, open **Settings → General → VPN & Device Management**, tap your Apple account, and tap **Trust**.
7. If iOS asks for Developer Mode, turn it on in **Settings → Privacy & Security → Developer Mode**. The phone restarts.

Already use SideStore? Open the `.ipa` there instead, and it can renew LocalFlow for you. Install it as a normal app, not inside LiveContainer, or its keyboard won't show up.

## Set up

1. Open LocalFlow and follow its steps. It downloads its speech model, about 460 MB, so use Wi-Fi.
2. Turn on the keyboard under **Settings → Apps → LocalFlow → Keyboards**, along with **Allow Full Access**. iOS gives a keyboard the microphone only with Full Access. iOS warns that such a keyboard could send what you type; LocalFlow's keyboard never uses the network.
3. In any app, tap a text field, hold the globe key, and choose LocalFlow.
4. Tap the sound wave key, speak, and tap it again.

## Style and names

- **Style:** slide up from the sound wave key and choose. **Casual** writes without capitals and with little punctuation. **Polished** writes full sentences. **Notes** makes lists, and **Verbatim** keeps your exact words.
- **Names:** common tech names such as Claude, Codex and DeepSeek are already in. Add your own in the app under **Settings → Dictation → Custom vocabulary**.

## If something goes wrong

- **"LocalFlow is no longer available", or it won't open:** the 7 days are over. Install it again.
- **No LocalFlow in the keyboard list:** the extensions were removed during the install. Install it again and keep them.
- **The old keyboard, or no keyboard, after an update or a switch between apps:** close and reopen that app.

## More

[LOCALFLOW.md](LOCALFLOW.md) covers network use, what differs from Hex, building it yourself and known problems. Only `ios/` is used; the other folders are Hex's desktop and Android apps, unchanged.

[MIT license](LICENSE), © 2026 Christopher Langton for Hex. The word lists and models have their own licenses, listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
