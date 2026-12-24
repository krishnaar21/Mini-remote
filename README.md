# Mini Remote (Android)

Universal TV remote with a soft-touch charcoal design. Kotlin + Jetpack Compose.

- Control over local Wi-Fi: **Roku** (ECP), **Samsung** Tizen, **LG** webOS, **Android TV / Google TV** (remote protocol v2, pair with the code on screen). Fire TV runs Fire OS and doesn't support this protocol.
- **Material design**, dark, with your accent colour.
- **Remote page (Apple TV Remote style):** mute · TV picker (with what's on screen) · power on top; one big touch surface or the dial (Settings); Back, Home, Play and Search below. One finger navigates; two fingers slide for volume (up/down) and channels (sideways). The Vol · Ch pill (bottom left) opens a volume / channel / number tray, and the phone's volume buttons work too. OK: tap = OK, double tap = mute, hold = voice.
- **Two pages:** Remote and Apps (dots bottom right; tap or swipe). Settings open from the gear in the TV sheet.
- **Search** by typing or by voice (the phone's speech recognition).
- **Channels tab:** a quick access row you pin to, apps the TV reports (Roku, Samsung, LG), popular apps (Netflix, YouTube, Prime Video, JioHotstar…), and your own TV channels by number.
- Round clickpad: tap, hold to repeat, drag to scrub (landing zone picks the axis), hold OK for voice.
- Haptics, synthesized click sounds, accent colours, retro fader, keyboard sheet.
- Local-network only: private IPv4 addresses are enforced in code.
- Samsung and LG secure connections are pinned to the TV's certificate on first pairing. If it changes, the app refuses to connect until you remove and re-add the TV.

## Install
Every push to `main` builds an APK and publishes it here:
`https://github.com/krishnaar21/mini-remote/releases/tag/latest-build` (download `MiniRemote.apk`).

## iOS (native Swift / SwiftUI)
The `ios/` folder has the same app for iPhone, written natively in SwiftUI with Apple frameworks only (no third-party code). It supports Roku, Samsung, LG and Android / Google TV, like the Android app.
- **Build:** `brew install xcodegen && cd ios && xcodegen generate`, then open `MiniRemote.xcodeproj` in Xcode. CI (`Build iOS`) compiles it on GitHub's macOS runners and uploads an **unsigned** `MiniRemote-unsigned.ipa`.
- **Install:** an iPhone only runs signed apps. Either open the project in Xcode on a Mac and run it on your phone (a free Apple ID works for 7-day installs), sign the unsigned IPA with a tool such as Sideloadly or AltStore, or use a paid Apple Developer account for TestFlight.
- **Free, with one-time unlocks** (`Support.swift`): the dial, quick access in More and the Dark theme in red are free. $1 adds Trackpad and quick access on the Home page; $2 adds Touch, every theme and accent colour; $5 adds Backup & restore. Each includes the ones before it. They need three **non-consumable** in-app purchases in App Store Connect: `com.krishna.miniremote.unlock1`, `.unlock2` and `.unlock5`, with the United States as the base country. Apple works out the other countries' prices and the app shows them in the buyer's currency. Builds from Xcode with no App Store products use a pretend, free payment. `xcodebuild test` checks them against Apple's local test store (`ios/MiniRemote.storekit`).
- **Hidden until a later update** (`Later` in `ios/MiniRemote/Models.swift`): landscape on iPhone with its Landscape layout setting, TV controls, and Touch & sound. Set one to `true` to show it; landscape also needs its orientations back in `ios/project.yml`.
- **iOS differences:** no in-app updater (iOS doesn't allow it); the phone's volume buttons can't be taken over (Apple doesn't allow it); voice search uses the keyboard's dictation mic; app logos aren't downloaded (TV-provided icons still show).

## Privacy
See [PRIVACY.md](PRIVACY.md). No accounts, ads or tracking. Data stays on the phone, and pairing keys are encrypted with the Android Keystore.

## Legal
- Roku, Samsung, LG, webOS, Android TV, Google TV and all app names and logos are trademarks of their respective owners. Mini Remote is independent and not affiliated with or endorsed by any of them.
- Third-party software: AndroidX / Jetpack Compose, Kotlin, kotlinx.coroutines, OkHttp / Okio and AndroidSVG are under the Apache License 2.0; Simple Icons is CC0 1.0. The full licence texts ship in the app under **Settings › About › Open-source licences**.
- No fonts or images from third parties are bundled; logos are downloaded on demand (and can be turned off).
- **Google Play note:** the in-app updater uses `REQUEST_INSTALL_PACKAGES`, which Google Play only allows for apps whose main purpose is installing apps. Remove the updater (and that permission) before publishing on Play; it's meant for sideloaded builds from GitHub.
- This repository has no licence file yet, so all rights are reserved by default. Add one (for example MIT or Apache-2.0) if you want others to reuse the code.
