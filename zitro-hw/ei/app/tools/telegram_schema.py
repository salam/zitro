#!/usr/bin/env python3
"""Writes Resources/telegram.tl: Telegram's complete official schema, one line for each constructor and method.

    python3 tools/telegram_schema.py            fetches the current layer from core.telegram.org
    python3 tools/telegram_schema.py <folder>   uses json, mtproto-json and page.html that were saved there

The JSON does not say which layer it is, so its ids are compared with the page that does. After a new layer: run the tests, they read a message of every kind the chat uses.
"""
import datetime, html, json, pathlib, re, sys, urllib.request

BASE = "https://core.telegram.org/schema"
# Of MTProto, made of other messages, with lengths of their own: read by hand in TgTalk.swift, never by the table. (The API has a «message» too, that one stays.)
BY_HAND = {"vector", "message", "msg_container", "msg_copy", "gzip_packed", "rpc_result"}


def load(name, url):
    if len(sys.argv) > 1:
        return (pathlib.Path(sys.argv[1]) / name).read_text(encoding="utf8")
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "ZitroEi/0.1"}), timeout=60) as r:
        return r.read().decode("utf8")


def line(c, name):
    return " ".join([f"{c[name]}#{int(c['id']) & 0xFFFFFFFF:08x}"] + [f"{p['name']}:{p['type']}" for p in c["params"]] + ["=", c["type"]])


api, proto, page = json.loads(load("json", BASE + "/json")), json.loads(load("mtproto-json", BASE + "/mtproto-json")), load("page.html", BASE)
layer = int(re.search(r"Layer (\d+) <b class=\"caret\"", page).group(1))
shown = {(n, i.zfill(8)) for n, i in re.findall(r"([A-Za-z0-9_.]+)#([0-9a-f]{1,8})\b", html.unescape(re.sub(r"<[^>]+>", "", page)))}
mine = {(c[k], f"{int(c['id']) & 0xFFFFFFFF:08x}") for l, k in ((api["constructors"], "predicate"), (api["methods"], "method")) for c in l}
missing = {m for m in mine if m not in shown}
assert len(missing) < 5, f"the JSON is not layer {layer}: {sorted(missing)[:10]}"

out = [f"// Telegram's TL schema, layer {layer}, and the one of MTProto, from {BASE}/json and {BASE}/mtproto-json, fetched {datetime.date.today()}. Made by tools/telegram_schema.py, not edited by hand."]
out += [line(c, "predicate") for c in [c for c in proto["constructors"] if c["predicate"] not in BY_HAND] + [c for c in api["constructors"] if c["predicate"] != "vector"]]
out += ["---functions---"] + [line(c, "method") for c in proto["methods"] + api["methods"]]
ids = [re.search(r"#(\w{8})", l).group(1) for l in out if "#" in l]
assert len(ids) == len(set(ids)), "two things with the same number"
pathlib.Path(__file__).resolve().parent.parent.joinpath("Resources/telegram.tl").write_text("\n".join(out) + "\n", encoding="utf8")
print(f"layer {layer}, {len(ids)} lines, not on the page: {sorted(missing)}")
