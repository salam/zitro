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
| Zwei Finger auf der Karte | zoomen, in jedem Programm mit Karte | |

Schieber unten links: Mikrofon bleibt an. Nach einer Pause weckt der erste Druck nur auf.
Beim Zeichnen wechseln die Seitenknöpfe die Farbe.
Aus dem Schwarz weckt jeder der drei Knöpfe; dieser Druck macht sonst nichts.

**Zweimal kurz auf A** liest vor, was auf dem Bildschirm steht: lange Seiten fasst die KI in höchstens zwei Sätzen zusammen, kurze liest das Ei ohne KI. Aus dem Schwarz weckt der erste Klick, der zweite liest. Der einfache Klick wirkt darum 0,3 s später, ausser wo A Ton, Zeit oder ein Spiel steuert (Radio, Podcast, Stoppuhr, Verkäuferlis, Anruf …); dort gibt es keinen Doppelklick. Spricht das Ei, hält ein Klick auf A zuerst nur die Stimme an. 2FA-Codes und die drei Wörter eines Boards liest es nie vor. Der linke Knopf hat absichtlich keinen Doppelklick: Zweimal heisst dort «zurück, zurück», und jeder Schritt zurück würde sonst 0,3 s langsamer.

Ansicht: «Vorne», «Hinten» oder «Am Hals». Auf dem Tisch dreht auch ein Finger neben dem Gehäuse. Am Hals sieht man das Ei von oben über einem Strickpulli, wie man es selbst trägt: Es steht auf dem Kopf, darum dreht sich das Bild. «Weiter» ist der Knopf, der dann rechts unten liegt, «zurück» der links unten, sprechen geht oben.

Um das Ei herum: Netz wählen (Balken oben links), Originalgrösse, Daumen hoch oder runter, Tagebuch (mit CSV-Export), alle Bilder der Studie.
Zahnrad › «Daten holen und verbinden»: Importe, Preise, MATI-Board.

## Was echt ist

- Wetter (Open-Meteo), Abfahrten und Verbindungen (transport.opendata.ch), Wikipedia, Websites, Wechselkurse (frankfurter.dev), Feiertage und Schulferien aller Kantone (openholidaysapi.org)
- Fragen an die KI (Apple Intelligence oder eigener Schlüssel). Die letzten vier Fragen mit Antwort gehen als Zusammenhang mit, auch die zu Skizzen, Boards, Nachrichten und zum Bildschirm (dort mit dem Text, um den es ging, Bilder nicht nochmals). Bedingung: nie mehr als 90 Sekunden Pause zwischen dem Ende einer Antwort und der nächsten Frage; das Vorlesen zählt nicht zur Pause. Dieser Verlauf liegt nur im Arbeitsspeicher und wird beim Umschalten des Kinderschutzes gelöscht; länger behalten nur die «Gespräche», wenn sie eingeschaltet sind.
- Tenor.news: sechs Ausgaben zum Lesen, dazu die Aufnahme (`…/api/audio.php`). Gibt es keine, liest das Ei selbst; mit Kinderfilter immer.
- Podcasts (Apple-Verzeichnis, OPML), Radio (SRG, radio-browser.info), Hörbücher (LibriVox), Bücher (Gutenberg, EPUB, TXT)
- Ladenpreise von FoodAlly (Migros, Coop, Lidl, Aldi, Denner), ohne Schlüssel, 100 Fragen am Tag und Adresse. Aktionen mit Schlüssel: im Zahnrad eintragen oder `FOODALLY_KEY=…` einfügen; er liegt im Schlüsselbund. Dazu Open Prices und Open Food Facts (ODbL).
- Bank: eigene Auszüge als camt.053, MT940 oder CSV. Sie bleiben verschlüsselt auf dem iPhone.
- MATI: Board anlegen, per QR-Code einladen, Notizen schreiben, ergänzen, abhaken, färben, verschieben, löschen und zurückholen, Skizzen anheften, Notizblock, Neues seit dem letzten Mal, Fragen zum Board. Live-Video geht nicht, nur Standbilder. MATI vergisst ein Board, wenn es niemand offen hat; das Ei behält eine Kopie.
- Skizzen: Die KI sieht sie (Fragen dazu) und macht daraus Foto, Aquarell, Comic, Symbol, Knete oder Bauplan (`Sources/Atelier.swift`, OpenAI `images/edits`). Braucht den KI-Schlüssel und kostet pro Bild.
- Kalender, Erinnerungen, Kontakte, Musik-App, Wecker (auch bei geschlossener App), Tickets
- 2FA-Codes: hinter einer eigenen PIN (4 Ziffern, wird beim ersten Öffnen festgelegt). Die Liste zeigt nur Namen; antippen oder «Code für GitHub» zeigt einen Code. Sperrt sich beim Verlassen, beim dunklen Bildschirm und beim App-Wechsel; nach 5 falschen PINs Wartezeit. PIN vergessen heisst: Konten löschen und neu einrichten; auch der Zahlungsschlüssel, das Postfach und die behaltenen Gespräche sind dann weg. Import: QR-Code (Kamera des iPhones oder Bild), `otpauth://`, Google Authenticator («Konten übertragen»), 2FAS und Aegis ohne Passwort. Authy hat keinen Export. Steam und Zähler-Codes (HOTP) gehen nicht.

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

