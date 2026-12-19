# Changelog

Änderungen der Homey-App je Version. Ein Release bekommt den Tag `homey-v<version>`.

## 1.4.0

- **Sofort Bescheid geben** (#2): Eine Automatisierung in Ablago mit der Dann-Karte **URL aufrufen** kann die App über `/api/app/app.ablago.clients.homey/anstoss` auf dem Homey anstoßen, etwa bei **Neue Post** oder **Etwas ist zu erledigen**. Dann fragen alle Geräte „Ablago“ gleich nach, statt bis zum Abfrage-Abstand zu warten. Der Anstoß bringt keine Daten mit und braucht keine Anmeldung: Die App liest nichts davon, die Zahlen kommen wie immer mit dem Schlüssel des Geräts. Je Gerät höchstens ein Abruf in 10 Sekunden; Anstöße kurz nacheinander fasst die App zusammen. Anleitung im README.
- Damit ist der Hinweis „Sofort melden gibt es nicht“ (seit dem Wegfall des Zähler-Webhooks, motom001/dms#991) überholt.

## 1.3.2

- **Neuer Weg zu den API-Schlüsseln** (#57): Seit Ablago 0.349 stehen sie unter **Mein Konto → Schnittstellen → API-Schlüssel** (englisch *My account → Connections → API keys*), nicht mehr unter Sicherheit. Hinweis beim Koppeln, Fehlermeldungen und README nennen den neuen Weg.

## 1.3.1

Nacharbeit aus der Zertifizierung bei Athom (26.11.2026):
- **Beschreibung ohne Adresse:** `README.txt` und `README.de.txt` nennen help.ablago.app nicht mehr. Der App Store erlaubt in der Beschreibung keine URLs; die Website steht schon im Manifest und erscheint als Knopf auf der Seite der App. Ein Test verhindert neue URLs.
- **App-Bild:** ein Foto statt des Logos (Richtlinie 1.4: kein Logo, kein Symbol auf einfarbigem Grund) – Laptop mit Ablago und einer Rechnung aus den Demodaten, als JPEG ohne Metadaten.

## 1.3.0

- **Zahl auf der Kachel** (#37): In den Einstellungen des Geräts lässt sich unter **Statusanzeige** Neue Post, Zu erledigen oder Überfällig wählen; die Kachel zeigt dann die Zahl. Dafür heißen die drei Werte jetzt `measure_neue_post`, `measure_zu_erledigen` und `measure_ueberfaellig`, denn Homey bietet nur Werte mit `measure_` am Anfang als Statusanzeige an. Bestehende Geräte stellen beim Start selbst um und nehmen die letzte Zahl mit, damit kein Auslöser grundlos feuert. Flow-Karten und Tokens bleiben gleich; der Verlauf in Insights beginnt für die neuen Werte von vorn.
- **Beschreibung im Homey App Store** (`README.txt`, `README.de.txt`): Was Ablago ist und was die App kann, dazu der Hinweis auf help.ablago.app. Bisher war die Langbeschreibung leer.
- **Website** der App zeigt auf die Startseite des Handbuchs (help.ablago.app) statt auf die Seite zur Hausautomatisierung.

## 1.2.0

Umstellung auf Ablago ohne „Anstehend“ (#14, Folge aus [motom001/dms#725](https://github.com/motom001/dms/issues/725)), weiterhin vor der ersten Veröffentlichung.

- **Wert „Fällig in 7 Tagen“ entfällt.** Ablago kennt kein „Anstehend“ mehr: Fristen und Erinnerungen haben einen Vorlauf und stehen, sobald sie fällig werden, unter **Zu erledigen**. Die App braucht dafür kein eigenes Zeitfenster. Geräte aus 1.1.x verlieren den Wert beim Start ohne Fehlermeldung.
- **Neue Flow-Karte „Neue Aufgabe zu erledigen“:** löst aus, wenn die Zahl „Zu erledigen“ steigt – auch, wenn eine Frist mit ihrem Vorlauf fällig wird. Tokens: *Zu erledigen insgesamt*, *Neu dazugekommen*.
- Die Flow-Karte „Etwas wird bald fällig / ist überfällig“ heißt jetzt **„Etwas ist überfällig“** (ohne Auswahl). Tokens: *Überfällig insgesamt*, *Neu überfällig*.
- Die App liest das Feld `anstehend` aus `GET /api/v1/ich/zaehler` nicht mehr und läuft mit Ablago **mit und ohne** dieses Feld. Bisher wäre das Gerät ohne `anstehend` ganz „nicht verfügbar“ geworden.

## 1.1.1

Nacharbeit zu 1.1.0 (#7), weiterhin vor der ersten Veröffentlichung.

- Die Symbole der vier Werte haben jetzt **dieselben Formen wie in Ablago selbst** (Lucide aus `web/src/Symbol.tsx`): Neue Post `inbox`, Zu erledigen `list-checks`, Fällig in 7 Tagen `calendar`, Überfällig `triangle-alert`. In 1.1.0 waren es andere Lucide-Formen.

## 1.1.0

Die App heißt jetzt **Ablago** und erscheint so zum ersten Mal im Homey App Store (#6, #7). Version 1.0.0 war nicht veröffentlicht.

- **Name, App-ID und Logo:** App und Gerät heißen „Ablago“, die App-ID ist `app.ablago.clients.homey`. Alle Texte sprechen von Ablago statt vom DMS.
- **Begriffe wie in allen Clients:** Der Wert „Fristen in 7 Tagen“ heißt **„Fällig in 7 Tagen“** (er zählt Fristen, Erinnerungen und Aufgaben mit Datum). Die Flow-Karte heißt **„Etwas wird bald fällig / ist überfällig“**; ihr Hinweis sagt ehrlich, dass sie auch bei neu angelegten Einträgen auslöst. „Neue Post“: „für dich oder für alle“ statt „ohne *Für*“. Kennungen passend dazu (`dms_faellig_7_tage`, Karte `bald_faellig`, Token `faellig_7_tage`).
- **Wege, wie man klickt:** „Klick oben rechts auf deinen Namen → Mein Konto → Sicherheit → API-Schlüssel“ statt „Profil > Sicherheit > API-Schlüssel“. Stufen immer in Anführungszeichen; englische Texte nennen die deutschen Begriffe einheitlich mit Übersetzung.
- **Symbole** der vier Werte aus Lucide (ISC-Lizenz, siehe NOTICE).
- **Wartungsmodus:** Nennt Ablago eine Wartezeit (`Retry-After`), fragt Homey danach wieder – höchstens nach dem eingestellten Abstand.
- README: Hinweis zum Webhook berichtigt (gibt es in Ablago seit 0.150.0; die App nutzt ihn noch nicht).

## 1.0.0

Erste Version (#2).

- Gerät „DMS“ für Homey Pro: Einrichten mit Adresse und API-Schlüssel, Verbindungstest beim Anlegen, beim Ändern der Einstellungen und beim Reparieren.
- Werte **Neue Post**, **Zu erledigen**, **Fristen in 7 Tagen** und **Überfällig** aus `GET /api/v1/ich/zaehler` (DMS ab 0.148.0).
- Flow-Karten: Auslöser „Neue Post angekommen“ und „Frist wird fällig“ (in den nächsten 7 Tagen oder überfällig), Bedingung „Es liegt neue Post vor“.
- Abfrage im einstellbaren Abstand (Vorgabe 5 Minuten) mit `If-None-Match`: Bei unverändertem Stand kommt nur `304` ohne Daten.
- Schlüssel-Stufe „nur Zähler“ empfohlen, „nur lesen“ mit Hinweis, „lesen und schreiben“ abgelehnt.
- Verständliche Meldungen, u. a. für: DMS nicht erreichbar, Schlüssel ungültig oder abgelaufen, falsche Schlüssel-Stufe.
- Texte auf Deutsch und Englisch.
