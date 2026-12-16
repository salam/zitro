#!/usr/bin/env python3
"""Build the two-sided A4 "Get started with Zitro" sheet.

  python3 docs/getting-started/build.py [lang ...|all]     (default: en)

Writes webpage2/guide/zitro-getting-started-<lang>.pdf, linked on the homepage.
Words: strings/<lang>.json. Layout: this file. Stick screens: img/ (<name>-<lang>.png wins over <name>.png).
The phone pictures are the firmware's own setup page, rendered from the sketch on every build.
Needs Google Chrome, Pillow, opencv-python (QR code) and poppler (pdfinfo).
"""
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

import cv2
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SKETCH = ROOT / "sketch/sketch_jan12a/sketch_jan12a.ino"
GUIDE_URL = "https://zitro.spot/onboarding/?lang="  # German or English, like the stick
WIFI_QR = "WIFI:T:nopass;S:zitro;P:;;"  # The same code the stick shows (generate_wifi_qr.py)


# Heading font, body font. Sniglet and Instrument Sans only cover western Europe; the rest comes from Google Fonts.
WESTERN = ("Sniglet", "Instrument Sans")
NUNITO = ("Nunito", "Noto Sans")
FONTS = {**dict.fromkeys("ro pl cs sk hu hr sl bs sr lv lt mt tr et bg mk uk be ru".split(), NUNITO),
         "el": ("M PLUS Rounded 1c", "Noto Sans"), "ar": ("Baloo Bhaijaan 2", "Noto Sans Arabic"),
         "hi": ("Baloo 2", "Noto Sans Devanagari"), "bn": ("Baloo Da 2", "Noto Sans Bengali"),
         "zh": ("ZCOOL KuaiLe", "Noto Sans SC")}
LATIN_FIRST = {"ar", "hi", "bn", "zh"}  # Their English questions and names look right in the Latin font
WEIGHTS = {"Nunito": "900", "ZCOOL KuaiLe": "400"}


def chrome(*args):
    for attempt in range(3):  # Headless Chrome sometimes never ends: give up after a minute and start over
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as profile:
            try:
                subprocess.run([CHROME, "--headless", "--disable-gpu", f"--user-data-dir={profile}", "--hide-scrollbars",
                                "--allow-file-access-from-files", "--virtual-time-budget=15000", *args],
                               check=True, capture_output=True, timeout=60)
                return
            except subprocess.TimeoutExpired:
                print("Chrome hangs, trying again", file=sys.stderr)
    sys.exit("Chrome didn't finish")


def phone_shots(lang, tmp):
    """The setup page as a phone shows it: the AI tab and the WiFi tab, filled with sample values."""
    source = SKETCH.read_text()
    start = source.index('setupPage = R"rawliteral(') + len('setupPage = R"rawliteral(')
    page = source[start:source.index(')rawliteral"', start)]
    for weight, name in ((400, "Regular"), (800, "ExtraBold")):
        page = page.replace(f"/f/sniglet-{weight}.woff2", (ROOT / f"fonts/Sniglet-{name}.ttf").as_uri())
    page_lang = "de" if lang == "de" else "en"  # The setup page speaks German and English
    home = {"de": "Mein WLAN"}.get(page_lang, "My home WiFi")
    stub = f"""<script>
      Object.defineProperty(navigator, 'language', {{value: '{page_lang}'}});
      Object.defineProperty(navigator, 'languages', {{value: ['{page_lang}']}});
      window.fetch = function(u) {{
        var d = u === '/networks' ? [] : u === '/cities' ? [] : {{provider: 'openai', keys: {{}}, aiReady: false}};
        return Promise.resolve({{ok: true, json: function() {{ return Promise.resolve(d); }}}});
      }};</script>"""
    shots = {}
    for tab, last, fill in (("ai", "apiKey", "document.getElementById('apiKey').value='x'.repeat(22);"),
                            ("wifi", "addNetworkBtn", f"document.getElementById('ssidInput').value='{home}';"
                               "document.getElementById('passInput').value='x'.repeat(10);")):
        after = f"""<script>setTimeout(function() {{ startTutorial(); switchTab('{tab}'); {fill}
          // Longer languages push the last field down: move the page up so the phone still shows it
          var below = document.getElementById('{last}').getBoundingClientRect().bottom - 538;
          if (below > 0) document.body.style.marginTop = -below + 'px'; }}, 600);</script>"""
        inner = tmp / f"setup-{tab}.html"
        inner.write_text(page.replace("<head>", "<head>" + stub, 1).replace("</body>", after + "</body>"))
        outer = tmp / f"frame-{tab}.html"
        outer.write_text(f'<body style="margin:0"><iframe src="{inner.name}" '
                         'style="border:0;width:375px;height:780px;display:block"></iframe>')
        png = tmp / f"phone-{tab}.png"
        chrome("--window-size=600,780", "--force-device-scale-factor=2", f"--screenshot={png}", outer.as_uri())
        # Few flat colours: a smaller PDF that looks the same
        Image.open(png).convert("RGB").crop((0, 100 * 2, 375 * 2, 560 * 2)).quantize(40, dither=0).convert("RGB").save(png)
        shots[tab] = png.as_uri()
    return shots


