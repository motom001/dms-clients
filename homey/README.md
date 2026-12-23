# Ablago für Homey Pro

**Deutsch** · [English](README.en.md)

App für **Homey Pro**: Neue Post, Aufgaben und Überfälliges aus [Ablago](https://github.com/motom001/dms), deiner selbst gehosteten Dokumentenablage, als Werte am Gerät und als Flow-Karten. So kann zum Beispiel eine Lampe leuchten, wenn neue Post da ist, oder eine Mitteilung kommen, wenn eine neue Aufgabe zu erledigen ist – ohne dass jemand Ablago öffnet.

![Zusammenspiel: Homey fragt Ablago ab und löst Flows aus (erfundene Werte)](bilder/ablauf.svg)

## Voraussetzungen

- **Homey Pro** mit Homey ab Version 12.4.0. **Homey Cloud geht nicht:** Sie läuft im Internet und erreicht Ablago in deinem Heimnetz nicht.
- **Ablago ab Version 0.148.0** (Zähler-Endpunkt, [motom001/dms#625](https://github.com/motom001/dms/issues/625)).
- Homey muss Ablago im Heimnetz erreichen, z. B. unter `https://dms.home.arpa` oder `http://192.0.2.10:8080`.

## Welcher Schlüssel? Stufe „nur Zähler“

Die App braucht einen **API-Schlüssel mit der Stufe „nur Zähler“**. Den erzeugt Ablago für dich: **Klick oben rechts auf deinen Namen → Mein Konto → Meine Geräte → Neues Gerät verbinden → Zuhause: Homey**. Vor Ablago 0.355 legst du ihn unter **Mein Konto → Schnittstellen → API-Schlüssel** an.

- **Warum diese Stufe:** Ein Schlüssel „nur Zähler“ ruft nur `GET /api/v1/ich/zaehler` auf und bekommt dort nur Zahlen – keine Titel, Absender, Namen oder Dokumente. Alles andere beantwortet Ablago mit `403`. Geht der Schlüssel verloren (etwa mit einer Sicherung des Homey), erfährt jemand höchstens, wie viel Post und Aufgaben du hast.
- **„nur lesen“** funktioniert auch; das Gerät zeigt dann den Hinweis, dass „nur Zähler“ genügt.
- **„lesen und schreiben“** lehnt die App ab. Sie braucht keine Schreibrechte.
- Die Zahlen gelten für den **Benutzer des Schlüssels** und in seinen Rechten. Sollen mehrere Personen ihre eigenen Zahlen sehen, legt jede Person ihren eigenen Schlüssel „nur Zähler“ an; in Homey wird daraus je Person ein eigenes Gerät „Ablago“.

## Einrichten

1. In Ablago als die Person anmelden, deren Zahlen Homey zeigen soll, dann **Mein Konto → Meine Geräte → Neues Gerät verbinden → Zuhause: Homey** und **Schlüssel erzeugen**. Er hat gleich die Stufe „nur Zähler“. Den Schlüssel gleich kopieren – er ist nur einmal ganz zu sehen.
2. In der Homey-App **Gerät hinzufügen → Ablago** wählen.
3. **Adresse von Ablago** und **API-Schlüssel** eintragen. Homey prüft die Verbindung sofort: Erst wenn Zahlen kommen und die Stufe passt, geht es weiter.
4. Gerät „Ablago“ hinzufügen und bei Bedarf umbenennen, z. B. „Ablago Lena“.

![Einrichten mit Adresse und Schlüssel (schematisch, erfundene Werte)](bilder/einrichten.svg)

Adresse, Schlüssel und Abfrage-Abstand änderst du später in den **Einstellungen des Geräts**; auch dort prüft Homey die Verbindung vor dem Speichern. Ist der Schlüssel abgelaufen, geht auch **Reparieren**.

Brauchst du den Schlüssel nicht mehr, trennst du Homey in Ablago unter **Mein Konto → Meine Geräte**; das Gerät in Homey meldet dann „Der API-Schlüssel ist ungültig, gelöscht oder abgelaufen“.

## Werte und Flow-Karten

| Wert am Gerät | Zahl in Ablago (`GET /api/v1/ich/zaehler`) |
| --- | --- |
| **Neue Post** | `neuePost`: Post im Stand *Neu*, für dich oder für alle |
| **Zu erledigen** | `zuErledigen`: Mappen mit offenen Aufgaben für dich – auch Fristen und Erinnerungen, sobald sie mit ihrem Vorlauf fällig werden |
| **Überfällig** | `ueberfaellig`: offene Fristen, Erinnerungen und Aufgaben mit Datum vor heute |

| Flow-Karte | Art | Wann |
| --- | --- | --- |
| **Neue Post angekommen** | Auslöser | Die Zahl der neuen Post steigt. Tokens: *Neue Post insgesamt*, *Neu dazugekommen* |
| **Neue Aufgabe zu erledigen** | Auslöser | Die Zahl „Zu erledigen“ steigt – auch, wenn eine Frist oder Erinnerung mit ihrem Vorlauf fällig wird. Tokens: *Zu erledigen insgesamt*, *Neu dazugekommen* |
| **Etwas ist überfällig** | Auslöser | Die Zahl „Überfällig“ steigt. Tokens: *Überfällig insgesamt*, *Neu überfällig* |
| **Es liegt neue Post vor** | Bedingung | „Neue Post“ ist größer als 0 (auch umkehrbar: *keine* neue Post) |

Alle drei Werte stehen außerdem als Tokens in Flows und in Insights (Verlauf) zur Verfügung. In den Einstellungen des Geräts kannst du unter **Statusanzeige** einen Wert wählen, etwa „Neue Post“; die Kachel zeigt dann die Zahl.

## Abfrage

Homey fragt Ablago im **Abfrage-Abstand** (Vorgabe 5 Minuten, einstellbar von 1 Minute bis 1 Tag). Dabei schickt die App das `ETag` des letzten Abrufs als `If-None-Match`. Hat sich nichts geändert, antwortet Ablago mit `304 Not Modified` **ohne Inhalt** – es werden keine Zahlen übertragen. Ein Auslöser kommt also spätestens einen Abfrage-Abstand nach der neuen Post.

Beim ersten Abruf nach dem Einrichten löst nichts aus. Nach einem Neustart des Homey vergleicht die App mit den zuletzt gespeicherten Werten: Post, die in der Zwischenzeit kam, löst dann einmal aus.

## Sofort Bescheid geben

Soll Homey neue Post nicht erst nach dem Abfrage-Abstand bemerken, stößt Ablago die App an: Eine Automatisierung in Ablago ruft eine Adresse auf dem Homey auf, und alle Geräte „Ablago“ fragen gleich nach. Das richtet ein, wer in Ablago die Automatisierungen verwaltet.

1. **Ziel freigeben:** In Ablago unter **Werkbank → Automatisierungen → Ziele nach außen** die Adresse deines Homey Pro eintragen, z. B. `http://192.0.2.20/api/app/app.ablago.clients.homey/`, und **Im Heimnetz** anhaken. Die IP-Adresse des Homey zeigt dir z. B. dein Router; gib ihm dort am besten eine feste.
2. **Automatisierung anlegen:** Wenn **Neue Post** → Dann **URL aufrufen** mit der Adresse `http://192.0.2.20/api/app/app.ablago.clients.homey/anstoss`, Methode `POST`, Inhalt **Nur Meldung**. Für Aufgaben dasselbe mit der Wenn-Karte **Etwas ist zu erledigen**.
3. Speichern. Ein Geheimnis für die Signatur brauchst du nicht (siehe unten).

Die Karte **URL aufrufen** bringt das Paket **Nach außen** mit; wie sie arbeitet, steht im [Administratorhandbuch unter „Nach außen melden“](https://help.ablago.app/admin/aktuell/automatisierungen/#nach-aussen).

- **Was der Anstoß tut:** Er zieht nur die nächste Abfrage vor. Die Zahlen holt die App wie immer mit dem Schlüssel des Geräts, mit `If-None-Match`. Was Ablago mitschickt (Ereignis, Name der Automatisierung, Signatur), liest die App nicht.
- **Höchstens alle 10 Sekunden** fragt ein Gerät nach, egal wie oft Ablago anstößt. Kommen zehn Briefe auf einmal, gibt es einen Abruf sofort und höchstens einen zweiten 10 Sekunden später.
- **Ohne Anmeldung:** Ablago meldet sich bei anderen Systemen nicht an, deshalb nimmt der Homey diese eine Adresse ohne Anmeldung an. Wer sie im Heimnetz aufruft, erreicht nur, dass Homey öfter nachfragt; er erfährt nichts (die Antwort ist immer `{"ergebnis":"angenommen"}`).
- Die regelmäßige Abfrage bleibt. Geht ein Anstoß verloren, merkt Homey die neue Post spätestens nach dem Abfrage-Abstand; den kannst du jetzt ruhig größer stellen, etwa 30 Minuten.
- Antwortet der Homey nicht (aus, andere Adresse, App entfernt), versucht Ablago es einige Male und hält die Automatisierung dann an. Du siehst das in Ablago in der Liste der Automatisierungen.

## Fehlermeldungen

Bei einem Fehler zeigt das Gerät „nicht verfügbar“ mit dem Grund; beim Einrichten erscheint derselbe Text. Sobald ein Abruf wieder klappt, ist das Gerät von selbst wieder verfügbar.

| Meldung | Was tun |
| --- | --- |
| **Ablago ist nicht erreichbar.** | Adresse prüfen: Läuft Ablago, ist es im Heimnetz erreichbar? |
| **Der API-Schlüssel ist ungültig, gelöscht oder abgelaufen.** | In Ablago einen neuen Schlüssel „nur Zähler“ anlegen und eintragen (Einstellungen oder Reparieren). |
| **Dieser API-Schlüssel hat die falsche Stufe.** | Der Schlüssel darf schreiben (oder hat eine unbekannte Stufe). Neuen Schlüssel „nur Zähler“ anlegen. |
| Homey vertraut dem Zertifikat nicht. | Adresse mit gültigem Zertifikat nehmen oder, nur im eigenen Heimnetz, die `http://`-Adresse. |
| Unter dieser Adresse antwortet kein Ablago ab 0.148.0. | Adresse und Version prüfen. |
| Ablago ist im Wartungsmodus. | Nichts – Homey fragt nach der Wartezeit, die Ablago nennt, von selbst wieder (höchstens nach einem Abfrage-Abstand). |

## Datenschutz

- **Keine Telemetrie, keine Verbindungen zu Dritten.** Die App spricht nur mit der Adresse von Ablago, die du einträgst. Installation und Updates laufen über den Homey App Store; das verlangt die Plattform.
- **Eine Adresse auf dem Homey:** `/api/app/app.ablago.clients.homey/anstoss` nimmt den [Anstoß von Ablago](#sofort-bescheid-geben) an. Sie liest nichts vom Aufruf und gibt nichts heraus.
- **Nur Zahlen:** Die App liest bei Ablago nur drei Zahlen (und beim Start die Stufe des Schlüssels über `GET /api/v1/ich`; dort speichert sie nichts).
- **Wo was liegt:** Adresse und Schlüssel stehen in den Einstellungen des Geräts auf deinem Homey Pro (der Schlüssel in einem Passwortfeld, nicht angezeigt). Einen eigenen Schlüsselbund bietet Homey Apps nicht. Die Zahlen speichert Homey als Werte des Geräts und in Insights. Der Schlüssel steht nie im Protokoll der App.

## Grenzen

- Kommt in einem Abfrage-Abstand genauso viel Post dazu, wie erledigt wird, bleibt die Zahl gleich – dann löst „Neue Post angekommen“ nicht aus.
- Das gilt genauso für „Neue Aufgabe zu erledigen“ und „Etwas ist überfällig“: Ausgelöst wird nur, wenn die Zahl steigt.
- Wann eine Frist „zu erledigen“ wird, bestimmt ihr Vorlauf in Ablago. Ein eigenes Zeitfenster (etwa „in 7 Tagen“) hat die App nicht.
- Die App folgt keinen Weiterleitungen (z. B. von `http://` auf `https://`), damit der Schlüssel nicht an eine andere Adresse geht. Trag die Zieladresse direkt ein.

## Entwicklung

```sh
cd homey
npm ci              # nur Werkzeuge für die Prüfung; die App selbst hat keine Abhängigkeiten
npm test            # Logik und Gerät gegen einen nachgebauten Server (node --test)
npm run validieren  # Manifest, Bilder und Flow-Karten wie „homey app validate --level publish“
```

- Aufbau: `lib/` enthält die Logik ohne Homey-Laufzeit (Abruf mit ETag, Auswertung, Fehlerzuordnung), `drivers/dms/` das Gerät und das Einrichten, `api.js` den Anstoß von Ablago, `locales/` die Texte (de, en). Das Manifest steht direkt in `app.json` (ohne Homey Compose). Die Werte heißen `measure_…`, weil Homey nur solche als Statusanzeige anbietet (#37); der Treiber heißt weiter `drivers/dms/`.
- Begriffe, Wege und Symbole folgen den Regeln für alle Clients (siehe [CONTRIBUTING.md](../CONTRIBUTING.md)); die Tests prüfen das mit.
- Ausprobieren auf einem Homey Pro: `npx homey app run` (Homey-CLI, Anmeldung bei Athom nötig).
- Bilder: Das App-Bild unter `assets/images/` ist ein Foto (Ablago mit Demodaten, Richtlinie 1.4 von Athom), in 1000×700, 500×350 und 250×175 ohne Metadaten. Die Gerätebilder unter `drivers/dms/assets/images/` sind aus den SVG in `bilder/` gerendert (z. B. `rsvg-convert -w 1000 -h 700 bilder/geraet-bild.svg -o drivers/dms/assets/images/xlarge.png`). Die Symbole der Werte in `assets/capabilities/` stammen aus [Lucide](https://lucide.dev) (ISC-Lizenz, siehe `LICENSE-lucide.txt`).
- Neue Version: `version` in `package.json` und `app.json`, `CHANGELOG.md` und `.homeychangelog.json` ergänzen (Abschnitt unten).

## Neue Version veröffentlichen

**Was automatisch passiert** (#12):
1. Nach dem Merge legt der Workflow „Release“ den Tag `homey-v<version>` und das Release an.
2. Gleich danach lädt der Workflow „Homey: veröffentlichen“ genau diese Version zu Athom hoch – vorher laufen Tests und die Prüfung der Stufe `publish`. Er zählt keine Version hoch und committet nichts.
3. In der Zusammenfassung des Laufs steht der Link für den nächsten Schritt.

**Was du von Hand machst:** In den [Homey Developer Tools](https://tools.developer.homey.app/apps/app/app.ablago.clients.homey) die neue Version öffnen und **Test** (nur mit Link erreichbar) oder **Zur Prüfung einreichen** (nach der Prüfung durch Athom für alle) wählen.

**Einmal einrichten:**
1. In den Homey Developer Tools unter [Mein Konto](https://tools.developer.homey.app/me) den persönlichen Zugangsschlüssel (Personal Access Token) kopieren.
2. Im Repository unter **Settings → Environments** die Umgebung `homey-app-store` anlegen: „Deployment branches and tags“ auf **Selected branches and tags** mit nur `main`, dort das Secret `HOMEY_PAT` mit dem Zugangsschlüssel.
3. Unter **Settings → Secrets and variables → Actions → Variables** die Variable `HOMEY_VEROEFFENTLICHEN` mit dem Wert `ja` anlegen. Ohne sie lädt der Workflow nichts hoch.

**Zugangsschlüssel erneuern:** neuen Schlüssel in den Developer Tools erzeugen und in der Umgebung `homey-app-store` das Secret `HOMEY_PAT` ersetzen.

**Ein Release noch einmal hochladen:** Actions → „Homey: veröffentlichen“ → *Run workflow* (Branch `main`) mit dem Tag, z. B. `homey-v1.2.0`. Eine Version, die Athom schon hat, lehnt Athom ab.

**Von Hand, falls der Workflow einmal nicht geht:** im Ordner `homey/` auf dem Stand des Tags `npx homey@4.6.2 login`, dann `npx homey@4.6.2 app publish` und die Frage nach einer neuen Versionsnummer mit **Nein** beantworten.

## Lizenz

[Apache-2.0](../LICENSE), siehe auch [NOTICE](../NOTICE). Name und Logo „Ablago“ sind von der Lizenz nicht erfasst.
