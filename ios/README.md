# Ablago für iPhone und iPad

**Deutsch** · [English](README.en.md)

Die App für dein eigenes [Ablago](https://github.com/motom001/dms): Briefe scannen, aus anderen Apps teilen, unterwegs etwas finden oder vorzeigen und Aufgaben abhaken. Für alles andere, etwa Mappenarten und Einstellungen, ist Ablago im Browser da.

> **Stand:** erste Version zum Ausprobieren. Sie kommt über TestFlight, danach in den App Store ([#81](https://github.com/motom001/dms-clients/issues/81)).

![Start mit neuer Post, Suche nach einer Seriennummer und die gefundene Mappe (erfundene Beispieldaten)](bilder/app-de.jpg)

## Voraussetzungen

- **iPhone oder iPad ab iOS 17.**
- **Ablago ab 0.355.0**, vom Gerät aus erreichbar: mit `https://` von überall oder mit `http://` nur im Heimnetz (zum Beispiel `192.168.…`, `….fritz.box`, `….home.arpa`) und über ein VPN. Über das Internet verbindet sich die App nie unverschlüsselt.

## Verbinden

1. Öffne Ablago am Computer im Browser: **Mein Konto → Meine Geräte → Neues Gerät verbinden → iPhone und iPad**, dann weiter, bis der QR-Code erscheint.
2. Tipp in der App auf **QR-Code scannen** und halt das iPhone darauf.
3. Im Browser fragt Ablago, ob das dein iPhone ist. Steht auf beiden dieselbe Zahl, wähl **Ja, verbinden**. Ein älteres Ablago kennt das noch nicht: Dann zeigt die App einen kurzen Code, den du im Browser eingibst.
4. Zum Schluss fragt die App, ob sie sich sperren soll, und nach der Kamera.

Ohne QR-Code geht es über **Adresse eintippen**. Das ist die Adresse, die im Browser oben steht. Kennt dein Ablago das iPhone noch nicht, wähl dort **Mit API-Schlüssel verbinden** und leg unter **Mein Konto → API-Schlüssel** einen mit der Stufe „lesen und schreiben“ an.

Mit **Mit Beispieldaten umsehen** siehst du die App ganz ohne Ablago.

## Briefe fotografieren

Leg die Seite hin und halt das iPhone darüber. Die App findet das Blatt und löst selbst aus, sobald es ganz im Bild, gerade, nah genug und hell genug liegt; mit dem Knopf geht es auch von Hand. Ist es zu dunkel, bietet sie an, das Licht einzuschalten.

- **Schärfe:** Je Seite entstehen mehrere Bilder, das schärfste bleibt. Ist der Text trotzdem schwer zu lesen, bietet die App gleich **Noch mal** an.
- **Licht:** Schatten gleicht sie im Hintergrund aus, während du weiterfotografierst. Wird die Seite dadurch nicht besser lesbar, bleibt das ursprüngliche Bild.
- **Nachsehen:** Nach **Fertig** siehst du alle Seiten. Tipp auf eine, um sie zu drehen, zu löschen oder ohne Zuschnitt und mit ursprünglichem Licht zu nehmen. **In Neue Post legen** schickt den Brief los.
- **Foto:** Unten auf **Foto** umgestellt, kommt das ganze Bild ohne Zuschnitt mit, zum Beispiel für ein Typenschild. Dann löst nur der Knopf aus.

![Rückfrage bei einer unscharfen Seite, alle Seiten des Briefs, eine Seite mit ausgeglichenem Licht (erfundene Beispieldaten)](bilder/scan-de.jpg)

Alles davon rechnet das iPhone selbst. Wirst du unterbrochen, liegt der Brief auf dem Start zum Weitermachen. Beim ersten Brief erinnert die Kamera einmal daran, Falze glatt zu streichen.

## PDF mit Passwort

Teilst du ein geschütztes PDF mit Ablago oder wählst es in der App aus, fragt sie nach dem Passwort. Geprüft wird es auf dem iPhone, dann geht es nur an dein Ablago, damit es das Dokument lesen kann. Mit **Für weitere Dokumente merken** speichert Ablago es verschlüsselt in deinem Konto; beim nächsten PDF lässt du das Feld leer. Das PDF selbst bleibt unverändert, und auf dem iPhone bleibt das Passwort nicht.

## Ohne Verbindung

Jeder Brief liegt zuerst sicher auf dem iPhone, auch eine Datei aus dem Teilen-Menü, wenn Ablago gerade nicht erreichbar ist.

- **Beim Fotografieren:** Die Kamera sagt gleich, dass der Brief sicher auf dem iPhone bleibt und später rausgeht.
- **App offen:** Sie versucht es von selbst wieder, sobald Netz da ist und Ablago antwortet.
- **App verlassen oder iPhone gesperrt:** Was schon gesendet wird, sendet iOS weiter. Was noch auf eine Verbindung wartet, geht beim nächsten Öffnen raus.
- **App im App-Umschalter beendet:** Dann hört iOS auf zu senden, und es geht beim nächsten Öffnen weiter.

## Favoriten offline

Mit **Favoriten offline dabei** (beim Einrichten, unter **Favoriten** oder in den Einstellungen) liegen deine Favoriten samt Dokumenten auf dem iPhone. Ohne Verbindung kannst du sie ansehen, darin suchen und Dokumente vorzeigen; ändern und teilen geht wieder mit Verbindung.

- Offline öffnen sie sich nur mit Face ID, Touch ID oder Gerätecode. Ohne Gerätecode gibt es sie nicht.
- Unter **Auf diesem iPhone → Offline dabei** steht, was auf dem iPhone liegt, wie groß es ist und von wann. Dort löschst du es auch.
- Meldest du das iPhone in Ablago ab, löscht die App die Mappen, sobald sie wieder Verbindung hat. Bis dahin schützt sie der Gerätecode.

## Mehrere Ablagen

Büro und Privat, oder deine Ablage und die deiner Eltern: Tipp auf dein Bild und dann auf **Weitere Ablage verbinden**. Du arbeitest immer in genau einer, ihr Name steht unter dem Titel. Dort wechselst du auch.

- Neues in einer anderen Ablage zeigt eine Zahl an deinem Bild, Stand vom letzten Öffnen der App. Nach dem Wechsel ist es markiert.
- An Fristen erinnert das iPhone aus allen Ablagen. **Auf diesem iPhone → Mitteilungen → Auch aus der anderen Ablage melden** schaltet das ab.
- Beim Teilen aus anderen Apps wählst du die Ablage.
- Jede Ablage hat eigene Zugangsdaten, wartende Briefe und Offline-Mappen. **Trennen** entfernt nur die, in der du gerade bist.

## Neue Post zuordnen

Tipp auf einen Brief in **Neue Post**, auf dem Start oder in **Zu erledigen**. Oben stehen die erste Seite und **Das hat Ablago erkannt**: Absender, Datum, Betrag und Nummern.

- **Zuordnen** zeigt zuerst den Vorschlag von Ablago mit seinem Grund, dann deine Favoriten. Oben suchst du jede andere Mappe. **In „…“ ablegen** legt die Dokumente in die Mappe, wie **Zuordnen** im Browser.
- **Nur erledigt, ohne Mappe** für Briefe, die nirgends hingehören. Über die Suche findest du sie weiter.
- Nach dem Fotografieren führt **Zuordnen** gleich zum Brief. Neue Mappen legst du im Browser an. Ohne Verbindung geht Zuordnen nicht.

## Aufgaben und Fristen

- **Erledigt:** Die Aufgabe verschwindet sofort, und ein paar Sekunden lang kannst du unten **Rückgängig** tippen. Erst danach erfährt Ablago davon, oder sofort, wenn du die App verlässt. Mit VoiceOver bleibt mehr Zeit.
- **Erinnern:** Sieht die App zum ersten Mal eine Frist, fragt sie auf dem Start, ob sie dich vorher erinnern soll. Erst nach **Ja, erinnern** fragt iOS nach Mitteilungen; **Nein danke** fragt nicht wieder. Einschalten und ausschalten geht im Benutzermenü (dein Bild oben rechts) unter **Auf diesem iPhone → Mitteilungen**. Dort gibt es auch eine Zahl am App-Symbol; sie zeigt den Stand vom letzten Öffnen.
- Erinnert wird drei Tage vor der Frist um 9 Uhr, ist das schon vorbei, am Tag selbst. Das iPhone plant die Erinnerungen selbst, ohne Push über Apple. Abgehakte und verschobene Fristen fallen beim nächsten Laden weg.
- Tippst du auf eine Erinnerung, öffnet sich die Mappe mit der Aufgabe, auch aus einer anderen Ablage.

## Was die App in Ablago darf

Der Zugang hat die Stufe **„lesen und schreiben“**: Die App sieht und ändert, was du selbst siehst und ändern darfst. Weniger reicht nicht, denn mit „nur lesen“ gibt es kein Scannen und kein Abhaken, und mit „Post einliefern“ keine Suche. Gelöscht wird nichts; verwerfen lässt sich nur Post, die gerade erst angelegt wurde.

**Trennen:** in Ablago unter **Mein Konto → Meine Geräte**, das wirkt sofort, auch wenn das iPhone weg ist. In der App löscht **Dieses iPhone trennen** Adresse, Schlüssel, wartende Post und Offline-Mappen vom Gerät.

## Datenschutz

- Die App spricht nur mit deinem Ablago. Keine Telemetrie, keine Werbung, keine Dienste von anderen.
- Der Schlüssel liegt im Schlüsselbund dieses Geräts und wandert nicht in Backups oder auf andere Geräte. Nur solange ein Brief gesendet wird, kennt ihn auch der Dienst von iOS, der das im Hintergrund übernimmt.
- Dokumente lädt die App erst beim Öffnen. Auf dem Gerät bleibt nur Post, die noch nicht verschickt ist, und auf Wunsch deine Favoriten. Beides verschlüsselt iOS; die Favoriten sind bei gesperrtem iPhone nicht lesbar und fehlen in Backups.
- Erinnerungen an Fristen sagen nur „Eine Frist läuft ab“, ohne Brief und Betrag, weil sie auch auf dem gesperrten iPhone erscheinen. Mit Titel zeigt die App sie nur, wenn du das unter **Auf diesem iPhone → Was Ablago außerhalb der App zeigt** wählst.
- Beim Wechsel in eine andere App verdeckt sie den Inhalt. Öffnen lässt sie sich nur mit Face ID, Touch ID oder Gerätecode; das kannst du in den Einstellungen der App ausschalten.

## Entwickeln

Die App braucht nichts außer Xcode ab Version 27, auch keine fremden Pakete.

| Ordner | Inhalt |
| --- | --- |
| `Core/` | Swift-Paket `AblagoCore`: Adresse, Schnittstelle, Einliefern, Beispieldaten. Ohne Oberfläche, Tests laufen auch unter Linux |
| `App/` | die App (SwiftUI) |
| `Share/` | Erweiterung für das Teilen-Menü |
| `Shared/` | was App und Erweiterung teilen: Farben, Schlüsselbund, Ordner für wartende Post, Texte |
| `UITests/` | geht mit den Beispieldaten durch die App und macht Bildschirmfotos |
| `Config/` | Version, Rechte und Einstellungen für Xcode |

```sh
cd ios/Core && swift test          # Logik
cd ios && scripts/check-texts.py   # jeder Text auf Deutsch und Englisch?
open ios/Ablago.xcodeproj          # App im Simulator starten
```

Alle Texte stehen in `Shared/Localizable.xcstrings`. Der Workflow „iOS“ prüft die Logik gegen ein echtes Ablago, baut die App und legt die Bildschirmfotos als Artefakt ab.

### Neue Version und TestFlight

Version in `VERSION` und `Config/Base.xcconfig` erhöhen, Abschnitt in `CHANGELOG.md` schreiben, mergen. Danach entsteht das Release `ios-v…`, und der Workflow „iOS: TestFlight“ baut, signiert und lädt hoch. Von Hand geht es unter **Actions → iOS: TestFlight → Run workflow**.

Einmalig anzulegen ist dafür im Entwicklerkonto von Apple:

- die App Group `group.app.ablago.clients.ios`,
- die App-IDs `app.ablago.clients.ios` und `app.ablago.clients.ios.share`, beide mit der Fähigkeit **App Groups** und dieser Gruppe,
- die App in App Store Connect mit der ersten der beiden App-IDs.

Dazu kommt die GitHub-Umgebung `testflight`, nur für den Branch `main`, mit diesen Secrets:

| Secret | Inhalt |
| --- | --- |
| `APPLE_API_KEY` | Inhalt der Datei `AuthKey_….p8` (App Store Connect → Benutzer und Zugriff → Integrationen, Team-Schlüssel mit der Rolle „Admin“) |
| `APPLE_KEY_ID` | Schlüssel-ID |
| `APPLE_ISSUER_ID` | Aussteller-ID |
| `APPLE_TEAM_ID` | Team-ID aus dem Entwicklerkonto |

Zertifikat und Profile verwaltet Apple selbst, hier liegt keins davon.