Englisch ohne Geld bleibt der Normalfall. Am Anfang oder per Stimme wählbar: Deutsch (Brötli, Gipfeli, Rüebli) und Geld. «Mit Franken» zählt ganze Franken, «Mit Rappen» geht in 10-Rappen-Schritten bis 20 Franken. Beim Verkaufen gibt das Kind Rückgeld, beim Einkaufen legt es den Betrag hin. Stimmt er nicht, sagt das Ei, wie viel fehlt oder zu viel ist. Die Preise sind erfunden, Münzen und Noten selbst gezeichnet.

## Die Karte als Plugin

`Sources/MapView.swift` ist eine Karte, die jedes Programm verwenden kann: Nadeln, eigener Ort mit Kreis, Feld für die gewählte Nadel. Finden, Taxi und Ausflug zeigen sie als Seite (`mapView`), Anlässe öffnet sie als eigenes Programm (`MapPage`). «Ort» hat seine eigene, bis zu den Planeten.

- **Finger:** zwei zoomen, von der Strasse bis zur Weltkugel und zurück. Einer verschiebt, zweimal tippen zoomt hinein. Eine Nadel antippen wählt sie, das Feld oder ein zweites Tippen öffnet sie; bei Ausflug öffnet schon das erste.
- **Ohne zweiten Finger:** «Zoom rein», «Zoom raus», «Weltkugel». Links klicken führt zuerst zurück zum Ausschnitt. Rechts klicken geht von Nadel zu Nadel, bei Ausflug zur nächsten Seite.
- **Nadeln am selben Ort** rücken auseinander. Anlässe im selben Ort teilen sich eine mit Anzahl; ihr Ort ist oft nur die Ortsmitte, das steht dann dabei.
- **Privates:** Das öffnende Programm bestimmt, ob eine Stimme aus dem Netz oder eine KI die Namen auf der Karte kennen darf. Ohne Angabe: keine Stimme aus dem Netz.

## Karte, Weltkugel und Planeten

«Wo bin ich?» lässt sich in einem Zug zoomen: Strasse, Schweiz, Europa, Weltkugel, Mond, Sonnensystem, und dort in jeden Planeten hinein.

