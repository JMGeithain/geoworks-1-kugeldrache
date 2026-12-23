# Kugeldrache für GeoWorks 1 – Version 1.0

*English edition: **Kugeldrache EN** (`KUGELDEN.GEO`), see [readme.txt](readme.txt).*

Der kleine Drache Funki spuckt Feuerkugeln auf verzauberte Mauersteine: ein
Kugel-und-Ziegel-Spiel mit 40 Leveln. Native 8086-Anwendung für das
Ensemble-1.2-Profil des [PC/GEOS 1 SDK](https://github.com/dnesbitt142/pcgeos-1-sdk-v2)
(GeoWorks 1.28). Name, Figuren, Burghof, Schriftzug, Level, Töne und Code sind eigene.

![Spiel in GeoWorks 1.28](docs/kugeldrache.gif)

Bedienung: [liesmich.txt](liesmich.txt).

## Technik

- 624 x 400 Pixel, ab etwa 1250 x 800 doppelt so groß.
- Bewegtes wird im Speicher zusammengesetzt und mit einem `GrDrawBitmap`
  gezeichnet; nur geänderte Rechtecke, deshalb flackert nichts.
- Der BIOS-Zähler (18,2 Hz) gibt den Takt, je Zählung zwei Schritte.
- Kugeln fliegen in 1/32 Pixel; die Schrägen der Dreiecke stehen im Verhältnis
  3:4:5, so bleibt auch das Abprallen ganzzahlig.
- Der Hintergrund (20 KB gepackt) liegt in einer eigenen, beim Start geladenen
  Ressource. Mit dem Flag „discarded“ liefert `MemLock` in GeoWorks 1.28 dafür 0.

| Datei | Inhalt |
|---|---|
| `app/kugeldr.nasm` | das Programm |
| `tools/levels.txt` | die Level als Textbilder – hier lassen sich neue zeichnen |
| `tools/model.c` | Rechenmodell der Kugeln: Level-Bot und Vergleich im Test |
| `tools/make_levels.py` | stellt die Steinhärte ein, schreibt `app/levels.inc` |
| `tools/make_art.py` | zeichnet alle Bilder |

## Bauen und testen

```sh
SDK=/pfad/zu/pcgeos-1-sdk-v2 sh build.sh        # out/KUGELDR.GEO, out/en/KUGELDEN.GEO
SDK=/pfad/zu/pcgeos-1-sdk-v2 sh tests/test.sh   # Emulator-Test (gcc, unicorn, pillow)
python3 tools/make_art.py && python3 tools/make_icon.py && python3 tools/make_levels.py
```

## Stand

Deutsche Fassung geprüft in GeoWorks 1.28 unter DOSBox 0.74 mit VGA 640x480:
Start, Karte, Zielen und Schießen mit der Maus, Menüs, Hilfe, Info, Spielstand,
Verlassen; auch mit 3000 Zyklen. Englische Fassung geprüft bei 800x600: Start
und Spiel mit der Tastatur. Im Emulator-Test: alle 40 Level mit der Lösung des
Bots, jede Kugel Schritt für Schritt gegen das Rechenmodell, Teilbilder gegen
vollständiges Neuzeichnen, das doppelt große Bild. Noch nicht in GeoWorks
geprüft: die 64K-Treiber, der Klang und der Start aus dem GeoManager.

## Lizenz

Apache-Lizenz 2.0, Copyright 2026 Johannes Möller.
