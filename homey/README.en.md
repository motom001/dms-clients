# Ablago for Homey Pro

[Deutsch](README.md) · **English**

App for **Homey Pro**: new mail, to-dos and overdue items from [Ablago](https://github.com/motom001/dms), your self-hosted document filing, as device values and Flow cards. For example, a light can turn on when new mail has arrived, or you get a notification when there is a new to-do – without anyone opening Ablago.

Ablago itself is in German, so this page names its menus and key levels in German in quotation marks, with a translation in brackets.

![How it works: Homey polls Ablago and triggers Flows (made-up values)](bilder/ablauf.en.svg)

## Requirements

- **Homey Pro** with Homey version 12.4.0 or newer. **Homey Cloud does not work:** it runs on the internet and cannot reach Ablago on your home network.
- **Ablago version 0.148.0 or newer** (counts endpoint, [motom001/dms#625](https://github.com/motom001/dms/issues/625)).
- Homey must reach Ablago on your home network, e.g. at `https://dms.home.arpa` or `http://192.0.2.10:8080`.

## Which key? Level "nur Zähler" (counts only)

The app needs an **API key with the level "nur Zähler"** (counts only). Ablago creates it for you: **click your name at the top right → My account → My devices → Connect a new device → Home: Homey**. Before Ablago 0.355 you create it under **My account → Connections → API keys**.

- **Why this level:** a "nur Zähler" key can only call `GET /api/v1/ich/zaehler` and only gets numbers there – no titles, senders, names or documents. Ablago answers everything else with `403`. If the key gets lost (for example with a Homey backup), someone learns at most how much mail and how many tasks you have.
- **"nur lesen"** (read only) works too; the device then shows a hint that "nur Zähler" is enough.
- **"lesen und schreiben"** (read and write) is rejected by the app. It does not need write access.
- The numbers belong to the **user of the key**, within their permissions. If several people should see their own numbers, each person creates their own "nur Zähler" key; in Homey, that becomes one "Ablago" device per person.

## Setup

1. Sign in to Ablago as the person whose numbers Homey should show, then choose **My account → My devices → Connect a new device → Home: Homey** and **Create key**. It has the level "nur Zähler" right away. Copy the key right away – it is shown in full only once.
2. In the Homey app, choose **Add device → Ablago**.
3. Enter the **address of Ablago** and the **API key**. Homey tests the connection right away: you only get to the next step once numbers arrive and the level is right.
4. Add the "Ablago" device and rename it if you like, e.g. "Ablago Lena".

![Setup with address and key (schematic, made-up values)](bilder/einrichten.en.svg)

You can change the address, key and polling interval later in the **device settings**; Homey tests the connection there before saving, too. If the key has expired, **Repair** works as well.

If you no longer need the key, disconnect Homey in Ablago under **My account → My devices**; the device in Homey then reports "The API key is invalid, deleted or expired".

## Values and Flow cards

| Device value | Number in Ablago (`GET /api/v1/ich/zaehler`) |
| --- | --- |
| **New mail** | `neuePost`: mail in the state *Neu* (new), for you or for everyone |
| **To do** | `zuErledigen`: folders with open tasks for you – including deadlines and reminders as soon as they become due with their lead time |
| **Overdue** | `ueberfaellig`: open deadlines, reminders and tasks with a date before today |

| Flow card | Type | When |
| --- | --- | --- |
| **New mail arrived** | Trigger | The number of new mail goes up. Tokens: *New mail in total*, *Newly arrived* |
| **New to-do** | Trigger | The number "To do" goes up – also when a deadline or reminder becomes due with its lead time. Tokens: *To do in total*, *Newly added* |
| **Something is overdue** | Trigger | The number "Overdue" goes up. Tokens: *Overdue in total*, *Newly overdue* |
| **There is new mail** | Condition | "New mail" is greater than 0 (can be inverted: *no* new mail) |

All three values are also available as Flow tokens and in Insights (history). In the device settings, pick a value under **Status indicator**, for example "New mail"; the tile then shows the number.

## Polling

Homey asks Ablago once per **polling interval** (default 5 minutes, adjustable from 1 minute to 1 day). The app sends the `ETag` of the last answer as `If-None-Match`. If nothing has changed, Ablago answers `304 Not Modified` **without a body** – no numbers are transferred. A trigger therefore fires at the latest one polling interval after the new mail arrived.

Nothing fires on the first poll after setup. After Homey restarts, the app compares with the last stored values: mail that arrived in the meantime fires once.

## Instant updates

If Homey should notice new mail without waiting for the polling interval, Ablago can nudge the app: an automation in Ablago calls an address on your Homey, and every "Ablago" device polls right away. Whoever manages the automations in Ablago sets this up.

1. **Allow the target:** in Ablago, under **"Werkbank" (workbench) → "Automatisierungen" (automations) → "Ziele nach außen" (outbound targets)**, enter the address of your Homey Pro, e.g. `http://192.0.2.20/api/app/app.ablago.clients.homey/`, and tick **"Im Heimnetz" (on the home network)**. Your router, for example, shows the IP address of your Homey; ideally give it a fixed one there.
2. **Create the automation:** When **"Neue Post" (new mail)** → Then **"URL aufrufen" (call URL)** with the address `http://192.0.2.20/api/app/app.ablago.clients.homey/anstoss`, method `POST`, content **"Nur Meldung" (notice only)**. For tasks, do the same with the When card **"Etwas ist zu erledigen" (something to do)**.
3. Save. You don't need a secret for the signature (see below).

The card "URL aufrufen" comes with the package **"Nach außen" (outbound)**; how it works is described in the [admin manual under "Nach außen melden"](https://help.ablago.app/admin/aktuell/automatisierungen/#nach-aussen).

- **What the nudge does:** it only brings the next poll forward. The app fetches the numbers as always, with the device's key and `If-None-Match`. The app does not read what Ablago sends along (event, name of the automation, signature).
- **At most every 10 seconds** does a device poll, however often Ablago nudges. If ten letters arrive at once, there is one poll right away and at most a second one 10 seconds later.
- **Without sign-in:** Ablago does not sign in to other systems, so Homey accepts this one address without sign-in. Anyone on your home network who calls it only makes Homey poll more often; they learn nothing (the answer is always `{"ergebnis":"angenommen"}`).
- Regular polling stays. If a nudge gets lost, Homey notices the new mail after one polling interval at the latest; you can now safely set it longer, e.g. 30 minutes.
- If Homey does not answer (switched off, different address, app removed), Ablago retries a few times and then pauses the automation. You see this in Ablago in the list of automations.

## Error messages

On an error the device shows "unavailable" with the reason; during setup you see the same text. As soon as a poll works again, the device becomes available again by itself.

| Message | What to do |
| --- | --- |
| **Ablago cannot be reached.** | Check the address: is Ablago running and reachable on your home network? |
| **The API key is invalid, deleted or expired.** | Create a new "nur Zähler" key in Ablago and enter it (settings or Repair). |
| **This API key has the wrong level.** | The key may write (or has an unknown level). Create a new "nur Zähler" key. |
| Homey does not trust the certificate. | Use an address with a valid certificate or, on your own home network only, the `http://` address. |
| No Ablago 0.148.0 or newer answers at this address. | Check the address and the version. |
| Ablago is in maintenance mode. | Nothing – Homey asks again on its own after the waiting time Ablago gives (at most one polling interval). |

## Privacy

- **No telemetry, no connections to third parties.** The app only talks to the Ablago address you enter. Installation and updates go through the Homey App Store; the platform requires that.
- **One address on Homey:** `/api/app/app.ablago.clients.homey/anstoss` accepts the [nudge from Ablago](#instant-updates). It reads nothing from the call and gives nothing away.
- **Numbers only:** the app only reads three numbers from Ablago (and, on start, the level of the key via `GET /api/v1/ich`; it stores nothing from there).
- **What is stored where:** address and key are kept in the device settings on your Homey Pro (the key in a password field, never displayed). Homey does not offer apps a separate keychain. Homey stores the numbers as device values and in Insights. The key never appears in the app log.

## Limits

- If, within one polling interval, as much mail arrives as is dealt with, the number stays the same – "New mail arrived" then does not fire.
- The same applies to "New to-do" and "Something is overdue": they only fire when the number goes up.
- When a deadline becomes a to-do is set by its lead time in Ablago. The app has no time window of its own (such as "within 7 days").
- The app does not follow redirects (e.g. from `http://` to `https://`), so the key never goes to another address. Enter the target address directly.

## Development

```sh
cd homey
npm ci              # only tools for checking; the app itself has no dependencies
npm test            # logic and device against a fake server (node --test)
npm run validieren  # manifest, images and Flow cards like "homey app validate --level publish"
```

- Layout: `lib/` holds the logic without the Homey runtime (polling with ETag, evaluation, error mapping), `drivers/dms/` the device and setup, `api.js` the nudge from Ablago, `locales/` the texts (de, en). The manifest is written directly in `app.json` (without Homey Compose). The values are named `measure_…` because Homey only offers such values as status indicator (#37); the driver stays `drivers/dms/`.
- Terms, paths and icons follow the rules for all clients (see [CONTRIBUTING.en.md](../CONTRIBUTING.en.md)); the tests check them too.
- Try it on a Homey Pro: `npx homey app run` (Homey CLI, requires signing in with Athom).
- Images: the app image in `assets/images/` is a photo (Ablago with demo data, Athom guideline 1.4), in 1000×700, 500×350 and 250×175 without metadata. The device images in `drivers/dms/assets/images/` are rendered from the SVGs in `bilder/` (e.g. `rsvg-convert -w 1000 -h 700 bilder/geraet-bild.svg -o drivers/dms/assets/images/xlarge.png`). The value icons in `assets/capabilities/` come from [Lucide](https://lucide.dev) (ISC license, see `LICENSE-lucide.txt`).
- New version: bump `version` in `package.json` and `app.json`, add to `CHANGELOG.md` and `.homeychangelog.json` (section below).

## Publishing a new version

**What happens automatically** (#12):
1. After the merge, the workflow "Release" creates the tag `homey-v<version>` and the release.
2. Right after that, the workflow "Homey: veröffentlichen" uploads exactly this version to Athom – after the tests and the check of level `publish`. It bumps no version and commits nothing.
3. The run summary links to the next step.

**What you do by hand:** In the [Homey Developer Tools](https://tools.developer.homey.app/apps/app/app.ablago.clients.homey), open the new version and choose **Test** (reachable by link only) or **Submit for review** (for everyone after Athom's review).

**Set up once:**
1. In the Homey Developer Tools under [My account](https://tools.developer.homey.app/me), copy the Personal Access Token.
2. In the repository under **Settings → Environments**, create the environment `homey-app-store`: set "Deployment branches and tags" to **Selected branches and tags** with only `main`, and add the secret `HOMEY_PAT` with the token.
3. Under **Settings → Secrets and variables → Actions → Variables**, add the variable `HOMEY_VEROEFFENTLICHEN` with the value `ja`. Without it, the workflow uploads nothing.

**Renewing the token:** create a new one in the Developer Tools and replace the secret `HOMEY_PAT` in the environment `homey-app-store`.

**Uploading a release again:** Actions → "Homey: veröffentlichen" → *Run workflow* (branch `main`) with the tag, e.g. `homey-v1.2.0`. Athom rejects a version it already has.

**By hand, if the workflow ever fails:** in the folder `homey/` at the state of the tag, run `npx homey@4.6.2 login`, then `npx homey@4.6.2 app publish`, and answer **No** to the question about a new version number.

## License

[Apache-2.0](../LICENSE), see also [NOTICE](../NOTICE). The name and logo "Ablago" are not covered by the license.