- **Zoomen:** zwei Finger auf dem Glas (auch wenn einer daneben aufsetzt), der Schieber am rechten Rand oder zweimal tippen. Ein Finger verschiebt und dreht. Links klicken führt zurück zum eigenen Ort.
- **Sagen:** «Zeig mir die Weltkugel», «Planeten», «Flieg zum Saturn», «näher», «weiter weg», «zu mir». Knopf A liest vor, was man sieht.
- **Echtes Ei:** Der Berührungschip CHSC6417 kann laut Hersteller höchstens zwei Finger, bei kleinen Bildschirmen ist ab Werk nur einer eingeschaltet. Vor der Bestellung Panox nach Zweifinger-Firmware fragen; sonst bleiben Schieber und Doppeltippen.
- **Bilder nach Abstand** (`Sources/Zoom.swift`): bis 169 m pro Pixel die Strassenkarte vom Server, dann ein eigener Atlas (`Sources/Atlas.swift`, ohne Netz), ab etwa 6 km pro Pixel das Erdbild der NASA mit Tag und Nacht von jetzt.
- **Planeten** (`Sources/Planets.swift`): Sie stehen, wo sie heute sind, gerechnet mit den Bahnen des JPL und gegen JPL Horizons geprüft (31. Dezember 2026, unter 0,4 % daneben). Bis zum Mars stimmen die Abstände untereinander, weiter aussen sind sie zusammengeschoben. Grössen, der Abstand des Mondes und die Drehung der Planeten stimmen nicht. Zahlen: NASA Planetary Fact Sheet.
- **Quellen:** Natural Earth (gemeinfrei), NASA Blue Marble (gemeinfrei), Solar System Scope (CC BY 4.0, Nennung nötig, auch auf dem Gerät), siehe `Resources/atlas/SOURCES.txt`. `tools/atlas_data.py` baut alles neu. Umstrittene Gebiete innerhalb eines Landes bekommen wie auf dem Stick keinen Namen.
- **Daten:** Jeder neue Ausschnitt der Strassenkarte ist eine Anfrage (30 bis 110 KB); der Server erlaubt 600 am Tag.

## Wetter

Elf Seiten: Übersicht, Tage, Regen, Wind, UV, Sonne und Mond, Wolken und Sicht, Luftdruck und Feuchte, Luft und Pollen, Messstation, Orte. Einen Tag antippen zeigt dessen Regen, Wind, UV, Sonne und Wolken.

- **Fragen:** «Woher kommt der Wind?», «Regnet es morgen in Basel?», «Wann geht die Sonne unter?» beantwortet das Ei ohne KI. Anderes geht mit allen Werten an die KI.
- **Orte:** «Füge Bern hinzu» oder «Neuer Ort» antippen; lange drücken löscht. Der zuletzt gewählte Ort bleibt.
- **Gemessen oder berechnet:** Die Vorhersage rechnet Open-Meteo. Wind, Feuchte und Druck von jetzt kommen von der nächsten Station von MeteoSchweiz, wenn sie nah genug ist.
- **Quellen (CC BY 4.0):** Open-Meteo (gratis nur nicht kommerziell), MeteoSchweiz, Copernicus CAMS.

## Stoppuhr

Klassisches Zifferblatt. Vorne: Start und Stopp, rechts: Runde oder auf null, links: zurück (die Uhr läuft weiter). Es zählt der Moment, in dem der Knopf hinuntergeht, beim Sprechen der erste Laut. Wischen: Runden (schnellste und langsamste markiert) und Ansagen.

- **Nur mit Ohr und Stimme:** «Start», «Stopp», «Runde», «Zurücksetzen», «Zeit?», «In 3 Sekunden starten», «Ansage jede Minute», «Ticken an», «Welche Runde war die schnellste?». Ohne KI.
- **Ansagen:** alle 10 s, 30 s, 1 oder 5 min, auch in anderen Programmen und bei dunklem Ei. Bei gesperrtem iPhone nicht geprüft.

## Ausflug

Fünf Sehenswürdigkeiten, die mit dem Auto bald erreichbar sind, mit Distanz und Fahrzeit, danach alle auf der Karte und einzeln mit Bild und Text. Neun Interessen lassen sich kombinieren, auch per Stimme («Zeig mir Burgen in der Nähe», «das zweite», «fahr mich hin»). Auf Wunsch sagt das Ei Neues einmal an; Zeit und Seite nennt es nur mit GPS. «≈» heisst geschätzt. «Hinfahren» braucht das iPhone.

- **Quellen:** (auch hinter dem kleinen i im Bild) Wikipedia und Wikivoyage (CC BY-SA 4.0), Wikidata (CC0), Bilder von Wikimedia Commons mit Urheber und Lizenz, Fahrzeiten von Apple. Wikitravel sperrt Abfragen durch Programme.

## Taxi und Boxen

