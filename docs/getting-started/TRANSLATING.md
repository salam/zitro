# Translating the getting-started sheet

`strings/en.json` is the source and `strings/de.json` a finished example. Write `strings/<lang>.json` with the same keys, in the same order.

Readers: families who just got a Zitro, children included. Write the way a friendly native speaker would put it on a printed sheet: short, warm, informal "you" where that is normal. Translate the meaning, not the words. The same terms as on the website: look them up in `webpage2/i18n/<lang>.json` (keys and English text in `webpage2/i18n/en.json`).

Keep as they are: `lang` is your code; `k` and `img` values; `<b>` tags around the matching words; Zitro, StickS3, PLUS2, M5, M5StickC PLUS2, M5Stack StickS3, "zitro", SETUP, zitro.local, 192.168.4.1, zitro.spot/onboarding, platform.openai.com/api-keys, USB-C, OpenAI, ISS, Orion. Use the language's own quotation marks and decimal sign. No em dashes.

- **The setup page speaks only English and German.** So the buttons **Let's start**, **Save AI settings**, **Add network** and **Settings** stay in English, exactly as on the page. Add a translation in brackets only where it fits.
- **`tips[1]`** tells the reader about languages: "**The menus are in German.** Ask in <your language> and Zitro answers in <your language>. If you choose English under **Settings**, it answers in English." (With the stick set to English, the firmware asks the AI for English answers to every question.)
- **Questions to say (`say`, `first_say`, the second item in `more`, and the quoted commands in the running text)**: natural spoken sentences in your language, as short as possible. Use the local names of songs, places and stars.
- **`cards` "words"**: the trainer is for German speakers who learn English. Say so, as the English does.
- **`wifi_label`** (optional): "WiFi: zitro" with your word for WiFi.
- **`site`**: two link texts for the homepage. `pdf` prints this sheet, `onboarding` opens the step-by-step guide.
- **Length**: keep headings of the steps to 2 short lines (about 22 characters), `skip_p` under 95 characters, and the items in `more` on one line (about 48 characters for both parts together).

**Arabic, Hindi, Bengali, Chinese:** Zitro hears these languages, but its screen can't show their letters. So everything that is said to Zitro stays in English (as in en.json, in “…”), and the reader gets the meaning next to it:
- every card gets an extra key `say_tr` after `say`: the question in your language, without quotation marks;
- in `more`, the first item in your language makes the meaning clear;
- after `first_say` and other English commands in running text, add the meaning in brackets where it isn't obvious;
- `tips[1]`: "**Ask in English or German.** Zitro's screen can't show <your script> letters yet. Its menus start in German; for English, set it under **Settings** before step 4 and save."
- Arabic also gets `"dir": "rtl"` after `lang`.

Then check and build, and look at both sides:

    python3 docs/getting-started/check.py <lang>
    python3 docs/getting-started/build.py <lang>
    pdftoppm -r 90 -png webpage2/guide/zitro-getting-started-<lang>.pdf <some temp folder>/<lang>

The build says how much it had to shrink the type on each side. Aim for 94 % or more; shorten the text if it says 91 % or 88 %.
