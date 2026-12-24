# Mini Remote: Privacy Policy

_Last updated: 24 December 2026_

Mini Remote (Android and iPhone app `com.krishna.miniremote`) is a TV remote control app by Krishna, the developer. It has no accounts, ads, analytics or tracking, and the developer receives none of your data unless you choose to send it (for example, by emailing for help).

The Android app comes in two versions: one from Google Play and one downloaded from GitHub. They are the same apart from updates and purchases, as noted below: the Google Play version is free with optional one-time unlocks, and the GitHub version has none.

## What the app stores, on your phone only
- The TVs you add: name, brand, local network (IP) address. Each TV's pairing token and security-certificate fingerprint are encrypted with a key held in the phone's secure hardware (Android Keystore).
- An Android / Google TV pairing identity (a private key that stays inside the Android Keystore).
- Your quick access items, TV channels, added apps and settings.
- Your name and email, only if an older version saved them or a backup you restore has them. They are never sent anywhere.
- Cached files: app logos (when enabled) and, in the GitHub version, a downloaded app update.
- **Google Play version only:** which unlock you've bought, so it works without internet. **Erase all data** keeps it, since you paid for it; uninstalling removes it, and Google Play restores it when you reinstall.
- A troubleshooting log, only if you record one in Settings. It holds your TVs' names and local addresses, the keys you pressed and errors. It never holds what you typed or your pairing keys, and it leaves the phone only if you share it.

Nothing is backed up to the cloud or copied to a new phone. Use **Settings › Privacy & data › Erase all data** to delete it all, or uninstall the app.

## Network connections
- **Your TVs**, on your home Wi-Fi only. The app refuses public internet addresses for TV control and scans only your phone's local Wi-Fi subnet when you search for TVs.
- **GitHub** (github.com), to check for and download app updates, when Automatic updates is on. **GitHub version only:** the Google Play version updates through Google Play and never contacts GitHub.
- **Simple Icons** (cdn.simpleicons.org) and the **apps' own websites** (their home-screen icon, e.g. disneyplus.com/apple-touch-icon.png, or the one their home page names), to download app logos, when App logos is on. Only the app's name or website address is requested.
- **Google Play purchases** (**Google Play version only**): the app asks the Play Store app on your phone for the prices in your currency and which unlocks your Google account owns. Google handles the payment under its own privacy policy. The app never sees your name, email or card details, and the developer gets only the order records Google Play gives every seller.

## Voice search
The microphone is used only while you tap the mic in the Search panel, and it stops when you finish speaking or tap it again. Android's speech recognizer turns speech into text, on the phone where possible (otherwise through your phone's speech service, for example Google's). Mini Remote receives only the text and types it on your TV.

On Android / Google TV, the Assistant screen works like the mic on the TV's own remote: while it listens, your voice is sent over the encrypted connection to your TV, and the TV's own assistant (Gemini or Google Assistant) handles it under Google's privacy policy. No audio is saved by Mini Remote.

## The iPhone version
The iPhone app works the same way, with these differences:
- Pairing keys are kept in the iPhone's Keychain, on that device only. They are never synced or backed up.
- Quick access items and settings are part of the iPhone's own backup (iCloud or computer), if you have that turned on. TVs and pairing keys are not.
- App logos come only from the apps' own websites. It doesn't contact Simple Icons or GitHub, and updates come through Apple.
- Voice search uses Apple's speech recognition, on the iPhone where possible (otherwise through Apple's servers, under Apple's privacy policy).
- Purchases are optional and go through Apple, with your Apple Account. The app sees only what you've unlocked, never your name or how you paid.
- It asks for local network, microphone and speech recognition access, each only for the uses above.

## Older TVs
Pairing with Samsung, LG and Android / Google TVs is encrypted, and the app refuses a TV whose certificate changes. Roku TVs and LG TVs from before about 2018 only accept unencrypted commands, so someone already on your Wi-Fi could see key presses and text sent to those TVs. Avoid typing passwords on them from any remote app.

## Permissions
- **Internet, network state, Wi-Fi state:** find and control TVs on your network; download app logos.
- **Microphone:** voice search, only while listening.
- **Bluetooth:** only if you pair a TV over Bluetooth; the phone then acts as a Bluetooth remote / keyboard for that TV.
- **Vibrate:** haptic feedback.
- **Post notifications:** show volume and play keys in a notification while a TV is connected and, in the GitHub version, tell you when an update is ready.
- **Google Play billing (Google Play version only):** buy and restore the optional unlocks.
- **Request install packages (GitHub version only):** hand a downloaded update to Android's installer. You always confirm.

## Children
The app isn't directed at children and collects no personal information from anyone.

## Keeping and deleting data
Your data stays on the phone until you delete it, with **Erase all data** in the app or by uninstalling. The developer holds no copy, so there is nothing to request or delete elsewhere. If you email the developer, that email is used only to answer you.

## Contact
Questions about privacy: iamyourdev123@gmail.com, or open an issue at https://github.com/krishnaar21/mini-remote/issues.

## Changes
Changes to this policy will appear in this file with a new date.