- **Taxi:** «Ruf ein Taxi» oder «Taxi in Bern» zeigt Firmen und Taxistände aus OpenStreetMap (ODbL). Knopf A öffnet die Telefon-App, iOS fragt vor dem Wählen nach. Gewählt werden nur gewöhnliche Nummern der Schweiz und der Nachbarländer. Viele Firmen fehlen im Verzeichnis. Die Adresse zum Vorlesen ist aus Funkzellen geschätzt. Das echte Ei hat nur Daten, keine Telefonie: Dort braucht es dafür einen anderen Weg.
- **Boxen:** steuert Sonos-Boxen im gleichen WLAN ohne Konto: Lautstärke am Ring, Pause, Titel, Raum. Lauter geht es höchstens in Zehnerschritten. In der Sonos-App muss UPnP eingeschaltet sein; Sonos rät aus Sicherheitsgründen, es auszuschalten. Nur mit einer nachgebauten Box geprüft.

## Gespräche

Im Normalfall aus. Eingeschaltet bleiben Fragen und Antworten höchstens 30 Tage (500 Fragen) in einer geschützten Datei, hinter derselben PIN wie die Codes. Nach Tagen blättern, lesen, vorlesen, «Weiterreden». «Was hast du gestern gesagt?» sucht ohne KI; Denkfragen gehen mit den passenden Stellen an die KI. Nie behalten: Kinderschutz, Codes, PINs, Zahlungen, Bank, Boards, Chats, Mails, MCP-Dienste. Beim Ausschalten fragt das Ei, ob es löschen soll.

## Finden

Spontane Wünsche unterwegs: «Günstigste Pasta in der Nähe von Josefstrasse und Militärstrasse, alles was gerade offen ist», «Welche Apotheke in Bern hat offen?», «Wo ist das nächste WC?». Rund 40 Arten von Orten, ohne KI verstanden. «Und Kebab?» sucht am selben Ort weiter. Ohne Frage zeigt das Programm zwei Seiten zum Antippen. Nach der letzten Liste kommt die Karte.

- **Wenn es eilt:** WC (mit Preis, Rollstuhl, Wickeltisch), Trinkwasser und Brunnen, Polizei, Spital, Arzt, Kinderarzt, Zahnarzt, Tierarzt, Defibrillator, Notfalltreffpunkt. Ein Wort genügt. Hier zählt die Nähe, nicht ob Zeiten bekannt sind. Die letzten Antworten bleiben auf dem Gerät und erscheinen ohne Netz mit ihrem Datum, aber nur, wenn dort schon einmal gesucht wurde.
- **Was das Verzeichnis nicht weiss, steht da:** «ob trinkbar, unbekannt», «Notfall unbekannt». Wer nach Trinkwasser fragt, sieht nur als trinkbar Eingetragenes. Notfalltreffpunkte sind nur im Ernstfall besetzt. Die Liste ist nicht amtlich und kann Lücken haben.
- **Notfallnummern** (144, 117, 112) stehen auf den Seiten für Notfälle. Gewählt wird nur nach Antippen im Rad, iOS fragt nach. Die Kindersperre für Anrufe gilt hier nicht. Das echte Ei hat nur Daten und **kann bisher niemanden anrufen**.

- **Orte und Öffnungszeiten** kommen aus OpenStreetMap. Was jetzt offen ist, rechnet das Ei selbst (`Sources/Hours.swift`). Was es nicht versteht, heisst «Zeiten unklar», und an Tagen, die nur in manchen Kantonen Feiertage sind, steht ein Fragezeichen. Um Josefstrasse und Militärstrasse hatten am 2. Januar 2027 138 von 163 Lokalen Zeiten, 136 davon versteht das Ei.
- **Preise** sucht OpenAI im Web, nur wenn nach «günstig» gefragt wird und ein Schlüssel von OpenAI gespeichert ist. Die Liste steht schon da, die Preise kommen nach. Ein Preis zählt nur mit einer Seite, die bei der Suche wirklich vorkam; «Quelle» öffnet sie. Ohne solche Seite heisst es «Preis unbestätigt». An OpenAI gehen die Frage, Strasse und Stadt und die Namen der Lokale, keine Koordinaten. Eine Suche kostet mindestens 1 US-Cent, meist mehrere.
- Mit echten Preisen wurde das noch nicht geprüft, nur mit nachgestellten Antworten.

## Anlässe

Das Ei fragt, was dich interessiert, wann und wie weit weg, und zeigt dann, was läuft. Oder du fragst: «Gibt es am Wochenende etwas für Kinder?» In den Kalender kommt ein Anlass nur, wenn du es willst. Tickets kaufst du beim Verkäufer; das Ei speichert keine Karte. Ohne eigenen Eventfrog-Schlüssel kennt es vor allem Konzerte.

