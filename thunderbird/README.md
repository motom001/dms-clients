# An Ablago – Erweiterung für Thunderbird

**Deutsch** · [English](README.en.md)

Mit dem Knopf **An Ablago** schickst du eine E-Mail mit allen Anhängen aus Thunderbird an dein eigenes [Ablago](https://github.com/motom001/dms). Sie liegt dann in **Neue Post**, als hättest du sie dort hineingezogen.

## Voraussetzungen

- **Thunderbird ab 140** am Rechner. Thunderbird für Android kennt solche Erweiterungen nicht.
- **Ablago ab 0.355.0**, von deinem Rechner aus erreichbar, auch mit `http://` im Heimnetz.

## Installieren und verbinden

Ablago führt dich durch diese Schritte: **Mein Konto → Meine Geräte → Neues Gerät verbinden → Mailprogramm**.

1. Öffne [An Ablago bei addons.thunderbird.net](https://addons.thunderbird.net/de/thunderbird/addon/ablago/) und klick auf **Jetzt herunterladen**. Dieselbe Datei liegt unter [Releases](https://github.com/motom001/dms-clients/releases) als `ablago-thunderbird-….xpi`.
2. Öffne in Thunderbird **Extras → Add-ons und Themes**, klick auf das Zahnrad und wähle **Add-on aus Datei installieren** und dann die heruntergeladene Datei. Danach öffnen sich die Einstellungen der Erweiterung.
3. Trag die Adresse deines Ablago ein und klick auf **Verbinden**. Thunderbird fragt, ob die Erweiterung auf diese Adresse zugreifen darf.
4. Gib den angezeigten Code in Ablago ein und klick auf **Erlauben**. Fertig.

![Einstellungen der Erweiterung mit dem Code zum Verbinden (erfundene Werte)](bilder/verbinden.png)

Eine neue Version installierst du genauso; die Verbindung bleibt.

## E-Mails schicken

- **Eine E-Mail:** öffnen und auf **An Ablago** klicken. Beim ersten Mal fragt die Erweiterung nach. Danach steht da „Liegt in Neue Post“, und **In Ablago öffnen** bringt dich hin.
- **Mehrere E-Mails:** in der Liste markieren, Rechtsklick, **An Ablago**. Ab elf E-Mails fragt die Erweiterung nach.
- Hast du eine E-Mail schon geschickt, sagt die Erweiterung das und schickt sie nicht noch einmal, außer du willst es. Sie merkt sich das, bis du Thunderbird beendest.

![Links die Frage vor der ersten E-Mail, rechts die Meldung „Liegt in Neue Post“](bilder/senden.png)

## Was die Erweiterung in Ablago darf

Der Zugang hat die Stufe **„Post einliefern“**: E-Mails als Post anlegen und nachsehen, ob diese noch in Neue Post liegen. Mappen, Suche und alles andere bleiben zu. Ablago vergibt die Stufe beim Verbinden selbst.

**Trennen:** in Ablago unter **Mein Konto → Meine Geräte**, das wirkt sofort. In den Einstellungen der Erweiterung löscht **Trennen** Adresse und Schlüssel aus Thunderbird.

## Wenn etwas nicht geht

| Meldung | Was tun |
| --- | --- |
| Ablago ist nicht erreichbar | Läuft Ablago, stimmt die Adresse, bist du im richtigen Netz? Bei einem eigenen Zertifikat muss Thunderbird ihm vertrauen: **Einstellungen → Datenschutz & Sicherheit → Zertifikate verwalten**. |
| Diese Adresse leitet weiter | Trag die Adresse ein, die der Browser am Ende zeigt. Die Erweiterung folgt keiner Weiterleitung, damit E-Mail und Schlüssel nirgendwo anders landen. |
| Thunderbird ist in Ablago nicht mehr verbunden | In den Einstellungen **Trennen** und neu verbinden. |
| Die E-Mail ist zu groß | Ablago nimmt bis 100 MB. Ein Reverse-Proxy davor erlaubt oft weniger. |
| Ablago nimmt 100 E-Mails in 10 Minuten | Kurz warten, dann **Noch einmal versuchen**: Es geht nur der Rest. |

**Verschlüsselte E-Mails** gehen so an Ablago, wie sie sind, also verschlüsselt. Ablago kann ihren Inhalt nicht lesen.

## Datenschutz

- **Kein anderer Server.** Die Erweiterung spricht nur mit der Adresse, die du einträgst. Keine Telemetrie, keine Fehlerberichte, kein nachgeladener Code.
- **Nur, was du schickst.** Eine E-Mail geht erst auf deinen Klick hin an dein Ablago, vollständig und unverändert mit Kopfzeilen und Anhängen.
- **Was wo liegt:** Adresse und Schlüssel stehen im Thunderbird-Profil auf deinem Rechner. Einen Schlüsselbund bietet Thunderbird Erweiterungen nicht an; wer dein Profil lesen kann, könnte mit dem Schlüssel Post einliefern, aber nichts in Ablago lesen außer dem Stand dieser Post. Betreff und Link der zuletzt geschickten E-Mails bleiben nur im Arbeitsspeicher, bis du Thunderbird beendest.

| Recht in Thunderbird | Wofür |
| --- | --- |
| Nachrichten lesen | die E-Mail holen, die du schickst |
| Zugriff auf eine Adresse | nur dein Ablago, erst beim Verbinden gefragt |

## Entwicklung

Kein Baukasten, keine Abhängigkeiten: `extension/` ist der lesbare Quelltext und zugleich der Inhalt der `.xpi`. Zum Testen braucht es Node.js ab 22, zum Bauen `bash` und `zip`.

```sh
cd thunderbird
npm test        # Logik gegen einen kleinen Server, Manifest und Texte
npm run build   # dist/ablago-thunderbird-<version>.xpi, bei gleichem Quelltext immer dieselben Bytes
```

- `extension/lib/ablago.js` spricht mit der API v1, `extension/lib/jobs.js` arbeitet das Senden im Hintergrund ab, `extension/pages/` sind Sendefenster und Einstellungen, `extension/_locales/` die Texte.
- `test/thunderbird.js` geht den ganzen Weg in einem echten Thunderbird gegen ein echtes Ablago. Die CI macht das mit der ältesten erlaubten Version und der aktuellen ESR.
- Zum Ausprobieren in Thunderbird: **Extras → Entwicklerwerkzeuge → Add-ons debuggen → Temporäres Add-on laden** und `extension/manifest.json` wählen.
- **Neue Version:** `version` in `package.json` und `extension/manifest.json` erhöhen, Abschnitt in `CHANGELOG.md`. Nach dem Merge entsteht das Release mit der `.xpi` von selbst.
- **addons.thunderbird.net:** Die `.xpi` des Releases lädt der Maintainer von Hand hoch. Als Datenschutzerklärung dient der Abschnitt „Datenschutz“ oben.

## Unterstützen

Ablago und die Erweiterung sind kostenlos. Wer die Entwicklung freiwillig unterstützen möchte, kann das über [GitHub Sponsors](https://github.com/sponsors/motom001) tun, einmalig oder monatlich.

## Lizenz

[Apache-2.0](../LICENSE), siehe auch [NOTICE](../NOTICE). Name und Logo „Ablago“ sind von der Lizenz nicht erfasst.
