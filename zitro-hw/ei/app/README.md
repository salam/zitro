# Zitro Ei als iPhone-App

Simuliert das Ei aus `../docs/software-study`: Gehäuse, drei Knöpfe, Schieber, Lampen, Vibration und der runde Bildschirm mit 466 × 466 Pixeln. Gedacht zum Ausprobieren über mehrere Tage: Welche Apps sind nützlich?

Alles ist in Swift nachgebaut, die Firmware läuft nicht mit.

## Bedienung

| | Klick | Halten |
|---|---|---|
| Blauer Knopf (A) | auswählen | sprechen |
| Rechts (B) | weiter | Menü |
| Links (C) | zurück | Startbild (auf dem Startbild: zuletzt benutzt) |
| Beide oben | Schnellzugriff: Ton, Netz, 5 Minuten, Sperren | Sperren |
| Finger auf dem Glas | antippen | Rad mit dem, was hier passt |
| Zwei Finger auf der Karte | zoomen | |

Schieber unten links: Mikrofon bleibt an. Nach einer Pause weckt der erste Druck nur auf.
Beim Zeichnen wechseln die Seitenknöpfe die Farbe.
Aus dem Schwarz weckt jeder der drei Knöpfe; dieser Druck macht sonst nichts.

Ansicht: «Vorne», «Hinten» oder «Am Hals». Auf dem Tisch dreht auch ein Finger neben dem Gehäuse. Am Hals sieht man das Ei von oben über einem Strickpulli, wie man es selbst trägt: Es steht auf dem Kopf, darum dreht sich das Bild. «Weiter» ist der Knopf, der dann rechts unten liegt, «zurück» der links unten, sprechen geht oben.

Um das Ei herum: Netz wählen (Balken oben links), Originalgrösse, Daumen hoch oder runter, Tagebuch (mit CSV-Export), alle 88 Bilder der Studie.
Zahnrad › «Daten holen und verbinden»: Importe, Preise, MATI-Board.

## Was echt ist

- Wetter (Open-Meteo), Abfahrten und Verbindungen (transport.opendata.ch), Wikipedia, Websites, Wechselkurse (frankfurter.dev), Feiertage und Schulferien aller Kantone (openholidaysapi.org)
- Fragen an die KI (Apple Intelligence oder eigener Schlüssel). Die letzten vier Fragen mit Antwort gehen als Zusammenhang mit, auch die zu Skizzen, Boards, Nachrichten und zum Bildschirm (dort mit dem Text, um den es ging, Bilder nicht nochmals). Bedingung: nie mehr als 90 Sekunden Pause zwischen dem Ende einer Antwort und der nächsten Frage; das Vorlesen zählt nicht zur Pause. Der Verlauf liegt nur im Arbeitsspeicher und wird beim Umschalten des Kinderschutzes gelöscht.
- Tenor.news: sechs Ausgaben zum Lesen, dazu die Aufnahme (`…/api/audio.php`). Gibt es keine, liest das Ei selbst; mit Kinderfilter immer.
- Podcasts (Apple-Verzeichnis, OPML), Radio (SRG, radio-browser.info), Hörbücher (LibriVox), Bücher (Gutenberg, EPUB, TXT)
- Ladenpreise von FoodAlly (Migros, Coop, Lidl, Aldi, Denner), ohne Schlüssel, 100 Fragen am Tag und Adresse. Aktionen mit Schlüssel: im Zahnrad eintragen oder `FOODALLY_KEY=…` einfügen; er liegt im Schlüsselbund. Dazu Open Prices und Open Food Facts (ODbL).
- Bank: eigene Auszüge als camt.053, MT940 oder CSV. Sie bleiben verschlüsselt auf dem iPhone.
- MATI: Board anlegen, per QR-Code einladen, Notizen schreiben, ergänzen, abhaken, färben, verschieben, löschen und zurückholen, Skizzen anheften, Notizblock, Neues seit dem letzten Mal, Fragen zum Board. Live-Video geht nicht, nur Standbilder. MATI vergisst ein Board, wenn es niemand offen hat; das Ei behält eine Kopie.
- Skizzen: Die KI sieht sie (Fragen dazu) und macht daraus Foto, Aquarell, Comic, Symbol, Knete oder Bauplan (`Sources/Atelier.swift`, OpenAI `images/edits`). Braucht den KI-Schlüssel und kostet pro Bild.
- Kalender, Erinnerungen, Kontakte, Musik-App, Wecker (auch bei geschlossener App), Tickets
- 2FA-Codes: hinter einer eigenen PIN (4 Ziffern, wird beim ersten Öffnen festgelegt). Die Liste zeigt nur Namen; antippen oder «Code für GitHub» zeigt einen Code. Sperrt sich beim Verlassen, beim dunklen Bildschirm und beim App-Wechsel; nach 5 falschen PINs Wartezeit. PIN vergessen heisst: Konten löschen und neu einrichten. Import: QR-Code (Kamera des iPhones oder Bild), `otpauth://`, Google Authenticator («Konten übertragen»), 2FAS und Aegis ohne Passwort. Authy hat keinen Export. Steam und Zähler-Codes (HOTP) gehen nicht.

