"""Turns the layers of app_shell.py and app_views.py into small pictures for the app (Resources/shell).

    blender -b --factory-startup -P app_shell_pack.py -- --in DIR --out ../app/Resources/shell

day, night and the pressed pieces: normal pictures (sRGB). led: light divided by LED_MAX, so that the bright cores survive."""
import bpy, json, os, subprocess, sys
import numpy as np
A = sys.argv[sys.argv.index("--") + 1:]; IN, OUT = A[A.index("--in") + 1], A[A.index("--out") + 1]; LED_MAX = 4.0
os.makedirs(OUT, exist_ok=True); meta = json.load(open(os.path.join(IN, "shell.json"))) if os.path.exists(os.path.join(IN, "shell.json")) else None; rng = np.random.default_rng(1)
def srgb(x): return np.where(x < 0.0031308, 12.92 * x, 1.055 * np.maximum(x, 1e-9) ** (1 / 2.4) - 0.055)
def shoulder(x): return np.where(x < 0.8, x, 0.8 + 0.2 * np.tanh((x - 0.8) / 0.2))
for f in sorted(os.listdir(IN)):
    n, e = os.path.splitext(f)
    if e != ".exr": continue
    i = bpy.data.images.load(os.path.join(IN, f)); w, h = i.size; a = np.empty(w * h * 4, np.float32); i.pixels.foreach_get(a); a = a.reshape(h, w, 4)
    v = srgb(np.clip(a[..., :3] / LED_MAX, 0, 1)) if n.split("-")[-1] == "led" else srgb(np.clip(shoulder(a[..., :3]), 0, 1))
    b = np.ones((h, w, 4), np.float32); b[..., :3] = np.clip(v + (rng.random((h, w, 1)) - 0.5) / 255, 0, 1)      # a little noise against bands in the soft light
    o = bpy.data.images.new(n, w, h); o.colorspace_settings.name = "Non-Color"; o.pixels.foreach_set(b.ravel()); o.file_format = "PNG"; o.filepath_raw = os.path.join(OUT, n + ".png"); o.save()
    if "_" not in n:
        subprocess.run(["sips", "-s", "format", "heic", "-s", "formatOptions", "85" if not n.startswith("turn") else "62", os.path.join(OUT, n + ".png"), "--out", os.path.join(OUT, n + ".heic")], check=True, capture_output=True); os.remove(os.path.join(OUT, n + ".png"))
if meta: json.dump({**meta, "ledMax": LED_MAX}, open(os.path.join(OUT, "shell.json"), "w"))
if os.path.exists(os.path.join(IN, "views.json")): json.dump(json.load(open(os.path.join(IN, "views.json"))), open(os.path.join(OUT, "views.json"), "w"), separators=(",", ":"))       # from app_views.py
