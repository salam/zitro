# Zitro

**The AI you ask and put down.** One question, one answer, then it goes quiet.

Zitro is a pocket-sized voice assistant for curious minds, made for children and their families. Press the button, ask out loud, read or hear the answer. No feed, no notifications, no ads, no account.

### [Order your Zitro at zitro.spot →](https://zitro.spot/shop.html)

Ready to use out of the box, or [install it for free](https://zitro.spot/?download=true) on a stick you already own.

![A hand holding the Zitro stick](webpage2/images/og-zitro.jpg)

## What Zitro does

- **Answers questions out loud**, in your own language. "Why is the sky blue?" "What's 12% of 340?"
- **Shows real things next to the answer**: photos from Wikipedia, molecules and organs you turn in your hand, a globe with a pin, the night sky, the ISS live, timelines, recipes, music notes and function graphs.
- **Calculates with Wolfram Alpha**, so numbers are computed, not guessed.
- **Helps every day**: timers and reminders, a world clock, an English vocabulary trainer with your own word lists, and printing a picture on your home printer.
- **Listens only while you ask.** The microphone is on from the button press until your question ends, never before, never after.

See everything on [zitro.spot](https://zitro.spot), or read the full [user guide](USERGUIDE.md).

## How the product is built

Zitro has three parts. You own the first, you choose the second, and the third is this repository.

| Part | What it is |
| --- | --- |
| **The stick** | A small open device from M5Stack: the [M5Stack StickS3](https://docs.m5stack.com/en/core/StickS3) or the [M5StickC PLUS2](https://docs.m5stack.com/en/core/M5StickC%20PLUS2). It has a screen, a microphone, a speaker, a motion sensor, WiFi and a battery. |
| **The Zitro firmware** | The software on the stick. It records your question, talks to the AI, draws the answer and runs the timers, views and games. It is open source, and you find it here. |
| **The AI service** | The "brain" that answers. It runs on the internet, not on the stick. You pick the provider and use your own key. |

Two smaller things complete it:

- **The installer** puts the firmware on a stick: an app for the Mac, or a [page in the browser](https://zitro.spot/install.html) on Linux. A stick from the [shop](https://zitro.spot/shop.html) comes with Zitro already installed.
- **zitro.spot** hosts prepared, static data that some views load, such as 3D models, songs and timeline pictures, and your own vocabulary lists if you upload any.

Setup takes a few minutes and needs no app: the stick opens its own "zitro" WiFi, you join it with your phone and enter your home WiFi and your AI key.

## How answering works

The stick is too small to run an AI itself. It needs WiFi, and each question travels to the services you chose and back:

```
 you speak ──► the stick records while you ask
                    │
                    ▼
        1. speech-to-text service      your voice becomes text
                    │
                    ▼
        2. the AI you chose            the text becomes a short answer
                    │
                    ▼
        3. real sources                photo, 3D model, calculation
                    │
                    ▼
 the stick shows the answer and, if you like, reads it aloud
```

1. **Your voice becomes text.** The recording goes to a speech-to-text service: OpenAI by default, or Infomaniak in Switzerland.
2. **The AI writes the answer.** The text goes to the provider you picked: OpenAI (ChatGPT), Anthropic (Claude), Infomaniak AI (Switzerland), or any OpenAI-compatible service. The AI returns a short answer and names what to look up, for example a photo or a molecule.
3. **Pictures and numbers come from real sources.** The stick fetches them itself: photos from Wikipedia and Wikimedia Commons, molecules from PubChem, protein structures from RCSB PDB, calculations from Wolfram Alpha. The AI never supplies the data for these, so a found photo is a real photo. Only when you ask Zitro to *draw* something does an AI make the picture.
4. **The answer is read aloud** by a text-to-speech service, OpenAI or Microsoft Azure Speech (Switzerland), if you turned read-aloud on.

Some things need no AI at all: the clock, running timers and the home menu's ready-made questions come from the stick itself.

### Your key, your choice

- **You bring your own AI key.** You create a key at the provider and enter it once on the setup page. The provider bills you directly for what you use. Zitro adds no subscription.
- **Keys stay on the stick.** No key is built into the firmware, and the setup page never shows a stored key again.
- **No Zitro server sits between you and the AI.** Questions go straight from the stick to your provider. There is no Zitro account.
- **Short memory.** Zitro remembers the last 10 minutes of a conversation for follow-up questions, in working memory only. You can turn this off.
- **Some providers need a second key.** Claude and most compatible services can't hear or speak, so voice input and read-aloud need an OpenAI key as well. The [user guide](USERGUIDE.md#choosing-your-ai) lists what each choice needs.

An AI can be wrong. The sentence comes from the AI, the photo comes from Wikipedia, so an answer that matters gets checked in a book or with a grown-up.

## Get Zitro

| | |
| --- | --- |
| **Order it ready to use** | [zitro.spot/shop.html](https://zitro.spot/shop.html): a stick with Zitro installed and a USB-C cable. |
| **Install it yourself** | Buy one of the two sticks, then [get the free installer](https://zitro.spot/?download=true). |
| **First steps** | [Printable getting-started sheet (PDF)](https://zitro.spot/guide/zitro-getting-started-en.pdf) |

## For developers

The firmware is an Arduino sketch for the ESP32.

| Folder | Contents |
| --- | --- |
| [sketch/sketch_jan12a/](sketch/sketch_jan12a/) | The firmware |
| [installer/](installer/) | The Mac installer and the flasher |
| [webpage2/](webpage2/) | The zitro.spot website, shop and prepared data |
| [tests/](tests/), [test/](test/) | Tests that run without a stick |
| [docs/](docs/) | Design notes and findings |

- `./verify.sh` compiles the firmware for both sticks.
- [REQUIREMENTS.md](REQUIREMENTS.md) describes how everything behaves, [USERGUIDE.md](USERGUIDE.md) how to use it, and [RELEASE_NOTES.md](RELEASE_NOTES.md) what's new.

---

Built by [Matthias Sala](https://matthias.sala.ch). Designed in Switzerland.