def qr_svg(text):
    matrix = cv2.QRCodeEncoder.create().encode(text)
    dark = [(x, y) for y, row in enumerate(matrix) for x, v in enumerate(row) if v < 128]
    n = matrix.shape[0]
    path = "".join(f"M{x} {y}h1v1h-1z" for x, y in dark)
    return f'<svg class="qr" viewBox="-1 -1 {n + 2} {n + 2}" shape-rendering="crispEdges"><path d="{path}"/></svg>'


def stick(img, model="s3", on="", extra=""):
    keys = "".join(f'<i class="key {k}{" on" if k in on.split() else ""}">{"M5" if k == "a" and model == "plus2" else ""}</i>'
                   for k in ("a", "b", "c"))
    return f'<div class="stick {model}">{keys}<img src="{img}">{extra}</div>'


ICONS = {
    "front": '<b class="ic a">1×</b>', "front2": '<b class="ic a">2×</b>', "side": '<b class="ic b">1×</b>',
    "wake": '<b class="ic a">1×</b>',
    "turn": '<svg class="ic" viewBox="0 0 24 24"><rect x="8.6" y="3" width="6.8" height="13" rx="1.6"/>'
            '<path d="M4 14a8.4 8.4 0 0 0 14.6 4.6M18.9 14.6v4.3h-4.3"/></svg>',
    "shake": '<svg class="ic" viewBox="0 0 24 24"><rect x="8.2" y="4.5" width="7.6" height="15" rx="1.8"/>'
             '<path d="M5 8v8M2.2 10v4M19 8v8M21.8 10v4"/></svg>',
}

