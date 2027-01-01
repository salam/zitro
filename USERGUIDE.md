# Zitro (AIStick) Voice Assistant User Guide

## Choosing your AI

Zitro can answer with different AI providers. Pick one on the setup page under **AI**:

| Provider | What you need | Notes |
| --- | --- | --- |
| **Zitro subscription** | Zitro key (`zk_...`) | Coming soon, shown but not selectable yet. One key for answers, voice and pictures. |
| **OpenAI (ChatGPT)** | OpenAI API key | Default model `gpt-6-luna`; also `gpt-6.1-terra`, `gpt-6-astra`, `gpt-5.5`. |
| **Anthropic (Claude)** | Claude API key + OpenAI API key | Default model `claude-opus-5-5`; also `claude-sonnet-5-5`, `claude-haiku-5-5`. |
| **Infomaniak AI (Switzerland)** | API token (ai-tools scope), AI Tools product ID + OpenAI API key (not needed for voice input if you tick the box below) | Suggested model `qwen3`. Check the exact names your product offers in the Infomaniak Manager (or `GET /2/ai/{product}/openai/v1/models`). Tick **Transcribe my voice at Infomaniak too (Switzerland)** and your voice is transcribed in Switzerland as well. Read-aloud and pictures still go to OpenAI. |
| **Other (OpenAI-compatible)** | Base URL (https), API key, model + OpenAI API key | For example Mistral, Groq or OpenRouter. A server of your own needs a certificate from a public authority such as Let's Encrypt; a self-made one is refused. |