- Antennenstandorte des BAKOM (geo.admin.ch) für die Ortung

## Verkäuferlis

Englisch üben an der Theke, wie auf dem Stick ([docs/features/shop.md](../../../docs/features/shop.md)): Café, Bäckerei oder Laden, fünf Gäste oder Einkaufszettel pro Runde, ein Herz für jeden, der auf Anhieb und ohne Bilder stimmt. «Lass uns Verkäuferlis spielen», «Ich will Bäckerei spielen, ich bin die Kundin» oder im Menü.

- **Verkaufen** (hören): Der Gast bestellt auf Englisch. Waren antippen oder sagen («Two lemonades and a cookie»), auch gemischt; antippen auf der Theke nimmt weg; Knopf A oder der grüne Haken gibt sie dem Gast.
- **Einkaufen** (sprechen): Der Zettel zeigt Bilder, bestellt wird mit der Stimme. Antippen sagt nur das Wort, es bestellt nicht.
- **«?»** (rechter Knopf oder den Gast antippen): nochmals langsam, beim zweiten Mal in Bildern. Ohne Ton kommen die Bilder sofort.
- Regeln in `Sources/Shop.swift`, übertragen aus `shop_core.h` samt dessen Tests. Kein KI-Modell. Anders als auf dem Stick: Café statt Limonadenbar (Kaffee statt Apfelsaft), «cupcake» statt «muffin», weil es so aussieht.
- Bilder: [Fluent Emoji](https://github.com/microsoft/fluentui-emoji) von Microsoft (MIT, Lizenz in `Resources/shop`), damit sie auch auf das echte Ei dürfen. Brötli, Milchflasche, heisse Schokolade, Limonade, Orangensaft und Wasser zeichnet `tools/shop_pictures.py` im gleichen Stil.
- Gehört wird mit der Spracherkennung von iOS auf Englisch, nur während einer Runde. Gemessen im Simulator mit Computerstimmen: 8 von 10 Bestellungen einer britischen Stimme richtig, keine von 3 einer deutschen. Mit Kindern nicht getestet.
- iOS bringt nur eine britische Männerstimme mit. Für Frauen und Kinder spricht die irische oder australische, bis in den iOS-Einstellungen eine britische Frauenstimme geladen ist.

## Karte, Weltkugel und Planeten

«Wo bin ich?» lässt sich in einem Zug zoomen: Strasse, Schweiz, Europa, Weltkugel, Mond, Sonnensystem, und dort in jeden Planeten hinein.

- **Zoomen:** zwei Finger auf dem Glas (auch wenn einer daneben aufsetzt), der Schieber am rechten Rand oder zweimal tippen. Ein Finger verschiebt und dreht. Links klicken führt zurück zum eigenen Ort.
- **Sagen:** «Zeig mir die Weltkugel», «Planeten», «Flieg zum Saturn», «näher», «weiter weg», «zu mir». Knopf A liest vor, was man sieht.
- **Echtes Ei:** Der Berührungschip CHSC6417 kann laut Hersteller höchstens zwei Finger, bei kleinen Bildschirmen ist ab Werk nur einer eingeschaltet. Vor der Bestellung Panox nach Zweifinger-Firmware fragen; sonst bleiben Schieber und Doppeltippen.
- **Bilder nach Abstand** (`Sources/Zoom.swift`): bis 169 m pro Pixel die Strassenkarte vom Server, dann ein eigener Atlas (`Sources/Atlas.swift`, ohne Netz), ab etwa 6 km pro Pixel das Erdbild der NASA mit Tag und Nacht von jetzt.
- **Planeten** (`Sources/Planets.swift`): Sie stehen, wo sie heute sind, gerechnet mit den Bahnen des JPL und gegen JPL Horizons geprüft (31. Dezember 2026, unter 0,4 % daneben). Bis zum Mars stimmen die Abstände untereinander, weiter aussen sind sie zusammengeschoben. Grössen, der Abstand des Mondes und die Drehung der Planeten stimmen nicht. Zahlen: NASA Planetary Fact Sheet.
- **Quellen:** Natural Earth (gemeinfrei), NASA Blue Marble (gemeinfrei), Solar System Scope (CC BY 4.0, Nennung nötig, auch auf dem Gerät), siehe `Resources/atlas/SOURCES.txt`. `tools/atlas_data.py` baut alles neu. Umstrittene Gebiete innerhalb eines Landes bekommen wie auf dem Stick keinen Namen.
- **Daten:** Jeder neue Ausschnitt der Strassenkarte ist eine Anfrage (30 bis 110 KB); der Server erlaubt 600 am Tag.

## Was simuliert ist

- **Ortung aus Funkzellen:** «Wo bin ich?», Wetter und Haltestellen nehmen ohne GPS den Ort aus Funkzellen. iOS zeigt Apps die echten Zellen nicht. Die App rechnet darum aus dem Ort des iPhones und den echten Antennen, was das Modem hören würde (`Sources/Cells.swift`), und schätzt daraus den Ort wie später ein Server. Der Kreis fasst den wahren Ort in etwa drei bis vier von fünf Fällen. Gerechnet, nicht gemessen: Mitte rund 100 m daneben in Zürich, 500 m in Aarau, 2 km in den Bergen. Die Karte zeigt das geschätzte Zentrum, den Kreis und die nächste Adresse («nahe …», sobald der Kreis grösser als 50 m ist). Die Karte zeichnet zitro.spot wie für das echte Gerät, im Stil der Landeskarte ([docs/EGG_LOCATION.md](../../../docs/EGG_LOCATION.md)); dafür braucht die App einen Schlüssel (`EGG_KEY=…` einfügen, er liegt im Schlüsselbund) und schickt den angezeigten Ort an zitro.spot, gespeichert wird er dort nicht. Ohne Schlüssel, im Ausland oder wenn der Server schweigt, springt Apples Karte ein. Die Adresse kommt von Apple. Der Server kann auch WLAN-Ortung, die iOS Apps nicht erlaubt. Ausserhalb der Schweiz ein 2-km-Raster. Für das echte Gerät braucht es ein Verzeichnis mit Zellnummern (zum Beispiel OpenCelliD), das BAKOM nennt keine.
- **Netz:** 4G 80 KB/s und 75 ms, 4G schwach 15 KB/s und 350 ms (Studie). WLAN 400 KB/s ist eine Annahme. Alles teilt sich eine Leitung.
- **Anrufe:** Testanruf mit dem eigenen Echo und der Verzögerung des Netzes.
- **Akku:** ein Modell, keine Messung. **Vibration:** Anlauf und Auslauf nachgeahmt.
- **Lautsprecher:** Sprache, Töne, Radio und Aufnahmen laufen durch ein Modell des vorgesehenen Lautsprechers (mono, 200 bis 5000 Hz, Resonanz 650 Hz, Begrenzung). Es folgt dem Datenblatt; Gehäuse, Tisch und Hand fehlen. Die Musik-App lässt sich nicht verändern. Schalter im Zahnrad.
- **Taxi und Hotspot:** nur noch in der Studienliste. **MATI-Demo-Board:** als Demo markiert.
- Banky hat keine öffentliche Schnittstelle; die App benutzt nur dessen Stichwortliste.

## Bauen und prüfen

    ./b.sh                      # Simulator
    ./b.sh tests && ./t.sh <Simulator-ID> [LogicTests|FlowTests|SpeakerTests|LiveTests|SheetTests|ShotTests]
    web/build.sh                # MATI-Brücke neu bündeln

Die Bilder des Gehäuses (`Resources/shell`) rechnet Blender: `../film/app_shell.py` (vorne), `app_views.py` (Drehung, hinten, am Hals), dann `app_shell_pack.py`.

`SheetTests` zeichnet alle Studienbilder neben die Vorlagen (`TEST_RUNNER_SHEET`, `TEST_RUNNER_SCREENS`), `LiveTests` fragt alle Quellen ab (`TEST_RUNNER_MATI` = lokaler MATI-Server, nie der öffentliche), `ShotTests` legt Bilder mit echten Daten ab (`TEST_RUNNER_SHOTS` = Ordner). Dem Simulator iOS 26.3 fehlen die Emojis.
Aufs iPhone: Projekt nach `xcodegen` in Xcode öffnen und starten.
