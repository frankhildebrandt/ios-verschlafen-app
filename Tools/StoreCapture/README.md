# Aufnahmen für den App Store

Das Hilfsprogramm zeigt die SwiftUI-Ansichten der App mit Beispieldaten. Der Simulator verwendet eine eigene Bundle-ID, eine Weckerliste im Speicher und ein Gerät ohne Zugriff auf AlarmKit. Das Schrittbeispiel zeigt 73 von 100 Schritten. Diese Änderungen betreffen nur eine temporäre Kopie des Projekts.

## Vorschau bauen

Wähle einen iPhone-Simulator mit 1206 × 2622 Pixeln, z. B. ein iPhone 17 Pro. Übergib seine Kennung als `SIMULATOR_UDID`. Von der Projektwurzel aus baut der folgende Aufruf die Vorschau.

```sh
WORK_DIR="$(mktemp -d)"
bash Tools/StoreCapture/prepare.sh "$WORK_DIR/source" "$SIMULATOR_UDID" "$WORK_DIR/derived"
```

Die App liegt unter `$WORK_DIR/derived/Build/Products/Debug-iphonesimulator/Verschlafen.app`. Installiere sie auf dem gewählten Simulator und verwende die Bundle-ID `io.hildebrandt.verschlafen.storepreview`. Die Startargumente `Screen=compact` und `SilentPreviews` öffnen die Übersicht mit der kleinen Systemschrift und schalten Songvorschauen in diesem Simulatorlauf stumm.

## Motive

Lege die vollständigen Bildschirmaufnahmen ohne Geräterahmen in einem eigenen Ordner ab.

| Datei | Startargument und Ansicht |
| --- | --- |
| `compact.png` | `Screen=compact`, Übersicht mit zwei aktiven Weckern |
| `math.png` | `Screen=math`, erste von zwei Rechenaufgaben |
| `steps.png` | `Screen=steps`, aktiver Schrittzähler |
| `snooze.png` | `Screen=snooze`, laufende Snooze-Pause |
| `captcha.png` | `Screen=captcha`, Aufgabe mit Schüttelhinweis |
| `weekend.png` | `Screen=compact`, Wochenendwecker öffnen, die beiden Uhrzeiten und die Wochentage im Bild lassen |
| `holidays.png` | `Screen=holidays`, Urlaub mit drei verschiedenen Regeln |
| `songs.png` | `Screen=compact` und `SilentPreviews`, Wochenendwecker öffnen, zu den Wecksongs scrollen und „Fenster auf“ vorhören |

Die Beispieltermine liegen relativ zum Aufnahmetag. Zeiten, Aufgaben und Codes können sich zwischen zwei Aufnahmen unterscheiden.

## Store-Format

```sh
swift Tools/StoreCapture/Compose.swift "$CAPTURE_DIR"
```

Der Befehl erzeugt die acht nummerierten Dateien in [AppStore/Screenshots/de-DE](../../AppStore/Screenshots/de-DE). Die Ausgabe besteht aus undurchsichtigen sRGB-PNGs im Format 1206 × 2622. Vor dem Hochladen die Texte und die sichtbaren Bedienelemente prüfen. Den Release immer aus dem ursprünglichen Xcode-Projekt archivieren.