CSS = """
@page { size: 210mm 297mm; margin: 0 }
* { margin: 0; padding: 0; box-sizing: border-box }
:root { --paper:#f4efe6; --ink:#2b2721; --soft:#5f584d; --line:#d9d1c3; --citrus:#f2b705; --csoft:#fbedc2 }
html { -webkit-print-color-adjust: exact; print-color-adjust: exact }
body { color: var(--ink); background: #fff }
b { font-weight: 600 }
.page { font: 400 calc(9.6pt * var(--fit))/1.38 var(--body); width: 210mm; height: 297mm; padding: 11mm 13mm 9mm; overflow: hidden; position: relative;
        display: flex; flex-direction: column; break-after: page }
.page:last-child { break-after: auto }
h1, h2, h3, .mark { font-family: var(--head); font-weight: var(--hw); line-height: 1.1 }
h1 { font-size: calc(30pt * var(--fit)) } h2 { font-size: calc(17pt * var(--fit)) } h3 { font-size: calc(11.5pt * var(--fit)) }
.mark { font-family: Sniglet !important; font-weight: 800 !important; font-size: 14pt; direction: ltr } .mark i { color: var(--citrus); font-style: normal } .mark span { font-weight: 400; color: var(--soft) }
.lead { font-size: calc(11.5pt * var(--fit)); color: var(--soft); margin-top: 1.6mm; max-width: 150mm; text-wrap: pretty }
.say { font-weight: 600; background: var(--csoft); border-radius: 1.6mm; padding: .3mm 1.8mm .5mm;
       box-decoration-break: clone; -webkit-box-decoration-break: clone }
img { display: block }
.top { display: flex; justify-content: space-between; align-items: flex-start }

/* The stick, held with the front button on the left; buttons sit where they are on the real ones */
.stick { position: relative; border-radius: 2.6mm; padding: 5.5% 5% 5.5% 21%; border: .3mm solid }
.stick.s3 { background: #57585a; border-color: #3d3e40 }
.stick.plus2 { background: #e0642a; border-color: #b44a1c }
.stick img { width: 100%; aspect-ratio: 240/135; border-radius: .6mm; image-rendering: pixelated; background: #000 }
.key { position: absolute; background: var(--ink); font: 600 6pt/1 "Instrument Sans"; color: #fff; display: grid; place-items: center }
.key.a { left: 6%; top: 50%; transform: translateY(-50%) }
.s3 .key.a { left: 8.5%; width: 4.4%; height: 42%; border-radius: 9mm; background: #1f7ff0 }
.plus2 .key.a { width: 10.5%; height: 30%; border-radius: 1.4mm }
.key.b { left: 42%; width: 16%; height: 1.5mm; bottom: -1.5mm; border-radius: 0 0 .8mm .8mm }
.key.c { left: 14%; width: 11%; height: 1.5mm; top: -1.5mm; border-radius: .8mm .8mm 0 0 }
.key.c.on { background: var(--citrus); height: 1.9mm; top: -1.9mm }

.have { margin-top: 3.5mm; border: .3mm solid var(--line); border-radius: 3mm; padding: 2.2mm 4mm; display: flex; gap: 6mm; align-items: baseline }
.have h3 { white-space: nowrap } .have ul { display: flex; gap: 6mm; list-style: none }
.have li { position: relative; padding-inline-start: 4.6mm } .have li:last-child { flex: 1 } .have li:not(:last-child) { max-width: 33mm }
.have li::before { content: ""; position: absolute; inset-inline-start: 0; top: .9mm; width: 2.7mm; height: 2.7mm; border: .35mm solid var(--ink); border-radius: .7mm }

.setup { margin-top: 5mm }
.head { display: flex; justify-content: space-between; align-items: baseline } .head p { font-size: calc(8.8pt * var(--fit)); color: var(--soft) }
.steps { display: grid; grid-template-columns: repeat(4, 1fr); gap: 6mm; margin-top: 2.6mm }
.step .pic { height: 43mm; display: flex; align-items: center; justify-content: center; background: var(--paper); border-radius: 3mm; overflow: hidden; position: relative }
.step .pic .stick { width: 36mm }
.step .n { display: inline-grid; place-items: center; width: 6mm; height: 6mm; border-radius: 50%; background: var(--citrus); font: 800 10.5pt/1 Sniglet; margin-inline-end: 1.6mm; flex: none }
.step h3 { display: flex; align-items: center; margin: 2mm 0 .8mm; min-height: 8.6mm; line-height: 1.05 }
.phone { align-self: flex-end; width: 33mm; height: 40mm; border: 1mm solid var(--ink); border-bottom: 0; border-radius: 4mm 4mm 0 0; overflow: hidden; background: var(--paper) }
.phone img { width: 100%; margin-top: 1.2mm }
.join { display: grid; justify-items: center; gap: 1.2mm; font-weight: 600 }
.join .qr { width: 30mm; background: #fff; border-radius: 2mm }
.tips { margin-top: 3mm; border-top: .3mm solid var(--line); padding-top: 2.4mm; display: grid; grid-template-columns: repeat(3, 1fr); gap: 6mm; font-size: calc(8.8pt * var(--fit)); color: var(--soft) }
.tips b { color: var(--ink) }

.useit { margin: 4.5mm 0 3mm; display: grid; grid-template-columns: 60mm 1fr; gap: 0 8mm }
.useit h2 { grid-column: 1/-1 }
.diagram { padding: 8.5mm 0 0 }
.diagram .stick { width: 56mm; margin: 0 auto }
.lab { position: absolute; font-size: 8.6pt; font-weight: 600; white-space: nowrap; color: var(--ink); line-height: 1 }
.lab::before { content: ""; position: absolute; width: .3mm; background: var(--ink) }
.lab.c { left: 14%; bottom: calc(100% + 5mm) } .lab.c::before { left: 3mm; top: 3.6mm; height: 3mm }
.lab.b { left: 47%; top: calc(100% + 5mm) } .lab.b::before { left: 1.8mm; bottom: 3.6mm; height: 3mm }
.lab.a { left: 0; top: calc(100% + 5mm) } .lab.a::before { left: 5.7mm; bottom: 3.6mm; height: 13mm }
.models { display: grid; gap: 1.6mm; margin: 11mm 2mm 0; font-size: 8.4pt; line-height: 1.25; color: var(--soft) }
.models div { flex: 1; display: flex; gap: 2mm; align-items: center }
.models i { flex: none; width: 9mm; height: 5mm; border-radius: 1mm; position: relative }
.models i::after { content: ""; position: absolute; right: .6mm; top: .7mm; width: 5.6mm; height: 3.6mm; background: #000; border-radius: .2mm }
.models i::before { content: ""; position: absolute; left: .8mm; top: 1.3mm; height: 2.4mm; border-radius: .5mm }
.models .s3 { background: #57585a } .models .s3::before { width: .7mm; background: #1f7ff0 }
.models .plus2 { background: #e0642a } .models .plus2::before { width: 1.3mm; background: var(--ink) }
.uses { list-style: none; display: grid; grid-template-columns: 1fr 1fr; gap: 2.8mm 5mm; padding-top: 3.5mm; align-content: start }
.uses li { display: grid; grid-template-columns: 9mm 1fr; gap: 0 2.6mm }
.uses h3 { font-size: calc(11pt * var(--fit)); margin-bottom: .6mm }
.nw { white-space: nowrap }
.ic { direction: ltr; width: 8.6mm; height: 8.6mm; display: grid; place-items: center; border-radius: 2mm; font: 600 9.5pt/1 "Instrument Sans" }
b.ic.a { background: var(--ink); color: #fff } b.ic.b { border: .5mm solid var(--ink) }
svg.ic { fill: none; stroke: var(--ink); stroke-width: 1.7; stroke-linecap: round; stroke-linejoin: round }
.first { background: var(--citrus); border-radius: 3.5mm; padding: 3.2mm 5mm; display: grid; grid-template-columns: 1.45fr 1fr 21mm; gap: 6mm; align-items: center; margin-top: auto }
.first .q { font: var(--hw) calc(13.5pt * var(--fit))/1.1 var(--head); margin: .8mm 0 1.2mm }
.first .qr { width: 21mm; background: #fff; border-radius: 1.6mm; display: block }
.foot { display: flex; justify-content: space-between; align-items: center; margin-top: 3mm; font-size: 8.4pt; color: var(--soft) }

.back .foot { margin-top: auto; padding-top: 3mm }
.cards { display: grid; grid-template-columns: 1fr 1fr; gap: 4.8mm 8mm; margin-top: 5mm }
.card { display: grid; grid-template-columns: 42mm 1fr; gap: 4mm; align-items: start }
.card img { width: 42mm; aspect-ratio: 240/135; border-radius: 1.6mm }
.card .tr { display: block; margin-top: .8mm; font-weight: 600 } [dir=rtl] .stick, [dir=rtl] .models i { direction: ltr }
.card h3 { margin-bottom: 1.2mm } .card .say { line-height: 1.5 } .card p { margin-top: 1.2mm; font-size: calc(8.9pt * var(--fit)); line-height: 1.34; color: var(--soft) }
.more { margin-top: 5.5mm; padding: 4.4mm 6mm; background: var(--paper); border-radius: 3.5mm }
.more ul { columns: 2; column-gap: 8mm; margin-top: 2.6mm; list-style: none }
.more li { break-inside: avoid; padding: .55mm 0; padding-inline-start: 4mm; position: relative; font-size: calc(9.2pt * var(--fit)) }
.more li::before { content: ""; position: absolute; inset-inline-start: 0; top: 2.1mm; width: 1.8mm; height: 1.8mm; border-radius: 50%; background: var(--citrus) }
.more li span { color: var(--soft) }
.idea { display: flex; gap: 6mm; align-items: center; margin-top: 4.5mm; background: var(--citrus); border-radius: 3.5mm; padding: 3.6mm 5mm }
.idea h3 { font-size: calc(13pt * var(--fit)); flex: none }
"""


