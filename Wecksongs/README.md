# Wecksongs

Die drei empfangenen WAV-Dateien liegen lokal in diesem Ordner, jeweils in Stereo mit 48 kHz und 24 Bit. Sie bleiben außerhalb von Git und dem iPhone-Paket. Die fertigen App-Dateien sind in [Verschlafen/Sounds](../Verschlafen/Sounds) enthalten.

Die Übertragung lässt sich im Projektverzeichnis mit `shasum -a 256 -c Wecksongs/SHA256SUMS.txt` gegen die Prüfsummen vom Produktions-Mac prüfen.

## App-Dateien bei Bedarf neu erzeugen

Die folgenden Befehle verwenden FFmpeg und ffprobe. Sie erstellen den ganzen Song als Stereo-AAC für den Player in der App und als Mono-WAV mit 44,1 kHz und 16 Bit für den Sperrbildschirm. Die Werte für Start und Länge in Sekunden gelten nur für den optionalen kurzen Ausschnitt. Die App plant die nächsten Reserven für die hier verwendeten Aufnahmen von sechs Minuten Länge.

```sh
python3 Tools/wecksongs.py apricotSky Wecksongs/01-Aprikosenhimmel.wav --start 0.065 --length 23.23
python3 Tools/wecksongs.py openWindow Wecksongs/02-Fenster-auf.wav --start 0 --length 24.68
python3 Tools/wecksongs.py outOfBed Wecksongs/03-Raus-aus-den-Federn.wav --start 1.055 --length 23.53
```