- **Quellen:** PETZI (keine ausdrückliche Lizenz, nur Fakten), Kultur Dietikon, Konzerte Bern, Bewegungsmelder und bird's eye (OLE, CC BY-SA 4.0), St. Jakob über data.bs.ch (CC BY 4.0), OpenAgenda (Licence Ouverte 1.0), Postleitzahlen von swisstopo.

## Mail

Liest ein Postfach über IMAP (TLS, Port 993), Anhänge mit den gemeinsamen Ansichten für Dateien (nächster Abschnitt). Es sendet, löscht und markiert nichts. Adresse und App-Passwort kommen ins Zahnrad unter «Mail»; das Passwort liegt im Schlüsselbund, Mails nur im Arbeitsspeicher. Das Postfach öffnet sich erst mit der PIN der 2FA-Codes und schliesst sich beim Verlassen, beim dunklen Bildschirm und beim App-Wechsel. Bilder aus dem Netz lädt es nie, Links zeigen zuerst ihr Ziel. Die KI bekommt eine Mail nur bei Fragen dazu. Microsoft-Konten gehen nicht. «Geld und Codes sperren» sperrt auch Mail.

## Dateien

Mail, MCP, Chat und MATI öffnen Dateien mit denselben Ansichten (`Sources/Viewers.swift`):

| Art | Formate |
|---|---|
| Bild | JPG, PNG, HEIC, GIF (nur das erste Bild), WebP, TIFF, BMP |
| PDF | Seiten ansehen, vergrössern, vorlesen |
| Tabelle | XLSX, CSV, TSV: drei Zeilen je Seite, antippen zeigt die ganze Zeile, «Suche Müller» filtert; höchstens 5000 Zeilen und 60 Spalten je Blatt, Formeln rechnet das Ei nicht |
| Text | DOCX, PPTX (nur die Wörter), HTML, Markdown, JSON, Text |
| Ticket, Termin, Kontakt | PKPASS, ICS, VCF; in die Tickets oder den Kalender kommt etwas nur, wenn du es wählst |
| Ton | MP3, M4A, WAV, bis zehn Minuten |

Höchstens 10 MB je Datei, ab 1 MB fragt das Ei zuerst. Der Inhalt entscheidet, nicht der Name. Dateien bleiben nur im Arbeitsspeicher, und die KI bekommt sie nur bei Fragen dazu (aus Telegram nie). Alte Office-Formate (XLS, DOC), ZIP und Filme gehen nicht. Die Ansichten sind fest eingebaut: Ein neues Format ist ein weiterer Eintrag in `FileKind.all`; aus dem Netz lädt das Ei nie Programmteile nach. Testdateien schreibt `tools/make_test_files.py`.

## Chat

Alle Chats in einer Liste, der neuste zuoberst, mit einem Zeichen je Dienst und einem Filter. Echt gehen Matrix (jeder Server mit Passwort-Anmeldung), XMPP (Gespräche zu zweit; der Server braucht WebSocket und ein Archiv) und Telegram (siehe unten). Anmelden kannst du dich in den Einstellungen unter «Chat-Konten». Ohne Konto zeigt Chat erfundene Leute, überall mit DEMO angeschrieben; mit dem ersten Konto verschwinden sie. WhatsApp und Signal gehen nur über eine Brücke auf einem eigenen Matrix-Server, die du in den Einstellungen einmal bestätigst. Die Brücke liest alles mit, und WhatsApp und Telegram sperren Konten, die ihnen auffallen. Verschlüsselte Chats kann das Ei nicht lesen, und es schreibt dort nichts. «Übers iPhone» füllt die Nachrichten-App aus; Empfänger wählen und abschicken musst du dort. Gesendet wird nur mit dem grünen Feld, und der Entwurf nennt Dienst und Empfänger. «Schreib Nora auf Matrix …» wählt den Dienst, sonst gilt der Chat, in dem du zuletzt geschrieben hast. «Lies die neuen Nachrichten» liest alle Dienste vor. Das Ei liest nur mit, solange Chat offen ist. Nachrichten bleiben höchstens 30 Tage und 60 je Chat, Schlüssel nur im Schlüsselbund. «Anrufe und Chat sperren» sperrt alle Dienste. Eine eigene RCS-App erlaubt Apple nur in der EU, nicht in der Schweiz. Mit echten Konten noch nicht geprüft.