def build(lang):
    words = (HERE / f"strings/{lang}.json").read_text()
    for term in ("USB-C", "platform.openai.com/api-keys"):  # Never broken at the hyphen
        words = words.replace(term, f"<span class=nw>{term}</span>")
    t = json.loads(words)
    if lang not in ("en", "de"):
        t["qr_guide"] += " (English)"  # The guide page speaks English and German
    own = lambda n: HERE / f"img/{n}-{lang}.png"  # A screen in this language, if there is one
    img = lambda n: (own(n) if own(n).exists() else HERE / f"img/{n}.png").as_uri()
    head, body = FONTS.get(lang, WESTERN)
    weight = WEIGHTS.get(head, "800")
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        phone = phone_shots(lang, tmp)
        mark = '<div class="mark">zitro<i>.</i><span>spot</span></div>'
        pics = [stick(img("setup"), "s3", "c"),
                f'<div class="join">{qr_svg(WIFI_QR)}<span>{t.get("wifi_label", "WiFi: zitro")}</span></div>',
                f'<div class="phone"><img src="{phone["ai"]}"></div>',
                f'<div class="phone"><img src="{phone["wifi"]}"></div>']
        steps = "".join(f'<div class="step"><div class="pic">{p}</div><h3><span class="n">{i}</span>{s["h"]}</h3><p>{s["p"]}</p></div>'
                        for i, (p, s) in enumerate(zip(pics, t["steps"]), 1))
        labels = "".join(f'<span class="lab {k}">{t[n]}</span>'
                         for k, n in (("c", "btn_power"), ("b", "btn_side"), ("a", "btn_front")))
        uses = "".join(f'<li>{ICONS[u["k"]]}<div><h3>{u["h"]}</h3><p>{u["p"]}</p></div></li>' for u in t["use"])
        cards = "".join(f'<div class="card"><img src="{img(c["img"])}"><div><h3>{c["t"]}</h3><span class="say" dir="auto">{c["say"]}</span>'
                        f'{"<span class=tr>" + c["say_tr"] + "</span>" if "say_tr" in c else ""}'
                        f'<p>{c["p"]}</p></div></div>' for c in t["cards"])
        more = "".join(f"<li><b>{a}</b> <span dir=auto>{b}</span></li>" for a, b in t["more"])
        faces = "".join(f'@font-face{{font-family:{f};font-weight:{w};src:url({u.as_uri()});{r}}}' for f, w, u, r in (
            ("Sniglet", 400, ROOT / "fonts/Sniglet-Regular.ttf", ""), ("Sniglet", 800, ROOT / "fonts/Sniglet-ExtraBold.ttf", ""),
            ('"Instrument Sans"', 400, HERE / "fonts/InstrumentSans-400.ttf", ""), ('"Instrument Sans"', 600, HERE / "fonts/InstrumentSans-600.ttf", "")))
        web = "" if (head, body) == WESTERN else (
            '<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family='
            f'{head.replace(" ", "+")}:wght@{weight}&family={body.replace(" ", "+")}:wght@400;600">')
        stack = f'"Instrument Sans","{body}"' if lang in LATIN_FIRST else f'"{body}","Instrument Sans"'
        root = f':root{{--head:"{head}",Sniglet;--hw:{weight};--body:{stack}}} .front{{--fit:1}} .back{{--fit:1}}'
        html = f"""<!DOCTYPE html><html lang="{lang}" dir="{t.get('dir', 'ltr')}"><meta charset="utf-8"><title>{t["title"]}</title>{web}
<style>{faces}{CSS}{root}</style>
<section class="page front">
  <div class="top"><div><h1>{t["title"]}</h1><p class="lead">{t["lead"]}</p></div>{mark}</div>
  <div class="have"><h3>{t["have_h"]}</h3><ul>{"".join(f"<li>{x}</li>" for x in t["have"])}</ul></div>
  <div class="setup"><div class="head"><h2>{t["setup_h"]}</h2><p>{t["skip_p"]}</p></div><div class="steps">{steps}</div>
    <div class="tips">{"".join(f"<p>{x}</p>" for x in t["tips"])}</div></div>
  <div class="useit"><h2>{t["use_h"]}</h2>
    <div class="diagram">{stick(img("heart"), "s3", "", labels)}
      <div class="models"><div><i class="s3"></i>{t["s3_note"]}</div><div><i class="plus2"></i>{t["plus2_note"]}</div></div></div>
    <ul class="uses">{uses}</ul></div>
  <div class="first"><div><h3>{t["first_h"]}</h3><p class="q">{t["first_say"]}</p><p>{t["first_p"]}</p></div>
    <div><p>{t["later_p"]}</p><p style="margin-top:1.6mm">{t["qr_guide"]}</p></div>{qr_svg(GUIDE_URL + ("de" if lang == "de" else "en"))}</div>
  <div class="foot"><span>{t["foot"]}</span><b>{t["turn_over"]}</b></div>
</section>
<section class="page back">
  <div class="top"><div><h1>{t["back_title"]}</h1><p class="lead">{t["back_lead"]}</p></div>{mark}</div>
  <div class="cards">{cards}</div>
  <div class="more"><h2>{t["more_h"]}</h2><ul>{more}</ul></div>
  <div class="idea"><h3>{t["idea_h"]}</h3><p>{t["idea_p"]}</p></div>
  <div class="foot"><span>{t["check_p"]}</span><span>{t["foot"]}</span></div>
</section></html>"""
        page, trial = tmp / "sheet.html", tmp / "trial.pdf"
        out = ROOT / "webpage2/guide" / f"zitro-getting-started-{lang}.pdf"
        out.parent.mkdir(exist_ok=True)
        # The pages clip what doesn't fit, so let each side grow on trial: a second sheet means text would be cut
        # off. Longer languages get slightly smaller type, each side on its own, down to 88 %
        sizes = []
        for side, other in (("front", "back"), ("back", "front")):
            for fit in (1, 0.97, 0.94, 0.91, 0.88):
                html = re.sub(rf"\.{side}{{--fit:[\d.]+}}", f".{side}{{--fit:{fit}}}", html, count=1)
                page.write_text(html.replace("</style>", f".{other}{{display:none}} .{side}{{height:auto;min-height:297mm;"
                                                         "overflow:visible;break-after:auto}</style>", 1))
                chrome("--no-pdf-header-footer", f"--print-to-pdf={trial}", page.as_uri())
                info = subprocess.run(["pdfinfo", str(trial)], check=True, capture_output=True, text=True).stdout
                if re.search(r"Pages:\s+1\b", info):
                    break
            else:
                out.unlink(missing_ok=True)
                sys.exit(f"{lang}: the {side} side is too long, shorten strings/{lang}.json")
            sizes.append(f"{side} {fit:.0%}")
        page.write_text(html)
        chrome("--no-pdf-header-footer", f"--print-to-pdf={out}", page.as_uri())
        print(f"{out.relative_to(ROOT)}  {", ".join(sizes)}")


wanted = sys.argv[1:] or ["en"]
if wanted == ["all"]:
    wanted = sorted(p.stem for p in (HERE / "strings").glob("*.json"))
for language in wanted:
    build(language)
