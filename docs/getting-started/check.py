#!/usr/bin/env python3
"""Compare strings/<lang>.json with the English: same keys, same tags, fixed words kept.

  python3 docs/getting-started/check.py [lang ...]     (default: every language in strings/)
"""
import json
import re
import sys
from pathlib import Path

STRINGS = Path(__file__).resolve().parent / "strings"
FIXED = ["StickS3", "PLUS2", "SETUP", "zitro.local", "192.168.4.1", "zitro.spot/onboarding", "platform.openai.com/api-keys", "USB-C"]
NO_SCRIPT = {"ar", "hi", "bn", "zh"}  # The stick's screen can't show these: questions stay English, with a translation
OPTIONAL = {"dir", "wifi_label"}


def compare(en, tr, path, bad, lang):
    if type(en) is not type(tr):
        bad.append(f"{path}: {type(tr).__name__} instead of {type(en).__name__}")
    elif isinstance(en, dict):
        extra = OPTIONAL if not path else {"say_tr"} if lang in NO_SCRIPT else set()
        for k in en.keys() - tr.keys():
            bad.append(f"{path}.{k}: missing")
        for k in tr.keys() - en.keys() - extra:
            bad.append(f"{path}.{k}: not in English")
        for k in en.keys() & tr.keys():
            if k in ("k", "img") and en[k] != tr[k]:
                bad.append(f"{path}.{k}: must stay {en[k]}")
            compare(en[k], tr[k], f"{path}.{k}", bad, lang)
    elif isinstance(en, list):
        if len(en) != len(tr):
            bad.append(f"{path}: {len(tr)} items instead of {len(en)}")
        for i, (a, b) in enumerate(zip(en, tr)):
            compare(a, b, f"{path}[{i}]", bad, lang)
    else:
        if not tr.strip():
            bad.append(f"{path}: empty")
        if re.findall(r"</?\w+[^>]*>", tr).count("<b>") != tr.count("</b>") or set(re.findall(r"<[^>]*>", tr)) - {"<b>", "</b>"}:
            bad.append(f"{path}: broken or unknown tags")
        if ("<b>" in en) != ("<b>" in tr):
            bad.append(f"{path}: bold differs")
        for word in FIXED:
            if word in en and word not in tr:
                bad.append(f"{path}: {word} is missing")
        if "—" in tr:
            bad.append(f"{path}: em dash")


english = json.loads((STRINGS / "en.json").read_text())
failed = False
for code in sys.argv[1:] or sorted(p.stem for p in STRINGS.glob("*.json")):
    words = json.loads((STRINGS / f"{code}.json").read_text())
    problems = []
    compare(english, words, "", problems, code)
    if words["lang"] != code:
        problems.append(f"lang: {words['lang']} instead of {code}")
    if code in NO_SCRIPT:
        problems += [f"cards[{i}]: say_tr missing" for i, c in enumerate(words["cards"]) if not c.get("say_tr")]
        problems += [f"cards[{i}].say: must stay English" for i, (a, c) in enumerate(zip(english["cards"], words["cards"]))
                     if a["say"].replace(" ", " ") != c["say"].replace(" ", " ")]
    print(f"{code}: " + ("ok" if not problems else "\n  ".join(["", *problems])))
    failed |= bool(problems)
sys.exit(failed)