**Telegram:** Das Ei spricht selbst mit Telegram, als du und nicht als Bot, mit eigenem Code nach der offiziellen Beschreibung (MTProto 2.0, Schema Schicht 225 vom 1.1.2027 in `Resources/telegram.tl`, gemacht von `tools/telegram_schema.py`). Zuerst braucht es eine Kennung fürs Programm: auf my.telegram.org mit deiner Nummer anmelden, «API development tools» wählen, api_id und api_hash in den Einstellungen eintragen. Danach Nummer, Code und, falls gesetzt, dein Passwort. Es gehen Chats zu zweit, Gruppen, Kanäle (nur lesen), Antworten, Reaktionen, Häkchen und «schreibt». Bilder und Dateien holt es erst beim Antippen und zeigt sie mit den gemeinsamen Ansichten. Videos, Sprachnachrichten, Umfragen und Anrufe nennt es nur, geheime Chats gibt es nicht. Die KI bekommt nichts aus Telegram, auch keine Dateien: Telegram erlaubt das nicht. Bricht die Verbindung beim Senden ab, steht «unklar»; «Nochmals» schickt dieselbe Nachricht nie zweimal. «Gelesen» und «online» meldet das Ei nur, wenn du es einschaltest. Telegram über eine Matrix-Brücke geht weiter und heisst dann «Telegram über Matrix». Das Ei ist kein Programm von Telegram; Telegram beobachtet Konten in fremden Programmen und kann sie sperren. Vor einer Veröffentlichung offen: Telegram verlangt Werbung in Kanälen, und «gelesen» und «online» müssen immer an sein. Geprüft gegen einen nachgebauten Server; mit dem echten Testserver nur der Schlüsseltausch, nie mit einem echten Konto.

**Plan für das echte Ei:** zuerst SMS über das Modem mit eigener Nummer (`AT+CMGS` und `AT+QCMGS` senden, `AT+CNMI` meldet neue), als weiterer `ChatCarrier` in `Sources/Chat.swift`. RCS kann das Modem laut Handbuch nicht selbst; es bräuchte ein eigenes Programm und die Zulassung durch den Anbieter.

## Funkgerät

Zwei iPhones mit dieser App sprechen im selben WLAN miteinander: halten zum Sprechen, loslassen zum Hören. Einmal koppeln: auf beiden «Anrufe», Name, «Koppeln», sechs Ziffern vergleichen. Die App muss auf beiden offen und das iPhone entsperrt sein, sonst klingelt nichts. Verschlüsselt, ohne Server, nichts wird aufgenommen. Gäste-WLANs trennen Geräte oft, dort geht es nicht. Das simulierte Netz bremst diese Anrufe nicht, nur «Kein Netz» sperrt sie. Ohne Kopplung gibt es den Testanruf mit dem eigenen Echo. Solange die App offen und jemand gekoppelt ist (oder gerade gekoppelt wird), können andere im WLAN sehen, dass hier ein Ei ist, und den Gerätenamen des iPhones; wen du gekoppelt hast, sehen sie nicht. Das echte Ei bräuchte über 4G einen Server, der Klingeln und verschlüsselte Sprache weiterreicht. Mit zwei echten iPhones noch nicht geprüft.

## MCP

Verbindet das Ei mit MCP-Diensten im Netz. Dienst per QR-Code oder Adresse in den App-Einstellungen unter «MCP-Dienste» hinzufügen (oder einen der vier Vorschläge nehmen), dann Werkzeuge, Inhalte und Vorlagen durchsehen, Felder einzeln ausfüllen und das Ergebnis lesen oder hören. Vor jedem Aufruf zeigt das Ei Dienst, Werkzeug und Angaben; nur bei vertrauten Diensten startet direkt, was laut Dienst nur liest. Löschendes fragt zweimal. Lokale Dienste (stdio) gehen nicht. «Nur ausgewählte Websites» im Kinderschutz sperrt MCP ganz. Die Anmeldung mit `web/mcp-client.json` geht erst, wenn die Datei unter zitro.spot/egg/ liegt; bis dahin muss der Login-Server das Ei selbst aufnehmen oder du trägst eine Client-ID ein. Testdienst: `tools/mcp_test_server.py`.

