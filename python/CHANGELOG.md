# Changelog

Änderungen des Python-Clients `ablago` je Version. Ein Release bekommt den Tag `python-v<version>` und landet auf [PyPI](https://pypi.org/project/ablago/).

## 0.5.1

API von Ablago 0.356.0 (automatischer Abgleich): nur Beschreibungen.

Nur Beschreibungen, Beispiele oder Einzelheiten geändert – keine neuen oder weggefallenen Routen, Objekte oder Felder.

## 0.5.0

API von Ablago 0.355.1 (automatischer Abgleich). Es fällt nichts weg. Einige Auswahlwerte in Antworten sind neu; der erzeugte Client bis 0.4.0 kennt sie nicht und kann solche Antworten nicht lesen – deshalb bitte aktualisieren, bevor Ablago 0.355.1 oder neuer läuft.

**Neue Auswahlwerte in Antworten**
- `herkunft` am Dokument: `link`
- `genauigkeit` am Datumsfeld: `jahr`
- `art` der Erkennung am Feld: `steuerangabe`
- `recht` am API-Schlüssel: `einliefern`
- `dialog` und `kern` bei Paket-Aktionen: `dms:belege-zip`
- `art` bei den Gründen der Klassifizierung: `werbung`

**Neue Routen**
- `GET /post/maildatei/{id}` – Stand einer eingelieferten E-Mail
- `GET /termine` – Termine eines Zeitraums
- `POST /geraete/koppeln` – Gerät koppeln: Code anfragen (ohne Anmeldung)
- `POST /geraete/koppeln/abholen` – Gerät koppeln: Schlüssel abholen (ohne Anmeldung)
- `POST /paketaktionen/laeufe/{lauf}/belege-zip` – Belege einer Mappe als ZIP (Kern-Dialog dms:belege-zip)
- `POST /pakete/wenn/{karte}` – Eigene Wenn-Karte auslösen (Pakete)
- `POST /post/maildatei` – E-Mail als Post einliefern

**Neue Objekte**
- `Angenommen`
- `Koppelcode`
- `KoppelnAbholen`
- `KoppelnAbholung`
- `KoppelnAnfrage`
- `MaildateiStand`
- `PaketWennAusloesen`
- `Termine`

**Neue Felder**
- `DokumentName`: `nachRegel`
- `Feld`: `abgleich`, `monatstag`, `uebernehmen`
- `Klassifizierung`: `keinTyp`
- `TypVorschlaege`: `stammdaten`
- `Volltext`: `textOhneKopf`

## 0.4.0

API von Ablago 0.353.0 (automatischer Abgleich). **Achtung: Es fällt etwas weg oder ändert sich** – Aufrufer prüfen.

**Neue Routen**
- `GET /betrieb/zustand` – Betriebszustand: Version, Pakete, Sicherung, Warnungen (nur Codes und Zahlen)
- `POST /typen/{id}/angebote/{paket}/{angebot}` – Angebot eines Pakets beim Ausfüllen abrufen
- `PUT /dokumente/{id}/name` – Dokument umbenennen

**Neue Objekte**
- `AngebotEingabe`
- `AngebotErgebnis`
- `Betriebszustand`
- `DokumentName`

**Neue Felder**
- `Dokument`: `nameOriginal`, `verkleinertDpi`
- `Feld`: `ausDatum`, `auswahlReihenfolge`, `genauigkeit`
- `Klassifizierung`: `gruende`, `schwelle`
- `Region`: `formate`
- `TypVorschlaege`: `angebote`

## 0.3.1

**Geändert:** README und Docstring von `AblagoClient` nennen den neuen Weg zu den API-Schlüsseln: **Mein Konto → Schnittstellen → API-Schlüssel** (seit Ablago 0.349, #57). Am Code ändert sich nichts.

## 0.3.0

**Neu:** `AblagoClient.betriebszustand()` mit `Betriebszustand`, `Paketstand`, `Sicherungsstand` und `Warnung` – Version von Ablago und der Pakete, Sicherung und Warnungen der Werkbank-Übersicht als Codes (`GET /api/v1/betrieb/zustand`, ab Ablago 0.349, motom001/dms#1822). Braucht einen Schlüssel der Stufe „Betriebszustand“. Für das Gerät „Ablago · System“ in Home Assistant (dms-clients#54). Es fällt nichts weg.

## 0.2.0

API von Ablago 0.304.3 (automatischer Abgleich). Es fällt nichts weg.

**Achtung:** Das Feld `herkunft` eines Dokuments kennt die neuen Werte `email` und `ordner`. Der erzeugte Teil `ablago.api` bis 0.1.2 kennt sie nicht und bricht beim Lesen solcher Dokumente ab – bitte auf 0.2.0 wechseln. Der handgeschriebene Teil (`AblagoClient`, Zähler, Gesundheit), den Home Assistant und Homey nutzen, ist nicht betroffen.

**Neue Felder**
- `Dokument`: `eingangFuer`
- `MappentypEingabe`: `mehrzahl`

## 0.1.2

API von Ablago 0.299.2 (automatischer Abgleich): nur Beschreibungen.

Nur Beschreibungen, Beispiele oder Einzelheiten geändert – keine neuen oder weggefallenen Routen, Objekte oder Felder.

## 0.1.1

API von Ablago 0.290.10 (automatischer Abgleich): nur Beschreibungen.

Nur Beschreibungen, Beispiele oder Einzelheiten geändert – keine neuen oder weggefallenen Routen, Objekte oder Felder.

## 0.1.0

Erste Fassung (#22).

- **Handschicht** `AblagoClient` auf aiohttp: `zaehler()` mit ETag/304 (Schlüssel „nur Zähler“ genügt) und `gesundheit()` ohne Schlüssel. Eigene aiohttp-Sitzung möglich, Umleitungen werden nicht verfolgt.
- **Fehler** `AblagoError`, `AblagoAuthError`, `AblagoConnectionError`, `AblagoSSLError`.
- **Vollständige API** `ablago.api` (Zusatz `[api]`), erzeugt aus der API-Beschreibung von Ablago 0.290.8.