- Voice input (speech-to-text), read-aloud and picture creation run on OpenAI, or on the Zitro relay for subscribers, unless you pick other services below. Claude and most compatible providers can't hear or speak, so they need an OpenAI key as well. Without it, Zitro shows "Voice needs an OpenAI or Zitro key".
- With Infomaniak you can keep your child's voice in Switzerland too: tick **Transcribe my voice at Infomaniak too (Switzerland)** on the AI tab. Zitro then uploads the recording to Infomaniak's Whisper and waits a second or two for the text. Read-aloud and pictures still need an OpenAI key; without one, Zitro answers in writing only. This option is new and hasn't been tried with a real Infomaniak account yet.
- **Read-aloud from Switzerland (Microsoft Azure):** under **Read-aloud** on the AI tab you can pick **Microsoft Azure Speech (Switzerland)** instead of OpenAI, with any AI that answers. OpenAI switches off the voices Zitro uses today on 6 January 2027, so Azure keeps Zitro talking after that.
  1. Sign in at [portal.azure.com](https://portal.azure.com) (a Microsoft account with a payment card).
  2. Create a **Speech** resource in the region **Switzerland North** (Zurich). The standard tier costs about $15 per million characters, roughly 0.2 cents for a 20-word answer; Azure also has a free tier with a monthly allowance.
  3. Copy **Key 1** from *Keys and Endpoint* into **Azure Speech key**. Leave **Region** at `switzerlandnorth` unless you created the resource elsewhere.
  4. **Voice**: the default, `de-DE-SeraphinaMultilingualNeural`, reads German, English and other languages and hears the language from the answer. `de-CH-LeniNeural` or `de-CH-JanNeural` speak with a Swiss accent but read only German.
  - English practice (vocabulary trainer, shop game) always uses English voices with a British accent, a different one for each person in the shop.
  - With Infomaniak answering, its box for voice input ticked and Azure reading aloud, only pictures still need OpenAI.
  - If the Azure key is missing, Zitro answers in writing; the setup page tells you what's missing. This option is new and hasn't been tried with a real Azure account yet.
- Keys are stored only on the device. The setup page never shows them again, only the last 4 characters. Leave a key field empty to keep the stored key.
- Before Zitro sends your question or your key, it checks that the server is the real one. If not, nothing is sent; see "Connection not secure" below.
- Models: you can type any model name. The suggestions list the current models.

## Conversation memory

- By default Zitro remembers the last **10 minutes** of your conversation, so follow-up questions work ("Who built the Eiffel Tower?" then "How tall is it?").
- At most the last 5 questions and answers are remembered. Older ones drop out automatically.
- The memory lives only in the device's working memory. It survives sleep but is erased on power-off, and it is never saved to flash or sent anywhere except along with your next question to the AI you chose.
- Settings, timers and Wolfram calculations are not remembered.
- Turn it off on the setup page (**Settings > Remember the last 10 minutes**) or by voice ("Gespraechsgedaechtnis aus", "turn off conversation memory"). Turning it off, or changing the language, erases the memory immediately.


## Project Website

[zitro.spot](https://zitro.spot) (folder `webpage2/`) has:
- Product overview and feature showcase
- Product comparison table vs other AI gadgets (Meta glasses, Bee, Rabbit R1, and more)
- Get Zitro: say which stick you have, the M5Stack StickS3 or the M5StickC PLUS2, enter your e-mail, and the installer link arrives right away, in the language the page is in. Both sticks get the same installer (1.5), which sees which stick is plugged in. Zitro installs from a Mac, or from the browser on Linux and Windows: if you pick Linux or Windows, the mail links to the installer page (zitro.spot/install.html) instead
- The shop, with Zitro pre-flashed on the gray StickS3. The yellow PLUS2 is not available right now: the order form shows it greyed out
  - Pay right away by card on Stripe's secure payment page, in US dollars. Back in the shop you see your order number and that it's paid. If you cancel the payment, nothing is charged and you can order again
- Pages for young minds, screen detox and creativity
- A printable getting-started sheet (PDF, A4, two sides), below "Get Zitro": setup with your phone on the front, things to ask on the back. It comes in the language the page is in
- "Get started" at the bottom of every page: the [step-by-step guide](https://zitro.spot/onboarding), in German and English
- Direct access to the GitHub repository

The site is available in 40 languages: pick one with the globe at the top, or link to a page with `?lang=de` (or `fr`, `it`, …). It opens in your browser's language when that one is available. German was translated by hand; the others by AI, not yet checked by native speakers.

## macOS Installer

### Install Zitro (End Users)

1. Download [Install-Zitro-1.5.dmg](https://zitro.spot/downloads/Install-Zitro-1.5.dmg) (macOS 11 or newer). It installs on the M5StickC PLUS2 and on the M5Stack StickS3
2. Double-click to open it, then double-click "Install Zitro"
3. Choose your AI service and enter its key, or click "Set up later"
4. Enter your WiFi, or click "Set up later"
5. Plug in your M5StickC Plus2 or StickS3 with a USB-C data cable and click "Install Zitro"

It takes about a minute. Your stick restarts on its own when it's done. The installer sees which stick you plugged in and puts the right Zitro on it (the StickS3 from installer 1.3 on).

- **Already using Zitro?** Click "Set up later" twice to just update. Your keys, WiFi networks and settings stay.
- **Set something up later?** Join the WiFi called "zitro" and open zitro.local.
- **Your keys:** they go from the app straight to the stick over the USB cable. They aren't saved on your Mac or sent anywhere else.
- **If the WiFi list is full:** the stick keeps 5 networks. Adding a sixth replaces the one it hasn't used for the longest time.
- **Something failed?** Click "Try again". Your stick is fine and can always be installed again.
- **Wrong board plugged in?** The installer checks the chip first and leaves anything but an M5StickC Plus2 or a StickS3 untouched.
- **StickS3 not found?** A sleeping StickS3 disappears from USB: press its power button once to wake it.
- **StickS3 doesn't answer?** Hold its power button for about 2 seconds, until the green light blinks, let go and click "Try again". This puts it into download mode by hand, for example when it still runs M5Stack's own firmware. From installer 1.4 on, it then starts Zitro by itself and checks that it runs. Screen still dark? Press the power button once.

There's no Windows app. On Windows, open zitro.spot/install.html in Chrome or Edge and install from the browser.

### Install Zitro on Linux

1. Open [zitro.spot/install.html](https://zitro.spot/install.html) in Chrome, Chromium or Edge
2. Plug in your M5StickC PLUS2 or StickS3 with a USB-C data cable
3. If you like, enter your WiFi name and password, choose your AI service and enter its key. "Get a key" below the field takes you to the right page of OpenAI, Anthropic or Infomaniak
4. Click "Install Zitro" and choose the stick in your browser's list ("USB Single Serial", "USB JTAG/serial debug unit" or "StickS3")

New StickS3, straight from M5Stack? Hold its power button for about 2 seconds, until the green light blinks, and let go before you click.

It takes about a minute. With WiFi and key filled in, your stick is ready to go. Whatever you leave empty stays as it is on the stick. Skipped it? Join the WiFi called "zitro" afterwards and open zitro.local to enter your WiFi and AI key.

- **Your password and keys:** they go from the page straight to the stick over the USB cable. The page doesn't save them or send them anywhere else.
- **Another AI service than OpenAI?** Add an OpenAI key for voice too: listening, speaking and pictures use OpenAI. Infomaniak also needs your AI Tools product ID, any other service its address and model name.
- **Settings didn't arrive?** Wait for the Zitro logo and click "Send my settings". No new install needed.
- **Stick opens the WiFi "zitro" anyway?** Something is missing or the WiFi password is wrong: join it and open zitro.local.

Got a personal installer link from the shop by e-mail? Open it on your computer in Chrome or Edge. Your AI key is already in the link: tick the box that shows its last 4 characters, and it goes onto the stick right after the install, and the page says when it has arrived. If it doesn't, wait for the Zitro logo and click "Send my settings". Enter your WiFi on the page too, and Zitro is ready. Keep the link to yourself: it holds your key.

- **The browser can't open the stick?** Many Linux systems lock it at first. The page has a command to paste into a terminal once; then unplug the stick and plug it in again. Chromium from the Snap store needs `sudo snap connect chromium:raw-usb` too.
- **Stick not in the list, or no answer?** Same as on the Mac: try another cable, wake a StickS3 with its power button, or hold that button for about 2 seconds until the green light blinks and try again.

### Publishing the Firmware for the Installer Page (Developers)

After a release build of the Mac installer, `ZITRO_DEPLOY_HOST=<ssh host> installer/publish_web.sh` puts the same firmware online for the installer page and prints the folder to enter as `FIRMWARE` in `webpage2/install.js`. Test without a stick: `tests/run_all.sh web-installer`. To try the page locally, copy `installer/firmware` to `webpage2/downloads/firmware/<date>-<commit>` and run `php -S localhost:8000 -t webpage2`.

### Rebuilding the Installer (Developers)

After changing the firmware:

```bash
cd installer
NOTARY_PROFILE=<keychain profile> ./rebuild_installer.sh
./publish.sh
```

This compiles the sketch from scratch, tests the flasher, signs and notarizes the app, and checks the finished DMG, including a scan for API keys. Details: [installer/INSTALLER_GUIDE.md](installer/INSTALLER_GUIDE.md).

## Development and Deployment

### Building and Deploying Firmware

The project includes deployment scripts for building and uploading firmware to your AI Stick device.

#### Quick Deploy

```bash
./deploy.sh           # Build, upload, and open serial monitor
```

#### Advanced Options

```bash
./deploy.sh --build   # Build only (verify compilation without uploading)
./deploy.sh --clean   # Clean previous build and rebuild from scratch
./deploy.sh --monitor # Open serial monitor only (no build/upload)
./deploy.sh -y        # Auto-confirm all prompts (useful for CI/CD)
./deploy.sh --port=/dev/ttyUSB0  # Specify custom serial port
```

#### Verify Compilation Only

```bash
./verify.sh           # Compile without uploading (quick syntax check)
```

#### Which build is on the stick?

Development builds show two small grey lines under the logo at power-on: the newest feature keywords, then the commit and the build time, for example `build, fast, sticks3, voci` and `#9b0a4+, 18:23` (`+` means the sketch had uncommitted changes). Serial prints the same as `Dev build: …`. This comes from a hook that `./verify.sh` installs into arduino-cli's ESP32 core, so it works for compiles by hand too; `scripts/install_build_hook.sh --uninstall` removes it. Release builds made with `installer/rebuild_installer.sh` show the logo alone.

**Requirements:**

- arduino-cli installed (`brew install arduino-cli` on macOS)
- ESP32 board support (installed automatically on first run)
- Device connected via USB

## Available interactions

### Buttons (M5StickC Plus2 and M5Stack StickS3)
Both sticks press the same way. You use two buttons: Button A on the front (the "M5" key on the Plus2, the blue key on the StickS3) and Button B on the side.

- Button A (front)
  - Single click: ask a question, text answer only.
  - Double click: ask a question, text answer plus spoken audio.
  - Sleep wake: first press shows previous result; press again after 2 seconds to start recording.
  - While recording: tap once to start the recording over; tap twice quickly to cancel and show the last answer again.
  - AP mode: retry WiFi connection. A big WiFi symbol and a progress bar show the search, then "Verbunden!" with your network's name.
  - Lists and menus: choose. In the print lists: confirm the printer, then the page size. The last confirmation prints.
  - Timer list: leave the list.
- Button B (side)
  - **Click: go forward.** It acts at once: no waiting, no double press. What "forward" means depends on the screen: the next page, the next timer, the next printer, the picture or the 3D view of an answer, the written answer, scrolling down a tall picture. Where a screen has nothing to go forward to (the home screen, a plain written answer), a click opens the menu.
  - **Hold for about a second: the menu.** One menu everywhere: on top come the things this screen can also do, below them the usual menu (see "The menu" below). In menus and lists, holding goes back or closes them instead, and in the word trainer and the shop game it opens their own menu.
  - While recording: cancel, back to where you were.
  - On "Keine Timer aktiv.": any press goes back to the home screen.
  - Setup page (AP mode): hold for about 5 seconds to erase the WiFi networks. Zitro asks first: "WLAN-Daten löschen und neu starten?" Button A means yes; a click of Button B, or waiting 10 seconds, means no.
- The small button on the Plus2 (the power button, sometimes called Button C) only switches the stick on and off. Zitro doesn't use it for anything else. The StickS3's power button does the same.

**Each screen.** A screen can do two things with Button B: a click does the forward one, and the other one waits at the top of the menu. Examples:
- A globe, the stars, a molecule or a shape: click for the written answer; "Zoom" in the menu.
- A timeline, a recipe, a fact sheet or a Wolfram result: click for the next page; "Zurück" (back) in the menu.
- Music: click to pause and play; "Lautstärke" (volume) and "Farbige Noten" (coloured notes) in the menu.
- A picture: click to scroll down when it's taller than the screen; "Drucken" (print) and "Nach oben" (scroll up) in the menu.
- Deleting a timer never happens on a click: it's "Timer löschen" in the menu.

**Tabs.** The small tab next to Button B shows what a click does. Where holding does something else, the tab is longer and shows both: the click's symbol, then a small bar ▬ and what holding does (usually ⋯ for the menu). The power button never gets a tab. The home screen, a written answer and a picture show no tabs.

### More about the M5Stack StickS3
Zitro's firmware also runs on the StickS3, and the installer puts it there (from 1.3), keeping its WiFi and settings. For developers: `./verify.sh` builds it into `sketch/sketch_jan12a/build/esp32s3/`. A StickS3 that already runs Zitro takes an update of the app alone, which keeps its WiFi and settings: `esptool --chip esp32s3 -p /dev/cu.usbmodem<…> write-flash 0x10000 sketch_jan12a.ino.bin`. A new StickS3 comes with M5Stack's own firmware and needs the whole image instead, which also clears its settings: `write-flash 0x0 sketch_jan12a.ino.merged.bin` (not tried yet).

- The StickS3 presses exactly like the Plus2 (see "Buttons" above).
- Where the Plus2 shows its "M5" key on screen, the StickS3 shows its own front button: a thin, upright blue key with no label.
- Button B's tab sits next to the side button, low on that side, not in the middle, and as long as the button itself.
- The speaker volume stops at 75 %: louder can restart the StickS3 when it runs on battery.
- The Grove and Hat ports get no power from the StickS3: the converter that feeds them hummed quietly the whole time, and Zitro uses neither.

### Gestures
- Shake: a surprise, no voice playback. Half the time a fact, otherwise a scene, a shape, a star map or the time in a big city, all built in, so it works without WiFi. Switch it off in the settings ("Schuetteln aus").
- Rotate: rotate to the opposite orientation and back to toggle text vs image.
- Roll: toggles image zoom mode (contain vs cover) while image is shown.
- To save battery, the gyroscope (needed for roll and for turning 3D models) only runs while an image or 3D model is on screen. Shake and turning the stick still work everywhere.

### The menu
There is one menu, on every screen. Hold Button B for about a second and it opens. On the home screen, or on a written answer without a picture, a single click of Button B opens it too.

In the menu, each click of Button B moves to the next row right away, and Button A chooses. To close it, hold Button B or choose "Menü schliessen": you're back on the screen you came from. Pressing B twice quickly just moves two rows. The tab next to Button B shows ▼ for a click and ▬ ✕ for holding.

**On top: what this screen can do.** When you open the menu over an answer, a list or a view, its own rows come first, and the first of them is already selected. Then comes a line. Which rows you see depends on the screen:
- **Drucken** (Print): on a picture and on a Wolfram result. See "Print an image".
- **The job a click doesn't do**: for example **Zoom** (globe, stars, 3D models, graphs), **Zurück** (one page back), **Nach oben** (scroll a tall picture up), **Lautstärke** (music volume), **Anders einstellen** (another setting in a physics scene) or **Timer löschen** (delete the timer you see).
- **Farbige Noten** (Coloured notes): in music.
- **Text zeigen** (Show text): the written answer, where a click doesn't already lead there.
- A view's own switches, such as **Ton an** / **Ton aus** in the wave lab. These switch right away and the menu stays open.

A 3D view or a song waits while the menu is open and goes on when you close it. If you choose a function or one of the 16 things to try, you leave the screen underneath.

**Below the line: the usual menu.** Each row has a small picture: a timer, a flag for the tour, a parcel for the surprise, gears for the settings, and one for each of the 16 things to try.
- **Timer anzeigen** (Show timers): your running timers, or "Keine Timer aktiv." (press B there to go back to the start screen; the tab with ◀ next to B shows it).
- **Tour starten** (Start the tour): the guided tour.
- **Überraschung** (Surprise): a surprise, as when you shake Zitro.
- **Wörter üben** (Practise words): the word trainer, with the list you practised last.
- **Einstellungen** (Settings): the setup page.
- **Menü schliessen** (Close menu).

Below a line come 16 things to try: Wo ist Orion?, Wo ist die ISS?, Mondlandungen, Mondphasen, Foto: Marie Curie, T-Rex, Das Herz, DNA in 3D, Salzkristall, Wassermolekül, Ikosaeder, Kurve von x², Matterhorn, Uhrzeit in Tokio, Pfannkuchen and Twinkle Twinkle (in English when the stick speaks English). Each opens its star map, live map, timeline, fact sheet, 3D model, recipe or song straight away (Marie Curie: her photo comes when you turn the stick or click Button B), without asking the AI: it costs nothing and needs no AI key, only WiFi. Zitro doesn't read these answers aloud. Afterwards you can ask about it by voice, for example "Wie gross war er?" after the T-Rex.

With the parental lock on, between 8 pm and 6 am only the timers, the settings and closing work; everything else shows "Ich schlafe z z z".

### Voice commands
- All device settings can be changed by speaking naturally.
- The device uses GPT to understand what you want to change. Examples:
  - "Lautstaerke auf 100" or "Set volume to 150"
  - "Switch to English" or "Sprache auf Englisch"
  - "Aufnahme 10 Sekunden" or "Recording time 15 seconds"
  - "Kindersicherung ein" or "Parental lock off"
  - "Bildersuche aus" or "Turn off image search"
  - "Deep sleep auf 5 Minuten" or "Display sleep 60 seconds"
  - "Audioqualitaet hoch" (16000 Hz) or "Sample rate 8000"
  - "Schuetteln aus" or "Disable shake"
  - "Gespraechsgedaechtnis aus" or "Turn off conversation memory"
  - "Stelle meinen Wohnort auf Berlin" or "Set my home city to Tokyo" (also sets the time zone)
- Settings take effect immediately where possible (volume, recording, parental lock).
- When parental lock is enabled, responses are blocked between 20:00 and 06:00, but settings changes (like disabling the lock) still work.
- Say "Start onboarding mode", "WLAN Einrichtung starten", "Open settings page", or similar to enter AP/setup mode by voice.
- Say "Was kannst du?" or "Show me the tour" to start the guided tour.
- Say "Lass uns Verkäuferlis spielen" or "Let's play shop" to play shop in English.

### Guided tour

After setup, Zitro shows you around once by itself, also after an update. It takes about two minutes. There's the same guide for your phone or laptop at [zitro.spot/onboarding](https://zitro.spot/onboarding).

1. **Your own question.** Press M5 and speak. Zitro shows what it heard, then answers.
2. **A photo.** Stand the stick upright and back again to switch between the picture and its text.
3. **The stars.** Turn the stick to look around.
4. **A song.** Notes move across the screen and the one on the line plays.
5. **Everything else.** Four pages with four tiles each, printing on paper first ("Bild zeigen, B halten > Drucken"). Click Button B or tip the stick to slide. Tiles only show what's possible, they don't open. One tile is music: "Spiel Twinkle Twinkle". On the StickS3, the read-aloud tile says "Blaue Taste zweimal schnell" instead of "M5".

The side button does it all, as in every menu: click it to go on (▶), hold it for a second for the tour's menu. Each click counts at once, so tapping fast just goes faster. Nothing ends the tour by accident: holding Button B, or pressing M5, first asks what you want: **Continue**, **One step back** or **End tour**. In this menu, a click moves to the next row, holding closes it, and M5 picks a row. On the first screen and on "Your turn!" M5 is the thing to do, and there's nothing to go on to, so there a click of Button B opens the menu.

The tab next to the side button shows both: "1× ▶" for a click and a small bar ▬ with ⋯ for holding (in the menu, "1× ▼" for the next row and ▬ ✕ to close it).

Want to see it again? Ask "Was kannst du?" or "Show me the tour". "Start onboarding mode" still opens the WiFi setup.

During the tour, the tabs stay on the screen. It keeps the stick awake for 5 minutes after your last press. If the stick goes into deep sleep in the middle, the tour comes back the next time you switch it on.

### Practising English words

Your child can practise the English words from school with Zitro. Zitro brings no word lists of its own: you upload
your child's lists, and they stay with your stick only.

**Upload a list (parents).** Say "Wörterlisten hochladen". The stick shows a QR code: scan it with your phone. The page
zitro.spot/voci opens for your stick. Upload the unit's word list: a CSV file (from Excel: save as CSV), a Quizlet
text export or an Anki deck (in Anki, export with "Support older Anki versions" ticked). Check the preview, fix the
book and name if needed ("Young World 3", "Unit 1") and save. Mark the book your child uses now as "aktuell". There's
no account: the code in the QR code is the key, so don't share it. Lists that no stick uses for a year are deleted.

**Practise (children).** Press M5 and say "Unit 1 Englisch üben" (or "Young World 4 Unit 2 üben"). Zitro shows a
German word. Press M5 and say it in English. A green check means right, and Zitro says the word for you. Otherwise
Zitro shows what it heard and the right word. "Fast!" means it sounded right but Zitro can't be sure, so it doesn't
count. Don't know? Click the side button (?). After 10 words you see how many you knew; the ones you didn't come
back first next time.

**Spell.** Say "Unit 1 buchstabieren" or choose "Buchstabieren" in the menu. Spell the English word with English letter
names, one by one: "tee, eye, em, ee". Say every letter, also when two are the same ("pee, pee", not "double p").
The boxes fill with what Zitro heard: green is right, red is different, orange is missing.

**Menu.** Hold the side button to open it (on screens where the side button has nothing else to do, a click opens it
too): go on, answer in German instead, spell or say the words, print a word sheet, or stop. In the menu, and in the
list of books and word lists, each click of the side button moves down a row, M5 picks, and holding the side button
goes back, as in every menu.

**On paper.** "Voci-Blatt drucken" in the menu (or say "Druck mir die Voci von Unit 1") prints the unit as pages to fill
in, then the same pages with the answers.

### Playing shop in English

**Start.** Say "Lass uns Verkäuferlis spielen", "Ich will Bäckerei spielen" or "Ich kaufe ein". The start screen shows
the place and your side. A click of the side button picks the place (lemonade bar, bakery, shop); holding it opens the
menu, where you swap sides (you sell or you shop) or stop. Press M5 to start. Five guests or shopping lists make a round; a heart for each one you got
right the first time.

**You sell.** A guest comes in and orders in English: "Can I have two lemonades and a cookie, please?" Press M5 and
say what you hand over: "Two lemonades and a cookie". It lands on the counter. If it's not what the guest wanted, they
tell you ("Just two lemonades, please.") and show the order in pictures. Didn't understand? Click the side button
(?): the guest says it again slowly; click it again to see the order in pictures.

**You shop.** The seller greets you. Your shopping list shows pictures ("3x" and an apple). Press M5 and order in
English: "Three apples and a bottle of milk, please". If the seller understood something else, they ask back
("Three apples and a piece of cheese?") and the list shows what was right. Said only part of it? The seller asks
"Anything else?" and you add the rest: "and two carrots". Answer the question: to "How many
apples?" just say "Three". A click of the side button (?) says the words for you, the second time the whole order.

**Menu.** Hold the side button (where it has nothing else to do, a click works too): go on, swap sides, go to the next
place, or stop. In the menu each click of it moves down a row, M5 picks, and holding it goes back, as in every menu.

### Timers and reminders

- Set timers by speaking naturally:
  - "Erinnere mich in 90 Minuten an die Waschmaschine"
  - "Set pomodoro timer" (25 minutes)
  - "Timer auf 5 Minuten"
  - "Alert for tomorrow 5:30am"
- List active timers: "Liste mir die Timer" or "List pending timers"
- Clear all timers: "Loesche alle Timer" or "Cancel all timers"
- When you set a timer, a white card confirms it: a stopwatch with a check mark, the timer's name and when it rings (for example "in 10 Min"). Once that timer is deleted or has rung, the card is gone and Zitro shows the home screen instead.
- Timer list: one timer at a time on a white card with a stopwatch, its name and the time left (counting down live). Dots show which timer of how many.
  - Button A (✓): leave the timer list.
  - Click Button B: the next timer (with two or more timers).
  - Hold Button B: the menu, with **Timer löschen** (delete the timer you see) on top. With just one timer, a click opens this menu too. A click never deletes a timer.
- When a timer fires, the device plays an alert sound and shows a swinging bell with the reminder text, even if the display is asleep or in light sleep. The screen blinks white and black and the sound keeps repeating until you press Button A (✓ tab). If nobody reacts, the screen goes dark after the display sleep time (default 30 seconds) and the sound stops at the light sleep time (default 90 seconds).
- Hold the stick upright and the timer card, the timer list and the alert turn to portrait with it.
- Maximum 5 concurrent timers. Active timers prevent deep sleep so they can fire on time.

### 3D molecules

Ask how a substance is built, or ask for it in 3D:
- "Wie ist Koffein aufgebaut?" or "How is caffeine built?"
- "Zeig mir Aspirin in 3D" or "Show me aspirin in 3D"
- "Visualisiere Koffein" or "Visualize caffeine"

1. The model opens right away.
2. Turn the stick to look around the molecule. It stays where you turned it. Put it down and after 3 seconds the model turns slowly by itself.
3. Hold Button B and choose "Zoom" to zoom (3 steps). Press Button A to ask something new.
4. Click Button B to read the answer. A small cube at the bottom right means the model is still there: click Button B again, or rotate the stick to the opposite orientation and back.

Good to know:
- The bottom line names the molecule and its source, and shows which color is which atom: C, H, O, N and so on.
- All 3D data comes from PubChem. The AI only picks the name to look up, so a model is never made up.
- PubChem has no 3D model for some things, such as table salt, DNA and proteins. Crystals and proteins have their own views, below; for anything else you get the usual picture.
- General questions like "What is water?" still show a picture. Only pictures can be printed, so a 3D answer can't be printed yet.
- Shake, roll and rotate don't do anything while the model is on screen, so turning it can't trigger them.
- While you keep turning, the screen stays on, for up to 5 minutes after your last button press. Put the stick down and it goes to sleep as usual.

### More than pictures

Zitro can show much more than pictures. You don't choose a mode: just ask. Everything shown comes from a real source or exact math, and the bottom line names it. If there's nothing, you get the usual picture. Button A always asks something new.

When a result opens, small tabs at the buttons show what each one does: a microphone at Button A for a new question, and at Button B what a click does: lines of text for the written answer, an arrow for next, pause or play in music. After the small bar ▬ comes what holding does: ⋯ for the menu. On a timeline the arrows point left and right, the way the years run. After 3 seconds the tabs disappear so you can enjoy the whole picture. Press Button B and they show up again for a moment.

In every result view, holding Button B opens the menu, and the view's other job waits there on top: "Zoom", "Zurück" (back), "Lautstärke" and so on (see "The menu").

Proteins, anatomy, recipes, timelines, dinosaur fact sheets and the detailed globe load their data from zitro.spot, so they need WiFi.

#### Music on an endless band

Ask for a song by name, for example "Spiel Alle meine Entchen", "Wie geht Bruder Jakob?" or "Play Silent Night". The notes move across the screen and the one on the line plays.

Zitro knows 26 songs by heart, listed below, and they work without WiFi. When it is connected, it also finds 18 more on its own server, zitro.spot, such as Oh! Susanna and Der Mond ist aufgegangen. Every server song comes from an old printed songbook and is checked note by note against a second score, and `https://zitro.spot/data/music/SOURCES.txt` shows where each one comes from. The footer names the source, for example "Oh! Susanna - Holt 1848". Zitro has no recordings and finds a song by its title. Capital letters, umlaut spelling and punctuation don't matter, and some songs have a second name that works too, but a near miss such as a misspelled word isn't guessed. If it doesn't know a song, it says "I don't know that song. Try ...!" and suggests one it knows. If it can't reach its song list, it says "I can't reach my song list right now. Try ...!". Either way you still get a picture. Ask for "Ode to Joy" to hear the famous tune from Beethoven's Ninth. If you just ask for "Beethoven's symphony", Zitro may play that tune, or say it doesn't know it and suggest another song.

German: Alle meine Entchen, Hänschen klein, Fuchs du hast die Gans gestohlen, Kommt ein Vogel geflogen, Ein Männlein steht im Walde, Alle Vögel sind schon da, Der Kuckuck und der Esel, Kuckuck Kuckuck ruft's aus dem Wald, Backe backe Kuchen, Schlaf Kindlein schlaf, Guten Abend gut' Nacht, Häschen in der Grube, Summ summ summ, O Tannenbaum, Stille Nacht, Schneeflöckchen Weißröckchen, Wer hat die schönsten Schäfchen, Hänsel und Gretel, Bruder Jakob, Zum Geburtstag viel Glück.

English and others: Twinkle Twinkle Little Star, Row Row Row Your Boat, London Bridge, Jingle Bells, Ode to Joy, Here We Go Round the Mulberry Bush.

- **Button A:** new question.
- **Click Button B:** pause. Click again to carry on.
- **Hold Button B** for the menu. On top:
  - **Lautstärke** (Volume): change the volume: silent, low, regular, loud, and round again. Each new song starts loud.
  - **Farbige Noten** (Coloured notes): colourful note heads on or off. Every note gets its own colour, as on Boomwhackers: C red, D orange, E yellow, F green, G teal, A indigo, B violet (H in German). A sharp or flat keeps the colour of its letter, so F♯ is green. Zitro remembers your choice for the next song. This works on the StickS3 too now.
  - **Text zeigen** (Show text): show the text answer and stop the music. Click Button B there to hear the song from the start.
  - The song waits while the menu is open and goes on when you close it.

The music plays with one click on Button A, and loud means your normal volume from the settings. It keeps going round until you stop it, and pauses by itself after 5 minutes.

Jingle Bells plays the chorus only. Stille Nacht is the version sung today.

#### Function graphs

Ask Zitro to show a curve, for example "Visualisiere sin(x)", "Zeichne x^2 minus 3" or "Wie sieht die Kurve von 1 durch x aus?". Zitro draws the graph itself and calculates every point exactly.

- **Tilt the stick** left or right and hold it to slide along the curve. Hold it level again to stop. The top line shows x and y at the white dot.
- **Click Button B** for the text answer. Click it again to return to the graph.
- **Hold Button B** and choose **Zoom**: closer, then far away, then back to where you started, one step each time.
- **Button A** asks a new question.

Where a curve has no value, the line stops. That's correct: `1/x` has no value at 0, so there's a gap.

Questions like "Was ist das Integral von sin(x)?" or "Loese x^2=4" still go to Wolfram Alpha.

#### Recipes step by step

Ask how to make something: "Wie mache ich Pfannkuchen?" or "How do I make pizza?". If Zitro has that recipe, it opens right away. If not, you get the usual picture.

First you see what you need, then one step at a time.

- **Click Button B**: next. After the last step you're back at the text answer.
- **Hold Button B** and choose **Zurück**: back.
- **Button A**: new question, as always.

"Schritt 3/8" means step 3 of 8. A small number at the bottom right, such as 2/3, means this step goes on: click Button B.

An orange **"Erwachsene fragen"** marker means the step has something hot or sharp in it, or the oven. Ask a grown-up to help. Without the marker you should still take care: Zitro only looks for certain words.

There are 59 dishes, such as pancakes, pizza, soups, cakes and cookies. 37 of them are in German and 40 in English. If a recipe only exists in the other language, Zitro shows it in that language and says so at the bottom, for example "Wikibooks (EN)". Recipes with alcohol are left out.

The recipes come from Wikibooks, written by volunteers. They aren't all written for children, so some steps are long and use cooks' words.

#### Globe with a pin

Ask where a place is: "Where is the Matterhorn?" or "Wo liegt Paris?". Zitro shows the Earth with a yellow pin on that place.

- **Turn the stick** to turn the globe.
- **Turn it like a steering wheel**, or hold it upright: the globe stays exactly where it is, north up, and only the writing turns so you can read it.
- **Flick it quickly** and the globe keeps spinning, then slows down. Move the stick again to stop it.
- **Lost the pin?** A yellow arrow shows which way it is.
- **The little white house** is your home city, when it's on your side of the globe. Right next to the pin it stays away, so you can see where the pin points.
- **Click Button B** for the written answer. Go back to the globe and the pin is in the middle again.
- **Hold Button B** and choose **Zoom** to zoom in, one of three steps each time.
- **Button A** asks a new question.

Zitro only shows a globe for places Wikipedia has a position for, on Earth. For anything else, such as Mars, you get the picture. "What does the Matterhorn look like?" also gets a picture.

The dark side of the globe is where it's night right now.

#### World clock

Ask for the time: "Wie spät ist es in Tokio?", "What time is it in New York?", or just "Wie spät ist es?".

Zitro shows the Earth turned to that city, with a yellow pin. The time there is big at the top left, with how many hours it is ahead or behind. Your own time is on the right, next to a little white house, which also marks your home on the globe. Held upright, the city's time is above the globe and yours below. The dark side of the Earth is where it's night right now, and a little sun marks where the Sun stands straight overhead. Faint lines show the time zones, 15 degrees each.

- **Turn the stick** to turn the globe; **flick** it to spin.
- **Turn it like a steering wheel** or hold it upright: the globe stays put and the writing turns to be read.
- **Click Button B** for the answer as text. Go back to the globe and the city is in the middle again.
- **Hold Button B** and choose **Zoom** to zoom in.

Zitro has 320 cities built in: every capital and the biggest cities of the world. For other places, such as "Wie spät ist es in Knoxville?", it asks the Zitro server, so those need WiFi. If several places share the name, you get the biggest, and you can say which one you mean: "Wie spät ist es in Paris in Texas?". Zitro always works out the time itself, summer time included, so it needs to have been online once to set its clock. For a place it can't find, it says so.

Set your own city on the setup page under **Home city**, or say "Stelle meinen Wohnort auf Berlin". It also sets your Zitro's time zone. Any town works, not only the cities in the list: "Stelle meinen Wohnort auf Winterthur". A town you type on the setup page is looked up as soon as Zitro is online again; until then your old home stays.

Or let Zitro find its home: tick **Find home through zitro.spot** on the setup page. Zitro then asks zitro.spot roughly where its internet address is, usually your town or one nearby, and takes that as home. It's off unless you switch it on. With a VPN or mobile data it can be wrong, and since the home also picks the children's helpline Zitro names, check the place the setup page shows.

#### ISS live

Ask "Wo ist die ISS gerade?" or "Where is the ISS?". Zitro shows the Earth with the space station where it is right now, lit by the Sun as it is this moment. The grey line is where it has just been, the yellow one where it will fly in the next 90 minutes. At the top right: how high and how fast it flies; at the bottom: where it is. The little white house is your home: see when the ISS flies over you. Watch closely: it moves, once round the Earth in about an hour and a half.

- **Turn the stick** to turn the globe; **click Button B** for the answer as text; **hold Button B** and choose **Zoom** to zoom. Go back to the globe and the space station is in the middle again, where it is now.
- **Turn it like a steering wheel** or hold it upright: the globe stays put and the writing turns to be read.

A yellow arrow above the coordinates shows what lies right below the station: a sea such as the South Pacific, a country, a state such as Alaska, a canton, or an island such as Korsika. Long names scroll slowly. Over a few places whose border is disputed, such as Crimea or Kashmir, there's no name, only the coordinates.

Zitro gets the path from NASA through the Zitro server, so it needs WiFi. After three hours the path runs out: ask again.

#### Proteins, DNA and crystals

Ask how something is built, or ask for 3D:

- "Wie ist Hämoglobin aufgebaut?", "Zeig mir DNA in 3D"
- "Wie ist Kochsalz aufgebaut?", "Show me a diamond in 3D"

Zitro then shows a real model that you turn with your hand. It stays where you turned it; after 3 seconds lying still, it turns slowly by itself.

**Proteins and DNA** are a coloured ribbon that follows the molecule's chain. Each chain starts blue and ends red. Zitro knows about 50 famous ones, such as hemoglobin, insulin, lysozyme, GFP, antibodies, enzymes like pepsin and amylase, and DNA. Is yours not there? You get the usual picture. Models come from the Zitro server, so they need WiFi.

**Crystals** show the atoms in their real places, each element in its own colour. Zitro knows salt, diamond, graphite, ice, quartz, calcite, pyrite, fluorite, copper, gold, silver, iron and silicon. Ice shows only its oxygen atoms.

Questions like "What is an enzyme?" or "What is a diamond?" still get a photo.

The bottom line names what you see and where it comes from, such as "Haemoglobin - RCSB PDB 4HHB".

| Button | What it does |
| --- | --- |
| A | Ask something new |
| B, click | Show the written answer |
| B, hold | The menu: "Zoom" zooms in, three steps |

#### Night sky

Ask about a constellation or the stars: "Where is Orion?", "What does the Great Bear look like?", "Show me the night sky."

Zitro opens a star map. Turn the stick and look around. The stars move when you turn, and stay put when you stop.

The constellation you asked for is drawn in yellow. If you lose it, follow the yellow arrow.

- **Button A:** new question
- **Click Button B:** back to the written answer
- **Hold Button B** and choose **Zoom:** zoom in, three steps, then back

This is a map of all the stars, not a window. The stick has no compass and doesn't know where you are, so it can't point at the real stars above you. It shows the stars as they sit on the whole sky, all year round, without planets or the Moon.

#### Physics scenes and geometric solids

Ask how something works, and Zitro shows it moving.

- "Wie funktioniert ein Hebel?", "Warum schwimmt Holz?", "Warum gibt es Jahreszeiten?", "Warum knickt ein Stab im Wasser?", "Wie ist ein Kohlenstoffatom aufgebaut?"
- Play with sound: "Was ist eine Wellenlänge?", "Ich will mit Tönen spielen", "Was ist eine Schwebung?" open the wave lab (below).
- Light, waves and atoms: "Was passiert beim Doppelspalt?", "Warum macht ein Prisma Regenbogenfarben?", "Was ist eine Halbwertszeit?", "Was ist Chaos?" (double pendulum), "Warum klingt ein Krankenwagen anders, wenn er vorbeifährt?"
- Space: "Wo stehen die Planeten gerade?", "Warum läuft der Mars manchmal rückwärts?", "Warum steht die Sonne im Winter so tief?", "Was ist ein geostationärer Satellit?", "Wie gross ist Jupiter im Vergleich zur Erde?"
- For shapes: "Zeig mir einen Torus", "Wie sieht ein Ikosaeder aus?" Just "Pyramide" or "Prisma" shows the square pyramid and the triangular prism; light through a prism is the prism scene.

The Doppler and half-life scenes make sound: a siren that changes pitch, and the clicks of a Geiger counter. The wave lab plays its tone once you switch the sound on. The planets, the seasons and the Sun's path use today's date and your home city from the settings. Scenes that are sped up, slowed down or not to scale say so on screen.

Questions like "Was ist ein Magnet?" still bring a photo.

**Scenes:** a click of Button B shows the written answer, and clicking again brings the scene back. To change something (a heavier weight, a longer pendulum, another planet), hold Button B and choose **Anders einstellen** (in scenes with more than one setting). Button A asks something new.

**Wave lab:** tilt Zitro left or right to make the tone higher or lower; held level it plays 440 Hz, the note A. Tilt it toward you or away from you to make it quieter or louder. The wave on screen stretches and squeezes with the tone, at its true length in air, and shows how many times a second it swings (Hz), how long one wave is, and the nearest note.
- **Click Button B:** the next wave: sine, triangle, square, sawtooth, then two tones together: an octave, a fifth, and a beat that swells and fades.
- **Hold Button B** for the menu. On top: "Ton an" switches the sound on, "Ton aus" off again (the menu stays open, so you can switch back), "Text zeigen" shows the written answer. In the menu, each click of B moves down a row, Button A chooses, holding B closes it.
- The little speaker in the corner shows how loud it is: up to three sound waves, none when the sound is off or Zitro's volume is at 0.
- The sound is off every time the wave lab opens, and switches itself off 5 minutes after your last press, so Zitro can sleep.

**Shapes:** turn the stick to look around the shape. Shapes with flat sides show how many faces, edges and corners they have. A click of Button B shows the written answer; hold Button B and choose **Zoom** to zoom.

#### Timelines with pictures

Ask for a timeline: "Zeig mir den Zeitstrahl der Weltkriege" or "Show me a timeline of space exploration". "Zeig mir den Zeitstrahl der Geschichte des Lebens" or "Show me a timeline of the history of life" goes from the first cells, about 3.5 billion years ago, to us.

Topics: world wars, space exploration, dinosaurs, Roman Empire, inventions, Swiss history, ancient Egypt, ancient Greece, Middle Ages, explorers, aviation, railways, computers, Moon missions, Mars missions, Olympic Games, medicine, scientists, composers, painters, Earth's history, Cold War, famous buildings, communication, cars, the history of life.

- **Click Button B:** next event. After the last one you're back at the answer.
- **Hold Button B** and choose **Zurück:** previous event.
- **Tip the stick** to the right for the next event, to the left for the previous one.
- **Button A:** new question.

The big year runs while the band moves. A long empty stretch between two pictures means a long time. A small cut in the line at the top means even longer than it looks.

#### Dinosaurs and other animals of the past

Ask about one animal by name: "Erzähl mir vom T-Rex", "How big was a Brachiosaurus?" or "Tell me about Quetzalcoatlus". Zitro answers your question in words and shows a fact sheet. It works for dinosaurs, early birds like Archaeopteryx, flying saurians and sea reptiles of the dinosaur age. Pterosaurs and sea reptiles are no dinosaurs, and the sheet says so under the name ("Flugsaurier - kein Dinosaurier", "Meeresreptil - kein Dinosaurier"). General questions like "Warum starben die Dinosaurier aus?" get no sheet.

The pages, in this order (a page without content is skipped):

- **Picture**, with the name and where the picture comes from.
- **Facts**: length, height, weight, speed, egg, when it lived, when it was named, what its name means, what it ate and where it was found. Only what a source tells us is shown, so many animals have just a few rows. Where sources disagree you see a range, and a speed always says "geschätzt" (estimated). Long lists continue on the next page.
- **Size**: the animal drawn to scale next to a person of 1.70 m. If nobody knows its height, you see only a line for its length.
- **Fun fact**: "Wusstest du?", with its source.

- **Click Button B:** next page. After the last one you're back at the answer.
- **Hold Button B** and choose **Zurück:** previous page.
- **Tip the stick** to the right for the next page, to the left for the previous one.
- **Button A:** new question.

The fun facts, the speeds and the pictures of the lesser-known animals were chosen by Zitro's builder (an AI), and no person checked them. If Zitro has no fact sheet for an animal, it says so and shows the usual picture. Fact sheets load from zitro.spot, so they need WiFi.

#### Organs, skeleton and cells

Ask for a body part in 3D, or ask what's inside: "Zeig mir das Herz in 3D", "Was ist im Herz?", "Wie sieht das Auge innen aus?", "Wie ist eine Pflanzenzelle aufgebaut?"

Zitro knows the heart, brain, lungs, stomach, liver, kidney, skeleton, skull, eye and hand bones. It also knows the animal cell, plant cell, red blood cell and nerve cell. For anything else, or when a model can't be loaded, you see a picture as usual.

Turn the stick and the model turns with it. Hold Button B and choose **Zoom** to zoom in. Button A asks something new.

A click of Button B shows the other view: from the outside to the inside, or the other way round. Click it again for the text answer. "Text zeigen" in the menu takes you straight there.

The inside view is cut open, with the name of each part beside it in its colour. It always stays turned towards you. Zoom in and the words make room for the model.

Heart, brain, kidney, eye, liver, lungs and skull have a real inside, from anatomy research, made simple enough for this small screen. With liver and lungs, part of the tissue is taken away so you can see the tubes inside: the screen says "Gewebe entfernt". The stomach, skeleton and hand have no inside view, because the research models don't have one.

The cells are always shown open. They are drawn from what school books describe, and they carry the sign "Vereinfachtes Schema", because they are simple drawings and not measurements.

#### Calculations and formulas

Ask Zitro to calculate something: "Was ist die Ableitung von x^2 sin(x)?", "Löse x^2 + x - 1 = 0", "Wie gross ist das Volumen eines Torus mit Radius 5 cm?"

The result opens right away, with real fractions, powers and roots. The small grey lines say what Wolfram assumed, like "assuming inner radius b": they matter, so read them.

- **Click Button B**: next page. After the last page you see Zitro's text answer. Click again to go back to the start.
- **Hold Button B** for the menu. On top: **Drucken** to print, **Zurück** for one page back (from the second page on), **Text zeigen** for the text answer.
- Printing: Zitro fetches Wolfram's full picture of the result and opens the printer list. The print shows that picture, not the formula on the screen, and the picture stays on screen afterwards.
- **Button A**: new question.

The numbers come straight from Wolfram|Alpha, unchanged, and a long number carries on in the next line. The bottom line shows what Wolfram understood. If Wolfram's answer can't be shown as text, you get the Wolfram picture as before. Some answers have a plot too: it comes as a page of its own.

### Answer sources and media
- Calculations and formulas come from Wolfram Alpha, shown as sharp text. Plain function plots ("Draw x^2") get Zitro's own graph.
- Requests to create images use OpenAI image generation (GPT Image 2.5 Flare, falling back to GPT Image 1.5).
- If a related Wikipedia article is found, the device also shows an image.
- Time questions ("what time is it?") return the current time including seconds.

### Web setup (AP mode)
- If no WiFi network is stored or no AI provider key is configured, the device creates an AP named "zitro". It does the same when you ask a question and no known WiFi is around, so you can add the network you're in.
- Connect to it — a captive portal should auto-open. If not, browse to `zitro.local` or `192.168.4.1`.
- Setup page actions:
  - **WiFi**: Add a network (SSID + password), reorder networks with Up/Down buttons, delete a network.
  - **AI**: Choose the provider (Zitro, OpenAI, Claude, Infomaniak, or OpenAI-compatible), paste keys, pick models. See "Choosing your AI".
  - **Settings**: Conversation memory, language (DE/EN), recording duration (1-30 seconds), audio quality (8 kHz standard or 16 kHz high), speaker volume, sleep timeouts, feature toggles and gesture controls. Out-of-range values are corrected to the nearest allowed value.
  - The device restarts after adding a network. AI and device settings are saved immediately and used from the next question on. After saving the AI tab, the page offers to restart Zitro; pressing Button A on the setup screen also leaves setup mode.

### Power and sleep
- After inactivity: display sleep ~30s, light sleep ~90s, deep sleep ~180s. The three times can be changed on the Settings tab and are used right away.
- Before sleeping, Zitro switches off WiFi, the screen, the motion sensor, the microphone and the speaker to save battery.
- Press Button A to wake. Deep sleep reboots and restores the last response if possible.
- Zitro doesn't wait for WiFi when it wakes: you can ask right away while it looks for the network in the background. A WiFi symbol pulses grey and white in the top right corner meanwhile. Once Zitro is connected, it gets a green tick for a moment and fades away. If your question is ready before the WiFi is, Zitro shows a big WiFi page with the network it's trying and a progress bar, then answers as soon as it's online.
- With a reminder timer running, Zitro stays in light sleep (not deep sleep) so the alarm can ring on time; this uses more battery.

## User interface hierarchy

- Boot and connection
  - Power on or wake (the logo appears for 2 seconds, 1 second when waking from deep sleep; two playful little pops sound on power-on and restart, at your speaker volume, and stay quiet when waking from deep sleep)
  - WiFi search in the background: the screen doesn't wait for it
  - AP setup mode (screen with SSID + IP, web setup page)
- Home / idle
  - "[lemon] Press [M5] button to ask a question" (M5 drawn as a key), tilted-phone shake icon + "Shake for a surprise." On the StickS3 the key is a thin, upright blue key without a label, like its front button. In German: "Drück die [M5] Taste und stell eine Frage", "Schüttle mich!"
  - WiFi symbol in the top right corner while Zitro is still looking for WiFi: pulsing grey and white while it searches, grey when it found no known network. When it is connected: the WiFi symbol with a green tick, which fades away after about a second
  - Battery indicator appears when low
  - Rotate icon appears when an image is available
- Question flow
  - Recording (large mic icon + progress; the WiFi symbol too while WiFi is still being searched)
    - Tap: "Restarting..." and record again
    - Double tap: cancel, back to the last answer
  - Waiting for WiFi, only if Zitro isn't connected yet: big WiFi symbol whose arcs light up outwards, "Suche WLAN...", the network it's trying (or "Netze in der Nähe" while it looks around), and a lemon-yellow progress bar
    - No known WiFi found: the WiFi page in grey, "Kein bekanntes WLAN", then the setup screen
  - Transcribing (icon)
  - Thinking (large robot icon) / Calculating / Creating image / Finding image
  - These screens speak the stick's language (Settings → Language). In German, the default: "Ich verstehe...", "Ich überlege...", "Ich rechne...", "Ich male...", "Ich suche ein Bild...", "Nochmal von vorn...", and so on. The setup screen with the QR code stays in English.
  - Answer (text view)
  - Optional image view
    - Scroll controls
    - Zoom mode toggle
    - Printer discovery
    - Printer selection
    - Page size and zoom
    - Print result
- Timer / Reminder
  - Timer confirmation screen (white card: stopwatch with check, name, "in 10 Min")
  - Timer list view (white card, stopwatch; tabs: ✓ Button A back, Button B: a click for the next timer, holding for the menu with "Timer löschen")
  - Timer alert (swinging bell + text, blinking white/black, repeating sound, Button A to dismiss)
  - All three also in portrait when the stick is held upright
- Sleep states
  - Display sleep
  - Light sleep
  - Deep sleep (restore last state on wake)

## Easy user guide

### Quick start
1. Power on the device and wait for the logo to go.
2. On the home screen, press Button A once and speak your question.
3. Wait for the answer on screen. The device records for about 5 seconds.

### Hear answers out loud
- Double click Button A to ask a question and hear the spoken response.

### Surprise
- Shake the device for a surprise: a random fact, or a scene, shape, star map or world time to look at. No voice.

### Reading answers
- Empty lines between paragraphs take only half a line, so more text fits on screen.
- Long answers and facts are set with slightly tighter line spacing so they stay on screen.

### View images
- If an image is available, a rotate icon appears on the text screen.
- Toggle to the image by:
  - Rotating the device to the opposite orientation and back, or
  - Clicking Button B.
- Scroll a tall image:
  - Each click of Button B scrolls down, however you hold the stick. To scroll up, hold Button B and choose "Nach oben".
  - On a picture that fits the screen, a click of Button B opens the menu.
- Back to the text: hold Button B and choose "Text zeigen", or rotate the device and back.
- Zoom:
  - Roll the device to toggle contain vs cover zoom.

### Animated GIFs
- Animated GIFs play on the screen at their own speed. They keep playing while you scroll, zoom or turn the stick, and stop when another screen takes over. They pause while the display sleeps and go on when you wake it.
- A GIF stays a still picture (its first frame) when it has only one frame, is larger than about 350 x 350 pixels, or is over 300 KB, because Zitro only downloads the first 300 KB.
- Printing uses the first frame. See-through parts of a GIF print white and show black on the screen.

### Print an image
1. Switch to image view (the picture must be on screen, not the text).
2. Hold Button B for about a second to open the menu, and choose "Drucken" (it's already selected at the top). Zitro searches for printers. On a Wolfram result, "Drucken" is in the menu too.
3. The printer list shows each printer by its own name (for example "Canon TS5100 series") with a printer icon; the selected one is highlighted in white.
   Small tabs at the screen edge sit right next to the button they belong to:
   - ✓ (white tab, next to Button A): use the selected printer
   - Next to Button B: ▼ for a click, the next printer; then a small bar ▬ and ✕ for holding, which cancels printing
   With only one printer there is no next one: then a click of Button B cancels too, and the tab shows ✕ alone.
   Hold the stick upright and the list turns to portrait: one printer at a time as a big card, with dots showing which one of how many. The tabs still sit next to the buttons.
4. Pick the page size (the buttons work the same: Button A prints, a click of Button B is the next size, holding Button B goes back to the printers). A small page picture in each row shows where your picture goes on the A4 sheet. Zitro remembers your last choice.
   - **Fit to page**: the whole picture, as large as it fits.
   - **Fill page**: fills the sheet; the edges of the picture get cut off.
   - **Half + text**: the whole picture in the top half, the answer in small text below it.
   - **Half page**: the whole picture in the top half, the rest stays empty.
   - **Zoom**: press ✓, then click Button B to step from 10% to 200% of the "Fit to page" size, and ✓ to print. Above 100% the edges get cut off.
5. A printer icon with a check (Sent!) or a cross (Print failed) shows the result, then the picture comes back.

Every page gets a small footnote at the bottom: where the picture comes from, and "Printed with" 🍋 https://zitro.spot. It follows the device language.

Good to know:
- Pages are A4, with margins of about 1 cm (the printer can't print to the very edge this way).
- Wikipedia pictures are small, so large prints look a bit blocky. "Half page" or a lower zoom looks sharper.
- Zitro asks each printer what it can take. Black-and-white printers get a grey page. If a printer refuses the page, Zitro tries another resolution, then grey, on its own. It may take a few seconds longer.
- A printer that takes none of these pages gets the plain picture file instead: no size choice applies and no footnote is added.

### WiFi setup and device configuration

1. Enter setup mode by either:
   - Waiting for the device to automatically enter AP mode (if no WiFi network or API key is stored, or when you ask a question and no known WiFi is around), or
   - Holding Button B and choosing "Einstellungen" (Settings) in the menu, or saying "Open settings page".

2. Connect your phone or computer to "zitro" (or scan the QR code on the screen).
3. The setup page opens automatically (captive portal). If not, open `zitro.local` in your browser (or `192.168.4.1`).
4. **First-time setup**: A welcome screen leads you to the **AI** tab to choose a provider and paste its key, then to the **WiFi** tab.
5. Configure device settings:
   - Choose an AI provider and enter its key (required). See "Choosing your AI".
   - Turn conversation memory on or off (default: on)
   - Set language to German (DE) or English (EN)
   - Adjust recording duration (1-30 seconds, default 5)
   - Choose audio quality: Standard (8 kHz, faster uploads) or High (16 kHz, best quality)
   - Configure sleep timeouts (display, light, deep sleep)
   - Enable/disable features: image search, Wolfram Alpha, local quotes, parental lock
   - Enable/disable gestures: shake for a surprise, double-click for audio, roll for zoom, rotation for toggle
   - Home city: sets the time zone (summer time included) and "here" for the world clock (default Zurich). Any town works; one that isn't in the list is looked up once Zitro is online
   - Find home through zitro.spot: off unless you tick it. Zitro then takes the town its internet address belongs to as home (roughly; IP Geolocation by DB-IP)
   - Set speaker volume (0-255, default 210)
6. Add WiFi networks, reorder, or delete old ones.
7. Save settings. The page says below the button whether it worked. They apply from the next question on; adding a WiFi network restarts the device.
   - After saving a key, a green tick with its last 4 characters appears below the field. The field itself is empty again: that's normal, the key is stored.
   - If a field is refused, the page names it and nothing is saved. Correct it and save again.
   - If a WiFi network is stored, tap **Restart now** to leave setup mode and start asking. Pressing Button A on the stick works too.
   - The setup page has no internet, so it can't try the key out. If the provider refuses it, Zitro says "API key rejected" at your first question.

### "Connection not secure" ("Verbindung nicht sicher")

Zitro shows this when the server that answers can't prove that it is the real one. Your question and your key stay on the stick.

- It mostly happens in WiFi networks with a login page (hotel, train) and in some school or company networks that look into the traffic.
- Use another WiFi: at home, or the hotspot of a phone.
- If it happens in every WiFi, check the base URL of your own AI server on the setup page.
- Some login pages answer nothing at all. Then Zitro shows "No connection" ("Keine Verbindung"). Another WiFi helps here too.
- Pictures or the voice can be missing for the same reason. The answer still shows.

### Language and character support

The device natively supports text in 30+ languages with proper character rendering:
- **European languages**: German (ä,ö,ü,ß), French (é,è,à,ç), Spanish (ñ,á,ó), Polish (ą,ć,ł), Czech, and more
- **Greek alphabet**: Full support for Greek characters (Α,Β,Γ,Δ...)
- **Cyrillic script**: Russian, Ukrainian, Bulgarian (А,Б,В,Г...)
- **Hebrew**: Full Hebrew character set (א,ב,ג,ד...)
- **Character range**: 0x20-0x5FF (1,504 glyphs)

Characters display correctly without conversion - umlauts and special characters render as they should.

### Reset WiFi credentials
- Open the setup page first (see above).
- On the setup page, hold Button B for about 5 seconds. Zitro asks "WLAN-Daten löschen und neu starten?" (Erase WiFi and restart?).
- Press Button A to erase the WiFi networks and restart. A click of Button B, or waiting 10 seconds, keeps them.

### When your child shares a worry
- Zitro is not a friend or a counsellor, and says so. If your child tells it about something sad, scary or painful ("Niemand will mit mir spielen", "Ich habe Kopfweh"), Zitro answers kindly in a sentence or two and suggests talking to you, a teacher or the school social worker.
- If it sounds serious, for example someone hurts your child or it doesn't want to live any more, Zitro names the free children's helpline: 147 (Pro Juventute) in Switzerland, 147 (Rat auf Draht) in Austria, 116 111 (Nummer gegen Kummer) in Germany, and 112 in acute danger. Which one depends on the home city in the settings. For other countries Zitro names no number and tells your child to get an adult right away.
- These answers never show a picture.

### Parental lock
- Say "Kindersicherung ein" to enable.
- Say "Kindersicherung aus" to disable.
- When enabled, the device goes to sleep between 20:00 and 06:00.

### Sleep and wake

- The display sleeps after about 30 seconds of inactivity.
- Light sleep starts after about 90 seconds, deep sleep after about 3 minutes.
- Press Button A to wake and show the previous result.
- Wait at least 2 seconds, then press Button A again to start a new recording. The press that wakes Zitro never starts a recording by itself.
- You don't need to wait for WiFi. Zitro looks for it in the background: first the network it used last, then all networks around in one go, the strongest known one first. While it searches, a WiFi symbol pulses grey and white in the top right corner of the home and recording screens. When it's connected, the symbol shows a green tick for a moment, then fades away. If you finish your question before that, Zitro waits with "Transcribing..." until it is connected.
- No known network around (at a friend's, say)? The symbol stays grey and Zitro tries again every 30 seconds. Ask a question anyway, and Zitro opens the setup screen so you can add the network.
- Deep sleep restarts and restores the last answer, with its picture or 3D model if it can. Pictures Zitro drew are kept on the stick for this; other pictures and models are fetched again. A Wolfram picture isn't kept, so that answer comes back without it.

## Screenshots of the device screens

With the stick connected over USB, run:

```bash
python3 scripts/capture_screens.py /dev/cu.usbserial-XXXX tour
```

Zitro draws each main screen once and sends it over USB. The PNGs land in `screenshots/states/`. Use `shot` instead of `tour` to capture only what is on screen right now.