## Bezahlen (Testversion)

Zahlen mit PIN und ohne Telefon, nur im Testmodus von Stripe und mit erfundenen Angeboten: höchstens 50 Franken pro Kauf und 100 pro Tag. Es fliesst kein echtes Geld. Ablauf, Schutz und Einrichtung stehen in `docs/EGG_PAY.md`.

## Symbole

Statt Emojis zeichnet `Canvas.icon` eigene Bilder aus `Resources/icons` (Papierschnitt mit Gouache). Der Dateiname ist der Unicode-Wert, `icon-twins.json` nennt Varianten, die dasselbe Bild nutzen. Fehlt ein Bild, erscheint das Emoji. Einkauf und MATI tragen die Zeichen von foodally.org und mati.sala.ch.

## Stimme

Im Zahnrad unter «Stimme» wählst du, wer vorliest, und hörst eine Probe:

| Stimme | Wo sie rechnet | Gut zu wissen |
|---|---|---|
| iPhone | iOS | Normalfall |
| Pico | auf dem Gerät, ohne Netz | PicoTTS, Apache-2.0, 16 kHz, liegt in `Vendor/pico` |
| Sano | auf dem Gerät, ohne Netz | sanoTTS, 24 kHz, klingt natürlicher. Das Ei holt es beim ersten Start selbst |
| Remote | Dienst im Netz | Azure Speech mit eigenem Schlüssel. Ohne Azure liest OpenAI mit dem Schlüssel für Fragen, aber nur bis 6. Januar 2027: dann schaltet OpenAI diese Modelle ab |

- Pico und Sano können Deutsch, Englisch, Französisch und Italienisch. Andere Sprachen, die Gäste im Verkäuferlis und die Ansagen der laufenden Stoppuhr spricht das iPhone.
- Geht eine Stimme nicht, liest die des iPhones ab diesem Satz weiter. Bei gesperrtem iPhone hält iOS Sano an.
- **Privates bleibt auf dem Gerät:** Bei «Remote» gehen nur Programme mit Allgemeinem an den Dienst (`shares` in `Sources/Egg.swift`). Alles andere liest Pico, auch eine Antwort, in die vorher eine Nachricht, ein Board, eine Skizze oder der Startbildschirm eingeflossen ist.
- **Sano holen** (`SanoFiles` in `Sources/Voices.swift`): 12 MB, im Hintergrund ab dem ersten Start, auf die Speicherkarte. Geladen wird eine feste Fassung direkt vom Urheber, jede Datei wird gegen `Resources/sano.sum` geprüft. Nach einem Unterbruch geht es bei der nächsten Datei weiter. Die mobilen Daten des iPhones werden dafür nicht benutzt. Bis alles da ist oder wenn die Karte fehlt, liest das iPhone. Es ist die Fassung für Browser, die für den Chip ist kleiner.
- **Pico ist eingebaut**, damit Privates auch ohne Netz und Karte auf dem Gerät gelesen werden kann.
- **Lizenz von Sano:** Die deutsche Stimme und die Umwandlung in Laute stehen unter GPL-3.0. Darum liegen die Dateien weder in diesem Repository noch in der App. Vor einem Verkauf des Eis mit Sano muss das trotzdem geklärt sein.
- Auf dem iPhone rechnet der Prozessor des iPhones. Wie schnell die beiden auf dem ESP32-S3 des Eis sind, ist nicht gemessen.

## Was simuliert ist

