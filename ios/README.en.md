# Ablago for iPhone and iPad

[Deutsch](README.md) · **English**

The app for your own [Ablago](https://github.com/motom001/dms): scan letters, share from other apps, find or show something on the go and tick off tasks. For everything else, such as folder types and settings, there is Ablago in the browser.

> **Status:** first version to try out. It comes through TestFlight, then in the App Store ([#81](https://github.com/motom001/dms-clients/issues/81)).

![Start with new post, search for a serial number and the folder found (made-up sample data)](bilder/app-en.jpg)

## Requirements

- **iPhone or iPad with iOS 17 or later.**
- **Ablago 0.355.0 or later**, reachable from the device: with `https://` from anywhere, or with `http://` only in your home network (for example `192.168.…`, `….fritz.box`, `….home.arpa`) and through a VPN. The app never connects unencrypted over the internet.

## Connect

1. Open Ablago in the browser on your computer: **My account → My devices → Connect a new device → iPhone and iPad**, then continue until the QR code appears.
2. Tap **Scan QR code** in the app and point the iPhone at it.
3. In the browser, Ablago asks whether this is your iPhone. If both show the same number, choose **Yes, connect**. An older Ablago does not know this yet: then the app shows a short code, which you enter in the browser.
4. Finally the app asks whether it should lock itself, and for the camera.

Without the QR code, choose **Type the address**. It is the address your browser shows at the top. If your Ablago does not know the iPhone yet, choose **Connect with an API key** there and create one with the level "read and write" under **My account → API keys**.

With **Look around with sample data** you see the app without any Ablago.

## Photographing letters

Put the page down and hold the iPhone above it. The app finds the sheet and takes the picture by itself as soon as the whole page is in the picture, straight, close enough and in enough light; the button works too. If it is too dark, it offers to turn on the light.

- **Sharpness:** every page gets several pictures, the sharpest stays. If the text is still hard to read, the app offers **Try again** at once.
- **Light:** it evens out shadows in the background while you go on photographing. If that does not make the page easier to read, the original picture stays.
- **Checking:** after **Done** you see all pages. Tap one to rotate or delete it, or to take it without cropping and with the original light. **Put in New post** sends the letter.
- **Photo:** switched to **Photo** at the bottom, the whole picture is kept without cropping, for example for a type plate. Then only the button takes the picture.

![Question about a blurred page, all pages of the letter, one page with even light (made-up sample data)](bilder/scan-en.jpg)

The iPhone does all of this itself. If you are interrupted, the letter waits on the start page for you to continue. With the first letter, the camera reminds you once to smooth the folds.

## PDFs with a password

When you share a protected PDF with Ablago or choose one in the app, it asks for the password. It is checked on the iPhone and then goes to your Ablago only, so that it can read the document. With **Remember for other documents** Ablago keeps it encrypted in your account; for the next PDF you leave the field empty. The PDF itself stays unchanged, and the password does not stay on the iPhone.

## Without a connection

Every letter first lies safely on the iPhone, also a file from the share menu when Ablago cannot be reached right now.

- **While photographing:** The camera says at once that the letter stays safe on the iPhone and goes out later.
- **App open:** it tries again by itself as soon as there is a network and Ablago answers.
- **App left or iPhone locked:** iOS carries on with what is already being sent. What still waits for a connection goes out the next time you open the app.
- **App closed in the app switcher:** then iOS stops sending, and it continues the next time you open the app.

## Favourites offline

With **Favourites available offline** (during setup, under **Favourites** or in the settings) your favourites and their documents are kept on the iPhone. Without a connection you can look at them, search them and show documents; changing and sharing need a connection.

- Offline they only open with Face ID, Touch ID or the device passcode. Without a device passcode the feature is not available.
- **On this iPhone → Available offline** shows what is on the iPhone, how big it is and from when. You also delete it there.
- If you disconnect the iPhone in Ablago, the app deletes the folders as soon as it has a connection again. Until then the device passcode protects them.

## Several libraries

Office and private, or your library and the one of your parents: tap your picture and then **Connect another library**. You always work in exactly one, and its name stands under the title. You switch in the same place.

- Something new in another library shows as a number at your picture, as of the last time you opened the app. After switching it is marked.
- The iPhone reminds you of deadlines in all libraries. **On this iPhone → Notifications → Also from the other library** switches that off.
- When you share from other apps, you choose the library.
- Each library has its own access, waiting letters and offline folders. **Disconnect** only removes the one you are in.

## Assigning new post

Tap a letter in **New post**, on Start or in **To do**. On top are its first page and **What Ablago recognised**: sender, date, amount and numbers.

- **Assign** shows Ablago's suggestion with its reason first, then your favourites. Search above for any other folder. **Put in “…”** moves the documents into the folder, like **Assign** in the browser.
- **Just done, no folder** for letters that belong nowhere. You can still find them with the search.
- After photographing, **Assign** leads straight to the letter. You create new folders in the browser. Assigning needs a connection.

## Tasks and deadlines

- **Done:** the task goes away at once, and for a few seconds you can tap **Undo** at the bottom. Only then does Ablago hear of it, or at once when you leave the app. With VoiceOver there is more time.
- **Reminders:** when the app sees a deadline for the first time, it asks on the start page whether it should remind you before. Only after **Yes, remind me** does iOS ask about notifications; **No thanks** never asks again. You switch it on and off in the user menu (your picture in the top right corner) under **On this iPhone → Notifications**. There is also a number on the app icon there; it shows the state of the last time you opened the app.
- The reminder comes three days before the deadline at 9 am, or on the day itself when that has passed. The iPhone plans the reminders itself, without push through Apple. Deadlines ticked off or moved go away the next time the app loads.
- Tapping a reminder opens the folder with the task, also from another library.

## What the app may do in Ablago

The access has the level **"read and write"**: the app sees and changes what you yourself may see and change. Less is not enough: "read only" allows no scanning and no ticking off, "deliver post" no search. Nothing is deleted; only post that was created a moment ago can be discarded.

**Disconnect:** in Ablago under **My account → My devices**, effective at once, even when the iPhone is gone. In the app, **Disconnect this iPhone** removes the address, the key, waiting post and offline folders from the device.

## Privacy

- The app talks to your Ablago only. No telemetry, no advertising, no services of others.
- The key is in the keychain of this device and does not travel in backups or to other devices. Only while a letter is being sent, the service of iOS that does this in the background knows it too.
- Documents are loaded only when you open them. Only post that has not been sent yet stays on the device and, if you want, your favourites. iOS encrypts both; the favourites cannot be read while the iPhone is locked and are left out of backups.
- Reminders of deadlines only say "A deadline is coming up", without the letter or the amount, because they also show on the locked iPhone. The app shows them with titles only if you choose so under **On this iPhone → What Ablago shows outside the app**.
- When you switch to another app, the content is covered. It only opens with Face ID, Touch ID or passcode; you can turn that off in the settings of the app.

## Development

The app needs nothing but Xcode 27 or later, and no third-party packages.

| Folder | Content |
| --- | --- |
| `Core/` | Swift package `AblagoCore`: address, API, delivery, sample data. No user interface, tests run on Linux too |
| `App/` | the app (SwiftUI) |
| `Share/` | extension for the share menu |
| `Shared/` | what app and extension have in common: colours, keychain, folder for waiting post, texts |
| `UITests/` | walks through the app with the sample data and takes screenshots |
| `Config/` | version, permissions and settings for Xcode |

```sh
cd ios/Core && swift test          # logic
cd ios && scripts/check-texts.py   # every text in German and English?
open ios/Ablago.xcodeproj          # run the app in the simulator
```

All texts are in `Shared/Localizable.xcstrings`. The workflow "iOS" checks the logic against a real Ablago, builds the app and keeps the screenshots as an artifact.

### New version and TestFlight

Raise the version in `VERSION` and `Config/Base.xcconfig`, write a section in `CHANGELOG.md`, merge. This creates the release `ios-v…`, and the workflow "iOS: TestFlight" builds, signs and uploads. By hand: **Actions → iOS: TestFlight → Run workflow**.

Once, this needs in Apple's developer account:

- the app group `group.app.ablago.clients.ios`,
- the app IDs `app.ablago.clients.ios` and `app.ablago.clients.ios.share`, both with the capability **App Groups** and this group,
- the app in App Store Connect with the first of the two app IDs.

It also needs the GitHub environment `testflight`, for the branch `main` only, with these secrets:

| Secret | Content |
| --- | --- |
| `APPLE_API_KEY` | content of the file `AuthKey_….p8` (App Store Connect → Users and Access → Integrations, team key with the role "Admin") |
| `APPLE_KEY_ID` | key ID |
| `APPLE_ISSUER_ID` | issuer ID |
| `APPLE_TEAM_ID` | team ID from the developer account |

Apple manages certificate and profiles itself; none of them is kept here.
