<img src="Verschlafen/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="80" height="80" alt="Schlafende Eule mit Zifferblatt">

# Verschlafen

[Website](https://frankhildebrandt.github.io/ios-verschlafen-app/) · [Support](https://frankhildebrandt.github.io/ios-verschlafen-app/support/) · [Datenschutz](https://frankhildebrandt.github.io/ios-verschlafen-app/datenschutz/)

[Deutsche App-Store-Texte und Screenshots](AppStore/) · [Aufnahmen im Simulator vorbereiten](Tools/StoreCapture/)

Ein deutschsprachiger Wecker für das iPhone ab iOS 26. Du bestimmst, wann du aufwachen möchtest und wie lange du höchstens schlummern darfst. Zum Ausschalten löst du ein Rätsel oder gehst mit deinem iPhone zum Beispiel 100 Schritte.

<p>
  <img src="docs/Wecker.png" width="30%" alt="Übersicht mit zwei Weckern und nächster Weckzeit">
  <img src="docs/Einstellen.png" width="30%" alt="Weckzeit und Verschlafzeit für das Wochenende einstellen">
  <img src="docs/Raetsel.png" width="30%" alt="Lautlose Captcha-Übung mit eigener Tastatur">
</p>

## Einmal auf dem iPhone ausprobieren

1. Öffne **Schutz → Wecker erlauben** und bestätige die iOS-Abfrage. Falls du die Freigabe abgelehnt hast, führt dich das Feld zu den Einstellungen.
2. Wähle zum Beispiel **Mathe → Leicht → 1 Runde**. Mit **Rätsel ausprobieren** kannst du lautlos üben.
3. Für einen hörbaren Test wähle unter **Testton** einen Weckton oder Song und tippe auf **Echten Wecker testen → Testwecker stellen**. Der Testwecker klingelt in ein bis zwei Minuten. Schalte das iPhone auf lautlos und sperre das Display. Prüfe vorher die Lautstärke für Klingel- und Hinweistöne und für Medien.
4. Für den Songtest lass das iPhone nach dem ersten Ton sechs Minuten lang gesperrt. Der Testwecker lässt dir bei einem Song sieben Minuten bis zur Verschlafzeit, bei einem kurzen Ton eine Minute.
5. Tippe beim Klingeln vor der Verschlafzeit auf **Stopp**. Der Testwecker pausiert für höchstens eine Minute. Ab der Verschlafzeit fordert die App nach **Stopp** einen neuen Weckruf für zwei Sekunden später an.
6. Schließe die gewählte Weckaufgabe ab. Der einmalige Testwecker schaltet sich aus und seine Folgealarme werden entfernt.

## Schütteln und Schritte einrichten

Für einen **vorhandenen Wecker** tippst du unter **Meine Wecker** auf seine Uhrzeit und scrollst zu **Verschlafschutz**. Speichere Änderungen mit dem Haken. Unter **Schutz → Standard für neue Wecker** legst du die Vorgaben für neue Wecker und Testwecker fest. Bisher gespeicherte Wecker behalten ihre eigene Auswahl.

- **Schütteln für Snooze** ergänzt die Snooze-Taste. Schüttle das iPhone zwei- bis dreimal zügig hin und her. Unter **Bewegung testen** kannst du die Geste lautlos üben. Auf einem iPhone mit Beschleunigungssensor nutzt die Übung dieselbe Erkennung wie bei gesperrtem Display.
- **Bei gesperrtem iPhone** genügt für Snooze ein Druck auf **Stopp**. Das funktioniert unabhängig von der Bewegungserkennung. Wenn iOS eine Gerätetaste als Stopp meldet, gilt dieselbe Regel. Läuft der Weckton der App beim erneuten Sperren weiter und ist Schütteln aktiviert, kannst du auch direkt schütteln.
- Der **erste Systemalarm** kann klingeln, während Verschlafen pausiert. [Apple erklärt, wann eine App Bewegungsdaten im Hintergrund empfangen kann](https://developer.apple.com/forums/thread/841001). Schütteln allein weckt eine pausierte App nicht. Bei fehlenden Sensordaten oder mehreren gleichzeitig aktiven Weckern öffnest du die Weckansicht. Nach Erreichen der Verschlafzeit bleibt nur die Weckaufgabe.
- **Ausschalten → Schritte** verlangt das ausgewählte Schrittziel. Standard sind 100 Schritte. Wählbar sind 50, 100, 150, 200 oder 300. Wähle **Rätsel oder Schritte**, wenn du dich beim Aufwachen entscheiden möchtest. Bei **Rätsel** allein schalten Schritte den Wecker nicht aus.
- Erlaube bei der ersten Auswahl des Schrittzählers **Bewegung & Fitness**. Die App zählt ab dem ersten Klingeln dieses Weckers und zeigt den Fortschritt an. Wenn der Sensor nicht verfügbar ist oder der Zugriff fehlt, musst du als Ersatz das Rätsel lösen.
- Die App prüft den Schrittstand nach „Stopp“ und beim Öffnen erneut. Bei einer vom System angehaltenen App können Aktualisierungen verzögert eintreffen. Öffne bei Bedarf die App mit dem iPhone in der Hand. [Apple beschreibt die Schrittzählung und Hintergrundausführung](https://developer.apple.com/documentation/coremotion/cmpedometer/startupdates%28from%3Awithhandler%3A%29).

## Eigene Wecker

Tippe in **Wecker** auf **+** oder wähle eine Vorlage aus dem [Schnellstart](docs/Start.png). Tippe oberhalb des Zeitrads abwechselnd auf **Weckzeit** und **Verschlafzeit**. Beim Verstellen der Weckzeit wandert die Verschlafzeit zunächst im gleichen Abstand mit. Ändere sie danach bei Bedarf separat. Speichere mit dem Haken rechts oben.

- **Snooze** ist pro Wecker einstellbar. Die Apple-Taste **Stopp** startet dieselbe Pause wie die Snooze-Taste in der App. Bei fünf Minuten Snooze und Verschlafzeit um 07:20 Uhr klingelt der Wecker nach einem Stopp um 07:10 Uhr um 07:15 Uhr wieder. Drückst du um 07:18 Uhr, endet die Pause schon um 07:20 Uhr. Ein weiterer Stopp während der laufenden Pause verlängert sie nicht. Du kannst das Rätsel in der Pause vorzeitig lösen.
- **Gleiche Zeiten** oder **Snooze → Aus** sperren Snooze sofort. Bei einer früheren Verschlafzeit gilt der Folgetag, etwa von 23:55 Uhr bis 00:10 Uhr.
- **Wiederholung** bietet Arbeitstage, Wochenende, täglich, einzelne Wochentage oder ein festes Datum. Halte einen Wecker gedrückt, um ihn zu duplizieren, zu bearbeiten oder zu löschen.
- **Urlaub** verwaltet mehrere Zeiträume inklusive erstem und letztem Tag. Für jeden wiederkehrenden Wecker wählst du **Pausieren**, **Weiterklingeln** oder **Nur im Urlaub**. So kann der Arbeitswecker pausieren und ein späterer Urlaubswecker übernehmen. Einmalige Wecker gelten auch im Urlaub.
- **Weckrätsel** bietet Mathe, Captcha, Zahlenfolge oder eine zufällige Auswahl. Wähle einen von drei Schwierigkeitsgraden und eine bis fünf Runden. Bei mehreren fälligen Weckern gilt für jeden seine eigene Aufgabe.
- **Weckton** bietet die kurzen Melodien Morgenlicht, Waldglocken und Aufbruch. Darunter findest du die Wecksongs.

## Wecksongs

Tippe beim Bearbeiten eines Weckers unter [Wecksongs](docs/Wecksongs.png) auf den Titel. Wähle darunter bei **Sperrbildschirm** entweder **Ganzer Song** (Standard) oder **Ausschnitt**. Der Haken oben speichert deine Auswahl. Öffne Verschlafen nach dem Update einmal, damit iOS auch für vorhandene Songwecker die vollständige Aufnahme erhält.

Mit ▶ kannst du beide Fassungen vorhören und im Song springen, ohne die Einstellung des Weckers zu ändern. Beim Sperren läuft die Vorschau des ganzen Songs einmal bis zum Ende. Mit ■ oder durch Schließen des Editors beendest du sie vorher.

- [Aprikosenhimmel](Verschlafen/Sounds/apricotSky.m4a) für einen sanften Start
- [Fenster auf](Verschlafen/Sounds/openWindow.m4a) für einen beschwingten Morgen
- [Raus aus den Federn](Verschlafen/Sounds/outOfBed.m4a) für mehr Energie

Alle drei Titel wurden mit YuE2 3B BF16 lokal im Music Generator erstellt, jeweils mit der regulären Maximallänge von sechs Minuten und ohne erweiterten Modus. Als [eigenen Alarmton](https://developer.apple.com/videos/play/wwdc2025/230/) erhält iOS die ausgewählte WAV-Datei. Apple gibt für die Wiedergabe mit gesperrtem Display keine Mindestdauer an. Falls iOS den Song auf deinem Gerät kürzt oder einen anderen Ton abspielt, kannst du den kurzen Ausschnitt wählen. Beim Öffnen der Weckansicht startet die vollständige Stereoaufnahme von vorn und wiederholt sich bis zum Schlummern oder zum Abschluss der Aufgabe. Alle Audiodateien liegen lokal auf dem iPhone.

**Die Verschlafzeit hat Vorrang.** Bei 07:00 Uhr Weckzeit und 07:03 Uhr Verschlafzeit klingelt es schon nach drei Minuten erneut. Für einen vollständigen ersten Durchlauf wähle z. B. 07:07 Uhr. Sind beide Zeiten gleich, ist Snooze von Beginn an gesperrt und es gibt keinen zweiten Termin innerhalb des Songs.

## Was iOS übernimmt

[Apple AlarmKit](https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit) liefert die geplanten Alarme auch bei gesperrtem Display, Lautlos und Fokus. Die App muss dafür nicht geöffnet bleiben. Nach dem Öffnen des Rätsels spielt die App den Weckton in einer Schleife. Die [Audiowiedergabe im Hintergrund](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playback) erlaubt, dass der Ton beim erneuten Sperren weiterläuft.

**Die Verschlafzeit bleibt unabhängig von Snooze bei iOS eingetragen.** Solange du schlummern darfst, gibt es keine kurzen Reservealarme vor diesem Zeitpunkt. Meldet iOS „Stopp“ verspätet oder kann es den Snooze-Termin nicht eintragen, bleibt der Weckruf zur Verschlafzeit bestehen.

**Ab der Verschlafzeit** oder bei ausgeschaltetem Snooze fordert Verschlafen nach „Stopp“ einen neuen Weckruf für zwei Sekunden später an. Ein früherer Termin hat Vorrang. Zusätzlich plant die App nach Möglichkeit Reserven ein. Bei kurzen Tönen und Ausschnitten folgen sie nach fünf und fünfzehn Sekunden, bei ganzen Songs frühestens nach sechs Minuten und fünf Sekunden. Wann der Ton tatsächlich startet, entscheidet iOS. Solange eine Aufgabe offen ist, sind Änderungen an den Weckern gesperrt.

Verstecke Verschlafen nicht und aktiviere keine zusätzliche Face-ID-Sperre für die App. Apple weist darauf hin, dass solche Apps keine zuverlässigen Wecker auslösen. Bei zeitgleichen Alarmen entscheidet iOS über die Reihenfolge. [Apple beantwortet Fragen zu AlarmKit](https://developer.apple.com/forums/thread/797158).

Normale Wochenpläne wiederholt iOS selbst. Bei Urlaubsausnahmen plant die App abhängig vom verfügbaren Platz bis zu 20 passende Termine pro Wecker vor. **Schutz** zeigt an, wie weit der Plan reicht. Die App aktualisiert ihn beim Öffnen, bei Änderungen und nach Möglichkeit im Hintergrund. Öffne sie nach einem Zeitzonenwechsel oder längerer Pause und prüfe vor dem angezeigten letzten Termin den nächsten Wecker.

## Projekt und Tests

Die öffentliche [Website](website/) verwendet Astro. Für einen lokalen Build mit Node.js 24 im Verzeichnis `website/` nacheinander `npm ci`, `npm run build` und `npm run check` ausführen. Die [Pages-Konfiguration](.github/workflows/pages.yml) veröffentlicht nur den Inhalt von `website/dist/`. Die Hörproben verwenden die kurzen Ausschnitte aus der App.

Öffne [Verschlafen.xcodeproj](Verschlafen.xcodeproj) in Xcode und wähle das Schema **Verschlafen**. Für die Installation auf einem iPhone ist automatische Signierung mit dem persönlichen Entwicklerteam und der Bundle-ID `io.hildebrandt.verschlafen` eingerichtet. Das Projekt wurde mit Xcode 27.2 gebaut. Eine Entwicklungsinstallation muss vor Ablauf des verwendeten Profils neu signiert werden.

Die App verwendet SwiftUI, AlarmKit, AVFoundation, UIKit und [Core Motion](https://developer.apple.com/documentation/coremotion/cmpedometer). Wecker, Urlaubszeiten und offene Aufgaben bleiben lokal im App-Speicher. Die App speichert weder Schrittzahlen noch Beschleunigungsdaten. Es gibt keine Anmeldung, keinen Server und keine externen Paketabhängigkeiten.

- `swift test` im Projektordner prüft unter anderem Kalenderregeln, Zeitumstellungen, Snooze-Grenzen, Rätsel und die Wiederherstellung nach einem Neustart.
- **⌘U** in Xcode prüft auf einem iOS-Simulator zusätzlich die App-Konfiguration, den Parallax-Effekt, das Beenden der Bewegungserkennung und die Audiodateien. Bei erteilter Weckerfreigabe prüfen die Integrationstests die Anmeldung der drei langen Töne und die von AlarmKit bestätigten Folgetermine nach „Stopp“ vor und ab der Verschlafzeit. Die Testtermine liegen in der Zukunft und werden danach entfernt. Prüfe den tatsächlichen Klang, die Spieldauer und die Erkennung von Schütteln und Schritten bei gesperrtem Bildschirm auf dem iPhone.
- `python3 Tools/tones.py` erzeugt die drei kurzen Melodien neu. Die [Bilder und Prompts](docs/Gestaltung.md) dokumentieren die Gestaltung der Eule.
- [Tools/wecksongs.py](Tools/wecksongs.py) verwendet FFmpeg und ffprobe, um die vollständige Aufnahme als Stereo-AAC für die App und Mono-WAV für AlarmKit zu speichern. Nur der separate Ausschnitt wird ein- und ausgeblendet und in der Lautstärke angepasst. Die [Importanleitung](Wecksongs/README.md) nennt die verwendeten Zeitmarken.