- **Ortung aus Funkzellen:** «Wo bin ich?», Wetter und Haltestellen nehmen ohne GPS den Ort aus Funkzellen. iOS zeigt Apps die echten Zellen nicht. Die App rechnet darum aus dem Ort des iPhones und den echten Antennen, was das Modem hören würde (`Sources/Cells.swift`), und schätzt daraus den Ort wie später ein Server. Der Kreis fasst den wahren Ort in etwa drei bis vier von fünf Fällen. Gerechnet, nicht gemessen: Mitte rund 100 m daneben in Zürich, 500 m in Aarau, 2 km in den Bergen. Die Karte zeigt das geschätzte Zentrum, den Kreis und die nächste Adresse («nahe …», sobald der Kreis grösser als 50 m ist). Kleine Punkte sind die Antennen, aus denen der Ort geschätzt ist, gelb die eigene Zelle, violett die Nachbarn; wer weiter weg steht, erscheint beim Herauszoomen. Die Karte zeichnet zitro.spot wie für das echte Gerät, im Stil der Landeskarte ([docs/EGG_LOCATION.md](../../../docs/EGG_LOCATION.md)); dafür braucht die App einen Schlüssel (`EGG_KEY=…` einfügen, er liegt im Schlüsselbund) und schickt den angezeigten Ort an zitro.spot, gespeichert wird er dort nicht. Ohne Schlüssel, im Ausland oder wenn der Server schweigt, springt Apples Karte ein. Die Adresse kommt von Apple. Der Server kann auch WLAN-Ortung, die iOS Apps nicht erlaubt. Ausserhalb der Schweiz ein 2-km-Raster. Für das echte Gerät braucht es ein Verzeichnis mit Zellnummern (zum Beispiel OpenCelliD), das BAKOM nennt keine.
- **Netz:** 4G 80 KB/s und 75 ms, 4G schwach 15 KB/s und 350 ms (Studie). WLAN 400 KB/s ist eine Annahme. Alles teilt sich eine Leitung.
- **microSD-Karte:** eine Datenleitung wie auf dem Board, im Zahnrad einsteckbar, mit Grösse und Takt. Bei 20 MHz liest sie 1,8 MB/s und schreibt 1,4 MB/s, bei 40 MHz 3,7 und 2,7 (Messung eines ESP32-S3 in [arduino-esp32 #12027](https://github.com/espressif/arduino-esp32/issues/12027), für 20 MHz halbiert; auf dem Ei nicht gemessen). Über WLAN wartet das Schreiben, bis der Funk ruht, weil die 3,3 V sonst nicht reichen. Bücher und Memos liegen darauf: Ohne Karte kommen freie Bücher jedes Mal aus dem Netz, und von einem Memo bleibt nur der Text. «Speicher» zeigt den freien Platz, misst das Tempo und nennt Ladezeiten (`Sources/Card.swift`).
- **Akku:** ein Modell, keine Messung. Antippen der Batterie über dem Ei öffnet Ladung, Kabel, Verbrauch und Restzeit; bei 0 % läuft die Simulation weiter. **Vibration:** Anlauf und Auslauf nachgeahmt.
- **Lautsprecher:** Sprache, Töne, Radio und Aufnahmen laufen durch ein Modell des vorgesehenen Lautsprechers (mono, 200 bis 5000 Hz, Resonanz 650 Hz, Begrenzung). Es folgt dem Datenblatt; Gehäuse, Tisch und Hand fehlen. Die Musik-App lässt sich nicht verändern. Schalter im Zahnrad.
- **Hotspot:** nur in der Studienliste, iOS lässt Apps ihn nicht einschalten. **MATI-Demo-Board:** als Demo markiert.
- Banky hat keine öffentliche Schnittstelle; die App benutzt nur dessen Stichwortliste.

## Bauen und prüfen

    ./b.sh                      # Simulator
    ./b.sh tests && ./t.sh <Simulator-ID> [LogicTests|FlowTests|SpeakerTests|LiveTests|SheetTests|ShotTests]
    web/build.sh                # MATI-Brücke neu bündeln

Die Bilder des Gehäuses (`Resources/shell`) rechnet Blender: `../film/app_shell.py` (vorne), `app_views.py` (Drehung, hinten, am Hals), dann `app_shell_pack.py`.

`SheetTests` zeichnet alle Studienbilder neben die Vorlagen (`TEST_RUNNER_SHEET`, `TEST_RUNNER_SCREENS`), `LiveTests` fragt alle Quellen ab (`TEST_RUNNER_MATI` = lokaler MATI-Server, nie der öffentliche), `ShotTests` legt Bilder mit echten Daten ab (`TEST_RUNNER_SHOTS` = Ordner). Dem Simulator iOS 26.3 fehlen die Emojis.
Aufs iPhone: Projekt nach `xcodegen` in Xcode öffnen und starten.
