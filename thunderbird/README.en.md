# To Ablago – extension for Thunderbird

[Deutsch](README.md) · **English**

With the button **To Ablago** you send an email with all its attachments from Thunderbird to your own [Ablago](https://github.com/motom001/dms). It is then in **New post**, as if you had dragged it there.

## Requirements

- **Thunderbird 140 or later** on a computer. Thunderbird for Android does not support such extensions.
- **Ablago 0.355.0 or later**, reachable from your computer, also with `http://` in your home network.

## Install and connect

Ablago guides you through these steps: **My account → My devices → Connect a new device → Email program**.

1. Open [Ablago on addons.thunderbird.net](https://addons.thunderbird.net/en-US/thunderbird/addon/ablago/) and click **Download Now**. The same file is under [Releases](https://github.com/motom001/dms-clients/releases) as `ablago-thunderbird-….xpi`.
2. In Thunderbird open **Tools → Add-ons and Themes**, click the gear and choose **Install Add-on From File**, then the downloaded file. The settings of the extension then open.
3. Enter the address of your Ablago and click **Connect**. Thunderbird asks whether the extension may access this address.
4. Enter the code shown in Ablago and click **Allow**. Done.

![Settings of the extension with the code for connecting (made-up values)](bilder/verbinden.en.png)

You install a new version the same way; the connection stays.

## Send emails

- **One email:** open it and click **To Ablago**. The first time, the extension asks. After that it says “It is in New post”, and **Open in Ablago** takes you there.
- **Several emails:** select them in the list, right-click, **To Ablago**. From eleven emails on, the extension asks first.
- If you have already sent an email, the extension says so and does not send it again unless you want it to. It remembers this until you quit Thunderbird.

![Left: the question before the first email. Right: the message “It is in New post”](bilder/senden.en.png)

## What the extension may do in Ablago

The access has the level **“Deliver post”**: create emails as post and check whether these are still in New post. Folders, search and everything else stay closed. Ablago assigns the level itself when you connect.

**Disconnect:** in Ablago under **My account → My devices**, effective immediately. In the settings of the extension, **Disconnect** deletes address and key from Thunderbird.

## If something does not work

| Message | What to do |
| --- | --- |
| Ablago cannot be reached | Is Ablago running, is the address correct, are you in the right network? With a certificate of your own, Thunderbird has to trust it: **Settings → Privacy & Security → Manage Certificates**. |
| This address redirects | Enter the address the browser shows in the end. The extension follows no redirect, so that email and key end up nowhere else. |
| Thunderbird is no longer connected in Ablago | **Disconnect** in the settings and connect again. |
| The email is too large | Ablago takes up to 100 MB. A reverse proxy in front often allows less. |
| Ablago takes 100 emails in 10 minutes | Wait a little, then **Try again**: only the rest is sent. |

**Encrypted emails** go to Ablago as they are, that is, encrypted. Ablago cannot read their content.

## Privacy

- **No other server.** The extension only talks to the address you enter. No telemetry, no error reports, no code loaded later.
- **Only what you send.** An email goes to your Ablago only when you click, complete and unchanged with headers and attachments.
- **What is stored where:** address and key are in the Thunderbird profile on your computer. Thunderbird offers extensions no keychain; whoever can read your profile could deliver post with the key, but read nothing in Ablago except the state of that post. Subject and link of the emails sent last stay in memory only, until you quit Thunderbird.

| Permission in Thunderbird | What for |
| --- | --- |
| Read messages | get the email you send |
| Access to one address | only your Ablago, asked when connecting |

## Development

No bundler, no dependencies: `extension/` is the readable source and at the same time the content of the `.xpi`. Testing needs Node.js 22 or later, building needs `bash` and `zip`.

```sh
cd thunderbird
npm test        # logic against a small server, manifest and texts
npm run build   # dist/ablago-thunderbird-<version>.xpi, always the same bytes for the same source
```

- `extension/lib/ablago.js` talks to the API v1, `extension/lib/jobs.js` does the sending in the background, `extension/pages/` are the send window and the settings, `extension/_locales/` the texts.
- `test/thunderbird.js` goes the whole way in a real Thunderbird against a real Ablago. CI does this with the oldest version allowed and the current ESR.
- To try it in Thunderbird: **Tools → Developer Tools → Debug Add-ons → Load Temporary Add-on** and choose `extension/manifest.json`.
- **New version:** raise `version` in `package.json` and `extension/manifest.json`, add a section to `CHANGELOG.md`. After the merge, the release with the `.xpi` is created by itself.
- **addons.thunderbird.net:** the maintainer uploads the `.xpi` of the release by hand. The section “Privacy” above serves as the privacy policy.

## Support

Ablago and the extension are free of charge. If you would like to support development voluntarily, you can do so via [GitHub Sponsors](https://github.com/sponsors/motom001), once or monthly.

## License

[Apache-2.0](../LICENSE), see also [NOTICE](../NOTICE). The name and logo “Ablago” are not covered by the license.
